import Foundation

/// A calendar day with no time or time zone, so a due date never shifts when the clock or zone changes.
struct DayDate: Codable, Hashable, Comparable {
    let year: Int
    let month: Int
    let day: Int

    init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    init(date: Date, calendar: Calendar) {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: parts.year!, month: parts.month!, day: parts.day!)
    }

    static func today(calendar: Calendar = .current, now: Date = Date()) -> DayDate {
        DayDate(date: now, calendar: calendar)
    }

    /// Start of this day in `calendar`'s time zone.
    func date(in calendar: Calendar) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    func adding(days: Int, calendar: Calendar) -> DayDate {
        DayDate(date: calendar.date(byAdding: .day, value: days, to: date(in: calendar))!, calendar: calendar)
    }

    static func < (a: DayDate, b: DayDate) -> Bool {
        (a.year, a.month, a.day) < (b.year, b.month, b.day)
    }

    // MARK: Codable as "yyyy-MM-dd"

    init(from decoder: Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Bad date \(text)"))
        }
        self.init(year: parts[0], month: parts[1], day: parts[2])
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(String(format: "%04d-%02d-%02d", year, month, day))
    }

    // MARK: Urgency

    /// Drives the tile's border: green, yellow or red.
    enum Urgency { case later, today, overdue }

    static func urgency(due: DayDate, today: DayDate) -> Urgency {
        due > today ? .later : due == today ? .today : .overdue
    }
}

/// "Today", "Tomorrow", a weekday for the rest of the coming week, otherwise "Nov 28" (with the year if it differs).
func dueLabel(_ due: DayDate, today: DayDate, calendar: Calendar, locale: Locale = .current) -> String {
    let days = calendar.dateComponents([.day], from: today.date(in: calendar), to: due.date(in: calendar)).day ?? 0
    if days == 0 { return "Today" }
    if days == 1 { return "Tomorrow" }
    let formatter = DateFormatter()
    formatter.calendar = calendar
    formatter.timeZone = calendar.timeZone
    formatter.locale = locale
    if (2...6).contains(days) {
        formatter.setLocalizedDateFormatFromTemplate("EEE")
    } else {
        formatter.setLocalizedDateFormatFromTemplate(due.year == today.year ? "MMMd" : "yMMMd")
    }
    return formatter.string(from: due.date(in: calendar))
}

/// The next local midnight after `now`; used to recolor tiles when the day changes.
func nextMidnight(after now: Date, calendar: Calendar) -> Date {
    calendar.startOfDay(for: calendar.date(byAdding: .day, value: 1, to: now)!)
}
