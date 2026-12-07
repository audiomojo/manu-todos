import AppKit

/// One to-do: urgency-colored border, checkbox, description, due date, and attachment chips.
final class TodoTileView: DropTargetView, NSTextFieldDelegate {
    var onComplete: (() -> Void)?
    var onRename: ((String) -> Void)?
    var onChangeDue: ((DayDate) -> Void)?
    var onSleep: (() -> Void)?
    var onRepeat: (() -> Void)?
    /// The file's own icon for a chip, if it can be found.
    var iconFor: ((Attachment) -> NSImage?)?
    /// The tile changed height while its description is being edited.
    var onHeightChange: (() -> Void)?
    var onDelete: (() -> Void)?
    var onOpenAttachment: ((Attachment) -> Bool)?
    var onRemoveAttachment: ((Attachment) -> Void)?

    private let checkbox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let textField = DoubleClickTextField(wrappingLabelWithString: "")
    private let dueButton = NSButton(title: "", target: nil, action: nil)
    private let repeatButton = NSButton(image: NSImage(systemSymbolName: "arrow.triangle.2.circlepath",
                                                       accessibilityDescription: "Repeat")!, target: nil, action: nil)
    private var repeatPopover: NSPopover?
    private let sleepButton = NSButton(image: NSImage(systemSymbolName: "moon.zzz", accessibilityDescription: "Sleep")!,
                                       target: nil, action: nil)
    private let chips = NSStackView()
    private var urgencyColor: NSColor = .systemGreen
    private var todo: Todo?
    private var calendar = Calendar.current
    private var popover: NSPopover?
    private var lastPickerDate: Date?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.borderWidth = 1.5

        checkbox.target = self
        checkbox.action = #selector(checked)
        checkbox.setContentHuggingPriority(.required, for: .horizontal)

        // Not selectable, or the first click hands the mouse to the text editor and the double-click never arrives.
        textField.isSelectable = false
        textField.maximumNumberOfLines = 0
        textField.lineBreakMode = .byWordWrapping
        textField.font = .systemFont(ofSize: NSFont.systemFontSize + 1)
        textField.delegate = self
        textField.onDoubleClick = { [weak self] in self?.beginEditing() }
        textField.onHeightChange = { [weak self] in self?.onHeightChange?() }
        textField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        dueButton.isBordered = false
        dueButton.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .medium)
        dueButton.target = self
        dueButton.action = #selector(showDatePicker)
        dueButton.toolTip = "Change due date"
        dueButton.setContentHuggingPriority(.required, for: .horizontal)
        dueButton.setContentCompressionResistancePriority(.required, for: .horizontal)

        sleepButton.isBordered = false
        sleepButton.contentTintColor = .secondaryLabelColor
        sleepButton.target = self
        sleepButton.action = #selector(sleepTapped)
        sleepButton.toolTip = sleepTooltip(days: sleepDays)
        sleepButton.setContentHuggingPriority(.required, for: .horizontal)
        sleepButton.setContentCompressionResistancePriority(.required, for: .horizontal)

        repeatButton.isBordered = false
        repeatButton.target = self
        repeatButton.action = #selector(repeatTapped)
        repeatButton.setContentHuggingPriority(.required, for: .horizontal)
        repeatButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        seriesChanged()

        let top = NSStackView(views: [checkbox, textField, repeatButton, sleepButton, dueButton])
        top.alignment = .firstBaseline
        top.distribution = .fill
        top.spacing = 6
        textField.setContentHuggingPriority(.defaultLow, for: .horizontal)

        // One chip per line so every name stays readable.
        chips.orientation = .vertical
        chips.alignment = .leading
        chips.spacing = 3

        let stack = NSStackView(views: [top, chips])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 4
        stack.edgeInsets = NSEdgeInsets(top: 8, left: 10, bottom: 8, right: 10)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            top.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -20),
            chips.widthAnchor.constraint(lessThanOrEqualTo: stack.widthAnchor, constant: -20),
        ])
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    // Frames in the tile's coordinates, for the layout self-test.
    var descriptionFrame: NSRect { convert(textField.bounds, from: textField) }
    var dueFrame: NSRect { convert(dueButton.bounds, from: dueButton) }
    var checkboxFrame: NSRect { convert(checkbox.bounds, from: checkbox) }
    var sleepFrame: NSRect { convert(sleepButton.bounds, from: sleepButton) }
    var chipIcons: [NSImage?] { chips.arrangedSubviews.compactMap { ($0 as? AttachmentChip)?.shownIcon } }
    var repeatFrame: NSRect { convert(repeatButton.bounds, from: repeatButton) }
    var repeatTint: NSColor? { repeatButton.contentTintColor }
    var repeatToolTip: String? { repeatButton.toolTip }
    /// Presses the ↻ button (for the self-test).
    func clickRepeat() { repeatButton.performClick(nil) }

    /// The series this to-do belongs to; the ↻ is faint for a one-off and accent-colored in a series.
    var series: Series? {
        didSet { seriesChanged() }
    }
    var isRepeating: Bool { series != nil }

    private func seriesChanged() {
        repeatButton.contentTintColor = isRepeating ? .controlAccentColor : .secondaryLabelColor
        repeatButton.toolTip = series.map { $0.rule.summary(calendar: calendar) } ?? "Repeat…"
    }

    /// Shows the Repeat panel under the ↻ button.
    func presentRepeatPanel(_ panel: RepeatPanel) {
        repeatPopover?.close()
        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentViewController = panel
        if window != nil, !repeatButton.bounds.isEmpty {
            popover.show(relativeTo: repeatButton.bounds, of: repeatButton, preferredEdge: .maxY)
        }
        repeatPopover = popover
    }

    func closeRepeatPanel() {
        repeatPopover?.close()
        repeatPopover = nil
    }
    var sleepToolTip: String? { sleepButton.toolTip }
    /// Presses the sleep button (for the self-test).
    func clickSleep() { sleepButton.performClick(nil) }

    /// How many days the sleep button pushes the to-do; shown in its tooltip.
    var sleepDays = SleepSetting.defaultDays {
        didSet { sleepButton.toolTip = sleepTooltip(days: sleepDays) }
    }
    var isEditingDescription: Bool { textField.currentEditor() != nil }
    var descriptionEditor: NSTextView? { textField.currentEditor() as? NSTextView }
    /// Types `text` into the open editor and presses Return (for the self-test).
    func commitDescriptionEdit(_ text: String) {
        textField.currentEditor()?.string = text
        window?.makeFirstResponder(nil)
    }

    func show(_ todo: Todo, today: DayDate, calendar: Calendar, isMissing: (Attachment) -> Bool) {
        self.todo = todo
        self.calendar = calendar
        checkbox.state = .off
        if textField.currentEditor() == nil { textField.stringValue = todo.text }
        textField.toolTip = todo.text
        dueButton.title = dueLabel(todo.due, today: today, calendar: calendar)
        switch DayDate.urgency(due: todo.due, today: today) {
        case .later: urgencyColor = .systemGreen
        case .today: urgencyColor = .systemYellow
        case .overdue: urgencyColor = .systemRed
        }
        dueButton.contentTintColor = urgencyColor == .systemRed ? .systemRed : .labelColor
        highlightChanged()

        chips.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for attachment in todo.attachments {
            let chip = AttachmentChip(attachment: attachment, isMissing: isMissing(attachment), icon: iconFor?(attachment))
            chip.onOpen = { [weak self] in self?.onOpenAttachment?(attachment) ?? false }
            chip.onRemove = { [weak self] in self?.onRemoveAttachment?(attachment) }
            chips.addArrangedSubview(chip)
        }
        chips.isHidden = todo.attachments.isEmpty
    }

    override func highlightChanged() {
        // Layer colors are fixed when set, so resolve them for this view's own light/dark mode.
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.borderColor = urgencyColor.cgColor
            layer?.backgroundColor = (isHighlighted ? NSColor.controlAccentColor.withAlphaComponent(0.15)
                                                    : NSColor.controlBackgroundColor).cgColor
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        highlightChanged()
    }

    /// Wrapping text needs to know its width to report its height.
    override func layout() {
        super.layout()
        let width = textField.frame.width
        if width > 0, textField.preferredMaxLayoutWidth != width {
            textField.preferredMaxLayoutWidth = width
            needsLayout = true
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        menu.addItem(withTitle: "Edit", action: #selector(editTodo), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Delete", action: #selector(deleteTodo), keyEquivalent: "").target = self
        return menu
    }

    // MARK: Actions

    @objc private func checked() { onComplete?() }
    @objc private func deleteTodo() { onDelete?() }
    @objc private func editTodo() { beginEditing() }
    @objc private func sleepTapped() { onSleep?() }
    @objc private func repeatTapped() { onRepeat?() }

    @objc private func showDatePicker() {
        guard let todo else { return }
        let picker = NSDatePicker()
        picker.datePickerStyle = .clockAndCalendar
        picker.datePickerElements = .yearMonthDay
        picker.calendar = calendar
        picker.timeZone = calendar.timeZone
        picker.dateValue = todo.due.date(in: calendar)
        lastPickerDate = picker.dateValue
        picker.target = self
        picker.action = #selector(datePicked(_:))
        picker.sizeToFit()

        let controller = NSViewController()
        let container = NSView(frame: NSRect(origin: .zero, size: NSSize(width: picker.frame.width + 16,
                                                                          height: picker.frame.height + 16)))
        picker.frame.origin = NSPoint(x: 8, y: 8)
        container.addSubview(picker)
        controller.view = container

        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentViewController = controller
        popover.show(relativeTo: dueButton.bounds, of: dueButton, preferredEdge: .maxY)
        self.popover = popover
    }

    @objc private func datePicked(_ picker: NSDatePicker) {
        let previous = lastPickerDate ?? picker.dateValue
        lastPickerDate = picker.dateValue
        guard datePickCloses(previous: previous, picked: picker.dateValue, calendar: calendar) else { return }
        popover?.close()
        onChangeDue?(DayDate(date: picker.dateValue, calendar: calendar))
    }

    // MARK: Editing the description

    private var isCancelling = false

    func beginEditingDescription() { beginEditing() }
    /// Types into the open editor without ending the edit (for the self-test).
    func typeIntoDescriptionEditor(_ text: String) { textField.currentEditor()?.string = text }

    private func beginEditing() {
        textField.isEditable = true
        textField.isSelectable = true
        textField.drawsBackground = true
        window?.makeFirstResponder(textField)
        textField.currentEditor()?.selectAll(nil)
        textField.heightMayHaveChanged()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if selector == #selector(NSResponder.cancelOperation(_:)) {
            isCancelling = true
            textField.stringValue = todo?.text ?? ""
            window?.makeFirstResponder(nil)
            return true
        }
        return false
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        textField.isEditable = false
        textField.drawsBackground = false
        let text = textField.stringValue
        if isCancelling || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            textField.stringValue = todo?.text ?? ""
        } else if text != todo?.text {
            onRename?(text)
        }
        isCancelling = false
        textField.heightMayHaveChanged()
    }
}

/// The graphical picker also reports month-arrow clicks as picks; only a day picked in the shown month closes it.
func datePickCloses(previous: Date, picked: Date, calendar: Calendar) -> Bool {
    calendar.isDate(previous, equalTo: picked, toGranularity: .month)
}

/// A label that reports double-clicks, for starting an inline edit.
/// While editing it stays tall enough to show the whole text, growing as you type.
final class DoubleClickTextField: NSTextField {
    var onDoubleClick: (() -> Void)?
    /// Called when the box changes height while editing, so the window can refit.
    var onHeightChange: (() -> Void)?

    override func mouseDown(with event: NSEvent) {
        if !isEditable, event.clickCount == 2 { onDoubleClick?(); return }
        super.mouseDown(with: event)
    }

    /// A label sizes itself from its own text, but while editing that text lives in the field editor,
    /// so measure the editor's wrapped text instead.
    override var intrinsicContentSize: NSSize {
        var size = super.intrinsicContentSize
        guard let editor = currentEditor() as? NSTextView, let manager = editor.layoutManager,
              let container = editor.textContainer else { return size }
        manager.ensureLayout(for: container)
        size.height = max(size.height, ceil(manager.usedRect(for: container).height + editor.textContainerInset.height * 2))
        return size
    }

    func heightMayHaveChanged() {
        invalidateIntrinsicContentSize()
        onHeightChange?()
    }

    override func textDidChange(_ notification: Notification) {
        super.textDidChange(notification)
        heightMayHaveChanged()
    }
}
