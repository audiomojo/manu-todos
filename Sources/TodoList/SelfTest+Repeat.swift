import AppKit

private func day(_ y: Int, _ m: Int, _ d: Int) -> DayDate { DayDate(year: y, month: m, day: d) }

private var laCalendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
    calendar.locale = Locale(identifier: "en_US")
    return calendar
}

/// Outlook-style patterns: the next date after a given one.
func testRepeatRule(_ run: SelfTestRun) {
    let cal = laCalendar
    func rule(_ frequency: RepeatRule.Frequency, every interval: Int = 1, weekdays: Set<Int> = [],
              _ mode: RepeatRule.DayMode = .day(1), month: Int = 1, anchor: DayDate) -> RepeatRule {
        RepeatRule(frequency: frequency, interval: interval, weekdays: weekdays, dayMode: mode, month: month, anchor: anchor)
    }
    func expectSequence(_ r: RepeatRule, _ expected: [DayDate], _ name: String) {
        var got: [DayDate] = []
        var last = r.anchor
        for _ in expected {
            guard let next = r.nextOccurrence(after: last, calendar: cal) else { break }
            got.append(next)
            last = next
        }
        run.expect(got == expected, "\(name): expected \(expected), got \(got)")
    }

    expectSequence(rule(.daily, anchor: day(2026, 12, 7)), [day(2026, 12, 8), day(2026, 12, 9)], "daily")
    expectSequence(rule(.daily, every: 3, anchor: day(2026, 12, 7)), [day(2026, 12, 10), day(2026, 12, 13)], "every 3 days")
    expectSequence(rule(.weekly, weekdays: [2], anchor: day(2026, 12, 7)), [day(2026, 12, 14), day(2026, 12, 21)], "weekly Monday")
    expectSequence(rule(.weekly, weekdays: [2, 4], anchor: day(2026, 12, 7)), [day(2026, 12, 9), day(2026, 12, 14)], "Mon+Wed")
    expectSequence(rule(.weekly, every: 3, weekdays: [4], anchor: day(2026, 12, 9)),
                   [day(2026, 12, 30), day(2027, 1, 20)], "every 3 weeks on Wednesday across the year end")
    expectSequence(rule(.monthly, .day(31), anchor: day(2027, 1, 31)), [day(2027, 2, 28), day(2027, 3, 31)],
                   "day 31 falls back to the month's last day")
    expectSequence(rule(.monthly, .weekday(.first, 4), anchor: day(2026, 12, 2)), [day(2027, 1, 6), day(2027, 2, 3)],
                   "first Wednesday")
    expectSequence(rule(.monthly, .weekday(.last, 6), anchor: day(2026, 12, 25)), [day(2027, 1, 29)], "last Friday")
    expectSequence(rule(.monthly, every: 2, .day(15), anchor: day(2026, 11, 15)), [day(2027, 1, 15), day(2027, 3, 15)],
                   "every 2 months on the 15th")
    expectSequence(rule(.yearly, .day(15), month: 3, anchor: day(2026, 3, 15)), [day(2027, 3, 15)], "yearly Mar 15")
    expectSequence(rule(.yearly, .weekday(.first, 2), month: 9, anchor: day(2026, 9, 7)), [day(2027, 9, 6)],
                   "first Monday of September")

    let start = RepeatRule.starting(on: day(2026, 12, 9), calendar: cal)
    run.expect(start.frequency == .weekly && start.interval == 1 && start.weekdays == [4] && start.anchor == day(2026, 12, 9),
               "a new series defaults to weekly on the to-do's weekday, got \(start)")
    let summary = rule(.weekly, every: 3, weekdays: [4], anchor: day(2026, 12, 9)).summary(calendar: cal)
    run.expect(summary == "Repeats every 3 weeks on Wednesday", "summary, got \(summary)")
    let firstWed = rule(.monthly, .weekday(.first, 4), anchor: day(2026, 12, 2)).summary(calendar: cal)
    run.expect(firstWed == "Repeats monthly on the first Wednesday", "monthly summary, got \(firstWed)")
    let daily = rule(.daily, anchor: day(2026, 12, 7)).summary(calendar: cal)
    run.expect(daily == "Repeats daily", "daily summary, got \(daily)")
}

/// Series in the store: the next to-do appears on its show date, one upcoming at a time, missed ones stay.
@MainActor
func testSeriesStore(_ run: SelfTestRun) {
    let cal = laCalendar
    func noon(_ d: DayDate) -> Date { cal.date(from: DateComponents(year: d.year, month: d.month, day: d.day, hour: 12))! }
    func makeStore(_ root: URL, _ clock: TestClock) -> TodoStore { TodoStore(root: root, now: { clock.now }, calendar: cal) }
    func members(_ store: TodoStore, _ series: Series) -> [Todo] {
        store.todos.filter { $0.seriesID == series.id }.sorted { $0.due < $1.due }
    }
    func rule(_ frequency: RepeatRule.Frequency, weekdays: Set<Int> = [], anchor: DayDate) -> RepeatRule {
        RepeatRule(frequency: frequency, interval: 1, weekdays: weekdays, dayMode: .day(anchor.day), month: anchor.month, anchor: anchor)
    }

    /// Runs `nights` day changes and returns the due dates made, in order.
    func nightly(lead: Int, _ r: RepeatRule, nights: Int, start: DayDate) -> [DayDate] {
        let clock = TestClock(noon(start))
        let store = makeStore(run.tempDir(), clock)
        let first = store.add(text: "Check backups", due: start)!
        guard let series = store.startSeries(from: first.id, rule: r, leadDays: lead, end: .never) else {
            run.expect(false, "startSeries returned a series"); return []
        }
        store.makeDueRecurrences()
        for _ in 0..<nights {
            clock.advance(days: 1)
            store.makeDueRecurrences()
            store.makeDueRecurrences()   // running twice in a day adds nothing more
        }
        return members(store, series).map(\.due).filter { $0 != start }
    }
    let dec7 = day(2026, 12, 7)
    let consecutive = (1...11).map { dec7.adding(days: $0, calendar: cal) }
    let lead1 = nightly(lead: 1, rule(.daily, anchor: dec7), nights: 10, start: dec7)
    run.expect(lead1 == consecutive, "daily shown 1 day early: one per night, none skipped, got \(lead1)")
    let lead3 = nightly(lead: 3, rule(.daily, anchor: dec7), nights: 10, start: dec7)
    run.expect(lead3 == consecutive, "daily shown 3 days early: still every date once, got \(lead3)")
    let lead0 = nightly(lead: 0, rule(.daily, anchor: dec7), nights: 10, start: dec7)
    run.expect(lead0 == Array(consecutive.prefix(10)), "daily shown on the day: one per day, got \(lead0)")
    let weekly = nightly(lead: 10, rule(.weekly, weekdays: [2], anchor: dec7), nights: 30, start: dec7)
    let mondays = [day(2026, 12, 14), day(2026, 12, 21), day(2026, 12, 28), day(2027, 1, 4), day(2027, 1, 11)]
    run.expect(weekly == mondays, "weekly shown 10 days early: every Monday once, got \(weekly)")

    // Missed ones stay open beside the new one.
    do {
        let clock = TestClock(noon(dec7))
        let store = makeStore(run.tempDir(), clock)
        let first = store.add(text: "Water plants", due: dec7)!
        let series = store.startSeries(from: first.id, rule: rule(.daily, anchor: dec7), leadDays: 0, end: .never)!
        for _ in 0..<3 { clock.advance(days: 1); store.makeDueRecurrences() }
        let open = store.open.filter { $0.seriesID == series.id }
        run.expect(open.count == 4, "missed to-dos stay open beside the new one, got \(open.count)")
    }

    // Two weeks away makes one, due today.
    do {
        let clock = TestClock(noon(dec7))
        let store = makeStore(run.tempDir(), clock)
        let first = store.add(text: "Stand-up notes", due: dec7)!
        let series = store.startSeries(from: first.id, rule: rule(.daily, anchor: dec7), leadDays: 0, end: .never)!
        clock.advance(days: 14)
        store.makeDueRecurrences()
        let made = members(store, series).filter { $0.id != first.id }
        run.expect(made.map(\.due) == [day(2026, 12, 21)], "two weeks away makes just today's, got \(made.map(\.due))")
    }

    // Checking off or re-dating the upcoming one doesn't make an extra one.
    do {
        let clock = TestClock(noon(dec7))
        let store = makeStore(run.tempDir(), clock)
        let first = store.add(text: "Journal", due: dec7)!
        let series = store.startSeries(from: first.id, rule: rule(.daily, anchor: dec7), leadDays: 1, end: .never)!
        store.makeDueRecurrences()
        let tomorrow = members(store, series).first { $0.due == day(2026, 12, 8) }
        run.expect(tomorrow != nil, "tomorrow's to-do appears a day early")
        if let tomorrow { store.complete(tomorrow.id) }
        store.makeDueRecurrences()
        run.expect(members(store, series).count == 2, "checking off tomorrow's early adds nothing extra today")
        if let tomorrow { store.uncomplete(tomorrow.id); store.setDue(tomorrow.id, day(2026, 12, 6)) }
        store.makeDueRecurrences()
        run.expect(members(store, series).count == 2, "re-dating tomorrow's to the past adds nothing extra")
    }

    // Ends after 3, and on a date.
    do {
        let clock = TestClock(noon(dec7))
        let store = makeStore(run.tempDir(), clock)
        let first = store.add(text: "Course", due: dec7)!
        let series = store.startSeries(from: first.id, rule: rule(.daily, anchor: dec7), leadDays: 0, end: .after(3))!
        for _ in 0..<6 { clock.advance(days: 1); store.makeDueRecurrences() }
        let texts = store.todos.filter { $0.text == "Course" }
        run.expect(texts.count == 3, "ends after 3 to-dos, got \(texts.count)")
        run.expect(store.series.isEmpty && texts.allSatisfy { $0.seriesID == nil },
                   "a finished series is removed and its to-dos become ordinary")
        _ = series
    }
    do {
        let clock = TestClock(noon(dec7))
        let store = makeStore(run.tempDir(), clock)
        let first = store.add(text: "Trial", due: dec7)!
        store.startSeries(from: first.id, rule: rule(.daily, anchor: dec7), leadDays: 0, end: .on(day(2026, 12, 9)))
        for _ in 0..<6 { clock.advance(days: 1); store.makeDueRecurrences() }
        let dues = store.todos.filter { $0.text == "Trial" }.map(\.due).sorted()
        run.expect(dues == [dec7, day(2026, 12, 8), day(2026, 12, 9)], "nothing past the end date, got \(dues)")
    }

    // Changing the pattern counts from the latest to-do; the count carries on.
    do {
        let clock = TestClock(noon(dec7))
        let store = makeStore(run.tempDir(), clock)
        let first = store.add(text: "Report", due: dec7)!
        let series = store.startSeries(from: first.id, rule: rule(.daily, anchor: dec7), leadDays: 0, end: .never)!
        clock.advance(days: 2); store.makeDueRecurrences()   // a 2-day jump catches up to Dec 9 only
        var weeklyRule = rule(.weekly, weekdays: [4], anchor: dec7)
        weeklyRule.interval = 2
        store.updateSeries(series.id, text: "Weekly report", rule: weeklyRule, leadDays: 1, end: .never)
        let updated = store.series.first { $0.id == series.id }
        run.expect(updated?.rule.anchor == day(2026, 12, 9) && updated?.createdCount == 2 && updated?.text == "Weekly report",
                   "an edited pattern counts from the latest to-do and keeps the count, got \(String(describing: updated))")
    }

    // Stop Repeating keeps the to-dos as ordinary ones.
    do {
        let clock = TestClock(noon(dec7))
        let store = makeStore(run.tempDir(), clock)
        let first = store.add(text: "Stretch", due: dec7)!
        let series = store.startSeries(from: first.id, rule: rule(.daily, anchor: dec7), leadDays: 1, end: .never)!
        store.makeDueRecurrences()
        store.stopSeries(series.id)
        run.expect(store.series.isEmpty, "Stop Repeating removes the series")
        run.expect(store.todos.count == 2 && store.todos.allSatisfy { $0.seriesID == nil && store.series(for: $0.id) == nil },
                   "its to-dos stay, as ordinary ones")
    }

    // Saving, reloading, lost links, and an unreadable file.
    do {
        let root = run.tempDir()
        let clock = TestClock(noon(dec7))
        let store = makeStore(root, clock)
        let first = store.add(text: "Invoices", due: dec7)!
        let series = store.startSeries(from: first.id, rule: rule(.weekly, weekdays: [2], anchor: dec7), leadDays: 2, end: .after(5))!
        let reloaded = makeStore(root, clock)
        run.expect(reloaded.series == [series], "series.json round-trips")
        run.expect(reloaded.series(for: first.id)?.id == series.id, "the to-do is still linked after a restart")

        // An older build drops seriesID from todos.json.
        let todosFile = root.appendingPathComponent("todos.json")
        if let text = try? String(contentsOf: todosFile, encoding: .utf8) {
            let stripped = text.split(separator: "\n").filter { !$0.contains("\"seriesID\"") }.joined(separator: "\n")
            try? stripped.replacingOccurrences(of: ",\n  }", with: "\n  }").write(to: todosFile, atomically: true, encoding: .utf8)
        }
        let older = makeStore(root, clock)
        run.expect(older.todos.count == 1, "todos.json without seriesID still loads")
        run.expect(older.series(for: first.id)?.id == series.id, "links survive an older build dropping seriesID")

        try? Data("not json".utf8).write(to: root.appendingPathComponent("series.json"))
        let broken = makeStore(root, clock)
        run.expect(broken.series.isEmpty && broken.todos.count == 1, "an unreadable series.json starts with no series")
        run.expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("series.json.bad").path),
                   "an unreadable series.json is kept aside")
    }
}

/// The ↻ button: where it sits, its two looks, and the Repeat panel it opens.
@MainActor
func testRepeatButton(_ run: SelfTestRun) {
    let cal = laCalendar
    let wed = day(2026, 12, 9)
    let long = "Send the Q4 numbers to Acme and ask whether the revised forecast includes the December adjustments"
    let todo = Todo(id: UUID(), text: long, due: wed, createdAt: Date(), completedAt: nil, attachments: [])
    let tile = TodoTileView()
    tile.show(todo, today: wed, calendar: cal) { _ in false }
    let host = NSView(frame: NSRect(x: 0, y: 0, width: 316, height: 400))
    tile.translatesAutoresizingMaskIntoConstraints = false
    host.addSubview(tile)
    NSLayoutConstraint.activate([
        tile.leadingAnchor.constraint(equalTo: host.leadingAnchor),
        tile.trailingAnchor.constraint(equalTo: host.trailingAnchor),
        tile.topAnchor.constraint(equalTo: host.topAnchor),
    ])
    for _ in 0..<3 { host.layoutSubtreeIfNeeded() }
    let repeatFrame = tile.repeatFrame, sleep = tile.sleepFrame, text = tile.descriptionFrame
    run.expect(repeatFrame.width >= 12 && repeatFrame.maxX <= sleep.minX, "↻ sits left of the moon, got \(repeatFrame) \(sleep)")
    run.expect(!repeatFrame.intersects(text), "↻ doesn't cover the description")
    run.expect(text.width > 150, "description still gets most of the width, got \(text.width)")
    run.expect(!tile.isRepeating && tile.repeatTint == .secondaryLabelColor, "a one-off to-do shows a faint ↻")
    run.expect(tile.repeatToolTip == "Repeat…", "one-off tooltip, got \(String(describing: tile.repeatToolTip))")

    var weekly = RepeatRule.starting(on: wed, calendar: cal)
    weekly.interval = 3
    tile.series = Series(id: UUID(), text: long, rule: weekly, leadDays: 2, end: .never, lastCreatedDue: wed,
                         createdCount: 1, todoIDs: [todo.id])
    run.expect(tile.isRepeating && tile.repeatTint == .controlAccentColor, "a to-do in a series shows an accent ↻")
    run.expect(tile.repeatToolTip == weekly.summary(calendar: .current), "series tooltip describes the pattern, got \(String(describing: tile.repeatToolTip))")
    tile.series = nil
    run.expect(!tile.isRepeating, "back to faint when the series ends")
    var asked = 0
    tile.onRepeat = { asked += 1 }
    tile.clickRepeat()
    run.expect(asked == 1, "clicking ↻ reports it")

    // The panel for a one-off to-do.
    let fresh = RepeatPanel(rule: .starting(on: wed, calendar: cal), leadDays: 0, end: .never, text: nil, calendar: cal)
    _ = fresh.view
    run.expect(fresh.frequency == .weekly && fresh.interval == 1 && fresh.leadDays == 0 && fresh.weekdays == [4],
               "a new repeat starts weekly on the to-do's weekday, got \(fresh.frequency) \(fresh.interval) \(fresh.weekdays)")
    run.expect(!fresh.showsStop && !fresh.showsText, "no Stop or Text for a to-do that doesn't repeat yet")
    var saved: (RepeatRule, Int, SeriesEnd, String?)?
    fresh.onSave = { saved = ($0, $1, $2, $3) }
    fresh.setInterval(3)
    fresh.setLeadDays(2)
    fresh.setEnd(.after(4))
    fresh.save()
    run.expect(saved?.0.frequency == .weekly && saved?.0.interval == 3 && saved?.0.weekdays == [4] && saved?.1 == 2
               && saved?.2 == .after(4), "Save reports every 3 weeks on Wednesday, 2 days early, 4 times, got \(String(describing: saved))")
    fresh.setFrequency(.monthly)
    fresh.setMonthlyWeekday(.first, 4)
    fresh.save()
    run.expect(saved?.0.frequency == .monthly && saved?.0.dayMode == .weekday(.first, 4),
               "monthly on the first Wednesday, got \(String(describing: saved?.0))")
    fresh.setFrequency(.daily)
    fresh.setInterval(1)
    fresh.save()
    run.expect(saved?.0.frequency == .daily && saved?.0.interval == 1, "daily, got \(String(describing: saved?.0))")

    // The panel for a to-do already in a series.
    let existing = RepeatPanel(rule: weekly, leadDays: 2, end: .on(day(2027, 3, 1)), text: "Timesheet", calendar: cal)
    _ = existing.view
    run.expect(existing.frequency == .weekly && existing.interval == 3 && existing.leadDays == 2 && existing.end == .on(day(2027, 3, 1)),
               "shows the series' settings")
    run.expect(existing.showsStop && existing.showsText && existing.text == "Timesheet", "Stop and Text for a series")
    var stopped = 0
    existing.onStop = { stopped += 1 }
    existing.stop()
    run.expect(stopped == 1, "Stop Repeating reports it")

    // In the window: ↻, Save makes a series; Stop ends it.
    let store = TodoStore(root: run.tempDir(), calendar: cal)
    let controller = TodoWindowController(store: store, calendar: cal, dockCenter: NotificationCenter(), defaults: selfTestDefaults())
    store.onChange = { controller.refresh(today: store.today) }
    let item = store.add(text: "Timesheet")!
    controller.refresh(today: store.today)
    controller.tile(for: item.id)?.clickRepeat()
    guard let panel = controller.repeatPanel else { run.expect(false, "↻ opens the Repeat panel"); return }
    panel.setFrequency(.weekly)
    panel.save()
    run.expect(store.series(for: item.id) != nil, "Save makes the to-do repeat")
    run.expect(controller.tile(for: item.id)?.isRepeating == true, "its tile shows the accent ↻")
    controller.tile(for: item.id)?.clickRepeat()
    controller.repeatPanel?.stop()
    run.expect(store.series.isEmpty && controller.tile(for: item.id)?.isRepeating == false, "Stop Repeating ends it")
    run.expect(store.open.count == 1, "and the to-do stays")
}

/// `TodoList --snapshot-repeat <file.png> [--dark]`: draws the Repeat panel for an existing series, monthly on the
/// first Wednesday, so its layout can be checked without screen access.
@MainActor
func renderRepeatSnapshot(to path: String, dark: Bool) {
    NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    let rule = RepeatRule(frequency: CommandLine.arguments.contains("--yearly") ? .yearly : .monthly, interval: 1, weekdays: [4], dayMode: .weekday(.first, 4), month: 12,
                          anchor: DayDate(year: 2026, month: 12, day: 2))
    let panel = RepeatPanel(rule: rule, leadDays: 3, end: .after(12), text: "Pay the water bill", calendar: .current)
    let view = panel.view
    view.appearance = NSApp.appearance
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: [], backing: .buffered, defer: false)
    window.contentView = view
    view.layoutSubtreeIfNeeded()
    window.setContentSize(view.fittingSize)
    view.layoutSubtreeIfNeeded()
    let background = NSView(frame: view.bounds)
    background.wantsLayer = true
    background.appearance = NSApp.appearance
    background.effectiveAppearance.performAsCurrentDrawingAppearance {
        background.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
    }
    view.addSubview(background, positioned: .below, relativeTo: nil)
    let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
    view.cacheDisplay(in: view.bounds, to: rep)
    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
}

/// Review fixes: DST-at-midnight zones, re-enabling a series, and the "Ends on" default.
@MainActor
func testRepeatReviewFixes(_ run: SelfTestRun) {
    // 1. In Santiago the spring-forward day (2026-09-06) starts at 01:00; counting must still be by whole days.
    var santiago = Calendar(identifier: .gregorian)
    santiago.timeZone = TimeZone(identifier: "America/Santiago")!
    let every2 = RepeatRule(frequency: .daily, interval: 2, weekdays: [], dayMode: .day(6), month: 9, anchor: day(2026, 9, 6))
    let d1 = every2.nextOccurrence(after: day(2026, 9, 6), calendar: santiago)
    let d2 = d1.flatMap { every2.nextOccurrence(after: $0, calendar: santiago) }
    run.expect(d1 == day(2026, 9, 8) && d2 == day(2026, 9, 10), "every 2 days across a midnight DST start, got \(String(describing: d1)) \(String(describing: d2))")
    let fortnight = RepeatRule(frequency: .weekly, interval: 2, weekdays: [1], dayMode: .day(6), month: 9, anchor: day(2026, 9, 6))
    let w1 = fortnight.nextOccurrence(after: day(2026, 9, 6), calendar: santiago)
    run.expect(w1 == day(2026, 9, 20), "every 2 weeks across a midnight DST start, got \(String(describing: w1))")

    // 2. Stop Repeating, then repeat again: no second copy of the upcoming to-do.
    let cal = laCalendar
    let dec7 = day(2026, 12, 7)
    let clock = TestClock(cal.date(from: DateComponents(year: 2026, month: 12, day: 7, hour: 12))!)
    let store = TodoStore(root: run.tempDir(), now: { clock.now }, calendar: cal)
    let first = store.add(text: "Journal", due: dec7)!
    let daily = RepeatRule(frequency: .daily, interval: 1, weekdays: [], dayMode: .day(7), month: 12, anchor: dec7)
    let series = store.startSeries(from: first.id, rule: daily, leadDays: 1, end: .never)!
    store.stopSeries(series.id)
    let again = store.startSeries(from: first.id, rule: daily, leadDays: 1, end: .never)
    let dues = store.todos.filter { $0.text == "Journal" }.map(\.due).sorted()
    run.expect(dues == [dec7, day(2026, 12, 8)], "re-enabling a series doesn't duplicate the upcoming to-do, got \(dues)")
    if let again {
        let linked = store.todos.filter { $0.text == "Journal" }.allSatisfy { store.series(for: $0.id)?.id == again.id }
        run.expect(linked, "the existing upcoming to-do joins the new series")
    }

    // 4. "Ends on" for an old series defaults to a date ahead of today, not one already past.
    let old = RepeatRule(frequency: .weekly, interval: 1, weekdays: [2], dayMode: .day(1), month: 1, anchor: day(2026, 1, 5))
    let panel = RepeatPanel(rule: old, leadDays: 0, end: .never, text: "Old", calendar: cal, today: dec7)
    _ = panel.view
    panel.chooseEndsOn()
    if case .on(let last) = panel.end {
        run.expect(last > dec7, "Ends on defaults to a future date, got \(last)")
    } else { run.expect(false, "choosing Ends on sets an end date") }
}

/// Daily can skip days of the week, e.g. no to-dos on weekends.
@MainActor
func testDailyOnChosenDays(_ run: SelfTestRun) {
    let cal = laCalendar
    let fri = day(2026, 12, 11)
    var weekdaysOnly = RepeatRule(frequency: .daily, interval: 1, weekdays: [], dayMode: .day(11), month: 12, anchor: fri)
    weekdaysOnly.dailyDays = [2, 3, 4, 5, 6]
    let next = weekdaysOnly.nextOccurrence(after: fri, calendar: cal)
    run.expect(next == day(2026, 12, 14), "daily on weekdays skips the weekend, got \(String(describing: next))")
    run.expect(weekdaysOnly.summary(calendar: cal) == "Repeats daily on weekdays", "summary, got \(weekdaysOnly.summary(calendar: cal))")
    var monWedFri = weekdaysOnly
    monWedFri.dailyDays = [2, 4, 6]
    run.expect(monWedFri.summary(calendar: cal) == "Repeats daily on Monday, Wednesday and Friday",
               "summary for some days, got \(monWedFri.summary(calendar: cal))")

    // Old daily series (saved before this, with weekdays set but no dailyDays) still repeat every day.
    let json = #"{"frequency":"daily","interval":1,"weekdays":[6],"dayMode":{"day":{"_0":11}},"month":12,"anchor":"2026-12-11"}"#
    if let old = try? JSONDecoder().decode(RepeatRule.self, from: Data(json.utf8)) {
        run.expect(old.nextOccurrence(after: fri, calendar: cal) == day(2026, 12, 12), "an older daily series still repeats every day")
        run.expect(old.summary(calendar: cal) == "Repeats daily", "older daily summary, got \(old.summary(calendar: cal))")
    } else { run.expect(false, "an older daily rule decodes") }

    // In the panel: Daily shows the day toggles, all on; turning off the weekend saves weekdays only.
    let panel = RepeatPanel(rule: .starting(on: fri, calendar: cal), leadDays: 0, end: .never, text: nil, calendar: cal, today: fri)
    _ = panel.view
    panel.setFrequency(.daily)
    run.expect(panel.showsDayToggles && panel.dailyDays == Set(1...7), "Daily starts with every day on")
    var saved: RepeatRule?
    panel.onSave = { rule, _, _, _ in saved = rule }
    panel.setDailyDays([2, 3, 4, 5, 6])
    panel.save()
    run.expect(saved?.frequency == .daily && saved?.dailyDays == [2, 3, 4, 5, 6], "Daily saves the chosen days, got \(String(describing: saved))")
    panel.setFrequency(.weekly)
    panel.save()
    run.expect(saved?.weekdays == [6], "Weekly keeps its own day choice, got \(String(describing: saved?.weekdays))")
    panel.setFrequency(.monthly)
    run.expect(!panel.showsDayToggles, "Monthly has no day toggles")
}

/// Back after the Mac was off: today's to-do and the upcoming one both appear right away, not the upcoming one at midnight.
@MainActor
func testCatchUpIncludesUpcoming(_ run: SelfTestRun) {
    let cal = laCalendar
    let dec7 = day(2026, 12, 7)
    let clock = TestClock(cal.date(from: DateComponents(year: 2026, month: 12, day: 7, hour: 12))!)
    let store = TodoStore(root: run.tempDir(), now: { clock.now }, calendar: cal)
    let first = store.add(text: "Inbox zero", due: dec7)!
    let daily = RepeatRule(frequency: .daily, interval: 1, weekdays: [], dayMode: .day(7), month: 12, anchor: dec7)
    let series = store.startSeries(from: first.id, rule: daily, leadDays: 3, end: .never)!
    clock.advance(days: 14)   // Dec 21
    store.makeDueRecurrences()
    let dues = store.todos.filter { $0.seriesID == series.id && $0.id != first.id }.map(\.due).sorted()
    run.expect(dues == [day(2026, 12, 8), day(2026, 12, 21), day(2026, 12, 22)],
               "after time away: today's and the upcoming one appear at once, got \(dues)")
    store.makeDueRecurrences()
    let again = store.todos.filter { $0.seriesID == series.id }.count
    run.expect(again == 4, "still one upcoming at a time, got \(again)")
}
