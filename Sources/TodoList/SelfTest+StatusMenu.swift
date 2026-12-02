import AppKit

func testStatusMenu(_ run: SelfTestRun) {
    var la = Calendar(identifier: .gregorian)
    la.timeZone = TimeZone(identifier: "America/Los_Angeles")!
    run.expect(StatusMenu.statusTitle(count: 0) == "", "no number when nothing is due")
    run.expect(StatusMenu.statusTitle(count: 3) == "3", "count shown")
    let todo = Todo(id: UUID(), text: "Book flights", due: DayDate(year: 2026, month: 12, day: 4), createdAt: Date(),
                    completedAt: Date(), attachments: [])
    let title = StatusMenu.doneItemTitle(todo, today: DayDate(year: 2026, month: 12, day: 1), calendar: la)
    run.expect(title == "Book flights — Fri", "done item title, got \(title)")
    let long = Todo(id: UUID(), text: String(repeating: "word ", count: 30), due: DayDate(year: 2026, month: 12, day: 1),
                    createdAt: Date(), completedAt: Date(), attachments: [])
    let longTitle = StatusMenu.doneItemTitle(long, today: DayDate(year: 2026, month: 12, day: 1), calendar: la)
    run.expect(longTitle.count <= 70 && longTitle.hasSuffix("… — Today"), "long titles are shortened, got \(longTitle)")
}

/// Right-clicking the window's empty space offers the same menu as the menu bar icon.
@MainActor
func testWindowMenu(_ run: SelfTestRun) {
    let view = DropTargetView()
    let menu = NSMenu()
    menu.addItem(withTitle: "Done", action: nil, keyEquivalent: "")
    view.contextMenu = { menu }
    let event = NSEvent.mouseEvent(with: .rightMouseDown, location: .zero, modifierFlags: [], timestamp: 0,
                                   windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    run.expect(view.menu(for: event)?.items.first?.title == "Done", "window right-click shows the app menu")
}

/// Clicking the menu bar icon brings the window to the display that was clicked, just under the icon.
@MainActor
func testPlacementNearIcon(_ run: SelfTestRun) {
    let main = (frame: NSRect(x: 0, y: 0, width: 3360, height: 1890), visible: NSRect(x: 0, y: 90, width: 3360, height: 1770))
    let left = (frame: NSRect(x: -3360, y: 0, width: 3360, height: 1890), visible: NSRect(x: -3360, y: 0, width: 3360, height: 1890))
    let icon = NSRect(x: 3000, y: 1860, width: 40, height: 30)   // in main's menu bar
    let window = NSRect(x: -3360, y: 0, width: 340, height: 191) // bottom-left of the left display
    let moved = TodoWindowController.placement(for: window, nearIcon: icon, screens: [main, left])
    run.expect(moved != nil, "a window on another display is moved")
    if let moved {
        run.expect(main.visible.contains(moved), "moved onto the clicked display, got \(moved)")
        run.expect(moved.maxY == main.visible.maxY && moved.size == window.size, "just under the menu bar, same size, got \(moved)")
        run.expect(moved.minX <= icon.midX && moved.maxX >= icon.midX, "lined up under the icon, got \(moved)")
    }
    let nearEdge = NSRect(x: 3340, y: 1860, width: 20, height: 30)
    if let clamped = TodoWindowController.placement(for: window, nearIcon: nearEdge, screens: [main, left]) {
        run.expect(clamped.maxX <= main.visible.maxX, "kept on screen near the right edge, got \(clamped)")
    }
    let already = NSRect(x: 500, y: 900, width: 340, height: 191)
    run.expect(TodoWindowController.placement(for: already, nearIcon: icon, screens: [main, left]) == nil,
               "a window already on the clicked display stays where the user put it")
}
