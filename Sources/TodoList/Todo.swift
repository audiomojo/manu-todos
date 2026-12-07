import Foundation

/// Something attached to a to-do: an email to reply to, a linked file, or the app's own copy of a dropped item.
struct Attachment: Codable, Identifiable, Equatable {
    enum Kind: String, Codable { case email, file, savedCopy }

    let id: UUID
    var kind: Kind
    var title: String
    /// For emails and saved copies: the app-owned file, relative to the data folder (e.g. `emails/<uuid>/Foo.eml`).
    var storedPath: String?
    /// For linked files: a bookmark that follows the file when it's moved or renamed.
    var bookmark: Data?
    /// For linked files: where it was last seen.
    var lastPath: String?
}

struct Todo: Codable, Identifiable, Equatable {
    let id: UUID
    var text: String
    var due: DayDate
    let createdAt: Date
    var completedAt: Date?
    var attachments: [Attachment]
    /// The repeating series this to-do belongs to, if any.
    var seriesID: UUID? = nil
}
