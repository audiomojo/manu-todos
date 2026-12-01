import AppKit

/// Lays a tile out off-screen and checks nothing is squeezed or overlapping.
@MainActor
func testTileLayout(_ run: SelfTestRun) {
    let today = DayDate(year: 2026, month: 12, day: 1)
    let long = "Send the Q4 numbers to Acme and ask whether the revised forecast includes the December adjustments"
    let todo = Todo(id: UUID(), text: long, due: today, createdAt: Date(), completedAt: nil,
                    attachments: [Attachment(id: UUID(), kind: .email, title: "Quarterly update", storedPath: nil,
                                             bookmark: nil, lastPath: nil)])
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

    let text = tile.descriptionFrame, due = tile.dueFrame, box = tile.checkboxFrame
    run.expect(text.width > 180, "description gets most of the width, got \(text.width)")
    run.expect(text.height > 30, "long description wraps onto several lines, got height \(text.height)")
    run.expect(!text.intersects(due) && !text.intersects(box), "description overlaps checkbox/date: \(box) \(text) \(due)")
    run.expect(due.maxX <= tile.bounds.maxX, "due date fits inside the tile")
    run.expect(tile.fittingSize.height >= text.height + 16, "tile is tall enough for its text")
}

/// `TodoList --snapshot <file.png>`: draws the window with sample to-dos (in a temp folder) to a PNG,
/// so layout can be checked without screen access.
@MainActor
func renderSnapshot(to path: String, dark: Bool) {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("TodoListSnapshot-\(UUID().uuidString)")
    let store = TodoStore(root: root)
    let today = store.today
    let overdue = store.add(text: "Send Q4 numbers to Acme and confirm the revised forecast includes December",
                            due: today.adding(days: -3, calendar: .current))!
    store.addAttachments([
        Attachment(id: UUID(), kind: .email, title: "Quarterly update", storedPath: "emails/x/a.eml", bookmark: nil, lastPath: nil),
        Attachment(id: UUID(), kind: .savedCopy, title: "Q4 forecast final v3.xlsx", storedPath: "copies/x/b", bookmark: nil, lastPath: nil),
    ], to: overdue.id)
    _ = store.add(text: "Review contract")
    _ = store.add(text: "Book flights", due: today.adding(days: 3, calendar: .current))
    NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    let controller = TodoWindowController(store: store)
    store.onChange = { controller.refresh(today: store.today) }
    controller.refresh(today: today)
    guard let view = controller.panel.contentView else { return }
    view.appearance = NSApp.appearance
    view.layoutSubtreeIfNeeded()
    let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
    view.cacheDisplay(in: view.bounds, to: rep)
    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    try? FileManager.default.removeItem(at: root)
}

/// Double-clicking the description starts an inline edit; Return commits through onRename.
@MainActor
func testTileRename(_ run: SelfTestRun) {
    let today = DayDate(year: 2026, month: 12, day: 1)
    let todo = Todo(id: UUID(), text: "Old name", due: today, createdAt: Date(), completedAt: nil, attachments: [])
    let tile = TodoTileView()
    tile.show(todo, today: today, calendar: .current) { _ in false }
    var renamed: String?
    tile.onRename = { renamed = $0 }
    let window = NSWindow(contentRect: NSRect(x: -3000, y: -3000, width: 316, height: 120),
                          styleMask: [.titled], backing: .buffered, defer: false)
    tile.frame = NSRect(x: 0, y: 0, width: 316, height: 120)
    window.contentView = tile
    window.layoutIfNeeded()
    window.orderFrontRegardless()
    window.makeKey()
    let point = tile.convert(NSPoint(x: tile.descriptionFrame.midX, y: tile.descriptionFrame.midY), to: nil)
    for clicks in 1...2 {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            if let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0,
                                              windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                              clickCount: clicks, pressure: 1) {
                window.sendEvent(event)
            }
        }
    }
    run.expect(tile.isEditingDescription, "double-click starts editing the description")
    if tile.isEditingDescription {
        tile.commitDescriptionEdit("New name")
        run.expect(renamed == "New name", "commit renames, got \(renamed ?? "nil")")
    }
    window.orderOut(nil)
}
