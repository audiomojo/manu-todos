import AppKit

/// Security fixes: risky attachments, disguised names, quarantine, stored paths, and dropped files.
@MainActor
func testSecurity(_ run: SelfTestRun) {
    // Risky types need a confirmation before opening; ordinary documents don't.
    let folder = run.tempDir()
    func file(_ name: String, directory: Bool = false) -> URL {
        let url = folder.appendingPathComponent(name)
        if directory { try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
        else { try? Data("x".utf8).write(to: url) }
        return url
    }
    for name in ["Run.terminal", "Do.command", "go.sh", "Setup.pkg", "Link.webloc", "Link.fileloc", "Tool.jar", "a.scpt",
                 "Disk.dmg", "Archive.zip", "x.inetloc"] {
        run.expect(AttachmentSafety.isRisky(file(name)), "\(name) asks before opening")
    }
    run.expect(AttachmentSafety.isRisky(file("Invoice.app", directory: true)), "an app bundle asks before opening")
    for name in ["Report.pdf", "Q4.xlsx", "Mail.eml", "photo.png", "notes.txt"] {
        run.expect(!AttachmentSafety.isRisky(file(name)), "\(name) opens without asking")
    }

    // Disguised names: right-to-left override and friends are removed from what the chip shows.
    run.expect(AttachmentSafety.displayName("Invoice\u{202E}fdp.terminal") == "Invoicefdp.terminal",
               "bidi controls are stripped from shown names")
    let chip = AttachmentChip(attachment: Attachment(id: UUID(), kind: .savedCopy, title: "Invoice\u{202E}fdp.terminal",
                                                     storedPath: nil, bookmark: nil, lastPath: nil), isMissing: false)
    run.expect(chip.shownTitle == "Invoicefdp.terminal", "the chip shows the real name, got \(chip.shownTitle)")

    // Saved copies are marked as downloaded, so Gatekeeper checks them.
    let copy = file("Downloaded.command")
    AttachmentSafety.markDownloaded(copy)
    let quarantine = (try? copy.resourceValues(forKeys: [.quarantinePropertiesKey]))?.quarantineProperties
    run.expect(quarantine != nil, "saved copies get the downloaded-file mark")

    // Opening a risky saved copy asks first; Cancel opens nothing, Show in Finder reveals it.
    let root = run.tempDir()
    let store = TodoStore(root: root)
    let todo = store.add(text: "Invoice")!
    let saved = store.newStorageFolder(.savedCopy)
    let risky = saved.appendingPathComponent("Run.terminal")
    try? Data("x".utf8).write(to: risky)
    let attachment = Attachment(id: UUID(), kind: .savedCopy, title: "Run.terminal",
                                storedPath: "copies/\(saved.lastPathComponent)/Run.terminal", bookmark: nil, lastPath: nil)
    store.addAttachments([attachment], to: todo.id)
    var opened: [URL] = [], revealed: [URL] = [], asked: [String] = []
    let realOpen = AttachmentOpener.openURL, realReveal = AttachmentOpener.reveal, realConfirm = AttachmentOpener.confirmRisky
    defer { AttachmentOpener.openURL = realOpen; AttachmentOpener.reveal = realReveal; AttachmentOpener.confirmRisky = realConfirm }
    AttachmentOpener.openURL = { opened.append($0); return true }
    AttachmentOpener.reveal = { revealed.append($0) }
    AttachmentOpener.confirmRisky = { asked.append($0.lastPathComponent); return .cancel }
    AttachmentOpener.open(attachment, in: todo.id, store: store)
    run.expect(asked == ["Run.terminal"] && opened.isEmpty, "a risky file asks first, and Cancel opens nothing")
    AttachmentOpener.confirmRisky = { _ in .showInFinder }
    AttachmentOpener.open(attachment, in: todo.id, store: store)
    run.expect(opened.isEmpty && revealed.map(\.lastPathComponent) == ["Run.terminal"], "Show in Finder reveals instead of opening")
    AttachmentOpener.confirmRisky = { _ in .open }
    AttachmentOpener.open(attachment, in: todo.id, store: store)
    run.expect(opened.map(\.lastPathComponent) == ["Run.terminal"], "Open Anyway opens it")
    let pdfFolder = store.newStorageFolder(.savedCopy)
    try? Data("x".utf8).write(to: pdfFolder.appendingPathComponent("Report.pdf"))
    let pdf = Attachment(id: UUID(), kind: .savedCopy, title: "Report.pdf",
                         storedPath: "copies/\(pdfFolder.lastPathComponent)/Report.pdf", bookmark: nil, lastPath: nil)
    asked = []
    AttachmentOpener.open(pdf, in: todo.id, store: store)
    run.expect(asked.isEmpty && opened.last?.lastPathComponent == "Report.pdf", "a PDF opens without asking")

    // Stored paths must be <emails|copies>/<UUID>/<name> inside the data folder, with no links leading out.
    func stored(_ path: String) -> Attachment {
        Attachment(id: UUID(), kind: .savedCopy, title: "x", storedPath: path, bookmark: nil, lastPath: nil)
    }
    run.expect(store.url(for: stored("../../Applications/Calculator.app")) == nil, "a path escaping the data folder is refused")
    run.expect(store.url(for: stored("copies/../../x")) == nil, "a path with .. is refused")
    run.expect(store.url(for: stored("other/\(UUID().uuidString)/x")) == nil, "only emails/ and copies/")
    run.expect(store.url(for: attachment) != nil, "a real saved copy resolves")
    let outsideFolder = run.tempDir()
    let outsideFile = outsideFolder.appendingPathComponent("precious.txt")
    try? Data("keep".utf8).write(to: outsideFile)
    let linkID = UUID().uuidString
    try? FileManager.default.createSymbolicLink(at: root.appendingPathComponent("copies/\(linkID)"), withDestinationURL: outsideFolder)
    let linked = stored("copies/\(linkID)/precious.txt")
    run.expect(store.url(for: linked) == nil, "a saved-copy folder that's a link elsewhere is refused")
    store.addAttachments([linked], to: todo.id)
    store.removeAttachment(linked.id, from: todo.id)
    run.expect(FileManager.default.fileExists(atPath: outsideFile.path), "removing it never deletes through the link")

    // Dropped files are only taken from the app's own staging folder, never followed through links.
    let staging = run.tempDir()
    let elsewhere = run.tempDir().appendingPathComponent("Budget.xlsx")
    try? Data("x".utf8).write(to: elsewhere)
    run.expect(DropReceiver.keep(elsewhere, stagingFolders: [staging], store: store) == nil
               && FileManager.default.fileExists(atPath: elsewhere.path), "a dropped file outside staging is left alone")
    let linkInStaging = staging.appendingPathComponent("Budget.xlsx")
    try? FileManager.default.createSymbolicLink(at: linkInStaging, withDestinationURL: elsewhere)
    run.expect(DropReceiver.keep(linkInStaging, stagingFolders: [staging], store: store) == nil, "a link in staging is refused")
    let real = staging.appendingPathComponent("Plan.command")
    try? Data("x".utf8).write(to: real)
    let kept = DropReceiver.keep(real, stagingFolders: [staging], store: store)
    let keptURL = kept.flatMap { store.url(for: $0) }
    run.expect(keptURL != nil, "a real dropped file is kept")
    if let keptURL {
        let mark = (try? keptURL.resourceValues(forKeys: [.quarantinePropertiesKey]))?.quarantineProperties
        run.expect(mark != nil, "a kept copy is marked as downloaded")
    }
}

/// Chips for files show the file's own icon (an app looks like an app), emails keep the envelope.
@MainActor
func testChipShowsRealIcon(_ run: SelfTestRun) {
    let terminalIcon = NSWorkspace.shared.icon(for: .init(filenameExtension: "terminal") ?? .data)
    let chip = AttachmentChip(attachment: Attachment(id: UUID(), kind: .savedCopy, title: "Run.terminal", storedPath: nil,
                                                     bookmark: nil, lastPath: nil), isMissing: false, icon: terminalIcon)
    run.expect(chip.shownIcon === terminalIcon, "a file chip shows the file's own icon")
    let email = AttachmentChip(attachment: Attachment(id: UUID(), kind: .email, title: "Hi", storedPath: nil,
                                                      bookmark: nil, lastPath: nil), isMissing: false, icon: terminalIcon)
    run.expect(email.shownIcon !== terminalIcon, "an email keeps the envelope")

    // The window passes the real file's icon to its tiles.
    let store = TodoStore(root: run.tempDir())
    let todo = store.add(text: "Script")!
    let folder = store.newStorageFolder(.savedCopy)
    try? Data("x".utf8).write(to: folder.appendingPathComponent("Run.command"))
    let attachment = Attachment(id: UUID(), kind: .savedCopy, title: "Run.command",
                                storedPath: "copies/\(folder.lastPathComponent)/Run.command", bookmark: nil, lastPath: nil)
    store.addAttachments([attachment], to: todo.id)
    let controller = TodoWindowController(store: store, dockCenter: NotificationCenter(), defaults: selfTestDefaults())
    controller.refresh(today: store.today)
    let shown = controller.tile(for: todo.id)?.chipIcons.first ?? nil
    run.expect(shown != nil && shown?.name() != "doc", "the window shows the saved file's real icon")
}
