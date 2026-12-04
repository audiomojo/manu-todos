import AppKit

/// The Sleep For setting, its menu, and pushing a due date later.
@MainActor
func testSleep(_ run: SelfTestRun) {
    let defaults = selfTestDefaults()
    let setting = SleepSetting(defaults: defaults)
    run.expect(setting.days == 2, "sleep defaults to 2 days, got \(setting.days)")
    setting.days = 5
    run.expect(SleepSetting(defaults: defaults).days == 5, "the sleep setting is remembered")
    defaults.set(4, forKey: "sleepDays")
    run.expect(SleepSetting(defaults: defaults).days == 2, "an unknown stored value falls back to 2")

    setting.days = 3
    var changed = 0
    setting.onChange = { changed += 1 }
    let menu = setting.menu()
    let titles = menu.items.map(\.title)
    run.expect(titles == ["1 Day", "2 Days", "3 Days", "5 Days", "7 Days"], "sleep menu choices, got \(titles)")
    run.expect(menu.items.map { $0.state == .on } == [false, false, true, false, false], "only the current choice is checked")
    if let seven = menu.items.last, let action = seven.action {
        NSApp.sendAction(action, to: seven.target, from: seven)
    }
    run.expect(setting.days == 7 && changed == 1, "picking 7 Days sets it and reports the change, got \(setting.days) \(changed)")

    run.expect(sleepTooltip(days: 1) == "Sleep 1 day", "singular tooltip")
    run.expect(sleepTooltip(days: 2) == "Sleep 2 days", "plural tooltip")

    let store = TodoStore(root: run.tempDir())
    let yearEnd = store.add(text: "Year end", due: DayDate(year: 2026, month: 12, day: 30))!
    store.sleep(yearEnd.id, days: 2)
    let movedYearEnd = store.open.first { $0.id == yearEnd.id }?.due
    run.expect(movedYearEnd == DayDate(year: 2027, month: 1, day: 1), "sleep crosses the year end, got \(String(describing: movedYearEnd))")
    let overdue = store.add(text: "Overdue", due: DayDate(year: 2026, month: 11, day: 20))!
    store.sleep(overdue.id, days: 2)
    let movedOverdue = store.open.first { $0.id == overdue.id }?.due
    run.expect(movedOverdue == DayDate(year: 2026, month: 11, day: 22),
               "sleep counts from the due date, not today, got \(String(describing: movedOverdue))")
}
