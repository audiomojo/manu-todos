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
