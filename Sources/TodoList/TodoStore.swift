import Foundation

/// All to-dos, open and done, saved to `<root>/todos.json` on every change.
/// Emails and saved copies live in `<root>/emails/<uuid>/` and `<root>/copies/<uuid>/`.
@MainActor
final class TodoStore {
    private(set) var todos: [Todo] = []
    var onChange: (() -> Void)?

    let root: URL
    private let now: () -> Date
    private let calendar: Calendar
    private var file: URL { root.appendingPathComponent("todos.json") }

    /// The real data folder: ~/Library/Application Support/TodoList.
    nonisolated static var defaultRoot: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("TodoList")
    }

    init(root: URL = TodoStore.defaultRoot, now: @escaping () -> Date = Date.init, calendar: Calendar = .autoupdatingCurrent) {
        self.root = root
        self.now = now
        self.calendar = calendar
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        load()
    }

    // MARK: Views

    var today: DayDate { DayDate.today(calendar: calendar, now: now()) }

    /// Not done, soonest due first; ties in the order they were made.
    var open: [Todo] {
        todos.filter { $0.completedAt == nil }
            .sorted { ($0.due, $0.createdAt) < ($1.due, $1.createdAt) }
    }

    /// Done, most recently checked off first.
    var done: [Todo] {
        todos.filter { $0.completedAt != nil }.sorted { $0.completedAt! > $1.completedAt! }
    }

    var dueOrOverdueCount: Int { open.filter { $0.due <= today }.count }
    var hasOverdue: Bool { open.contains { $0.due < today } }

    // MARK: Changes

    @discardableResult
    func add(text: String, due: DayDate? = nil) -> Todo? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let todo = Todo(id: UUID(), text: text, due: due ?? today, createdAt: now(), completedAt: nil, attachments: [])
        todos.append(todo)
        changed()
        return todo
    }

    func setText(_ id: UUID, _ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        update(id) { $0.text = text }
    }

    func setDue(_ id: UUID, _ due: DayDate) { update(id) { $0.due = due } }
    /// Pushes the due date `days` later, counted from the current due date (not today).
    func sleep(_ id: UUID, days: Int) { update(id) { [calendar] in $0.due = $0.due.adding(days: days, calendar: calendar) } }
    func complete(_ id: UUID) { update(id) { $0.completedAt = now() } }
    func uncomplete(_ id: UUID) { update(id) { $0.completedAt = nil } }

    func addAttachments(_ items: [Attachment], to id: UUID) {
        guard !items.isEmpty else { return }
        update(id) { $0.attachments += items }
    }

    func updateAttachment(_ attachment: Attachment, in id: UUID) {
        update(id) { todo in
            if let index = todo.attachments.firstIndex(where: { $0.id == attachment.id }) {
                todo.attachments[index] = attachment
            }
        }
    }

    func removeAttachment(_ attachmentID: UUID, from id: UUID) {
        guard let attachment = todos.first(where: { $0.id == id })?.attachments.first(where: { $0.id == attachmentID }) else { return }
        deleteStoredFolder(of: attachment)
        update(id) { $0.attachments.removeAll { $0.id == attachmentID } }
    }

    func delete(_ id: UUID) {
        guard let todo = todos.first(where: { $0.id == id }) else { return }
        todo.attachments.forEach(deleteStoredFolder)
        todos.removeAll { $0.id == id }
        changed()
    }

    /// Removes done to-dos checked off more than `olderThanDays` ago, with their saved emails and copies.
    func purgeDone(olderThanDays days: Int = 30) {
        let cutoff = now().addingTimeInterval(-Double(days) * 86_400)
        let old = todos.filter { ($0.completedAt ?? .distantFuture) < cutoff }
        guard !old.isEmpty else { return }
        old.flatMap(\.attachments).forEach(deleteStoredFolder)
        todos.removeAll { ($0.completedAt ?? .distantFuture) < cutoff }
        changed()
    }

    // MARK: Files

    /// Deletes staging folders and saved emails/copies no to-do refers to (left by a quit mid-drop, say).
    func sweepOrphans() {
        let manager = FileManager.default
        try? manager.removeItem(at: root.appendingPathComponent("incoming"))
        let used = Set(todos.flatMap(\.attachments).compactMap { $0.storedPath?.split(separator: "/").dropLast().joined(separator: "/") })
        for kind in ["emails", "copies"] {
            let folder = root.appendingPathComponent(kind)
            for name in (try? manager.contentsOfDirectory(atPath: folder.path)) ?? [] where !used.contains("\(kind)/\(name)") {
                try? manager.removeItem(at: folder.appendingPathComponent(name))
            }
        }
    }

    func url(for attachment: Attachment) -> URL? {
        attachment.storedPath.map { root.appendingPathComponent($0) }
    }

    /// Makes an empty `emails/<uuid>/` or `copies/<uuid>/` folder for an incoming file.
    func newStorageFolder(_ kind: Attachment.Kind) -> URL {
        let folder = root.appendingPathComponent(kind == .email ? "emails" : "copies")
            .appendingPathComponent(UUID().uuidString)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// Deletes the `<uuid>` folder holding an email or saved copy. Never anything outside `emails/` or `copies/`.
    private func deleteStoredFolder(of attachment: Attachment) {
        guard let folder = url(for: attachment)?.deletingLastPathComponent().standardizedFileURL else { return }
        let allowed = ["emails", "copies"].map { root.appendingPathComponent($0).standardizedFileURL.path + "/" }
        guard allowed.contains(where: { folder.path.hasPrefix($0) }) else { return }
        try? FileManager.default.removeItem(at: folder)
    }

    // MARK: Saving

    private func update(_ id: UUID, _ change: (inout Todo) -> Void) {
        guard let index = todos.firstIndex(where: { $0.id == id }) else { return }
        change(&todos[index])
        changed()
    }

    private func changed() {
        save()
        onChange?()
    }

    private func load() {
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        do {
            todos = try Self.decoder.decode([Todo].self, from: Data(contentsOf: file))
        } catch {
            // Keep the unreadable file instead of overwriting it on the next save, and never replace an older one.
            var bad = root.appendingPathComponent("todos.json.bad")
            var number = 2
            while FileManager.default.fileExists(atPath: bad.path) {
                bad = root.appendingPathComponent("todos.json.bad-\(number)")
                number += 1
            }
            try? FileManager.default.moveItem(at: file, to: bad)
            NSLog("To Do List: couldn't read todos.json (\(error)); moved it to \(bad.lastPathComponent)")
        }
    }

    private func save() {
        do {
            try Self.encoder.encode(todos).write(to: file, options: .atomic)
        } catch {
            NSLog("To Do List: couldn't save todos.json: \(error)")
        }
    }

    /// ISO 8601 with milliseconds, so to-dos made in the same second keep their order after a restart.
    nonisolated(unsafe) private static let isoFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(isoFormatter.string(from: date))
        }
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            guard let date = isoFormatter.date(from: text) else {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Bad date \(text)"))
            }
            return date
        }
        return decoder
    }()
}
