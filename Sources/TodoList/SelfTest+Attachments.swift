import Foundation

func testAttachments(_ run: SelfTestRun) {
    // Subjects from headers.
    for (headers, want) in [
        ("From: a\r\nSubject: Quarterly update\r\n\r\nSubject: body", "Quarterly update"),
        ("Subject: Q4 numbers\r\n for Acme\r\n\r\n", "Q4 numbers for Acme"),
        ("Subject: Q4 numbers\n\tfor Acme\n\n", "Q4 numbers for Acme"),
        ("Subject: =?utf-8?B?Q2Fmw6kgbWVldGluZw==?=\r\n\r\n", "Café meeting"),
        ("Subject: =?iso-8859-1?Q?Caf=E9_meeting?=\r\n\r\n", "Café meeting"),
        ("Subject: =?UTF-8?Q?RE:_Caf=C3=A9?= =?UTF-8?Q?_plans?=\r\n\r\n", "RE: Café plans"),
        ("Subject: Re: =?utf-8?B?Q2Fmw6k=?= today\r\n\r\n", "Re: Café today"),
        ("SUBJECT: shouting\r\n\r\n", "shouting"),
    ] {
        let got = EmailFile.subject(fromHeaders: headers)
        run.expect(got == want, "subject \(want), got \(got ?? "nil")")
    }
    run.expect(EmailFile.subject(fromHeaders: "From: a\r\n\r\nSubject: in body\r\n") == nil, "Subject in body is ignored")
    run.expect(EmailFile.subject(fromHeaders: "Subject:   \r\n\r\n") == nil, "blank subject is nil")

    // Titles from saved .eml files.
    let dir = run.tempDir()
    let withSubject = dir.appendingPathComponent("Ignored name.eml")
    try? Data("Subject: From the header\r\n\r\nbody".utf8).write(to: withSubject)
    run.expect(EmailFile.attachmentTitle(forEmailAt: withSubject) == "From the header", "title from header")
    let noSubject = dir.appendingPathComponent("Quarterly update.eml")
    try? Data("From: a\r\n\r\nbody".utf8).write(to: noSubject)
    run.expect(EmailFile.attachmentTitle(forEmailAt: noSubject) == "Quarterly update", "title falls back to filename")

    // Drop classification.
    run.expect(DropClassifier.kind(forPromisedFileName: "Update.EML") == .email, ".EML is an email")
    run.expect(DropClassifier.kind(forPromisedFileName: "Quarterly update.eml") == .email, ".eml is an email")
    run.expect(DropClassifier.kind(forPromisedFileName: "invoice.pdf") == .savedCopy, "pdf is a saved copy")
    run.expect(DropClassifier.kind(forPromisedFileName: "photo.png") == .savedCopy, "png is a saved copy")

    // File links follow renames, and report deleted files as missing.
    let file = run.tempDir().appendingPathComponent("Q4.xlsx")
    try? Data("x".utf8).write(to: file)
    let link = FileLink.make(for: file)
    run.expect(link?.kind == .file && link?.title == "Q4.xlsx" && link?.lastPath == file.path, "FileLink.make")
    let renamed = file.deletingLastPathComponent().appendingPathComponent("Q4 final.xlsx")
    try? FileManager.default.moveItem(at: file, to: renamed)
    let resolved = link.flatMap { FileLink.resolve($0) }
    run.expect(resolved?.url.resolvingSymlinksInPath().path == renamed.resolvingSymlinksInPath().path,
               "FileLink follows rename, got \(resolved?.url.path ?? "nil")")
    run.expect(link.flatMap { FileLink.resolve($0, mount: false) }?.url.lastPathComponent == "Q4 final.xlsx",
               "redraw-time resolve (no mounting) follows rename")
    try? FileManager.default.removeItem(at: renamed)
    run.expect(link.flatMap { FileLink.resolve($0) } == nil, "deleted file resolves to nil")
    run.expect(FileLink.resolve(Attachment(id: UUID(), kind: .file, title: "x", storedPath: nil, bookmark: nil,
                                           lastPath: "/nonexistent/x")) == nil, "no bookmark and missing path is nil")
}
