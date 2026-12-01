import Foundation

/// A clock the tests can move.
final class TestClock {
    var now: Date
    init(_ now: Date) { self.now = now }
    func advance(days: Double) { now += days * 86_400 }
}

@MainActor
func testStore(_ run: SelfTestRun) {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "America/Los_Angeles")!
    let start = cal.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 10))!
    let today = DayDate(year: 2026, month: 12, day: 1)
    func day(_ m: Int, _ d: Int) -> DayDate { DayDate(year: 2026, month: m, day: d) }
    func makeStore(_ root: URL, _ clock: TestClock) -> TodoStore {
        TodoStore(root: root, now: { clock.now }, calendar: cal)
    }
    /// Saves a stand-in .eml in a new email folder and returns its attachment.
    func emailAttachment(_ store: TodoStore, name: String = "Same.eml") -> Attachment {
        let folder = store.newStorageFolder(.email)
        try? Data("Subject: x\r\n\r\n".utf8).write(to: folder.appendingPathComponent(name))
        return Attachment(id: UUID(), kind: .email, title: "x",
                          storedPath: "emails/\(folder.lastPathComponent)/\(name)", bookmark: nil, lastPath: nil)
    }
    func exists(_ url: URL?) -> Bool { url.map { FileManager.default.fileExists(atPath: $0.path) } ?? false }

    // Adding trims, defaults to today, rejects blanks.
    do {
        let clock = TestClock(start)
        let store = makeStore(run.tempDir(), clock)
        let todo = store.add(text: "  Call Sam ")
        run.expect(todo?.text == "Call Sam", "add trims text, got \(String(describing: todo?.text))")
        run.expect(todo?.due == today, "add defaults due to today")
        run.expect(store.add(text: "  ") == nil && store.todos.count == 1, "blank add is ignored")
    }

    // Open order: due date, then creation.
    do {
        let clock = TestClock(start)
        let store = makeStore(run.tempDir(), clock)
        let later = store.add(text: "later", due: day(12, 4))!
        clock.advance(days: 0.001)
        let a = store.add(text: "a")!
        clock.advance(days: 0.001)
        let b = store.add(text: "b")!
        let overdue = store.add(text: "overdue", due: day(11, 30))!
        run.expect(store.open.map(\.id) == [overdue.id, a.id, b.id, later.id],
                   "open order, got \(store.open.map(\.text))")
    }

    // Complete / uncomplete, counts.
    do {
        let clock = TestClock(start)
        let store = makeStore(run.tempDir(), clock)
        var changes = 0
        store.onChange = { changes += 1 }
        let overdue = store.add(text: "overdue", due: day(11, 30))!
        let due = store.add(text: "due")!
        _ = store.add(text: "later", due: day(12, 5))!
        store.addAttachments([emailAttachment(store)], to: overdue.id)
        run.expect(store.dueOrOverdueCount == 2 && store.hasOverdue, "count 2 with overdue")
        store.complete(overdue.id)
        run.expect(!store.open.contains { $0.id == overdue.id } && store.done.first?.id == overdue.id, "complete moves to done")
        run.expect(store.dueOrOverdueCount == 1 && !store.hasOverdue, "done items don't count")
        clock.advance(days: 0.01)
        store.complete(due.id)
        run.expect(store.done.map(\.id) == [due.id, overdue.id], "done newest first")
        store.uncomplete(overdue.id)
        let back = store.open.first { $0.id == overdue.id }
        run.expect(back != nil && back?.completedAt == nil && back?.attachments.count == 1, "uncomplete restores with attachments")
        run.expect(changes >= 6, "onChange fires on each change, got \(changes)")
    }

    // Edits.
    do {
        let store = makeStore(run.tempDir(), TestClock(start))
        let todo = store.add(text: "old")!
        store.setText(todo.id, "  ")
        run.expect(store.todos.first?.text == "old", "blank edit keeps old text")
        store.setText(todo.id, " new ")
        store.setDue(todo.id, day(12, 9))
        run.expect(store.todos.first?.text == "new" && store.todos.first?.due == day(12, 9), "edit text and due")
    }

    // Persistence round trip.
    do {
        let root = run.tempDir()
        let clock = TestClock(start)
        let store = makeStore(root, clock)
        let one = store.add(text: "one")!
        _ = store.add(text: "two", due: day(12, 3))
        store.addAttachments([emailAttachment(store)], to: one.id)
        store.complete(one.id)
        let reopened = makeStore(root, clock)
        run.expect(reopened.todos == store.todos, "store survives reopening")
    }

    // Corrupt file is moved aside and kept.
    do {
        let root = run.tempDir()
        let file = root.appendingPathComponent("todos.json")
        try? Data("{not json".utf8).write(to: file)
        let store = makeStore(root, TestClock(start))
        let bad = root.appendingPathComponent("todos.json.bad")
        run.expect(store.todos.isEmpty, "corrupt file starts empty")
        run.expect((try? Data(contentsOf: bad)) == Data("{not json".utf8), "corrupt file moved to todos.json.bad")
        _ = store.add(text: "new")
        run.expect((try? Data(contentsOf: bad)) == Data("{not json".utf8), "save keeps todos.json.bad")
        run.expect(makeStore(root, TestClock(start)).todos.count == 1, "save after corruption works")
    }

    // Same email attached twice: removing one leaves the other.
    do {
        let store = makeStore(run.tempDir(), TestClock(start))
        let a = store.add(text: "a")!, b = store.add(text: "b")!
        let first = emailAttachment(store), second = emailAttachment(store)
        store.addAttachments([first], to: a.id)
        store.addAttachments([second], to: b.id)
        let firstURL = store.url(for: first), secondURL = store.url(for: second)
        run.expect(firstURL != secondURL, "duplicate emails get separate folders")
        store.removeAttachment(first.id, from: a.id)
        run.expect(!exists(firstURL) && !exists(firstURL?.deletingLastPathComponent()), "removed email's folder deleted")
        run.expect(exists(secondURL), "other copy of same email kept")
        run.expect(store.todos.first { $0.id == a.id }?.attachments.isEmpty == true, "attachment removed from todo")
    }

    // updateAttachment replaces by id.
    do {
        let store = makeStore(run.tempDir(), TestClock(start))
        let todo = store.add(text: "a")!
        var link = Attachment(id: UUID(), kind: .file, title: "f", storedPath: nil, bookmark: Data([1]), lastPath: "/x")
        store.addAttachments([link], to: todo.id)
        link.bookmark = Data([2])
        store.updateAttachment(link, in: todo.id)
        run.expect(store.todos.first?.attachments == [link], "updateAttachment replaces")
    }

    // Purge after 30 days; delete; the user's own files are never touched.
    do {
        let root = run.tempDir()
        let clock = TestClock(start)
        let store = makeStore(root, clock)
        let old = store.add(text: "old")!, recent = store.add(text: "recent")!, open = store.add(text: "open")!
        let email = emailAttachment(store)
        store.addAttachments([email], to: old.id)
        store.complete(old.id)
        clock.advance(days: 2)
        store.complete(recent.id)
        clock.advance(days: 29.5)  // old: 31.5 days, recent: 29.5 days
        store.purgeDone()
        run.expect(store.todos.map(\.id).sorted { $0.uuidString < $1.uuidString } ==
                   [recent.id, open.id].sorted { $0.uuidString < $1.uuidString }, "purge keeps recent done and open")
        run.expect(!exists(store.url(for: email)), "purge deletes saved email")

        let userFile = run.tempDir().appendingPathComponent("mine.txt")
        try? Data("keep".utf8).write(to: userFile)
        let link = Attachment(id: UUID(), kind: .file, title: "mine.txt", storedPath: nil, bookmark: nil, lastPath: userFile.path)
        let copy = emailAttachment(store, name: "Other.eml")
        store.addAttachments([link, copy], to: open.id)
        store.delete(open.id)
        run.expect(!store.todos.contains { $0.id == open.id }, "delete removes todo")
        run.expect(!exists(store.url(for: copy)), "delete removes saved files")
        run.expect(exists(userFile), "delete never touches the user's linked file")
    }

    // Stored paths that escape the root are never deleted.
    do {
        let root = run.tempDir()
        let store = makeStore(root, TestClock(start))
        let outside = run.tempDir().appendingPathComponent("x.eml")
        try? Data("x".utf8).write(to: outside)
        let todo = store.add(text: "a")!
        let sneaky = Attachment(id: UUID(), kind: .savedCopy, title: "x",
                                storedPath: "../\(outside.deletingLastPathComponent().lastPathComponent)/x.eml",
                                bookmark: nil, lastPath: nil)
        store.addAttachments([sneaky], to: todo.id)
        store.removeAttachment(sneaky.id, from: todo.id)
        run.expect(exists(outside), "never deletes outside the data folder")
    }
}
