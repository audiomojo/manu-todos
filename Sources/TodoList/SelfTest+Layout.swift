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
    let controller = TodoWindowController(store: store, dockCenter: NotificationCenter(), defaults: selfTestDefaults())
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

/// Tiles and chips follow light and dark mode, even when they're rebuilt while a stale appearance is current
/// (e.g. the Mac switched to light mode during the day after the app started in dark mode).
@MainActor
func testAppearanceColors(_ run: SelfTestRun) {
    let light = NSAppearance(named: .aqua)!, dark = NSAppearance(named: .darkAqua)!
    func resolved(_ color: NSColor, in appearance: NSAppearance) -> CGColor {
        var cg = color.cgColor
        appearance.performAsCurrentDrawingAppearance { cg = color.cgColor }
        return cg
    }
    let today = DayDate(year: 2026, month: 12, day: 1)
    let todo = Todo(id: UUID(), text: "Review contract", due: today, createdAt: Date(), completedAt: nil,
                    attachments: [Attachment(id: UUID(), kind: .file, title: "Contract.pdf", storedPath: nil,
                                             bookmark: nil, lastPath: nil)])
    let tile = TodoTileView()
    tile.appearance = light
    dark.performAsCurrentDrawingAppearance {
        tile.show(todo, today: today, calendar: .current) { _ in false }
    }
    run.expect(tile.layer?.backgroundColor == resolved(.controlBackgroundColor, in: light),
               "light-mode tile gets a light background even when built under a stale dark appearance")
    tile.appearance = dark
    tile.viewDidChangeEffectiveAppearance()
    run.expect(tile.layer?.backgroundColor == resolved(.controlBackgroundColor, in: dark),
               "tile background turns dark in dark mode")

    let chip = tile.subviewsDeep.compactMap { $0 as? AttachmentChip }.first
    run.expect(chip != nil, "tile shows its attachment chip")
    if let chip {
        tile.appearance = light
        chip.viewDidChangeEffectiveAppearance()
        run.expect(chip.layer?.backgroundColor == resolved(AttachmentChip.background, in: light),
                   "chip background follows the switch to light mode")
    }
}

extension NSView {
    var subviewsDeep: [NSView] { subviews + subviews.flatMap(\.subviewsDeep) }
}

/// A tile shows its whole description, however long.
@MainActor
func testTileShowsWholeDescription(_ run: SelfTestRun) {
    let today = DayDate(year: 2026, month: 12, day: 1)
    let long = String(repeating: "Call the vendor about the renewal terms and the revised pricing. ", count: 6)
    let todo = Todo(id: UUID(), text: long, due: today, createdAt: Date(), completedAt: nil, attachments: [])
    let tile = TodoTileView()
    tile.show(todo, today: today, calendar: .current) { _ in false }
    let host = NSView(frame: NSRect(x: 0, y: 0, width: 316, height: 1000))
    tile.translatesAutoresizingMaskIntoConstraints = false
    host.addSubview(tile)
    NSLayoutConstraint.activate([
        tile.leadingAnchor.constraint(equalTo: host.leadingAnchor),
        tile.trailingAnchor.constraint(equalTo: host.trailingAnchor),
        tile.topAnchor.constraint(equalTo: host.topAnchor),
    ])
    for _ in 0..<3 { host.layoutSubtreeIfNeeded() }
    let lineHeight = NSFont.systemFont(ofSize: NSFont.systemFontSize + 2).boundingRectForFont.height
    let lines = tile.descriptionFrame.height / lineHeight
    run.expect(lines > 6, "long description isn't cut off at 3 lines, got \(lines) lines")
}

/// The "Add a to-do…" box is one line until you click in it, then at least three lines, growing with the text.
@MainActor
func testEntryFieldGrows(_ run: SelfTestRun) {
    let field = EntryField()
    field.placeholderString = "Add a to-do…"
    let other = NSTextField()
    let content = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 400))
    let window = NSWindow(contentRect: NSRect(x: -3000, y: -3000, width: 300, height: 400),
                          styleMask: [.titled], backing: .buffered, defer: false)
    window.contentView = content
    for view in [field, other] {
        view.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(view)
    }
    NSLayoutConstraint.activate([
        field.leadingAnchor.constraint(equalTo: content.leadingAnchor),
        field.widthAnchor.constraint(equalToConstant: 260),
        field.topAnchor.constraint(equalTo: content.topAnchor),
        other.leadingAnchor.constraint(equalTo: content.leadingAnchor),
        other.bottomAnchor.constraint(equalTo: content.bottomAnchor),
    ])
    window.makeFirstResponder(other)
    window.layoutIfNeeded()
    let idle = field.frame.height
    let lineHeight = (field.font ?? .systemFont(ofSize: NSFont.systemFontSize)).boundingRectForFont.height
    run.expect(idle < lineHeight * 2, "one line when not in use, got \(idle)")

    window.makeFirstResponder(field)
    window.layoutIfNeeded()
    let editing = field.frame.height
    run.expect(editing >= lineHeight * 3, "at least three lines while typing, got \(editing) (line \(lineHeight))")

    (field.currentEditor() as? NSTextView)?.insertText(String(repeating: "Ask Dana for the signed contract and the invoice. ", count: 5), replacementRange: NSRange(location: NSNotFound, length: 0))
    window.layoutIfNeeded()
    run.expect(field.frame.height > editing, "grows with long text, got \(field.frame.height)")
    run.expect(field.stringValue.hasPrefix("Ask Dana"), "typed text is in the field")

    let target = ReturnCatcher()
    field.target = target
    field.action = #selector(ReturnCatcher.fired)
    (field.currentEditor() as? NSTextView)?.doCommand(by: #selector(NSResponder.insertNewline(_:)))
    run.expect(target.count == 1, "Return adds the to-do rather than starting a new line")
    run.expect(!field.stringValue.contains("\n"), "no line break typed into the to-do")

    window.makeFirstResponder(other)
    window.layoutIfNeeded()
    run.expect(field.frame.height < lineHeight * 2, "back to one line after leaving it, got \(field.frame.height)")
}

private final class ReturnCatcher: NSObject {
    var count = 0
    @objc func fired() { count += 1 }
}

/// Right-clicking a tile offers Edit (above Delete), which opens the description for editing like a double-click.
@MainActor
func testTileEditMenu(_ run: SelfTestRun) {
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
    let event = NSEvent.mouseEvent(with: .rightMouseDown, location: .zero, modifierFlags: [], timestamp: 0,
                                   windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    let menu = tile.menu(for: event)
    let titles = menu?.items.map(\.title) ?? []
    run.expect(titles == ["Edit", "Delete"], "tile menu offers Edit then Delete, got \(titles)")
    if let edit = menu?.items.first(where: { $0.title == "Edit" }), let action = edit.action {
        NSApp.sendAction(action, to: edit.target, from: edit)
    }
    run.expect(tile.isEditingDescription, "Edit opens the description for editing")
    if tile.isEditingDescription {
        tile.commitDescriptionEdit("New name")
        run.expect(renamed == "New name", "an edit started from the menu saves, got \(renamed ?? "nil")")
    }
    window.orderOut(nil)
}
