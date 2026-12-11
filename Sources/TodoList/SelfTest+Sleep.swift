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

    var noon = DateComponents(year: 2026, month: 12, day: 30, hour: 12)
    let store = TodoStore(root: run.tempDir(), now: { Calendar.current.date(from: noon)! })
    let yearEnd = store.add(text: "Year end", due: DayDate(year: 2026, month: 12, day: 30))!
    store.sleep(yearEnd.id, days: 2)
    let movedYearEnd = store.open.first { $0.id == yearEnd.id }?.due
    run.expect(movedYearEnd == DayDate(year: 2027, month: 1, day: 1), "sleep crosses the year end, got \(String(describing: movedYearEnd))")
    let overdue = store.add(text: "Overdue", due: DayDate(year: 2026, month: 11, day: 20))!
    store.sleep(overdue.id, days: 2)
    let movedOverdue = store.open.first { $0.id == overdue.id }?.due
    run.expect(movedOverdue == DayDate(year: 2027, month: 1, day: 1),
               "sleep counts from today, not the old due date, got \(String(describing: movedOverdue))")
    noon.day = 10
    let later = store.add(text: "Later", due: DayDate(year: 2026, month: 12, day: 20))!
    store.sleep(later.id, days: 3)
    let movedLater = store.open.first { $0.id == later.id }?.due
    run.expect(movedLater == DayDate(year: 2026, month: 12, day: 13),
               "sleep sets today + N even for a later due date, got \(String(describing: movedLater))")
}

/// The moon button sits left of the due date and pushes the to-do by the Sleep For setting.
@MainActor
func testSleepButton(_ run: SelfTestRun) {
    let today = DayDate(year: 2026, month: 12, day: 1)
    let long = "Send the Q4 numbers to Acme and ask whether the revised forecast includes the December adjustments"
    let todo = Todo(id: UUID(), text: long, due: today, createdAt: Date(), completedAt: nil, attachments: [])
    let tile = TodoTileView()
    tile.show(todo, today: today, calendar: .current) { _ in false }
    let host = NSView(frame: NSRect(x: 0, y: 0, width: 316, height: 400))
    tile.translatesAutoresizingMaskIntoConstraints = false
    host.addSubview(tile)
    NSLayoutConstraint.activate([
        tile.leadingAnchor.constraint(equalTo: host.leadingAnchor),
        tile.trailingAnchor.constraint(equalTo: host.trailingAnchor),
        tile.topAnchor.constraint(equalTo: host.topAnchor),
    ])
    for _ in 0..<3 { host.layoutSubtreeIfNeeded() }
    let sleep = tile.sleepFrame, due = tile.dueFrame, text = tile.descriptionFrame
    run.expect(sleep.width >= 12 && sleep.height >= 12, "sleep button is visible, got \(sleep)")
    run.expect(sleep.maxX <= due.minX, "sleep button sits left of the due date, got \(sleep) \(due)")
    run.expect(!sleep.intersects(text), "sleep button doesn't cover the description, got \(sleep) \(text)")
    run.expect(text.width > 160, "description still gets most of the width, got \(text.width)")

    tile.sleepDays = 3
    run.expect(tile.sleepToolTip == "Sleep 3 days", "tooltip follows the setting, got \(String(describing: tile.sleepToolTip))")
    var slept = 0
    tile.onSleep = { slept += 1 }
    tile.clickSleep()
    run.expect(slept == 1, "clicking sleep reports it")

    let store = TodoStore(root: run.tempDir(), now: { today.date(in: .current).addingTimeInterval(12 * 3600) })
    let defaults = selfTestDefaults()
    SleepSetting(defaults: defaults).days = 3
    let controller = TodoWindowController(store: store, dockCenter: NotificationCenter(), defaults: defaults)
    store.onChange = { controller.refresh(today: store.today) }
    let item = store.add(text: "Call the bank", due: DayDate(year: 2026, month: 11, day: 25))!
    controller.refresh(today: store.today)
    let shown = controller.tile(for: item.id)
    run.expect(shown?.sleepToolTip == "Sleep 3 days", "window tiles use the saved setting")
    shown?.clickSleep()
    let moved = store.open.first { $0.id == item.id }?.due
    run.expect(moved == DayDate(year: 2026, month: 12, day: 4), "sleep in the window sets the due date 3 days from today, got \(String(describing: moved))")
}
