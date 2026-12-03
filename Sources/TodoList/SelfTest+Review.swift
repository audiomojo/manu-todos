import AppKit

/// Regression tests for the final-review findings.
@MainActor
func testReviewFixes(_ run: SelfTestRun) {
    let email = { Attachment(id: UUID(), kind: .email, title: "Mail", storedPath: nil, bookmark: nil, lastPath: nil) }

    // 1. Changing one tile while another is being renamed must not duplicate tiles.
    do {
        let store = TodoStore(root: run.tempDir())
        let a = store.add(text: "a")!, b = store.add(text: "b")!
        _ = store.add(text: "c")
        let controller = TodoWindowController(store: store, dockCenter: NotificationCenter(), defaults: selfTestDefaults())
        store.onChange = { controller.refresh(today: store.today) }
        controller.panel.setFrameOrigin(NSPoint(x: -4000, y: -4000))
        controller.panel.orderFrontRegardless()
        controller.panel.makeKey()
        controller.tile(for: a.id)?.beginEditingDescription()
        run.expect(controller.tile(for: a.id)?.isEditingDescription == true, "editing started")
        controller.tile(for: a.id)?.typeIntoDescriptionEditor("a renamed")
        store.complete(b.id)
        run.expect(controller.tileCount == 2, "no duplicate tiles after a change mid-edit, got \(controller.tileCount)")
        run.expect(store.todos.first { $0.id == a.id }?.text == "a renamed", "the mid-edit rename is kept")
        controller.panel.orderOut(nil)
    }

    // 2. A drop that finishes after its tile is gone still lands; on a vanished to-do it makes a new one.
    do {
        let store = TodoStore(root: run.tempDir())
        let a = store.add(text: "a")!
        let controller = TodoWindowController(store: store, dockCenter: NotificationCenter(), defaults: selfTestDefaults())
        store.onChange = { controller.refresh(today: store.today) }
        var finish: (([Attachment]) -> Void)?
        weak var oldTile: TodoTileView?
        autoreleasepool {
            oldTile = controller.tile(for: a.id)
            finish = oldTile?.dropCompletion()
            store.setText(a.id, "renamed")  // rebuild frees the old tile
        }
        let attachment = email()
        finish?([attachment])
        run.expect(store.todos.first { $0.id == a.id }?.attachments == [attachment], "late drop still attaches")
        finish = controller.tile(for: a.id)?.dropCompletion()
        store.delete(a.id)
        let other = email()
        finish?([other])
        run.expect(store.open.count == 1 && store.open.first?.attachments == [other], "drop on a deleted to-do makes a new one")
    }

    // 2b. Orphaned saved files and staging folders are swept at launch.
    do {
        let root = run.tempDir()
        let store = TodoStore(root: root)
        let kept = store.newStorageFolder(.email)
        try? Data("x".utf8).write(to: kept.appendingPathComponent("k.eml"))
        let todo = store.add(text: "a")!
        store.addAttachments([Attachment(id: UUID(), kind: .email, title: "k",
                                         storedPath: "emails/\(kept.lastPathComponent)/k.eml", bookmark: nil, lastPath: nil)],
                             to: todo.id)
        let orphan = store.newStorageFolder(.savedCopy)
        let staging = root.appendingPathComponent("incoming/x")
        try? FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        store.sweepOrphans()
        run.expect(FileManager.default.fileExists(atPath: kept.path), "referenced email kept")
        run.expect(!FileManager.default.fileExists(atPath: orphan.path), "orphan copy swept")
        run.expect(!FileManager.default.fileExists(atPath: staging.path), "staging swept")
    }

    // 3. The entry field's editor doesn't take drops, so they fall through to the window.
    do {
        let controller = TodoWindowController(store: TodoStore(root: run.tempDir()), dockCenter: NotificationCenter(), defaults: selfTestDefaults())
        let editor = controller.windowWillReturnFieldEditor(controller.panel, to: NSTextField()) as? NSTextView
        run.expect(editor != nil && editor!.registeredDraggedTypes.isEmpty, "field editor refuses drops")
    }

    // 5. Any .eml opens in Outlook, even one linked from Finder.
    do {
        let linked = Attachment(id: UUID(), kind: .file, title: "Saved.EML", storedPath: nil, bookmark: nil, lastPath: "/x/Saved.EML")
        let doc = Attachment(id: UUID(), kind: .file, title: "a.pdf", storedPath: nil, bookmark: nil, lastPath: "/x/a.pdf")
        run.expect(AttachmentOpener.opensInOutlook(email()), "email opens in Outlook")
        run.expect(AttachmentOpener.opensInOutlook(linked), "linked .eml opens in Outlook")
        run.expect(!AttachmentOpener.opensInOutlook(doc), "pdf opens in its default app")
    }

    // 6. Month arrows in the date picker don't close it; picking a day does.
    do {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let dec1 = cal.date(from: DateComponents(year: 2026, month: 12, day: 1))!
        let dec9 = cal.date(from: DateComponents(year: 2026, month: 12, day: 9))!
        let jan1 = cal.date(from: DateComponents(year: 2027, month: 1, day: 1))!
        run.expect(datePickCloses(previous: dec1, picked: dec9, calendar: cal), "picking a day closes")
        run.expect(!datePickCloses(previous: dec1, picked: jan1, calendar: cal), "changing month stays open")
    }

    // 7. An unreadable todos.json is set aside, never overwritten; an existing .bad is never deleted.
    do {
        let root = run.tempDir()
        let file = root.appendingPathComponent("todos.json")
        let good = Data("[]".utf8)
        try? good.write(to: file)
        try? Data("older".utf8).write(to: root.appendingPathComponent("todos.json.bad"))
        chmod(file.path, 0o000)
        let store = TodoStore(root: root)
        _ = store.add(text: "new")
        let names = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        let badFiles = names.filter { $0.hasPrefix("todos.json.bad") }
        run.expect(badFiles.count == 2, "unreadable file set aside next to the older .bad, got \(names)")
        run.expect((try? Data(contentsOf: root.appendingPathComponent("todos.json.bad"))) == Data("older".utf8),
                   "older .bad kept")
        for name in badFiles { chmod(root.appendingPathComponent(name).path, 0o644) }
    }
}

/// macOS posts NSCalendarDayChanged at midnight on a background queue; the app's handler rebuilds the window,
/// which crashes unless it runs on the main thread.
@MainActor
func testDayChangeOnMainThread(_ run: SelfTestRun) {
    let center = NotificationCenter()
    let name = Notification.Name("TodoListSelfTestDayChanged")
    var ranOnMain: Bool?
    let tokens = observeOnMainThread([name], center: center) { ranOnMain = Thread.isMainThread }
    DispatchQueue.global(qos: .userInteractive).async { center.post(name: name, object: nil) }
    let deadline = Date().addingTimeInterval(2)
    while ranOnMain == nil, Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
    run.expect(ranOnMain == true, "a day-change notice posted off the main thread is handled on it, got \(String(describing: ranOnMain))")
    tokens.forEach(center.removeObserver)
}
