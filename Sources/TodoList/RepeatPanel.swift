import AppKit

/// The ↻ popover: set up, change or stop a repeating to-do, Outlook style.
@MainActor
final class RepeatPanel: NSViewController {
    /// Pattern, lead days, end, and the series text (nil when the to-do doesn't repeat yet).
    var onSave: ((RepeatRule, Int, SeriesEnd, String?) -> Void)?
    var onStop: (() -> Void)?
    var onCancel: (() -> Void)?

    private(set) var frequency: RepeatRule.Frequency
    private(set) var interval: Int
    private(set) var weekdays: Set<Int>
    /// Daily's days of the week; all seven means every day.
    private(set) var dailyDays: Set<Int>
    var showsDayToggles: Bool { frequency == .daily || frequency == .weekly }
    private(set) var leadDays: Int
    private(set) var end: SeriesEnd
    private var useWeekdayOfMonth: Bool
    private var dayNumber: Int
    private var ordinal: RepeatRule.Ordinal
    private var weekday: Int
    private var month: Int
    private let anchor: DayDate
    private let initialText: String?
    private let calendar: Calendar

    var showsStop: Bool { initialText != nil }
    var showsText: Bool { initialText != nil }
    var text: String { textField.stringValue }

    // Controls
    private let frequencyControl = NSSegmentedControl(labels: ["Daily", "Weekly", "Monthly", "Yearly"],
                                                      trackingMode: .selectOne, target: nil, action: nil)
    private let intervalBox = NumberBox(range: 1...99)
    private let unitLabel = NSTextField(labelWithString: "")
    private let weekdayControl = NSSegmentedControl()
    private let onDayRadio = NSButton(radioButtonWithTitle: "On day", target: nil, action: nil)
    private let dayBox = NumberBox(range: 1...31)
    private let onTheRadio = NSButton(radioButtonWithTitle: "On the", target: nil, action: nil)
    private let ordinalPopup = NSPopUpButton()
    private let weekdayPopup = NSPopUpButton()
    private let monthPopup = NSPopUpButton()
    private let ofLabel = NSTextField(labelWithString: "of")
    private let monthForDayPopup = NSPopUpButton()
    private let leadBox = NumberBox(range: 0...365)
    private let endPopup = NSPopUpButton()
    private let endDatePicker = NSDatePicker()
    private let endCountBox = NumberBox(range: 1...999)
    private let endCountLabel = NSTextField(labelWithString: "times")
    private let textField = NSTextField()
    private var weeklyRow: NSView!
    private var monthlyRows: NSView!

    private let today: DayDate

    init(rule: RepeatRule, leadDays: Int, end: SeriesEnd, text: String?, calendar: Calendar, today: DayDate? = nil) {
        self.today = today ?? DayDate.today(calendar: calendar)
        frequency = rule.frequency
        interval = max(1, rule.interval)
        weekdays = rule.weekdays.isEmpty ? [calendar.component(.weekday, from: rule.anchor.date(in: calendar))] : rule.weekdays
        dailyDays = rule.dailyDays.flatMap { $0.isEmpty ? nil : $0 } ?? Set(1...7)
        self.leadDays = max(0, leadDays)
        self.end = end
        anchor = rule.anchor
        month = rule.month
        initialText = text
        self.calendar = calendar
        let anchorWeekday = calendar.component(.weekday, from: rule.anchor.date(in: calendar))
        switch rule.dayMode {
        case .day(let d):
            useWeekdayOfMonth = false; dayNumber = d
            ordinal = RepeatRule.Ordinal(rawValue: min((rule.anchor.day - 1) / 7 + 1, 4)) ?? .first
            weekday = anchorWeekday
        case .weekday(let o, let w):
            useWeekdayOfMonth = true; dayNumber = rule.anchor.day; ordinal = o; weekday = w
        }
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    // MARK: Building

    override func loadView() {
        frequencyControl.target = self
        frequencyControl.action = #selector(frequencyChanged)

        intervalBox.onChange = { [weak self] in self?.interval = $0; self?.refresh() }
        let everyRow = row([label("Every"), intervalBox, unitLabel])

        let symbols = calendar.veryShortWeekdaySymbols
        weekdayControl.segmentCount = 7
        weekdayControl.trackingMode = .selectAny
        for index in 0..<7 {
            weekdayControl.setLabel(symbols[index], forSegment: index)
            weekdayControl.setWidth(26, forSegment: index)
        }
        weekdayControl.target = self
        weekdayControl.action = #selector(weekdaysChanged)
        weeklyRow = row([label("On"), weekdayControl])

        for radio in [onDayRadio, onTheRadio] {
            radio.target = self
            radio.action = #selector(dayModeChanged(_:))
        }
        dayBox.onChange = { [weak self] in self?.dayNumber = $0 }
        ordinalPopup.addItems(withTitles: RepeatRule.Ordinal.allCases.map(\.name))
        weekdayPopup.addItems(withTitles: calendar.weekdaySymbols)
        monthPopup.addItems(withTitles: calendar.monthSymbols)
        monthForDayPopup.addItems(withTitles: calendar.monthSymbols)
        for popup in [ordinalPopup, weekdayPopup, monthPopup, monthForDayPopup] {
            popup.target = self
            popup.action = #selector(popupChanged)
        }
        let onDayRow = row([onDayRadio, monthForDayPopup, dayBox])
        let onTheRow = row([onTheRadio, ordinalPopup, weekdayPopup, ofLabel, monthPopup])
        monthlyRows = column([onDayRow, onTheRow], spacing: 6)

        leadBox.onChange = { [weak self] in self?.leadDays = $0 }
        let leadRow = row([label("Show it"), leadBox, label("days before it's due")])

        endPopup.addItems(withTitles: ["Never ends", "Ends on", "Ends after"])
        endPopup.target = self
        endPopup.action = #selector(endChanged)
        endDatePicker.datePickerStyle = .textFieldAndStepper
        endDatePicker.datePickerElements = .yearMonthDay
        endDatePicker.calendar = calendar
        endDatePicker.timeZone = calendar.timeZone
        endDatePicker.target = self
        endDatePicker.action = #selector(endDateChanged)
        endCountBox.onChange = { [weak self] in self?.end = .after($0) }
        let endRow = row([endPopup, endDatePicker, endCountBox, endCountLabel])

        textField.placeholderString = "Text for new to-dos"
        textField.stringValue = initialText ?? ""
        let textRow = row([label("Text"), textField])
        textField.widthAnchor.constraint(greaterThanOrEqualToConstant: 220).isActive = true
        textRow.isHidden = !showsText

        let stop = NSButton(title: "Stop Repeating", target: self, action: #selector(stopClicked))
        stop.isHidden = !showsStop
        let cancel = NSButton(title: "Cancel", target: self, action: #selector(cancelClicked))
        cancel.keyEquivalent = "\u{1b}"
        let save = NSButton(title: "Save", target: self, action: #selector(saveClicked))
        save.keyEquivalent = "\r"
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let buttons = row([stop, spacer, cancel, save])

        let stack = column([frequencyControl, everyRow, weeklyRow, monthlyRows, leadRow, endRow, textRow, buttons], spacing: 10)
        stack.edgeInsets = NSEdgeInsets(top: 14, left: 14, bottom: 14, right: 14)
        buttons.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -28).isActive = true
        // Keep every row inside the margins, so the panel grows to the widest one (Yearly's "of December").
        for view in [frequencyControl, everyRow, weeklyRow!, onDayRow, onTheRow, leadRow, endRow, textRow] {
            view.trailingAnchor.constraint(lessThanOrEqualTo: stack.trailingAnchor, constant: -14).isActive = true
        }
        view = stack
        refresh()
    }

    private func label(_ text: String) -> NSTextField { NSTextField(labelWithString: text) }

    private func row(_ views: [NSView]) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 6
        return stack
    }

    private func column(_ views: [NSView], spacing: CGFloat) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = spacing
        return stack
    }

    /// Puts the state into the controls and shows only the rows the frequency uses.
    private func refresh() {
        guard isViewLoaded else { return }
        let index = RepeatRule.Frequency.allCases.firstIndex(of: frequency) ?? 1
        frequencyControl.selectedSegment = index
        intervalBox.value = interval
        let units = ["day", "week", "month", "year"]
        unitLabel.stringValue = interval == 1 ? units[index] : units[index] + "s"
        let shownDays = frequency == .daily ? dailyDays : weekdays
        for segment in 0..<7 { weekdayControl.setSelected(shownDays.contains(segment + 1), forSegment: segment) }
        weeklyRow.isHidden = !showsDayToggles
        monthlyRows.isHidden = frequency != .monthly && frequency != .yearly
        let yearly = frequency == .yearly
        monthForDayPopup.isHidden = !yearly
        ofLabel.isHidden = !yearly
        monthPopup.isHidden = !yearly
        monthForDayPopup.selectItem(at: month - 1)
        monthPopup.selectItem(at: month - 1)
        onDayRadio.state = useWeekdayOfMonth ? .off : .on
        onTheRadio.state = useWeekdayOfMonth ? .on : .off
        dayBox.value = dayNumber
        ordinalPopup.selectItem(at: RepeatRule.Ordinal.allCases.firstIndex(of: ordinal) ?? 0)
        weekdayPopup.selectItem(at: weekday - 1)
        leadBox.value = leadDays
        switch end {
        case .never:
            endPopup.selectItem(at: 0)
        case .on(let day):
            endPopup.selectItem(at: 1)
            endDatePicker.dateValue = day.date(in: calendar)
        case .after(let count):
            endPopup.selectItem(at: 2)
            endCountBox.value = count
        }
        endDatePicker.isHidden = endPopup.indexOfSelectedItem != 1
        endCountBox.isHidden = endPopup.indexOfSelectedItem != 2
        endCountLabel.isHidden = endCountBox.isHidden
    }

    // MARK: Actions

    @objc private func frequencyChanged() {
        frequency = RepeatRule.Frequency.allCases[max(0, frequencyControl.selectedSegment)]
        refresh()
    }

    @objc private func weekdaysChanged() {
        let chosen = Set((0..<7).filter { weekdayControl.isSelected(forSegment: $0) }.map { $0 + 1 })
        if frequency == .daily { dailyDays = chosen } else { weekdays = chosen }
    }

    @objc private func dayModeChanged(_ sender: NSButton) {
        useWeekdayOfMonth = sender === onTheRadio
        refresh()
    }

    @objc private func popupChanged(_ sender: NSPopUpButton) {
        switch sender {
        case ordinalPopup: ordinal = RepeatRule.Ordinal.allCases[max(0, sender.indexOfSelectedItem)]
        case weekdayPopup: weekday = sender.indexOfSelectedItem + 1
        default: month = sender.indexOfSelectedItem + 1
        }
        refresh()
    }

    @objc private func endChanged() {
        switch endPopup.indexOfSelectedItem {
        case 1:
            // Counted from today: an old series' start can be months back, and a past end date ends it at once.
            if case .on = end {} else { end = .on(today.adding(days: 90, calendar: calendar)) }
        case 2:
            if case .after = end {} else { end = .after(10) }
        default:
            end = .never
        }
        refresh()
    }

    @objc private func endDateChanged() {
        end = .on(DayDate(date: endDatePicker.dateValue, calendar: calendar))
    }

    @objc private func saveClicked() { save() }
    @objc private func stopClicked() { stop() }
    @objc private func cancelClicked() { onCancel?() }

    // MARK: Results (also the self-test's hooks)

    var rule: RepeatRule {
        RepeatRule(frequency: frequency, interval: interval,
                   weekdays: weekdays.isEmpty ? [calendar.component(.weekday, from: anchor.date(in: calendar))] : weekdays,
                   dayMode: useWeekdayOfMonth ? .weekday(ordinal, weekday) : .day(dayNumber), month: month, anchor: anchor,
                   dailyDays: frequency == .daily && !dailyDays.isEmpty && dailyDays.count < 7 ? dailyDays : nil)
    }

    func save() {
        view.window?.makeFirstResponder(nil)   // commit a number still being typed
        onSave?(rule, leadDays, end, showsText ? text : nil)
    }

    func stop() { onStop?() }

    func setFrequency(_ value: RepeatRule.Frequency) { frequency = value; refresh() }
    func setInterval(_ value: Int) { interval = max(1, value); refresh() }
    func setWeekdays(_ value: Set<Int>) { weekdays = value; refresh() }
    func setDailyDays(_ value: Set<Int>) { dailyDays = value; refresh() }
    func setLeadDays(_ value: Int) { leadDays = max(0, value); refresh() }
    func setEnd(_ value: SeriesEnd) { end = value; refresh() }
    /// Picks "Ends on" as if from the pop-up, keeping its default date.
    func chooseEndsOn() { endPopup.selectItem(at: 1); endChanged() }
    func setMonthlyWeekday(_ o: RepeatRule.Ordinal, _ w: Int) { useWeekdayOfMonth = true; ordinal = o; weekday = w; refresh() }
}

/// A small number field with a stepper.
@MainActor
final class NumberBox: NSStackView, NSTextFieldDelegate {
    var onChange: ((Int) -> Void)?
    private let field = NSTextField()
    private let stepper = NSStepper()
    private let range: ClosedRange<Int>

    var value: Int {
        get { stepper.integerValue }
        set {
            let clamped = min(max(newValue, range.lowerBound), range.upperBound)
            stepper.integerValue = clamped
            field.integerValue = clamped
        }
    }

    init(range: ClosedRange<Int>) {
        self.range = range
        super.init(frame: .zero)
        orientation = .horizontal
        spacing = 2
        let formatter = NumberFormatter()
        formatter.allowsFloats = false
        formatter.minimum = NSNumber(value: range.lowerBound)
        formatter.maximum = NSNumber(value: range.upperBound)
        field.formatter = formatter
        field.alignment = .right
        field.delegate = self
        field.widthAnchor.constraint(equalToConstant: 40).isActive = true
        stepper.minValue = Double(range.lowerBound)
        stepper.maxValue = Double(range.upperBound)
        stepper.valueWraps = false
        stepper.target = self
        stepper.action = #selector(stepped)
        addArrangedSubview(field)
        addArrangedSubview(stepper)
        value = range.lowerBound
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    @objc private func stepped() {
        field.integerValue = stepper.integerValue
        onChange?(stepper.integerValue)
    }

    func controlTextDidChange(_ obj: Notification) { commitTyped() }
    func controlTextDidEndEditing(_ obj: Notification) { commitTyped() }

    private func commitTyped() {
        guard let typed = Int(field.stringValue.trimmingCharacters(in: .whitespaces)), range.contains(typed) else { return }
        stepper.integerValue = typed
        onChange?(typed)
    }
}
