import Foundation

/// When a repeating series stops.
enum SeriesEnd: Codable, Equatable {
    case never
    case on(DayDate)
    case after(Int)
}

/// A repeating to-do: the pattern, its text, how early each one appears, and what it has made so far.
struct Series: Codable, Identifiable, Equatable {
    let id: UUID
    var text: String
    var rule: RepeatRule
    /// Each to-do appears this many days before it's due.
    var leadDays: Int
    var end: SeriesEnd
    /// Due date of the newest to-do this series made (or started from).
    var lastCreatedDue: DayDate
    var createdCount: Int
    /// The to-dos it made or started from, so links survive an older build dropping `Todo.seriesID`.
    var todoIDs: [UUID]
}
