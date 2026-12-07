import AppKit

/// The floating window: an entry field on top, then one tile per open to-do, soonest due first.
@MainActor
final class TodoWindowController: NSObject, NSWindowDelegate {
    let panel: NSPanel
    /// Right-clicking empty window space shows this (the menu bar icon's menu, which macOS may hide).
    var contextMenu: (() -> NSMenu)? {
        didSet { (panel.contentView as? DropTargetView)?.contextMenu = contextMenu }
    }
    private let store: TodoStore
    private let calendar: Calendar
    private var today: DayDate

    private let field = EntryField()
    private let addButton = NSButton(title: "Add", target: nil, action: nil)
    private let tilesStack = NSStackView()
    private let scrollView = NSScrollView()
    private var scrollHeight: NSLayoutConstraint!
    private let emptyLabel = NSTextField(labelWithString: "Nothing to do — type above or drop an email")

    private let frameDefaultsKey = "panelFrame"
    private let minWidth: CGFloat = 280
    /// True while we position the panel ourselves, so only user moves and resizes get saved.
    private var isPlacing = false
    private var dock: DockController!
    /// Where the window's spot is saved; tests pass a throwaway store.
    private let defaults: UserDefaults

    /// `dockCenter` is how it talks to Alarm Timer; tests and snapshots pass a private one.
    init(store: TodoStore, calendar: Calendar = .autoupdatingCurrent,
         dockCenter: NotificationCenter = DistributedNotificationCenter.default(), defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.store = store
        self.calendar = calendar
        self.today = store.today
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 340, height: 200),
                        styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        super.init()
        panel.title = "To Do"
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = makeContent()
        dock = DockController(panel: panel, app: "local.todolist", peer: "local.alarmtimer", center: dockCenter,
                              defaults: defaults)
        dock.place = { [unowned self] in self.place($0) }
        dock.save = { [unowned self] in self.defaults.set(NSStringFromRect($0), forKey: self.frameDefaultsKey) }
        rebuild()
        restoreFrame()
        panel.delegate = self
        dock.start()
    }

    // MARK: Building

    private func makeContent() -> NSView {
        field.placeholderString = "Add a to-do…"
        field.target = self
        field.action = #selector(submit)
        field.onHeightChange = { [weak self] in self?.fitHeight() }
        addButton.bezelStyle = .rounded
        addButton.target = self
        addButton.action = #selector(submit)
        let bar = NSStackView(views: [field, addButton])
        bar.spacing = 8

        tilesStack.orientation = .vertical
        tilesStack.alignment = .leading
        tilesStack.spacing = 6
        tilesStack.translatesAutoresizingMaskIntoConstraints = false
        let document = FlippedView()
        document.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(tilesStack)
        scrollView.documentView = document
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollHeight = scrollView.heightAnchor.constraint(equalToConstant: 60)
        NSLayoutConstraint.activate([
            tilesStack.topAnchor.constraint(equalTo: document.topAnchor),
            tilesStack.leadingAnchor.constraint(equalTo: document.leadingAnchor),
            tilesStack.trailingAnchor.constraint(equalTo: document.trailingAnchor),
            tilesStack.bottomAnchor.constraint(equalTo: document.bottomAnchor),
            document.leadingAnchor.constraint(equalTo: scrollView.contentView.leadingAnchor),
            document.trailingAnchor.constraint(equalTo: scrollView.contentView.trailingAnchor),
            document.topAnchor.constraint(equalTo: scrollView.contentView.topAnchor),
            scrollHeight,
        ])

        emptyLabel.textColor = .tertiaryLabelColor
        emptyLabel.alignment = .center
        emptyLabel.lineBreakMode = .byWordWrapping

        let stack = NSStackView(views: [bar, scrollView])
        stack.orientation = .vertical
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 10, left: 12, bottom: 12, right: 12)
        stack.translatesAutoresizingMaskIntoConstraints = false
        for view in [bar, scrollView] {
            view.leadingAnchor.constraint(equalTo: stack.leadingAnchor, constant: 12).isActive = true
            view.trailingAnchor.constraint(equalTo: stack.trailingAnchor, constant: -12).isActive = true
        }

        // Dropping anywhere that isn't a tile makes a new to-do.
        let content = DropTargetView()
        content.store = store
        content.onDrop = { [weak self] attachments in self?.addTodo(from: attachments) }
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
        ])
        return content
    }

    /// Replaces the tiles with one per open to-do, then fits the window to them.
    private var isRebuilding = false
    private var rebuildAgain = false

    /// Removing a tile that's being renamed ends the edit, which saves and asks for another rebuild
    /// mid-rebuild; that request is run afterwards instead of nesting (which duplicated tiles).
    private func rebuild() {
        if isRebuilding { rebuildAgain = true; return }
        isRebuilding = true
        defer { isRebuilding = false }
        repeat {
            rebuildAgain = false
            rebuildOnce()
        } while rebuildAgain
    }

    private func rebuildOnce() {
        tilesStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        tiles = [:]
        let open = store.open
        if open.isEmpty {
            add(emptyLabel)
        }
        for todo in open {
            let tile = makeTile(for: todo.id)
            tiles[todo.id] = tile
            tile.sleepDays = SleepSetting(defaults: defaults).days
            tile.series = store.series(for: todo.id)
            tile.iconFor = { [store] attachment in
                let path = attachment.kind == .file ? attachment.lastPath : store.url(for: attachment)?.path
                guard let path, FileManager.default.fileExists(atPath: path),
                      let icon = NSWorkspace.shared.icon(forFile: path).copy() as? NSImage else { return nil }
                icon.size = NSSize(width: 16, height: 16)
                return icon
            }
            tile.show(todo, today: today, calendar: calendar) { attachment in
                attachment.kind == .file ? FileLink.resolve(attachment, mount: false) == nil
                    : !FileManager.default.fileExists(atPath: store.url(for: attachment)?.path ?? "")
            }
            add(tile)
        }
        fitHeight()
    }

    private func add(_ view: NSView) {
        tilesStack.addArrangedSubview(view)
        view.leadingAnchor.constraint(equalTo: tilesStack.leadingAnchor).isActive = true
        view.trailingAnchor.constraint(equalTo: tilesStack.trailingAnchor).isActive = true
    }

    private func makeTile(for id: UUID) -> TodoTileView {
        let tile = TodoTileView()
        tile.store = store
        tile.onComplete = { [weak self] in self?.store.complete(id) }
        tile.onRename = { [weak self] text in self?.store.setText(id, text) }
        tile.onChangeDue = { [weak self] due in self?.store.setDue(id, due) }
        tile.onDelete = { [weak self] in self?.store.delete(id) }
        tile.onHeightChange = { [weak self] in self?.fitHeight() }
        tile.onRepeat = { [weak self, weak tile] in
            guard let self, let tile else { return }
            self.showRepeatPanel(for: id, on: tile)
        }
        tile.onSleep = { [weak self] in
            guard let self else { return }
            self.store.sleep(id, days: SleepSetting(defaults: self.defaults).days)
        }
        tile.onDrop = { [weak self] attachments in
            guard let self else { return }
            // The to-do may have been checked off or deleted while the files arrived.
            if self.store.open.contains(where: { $0.id == id }) {
                self.store.addAttachments(attachments, to: id)
            } else {
                self.addTodo(from: attachments)
            }
        }
        tile.onOpenAttachment = { [weak self] attachment in
            guard let self else { return false }
            return AttachmentOpener.open(attachment, in: id, store: self.store)
        }
        tile.onRemoveAttachment = { [weak self] attachment in self?.store.removeAttachment(attachment.id, from: id) }
        return tile
    }

    /// The open Repeat panel (the self-test drives it).
    private(set) var repeatPanel: RepeatPanel?

    private func showRepeatPanel(for id: UUID, on tile: TodoTileView) {
        guard let todo = store.todos.first(where: { $0.id == id }) else { return }
        let existing = store.series(for: id)
        let panel = RepeatPanel(rule: existing?.rule ?? .starting(on: todo.due, calendar: calendar),
                                leadDays: existing?.leadDays ?? 0, end: existing?.end ?? .never,
                                text: existing?.text, calendar: calendar)
        // Close first: saving rebuilds the tiles, which would leave the popover pointing at a removed tile.
        let finish = { [weak self, weak tile] in
            tile?.closeRepeatPanel()
            self?.repeatPanel = nil
        }
        panel.onCancel = finish
        panel.onSave = { [weak self] rule, lead, end, text in
            finish()
            guard let self else { return }
            if let existing {
                self.store.updateSeries(existing.id, text: text ?? existing.text, rule: rule, leadDays: lead, end: end)
            } else {
                self.store.startSeries(from: id, rule: rule, leadDays: lead, end: end)
            }
        }
        panel.onStop = { [weak self] in
            finish()
            if let existing { self?.store.stopSeries(existing.id) }
        }
        repeatPanel = panel
        tile.presentRepeatPanel(panel)
    }

    var tileCount: Int { tilesStack.arrangedSubviews.filter { $0 is TodoTileView }.count }
    func tile(for id: UUID) -> TodoTileView? { tiles[id] }
    private var tiles: [UUID: TodoTileView] = [:]

    private let fieldEditor = NoDropFieldEditor()
    /// Text fields here don't take drops, so a drop on the entry field makes a to-do instead of pasting a path.
    func windowWillReturnFieldEditor(_ sender: NSWindow, to client: Any?) -> Any? { fieldEditor }

    // MARK: Updating

    /// Called whenever the to-dos change and when the day changes.
    func refresh(today: DayDate) {
        self.today = today
        rebuild()
    }

    func show() {
        if !panel.isVisible, !isOnScreen(panel.frame) { placeAtDefault() }
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(field)
        dock.announce()
    }

    /// From the menu bar icon: brings the window to the clicked display (just under the icon) if it's elsewhere,
    /// otherwise shows or hides it.
    func toggle(nearIcon icon: NSRect? = nil) {
        let screens = NSScreen.screens.map { (frame: $0.frame, visible: $0.visibleFrame) }
        let moved = icon.flatMap { Self.placement(for: panel.frame, nearIcon: $0, screens: screens) }
        if panel.isVisible, moved == nil { panel.close(); return }
        if let moved { dock.detach(); place(moved); fitHeight() }
        show()
    }

    /// Where the window should go when the icon at `icon` is clicked, or nil if it's already on that display.
    static func placement(for frame: NSRect, nearIcon icon: NSRect,
                          screens: [(frame: NSRect, visible: NSRect)]) -> NSRect? {
        let iconCenter = NSPoint(x: icon.midX, y: icon.midY)
        guard let screen = screens.first(where: { $0.frame.contains(iconCenter) }) else { return nil }
        let shown = screen.visible.intersection(frame)
        if shown.width >= min(frame.width, 100), shown.height >= min(frame.height, 60) { return nil }
        let visible = screen.visible
        let width = min(frame.width, visible.width), height = min(frame.height, visible.height)
        let x = min(max(icon.midX - width / 2, visible.minX), visible.maxX - width)
        return NSRect(x: x, y: visible.maxY - height, width: width, height: height)
    }

    // MARK: Adding

    @objc private func submit() {
        guard store.add(text: field.stringValue) != nil else { return }
        field.stringValue = ""
    }

    /// A drop on the window: one new to-do named after the first item, with everything attached.
    private func addTodo(from attachments: [Attachment]) {
        guard let first = attachments.first else { return }
        let name = first.kind == .email ? first.title : (first.title as NSString).deletingPathExtension
        guard let todo = store.add(text: name.isEmpty ? first.title : name) else { return }
        store.addAttachments(attachments, to: todo.id)
    }

    // MARK: Window placement

    /// Sizes the window to its tiles (up to 70% of the screen, then they scroll), keeping the top edge where it is.
    private func fitHeight() {
        guard let content = panel.contentView else { return }
        content.layoutSubtreeIfNeeded()
        tilesStack.layoutSubtreeIfNeeded()
        let visible = (panel.screen ?? NSScreen.main)?.visibleFrame
        let maxTiles = (visible?.height ?? 800) * 0.7
        scrollHeight.constant = min(max(tilesStack.fittingSize.height, 40), maxTiles)
        content.layoutSubtreeIfNeeded()
        let contentHeight = content.fittingSize.height
        panel.contentMinSize = NSSize(width: minWidth, height: contentHeight)
        panel.contentMaxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: contentHeight)

        var frame = panel.frame
        let top = frame.maxY
        frame.size.height = panel.frameRect(forContentRect: NSRect(x: 0, y: 0, width: frame.width, height: contentHeight)).height
        if let visible {
            frame.size.height = min(frame.size.height, visible.height)
            frame.origin.y = max(top - frame.size.height, visible.minY)
        } else {
            frame.origin.y = top - frame.size.height
        }
        place(frame)
        dock?.ownSizeChanged()
    }

    /// Moves the window without counting it as the user's move, and tells Alarm Timer where it is.
    private func place(_ frame: NSRect) {
        isPlacing = true
        panel.setFrame(frame, display: true)
        isPlacing = false
        dock?.announce()
    }

    /// Puts the window back where the user left it: top-left corner and width; the height comes from the tiles.
    /// Back where it was if that spot is fully on a screen; otherwise the upper right of the main screen.
    private func restoreFrame() {
        let saved = defaults.string(forKey: frameDefaultsKey).map(NSRectFromString)
        let size = NSSize(width: max(saved?.width ?? panel.frame.width, minWidth), height: panel.frame.height)
        place(dock.restoredFrame(saved: saved, size: size))
        fitHeight()
    }

    /// Upper right of the screen that has focus.
    private func placeAtDefault() {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let margin: CGFloat = 16
        let visible = screen.visibleFrame
        let size = panel.frame.size
        place(NSRect(x: visible.maxX - size.width - margin, y: visible.maxY - size.height - margin,
                     width: size.width, height: size.height))
    }

    /// The whole window is on some display.
    private func isOnScreen(_ frame: NSRect) -> Bool {
        WindowDock.fitsOnScreen(frame, screens: NSScreen.screens.map(\.visibleFrame))
    }

    private func saveFrame() {
        guard !isPlacing else { return }
        defaults.set(NSStringFromRect(panel.frame), forKey: frameDefaultsKey)
    }

    func windowDidMove(_ notification: Notification) {
        saveFrame()
        if !isPlacing { dock.dragMayHaveEnded() }
    }

    func windowWillClose(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in self?.dock.announce() }
    }

    func windowDidResize(_ notification: Notification) {
        saveFrame()
        // Wrapped descriptions change height with the width.
        guard !isPlacing else { return }
        DispatchQueue.main.async { [weak self] in self?.fitHeight() }
    }
}

/// Lays the tiles out from the top.
private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

/// A field editor that never registers for drags; they fall through to the window's drop target.
final class NoDropFieldEditor: NSTextView {
    convenience init() {
        self.init(frame: .zero)
        isFieldEditor = true
        unregisterDraggedTypes()
    }

    override var acceptableDragTypes: [NSPasteboard.PasteboardType] { [] }
    override func updateDragTypeRegistration() { unregisterDraggedTypes() }
}

/// The "Add a to-do…" box, with a focus ring half as thick as the system one.
final class EntryField: NSTextField {
    static let ringWidth: CGFloat = 1.5

    static let minEditingLines = 3

    /// Called when the box changes height, so the window can refit.
    var onHeightChange: (() -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        focusRingType = .none
        wantsLayer = true
        layer?.cornerRadius = 4
        usesSingleLineMode = false
        cell?.wraps = true
        cell?.isScrollable = false
        lineBreakMode = .byWordWrapping
    }

    private var isEditingText: Bool { currentEditor() != nil }

    /// One line when idle; while typing, at least three lines and tall enough for all the text.
    override var intrinsicContentSize: NSSize {
        var size = super.intrinsicContentSize
        guard isEditingText, bounds.width > 0 else { return size }
        let lineHeight = ceil((font ?? .systemFont(ofSize: NSFont.systemFontSize)).boundingRectForFont.height)
        let text = (currentEditor() as? NSTextView).map { view -> CGFloat in
            guard let manager = view.layoutManager, let container = view.textContainer else { return 0 }
            manager.ensureLayout(for: container)
            return manager.usedRect(for: container).height
        } ?? 0
        let padding = max(size.height - lineHeight, 4)
        size.height = max(lineHeight * CGFloat(Self.minEditingLines), ceil(text)) + padding
        return size
    }

    private func heightMayHaveChanged() {
        invalidateIntrinsicContentSize()
        onHeightChange?()
    }

    override func textDidChange(_ notification: Notification) {
        super.textDidChange(notification)
        heightMayHaveChanged()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    var showsRing: Bool { (layer?.borderWidth ?? 0) > 0 }

    private func setRing(_ on: Bool) {
        layer?.borderWidth = on ? Self.ringWidth : 0
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.borderColor = NSColor.keyboardFocusIndicatorColor.cgColor
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        setRing(showsRing)
    }

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became { setRing(true); heightMayHaveChanged() }
        return became
    }

    override func textDidEndEditing(_ notification: Notification) {
        super.textDidEndEditing(notification)
        setRing(false)
        heightMayHaveChanged()
    }
}
