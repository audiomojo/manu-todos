import Foundation

/// All to-dos, open and done, saved to `<root>/todos.json` on every change.
/// Emails and saved copies live in `<root>/emails/<uuid>/` and `<root>/copies/<uuid>/`.
@MainActor
final class TodoStore {
    private(set) var todos: [Todo] = []
    /// Repeating series, saved to `<root>/series.json`.
    private(set) var series: [Series] = []
    var onChange: (() -> Void)?

    let root: URL
    private let now: () -> Date
    private let calendar: Calendar
    private var file: URL { root.appendingPathComponent("todos.json") }
    private var seriesFile: URL { root.appendingPathComponent("series.json") }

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
    /// Puts a to-do off by `days`: counted from today if it's overdue, from its due date otherwise.
    func sleep(_ id: UUID, days: Int) {
        let today = today
        update(id) { [calendar] in $0.due = max($0.due, today).adding(days: days, calendar: calendar) }
    }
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

    // MARK: Repeating

    /// The series a to-do belongs to, by its own link or the series' list (an older build may drop the former).
    func series(for todoID: UUID) -> Series? {
        let seriesID = todos.first { $0.id == todoID }?.seriesID
        return series.first { $0.id == seriesID || $0.todoIDs.contains(todoID) }
    }

    /// Makes a to-do the first of a new series. Its due date stays as it is; the pattern applies from the next one.
    @discardableResult
    func startSeries(from todoID: UUID, rule: RepeatRule, leadDays: Int, end: SeriesEnd) -> Series? {
        guard let todo = todos.first(where: { $0.id == todoID }) else { return nil }
        if let existing = series(for: todoID) { stopSeries(existing.id) }
        var rule = rule
        rule.anchor = todo.due
        let new = Series(id: UUID(), text: todo.text, rule: rule, leadDays: max(0, leadDays), end: end,
                         lastCreatedDue: todo.due, createdCount: 1, todoIDs: [todoID])
        series.append(new)
        update(todoID) { $0.seriesID = new.id }
        makeDueRecurrences()
        return series.first { $0.id == new.id }
    }

    /// Changes a series. A new pattern counts from the latest to-do; "after N times" keeps counting.
    /// To-dos already in the list aren't changed.
    func updateSeries(_ id: UUID, text: String, rule: RepeatRule, leadDays: Int, end: SeriesEnd) {
        guard let index = series.firstIndex(where: { $0.id == id }) else { return }
        var rule = rule
        let old = series[index].rule
        var sameAnchor = rule
        sameAnchor.anchor = old.anchor
        rule.anchor = sameAnchor == old ? old.anchor : series[index].lastCreatedDue
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { series[index].text = trimmed }
        series[index].rule = rule
        series[index].leadDays = max(0, leadDays)
        series[index].end = end
        changed()
        makeDueRecurrences()
    }

    /// Ends a series. Its to-dos stay, as ordinary ones.
    func stopSeries(_ id: UUID) {
        series.removeAll { $0.id == id }
        for index in todos.indices where todos[index].seriesID == id { todos[index].seriesID = nil }
        changed()
    }

    /// Adds each series' next to-do once its show date (due date minus lead days) has arrived.
    /// One upcoming to-do per series at a time; missed ones stay. After the app was away past due dates,
    /// only the newest one due to show is made, not one per missed date.
    func makeDueRecurrences() {
        let today = self.today
        var didChange = false
        var finished: [UUID] = []
        for index in series.indices {
            var item = series[index]
            // Usually one step. After the app was away, the step that catches up to today's to-do is followed
            // by one more, so the upcoming one appears now instead of at midnight on its due date.
            while true {
                // One upcoming at a time, by the schedule.
                guard item.lastCreatedDue <= today else { break }
                guard var next = item.rule.nextOccurrence(after: item.lastCreatedDue, calendar: calendar) else {
                    finished.append(item.id); break
                }
                func shows(_ day: DayDate) -> DayDate { day.adding(days: -item.leadDays, calendar: calendar) }
                // Catch up past dates missed entirely, without making one for each.
                while next < today, let after = item.rule.nextOccurrence(after: next, calendar: calendar),
                      shows(after) <= today, !Self.isPastEnd(after, item) {
                    next = after
                }
                if Self.isPastEnd(next, item) { finished.append(item.id); break }
                guard shows(next) <= today else { break }

                // An open to-do with the same text and date already there (left by an earlier series that was
                // stopped and started again) joins the series instead of getting a twin.
                let todoID: UUID
                if let twin = todos.firstIndex(where: { $0.completedAt == nil && $0.due == next && $0.text == item.text
                                                        && series(for: $0.id) == nil }) {
                    todos[twin].seriesID = item.id
                    todoID = todos[twin].id
                } else {
                    let todo = Todo(id: UUID(), text: item.text, due: next, createdAt: now(), completedAt: nil,
                                    attachments: [], seriesID: item.id)
                    todos.append(todo)
                    todoID = todo.id
                }
                item.lastCreatedDue = next
                item.createdCount += 1
                item.todoIDs.append(todoID)
                series[index] = item
                didChange = true
                if case .after(let count) = item.end, item.createdCount >= count { finished.append(item.id); break }
            }
        }
        for id in finished {
            series.removeAll { $0.id == id }
            for index in todos.indices where todos[index].seriesID == id { todos[index].seriesID = nil }
            didChange = true
        }
        if didChange { changed() }
    }

    private static func isPastEnd(_ day: DayDate, _ series: Series) -> Bool {
        switch series.end {
        case .never: false
        case .on(let last): day > last
        case .after(let count): series.createdCount >= count
        }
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

    /// Where an email or saved copy lives. Only `emails/<uuid>/<name>` or `copies/<uuid>/<name>` inside the data
    /// folder, reached without following links, so a tampered todos.json can't point the app at other files.
    func url(for attachment: Attachment) -> URL? {
        guard let path = attachment.storedPath else { return nil }
        let parts = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 3, ["emails", "copies"].contains(parts[0]), UUID(uuidString: parts[1]) != nil,
              !parts[2].isEmpty, parts[2] != ".", parts[2] != ".." else { return nil }
        let folder = root.appendingPathComponent(parts[0]).appendingPathComponent(parts[1])
        // The <uuid> folder itself must be a real folder, not a link to somewhere else.
        if let values = try? folder.resourceValues(forKeys: [.isSymbolicLinkKey]), values.isSymbolicLink == true { return nil }
        let kindFolder = root.appendingPathComponent(parts[0]).resolvingSymlinksInPath().path + "/"
        guard folder.resolvingSymlinksInPath().path.hasPrefix(kindFolder) else { return nil }
        return folder.appendingPathComponent(parts[2])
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
        // url(for:) only allows a real <uuid> folder directly inside emails/ or copies/.
        guard let folder = url(for: attachment)?.deletingLastPathComponent() else { return }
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
        todos = Self.read([Todo].self, from: file) ?? []
        series = Self.read([Series].self, from: seriesFile) ?? []
    }

    /// Decodes a saved file. An unreadable one is moved aside (never over an older one) rather than overwritten.
    private static func read<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        do {
            return try decoder.decode(type, from: Data(contentsOf: url))
        } catch {
            let folder = url.deletingLastPathComponent(), name = url.lastPathComponent
            var bad = folder.appendingPathComponent("\(name).bad")
            var number = 2
            while FileManager.default.fileExists(atPath: bad.path) {
                bad = folder.appendingPathComponent("\(name).bad-\(number)")
                number += 1
            }
            try? FileManager.default.moveItem(at: url, to: bad)
            NSLog("To Do List: couldn't read \(name) (\(error)); moved it to \(bad.lastPathComponent)")
            return nil
        }
    }

    private func save() {
        do {
            try Self.encoder.encode(todos).write(to: file, options: .atomic)
            try Self.encoder.encode(series).write(to: seriesFile, options: .atomic)
        } catch {
            NSLog("To Do List: couldn't save: \(error)")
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
