import Foundation

/// An Outlook-style repeat pattern: daily, weekly on chosen days, monthly or yearly on a day or "the first Wednesday".
/// "Every N" counts from `anchor`, the first to-do's due date.
struct RepeatRule: Codable, Equatable {
    enum Frequency: String, Codable, CaseIterable { case daily, weekly, monthly, yearly }
    enum Ordinal: Int, Codable, CaseIterable { case first = 1, second, third, fourth, last = -1 }
    /// For monthly and yearly: a day of the month, or e.g. the first Wednesday (weekday 1 = Sunday … 7 = Saturday).
    enum DayMode: Codable, Equatable { case day(Int); case weekday(Ordinal, Int) }

    var frequency: Frequency
    var interval: Int
    /// For weekly: 1 = Sunday … 7 = Saturday.
    var weekdays: Set<Int>
    var dayMode: DayMode
    /// For yearly: 1…12.
    var month: Int
    var anchor: DayDate
    /// For daily: the days of the week it lands on (1 = Sunday … 7 = Saturday); nil means every day.
    var dailyDays: Set<Int>? = nil

    /// What the Repeat panel starts with for a to-do due on `due`: weekly, on that weekday.
    static func starting(on due: DayDate, calendar: Calendar) -> RepeatRule {
        let date = due.date(in: calendar)
        return RepeatRule(frequency: .weekly, interval: 1, weekdays: [calendar.component(.weekday, from: date)],
                          dayMode: .day(due.day), month: due.month, anchor: due)
    }

    /// The first date after `after` that fits the pattern, or nil if none within a long search.
    func nextOccurrence(after: DayDate, calendar: Calendar) -> DayDate? {
        let step = max(1, interval)
        let limit = 366 * (step + 1)
        var candidate = after
        for _ in 0..<limit {
            candidate = candidate.adding(days: 1, calendar: calendar)
            if matches(candidate, calendar: calendar) { return candidate }
        }
        return nil
    }

    private func matches(_ day: DayDate, calendar: Calendar) -> Bool {
        let step = max(1, interval)
        let date = day.date(in: calendar)
        switch frequency {
        case .daily:
            if let days = dailyDays, !days.isEmpty, !days.contains(calendar.component(.weekday, from: date)) { return false }
            return Self.days(from: anchor, to: day, calendar: calendar) % step == 0
        case .weekly:
            let days = weekdays.isEmpty ? [calendar.component(.weekday, from: anchor.date(in: calendar))] : weekdays
            guard days.contains(calendar.component(.weekday, from: date)) else { return false }
            let weeks = Self.days(from: Self.weekStart(anchor, calendar), to: Self.weekStart(day, calendar), calendar: calendar) / 7
            return weeks % step == 0
        case .monthly:
            let months = (day.year - anchor.year) * 12 + (day.month - anchor.month)
            return months % step == 0 && dayMatches(day, calendar: calendar)
        case .yearly:
            return day.month == month && (day.year - anchor.year) % step == 0 && dayMatches(day, calendar: calendar)
        }
    }

    private func dayMatches(_ day: DayDate, calendar: Calendar) -> Bool {
        let length = Self.daysInMonth(day, calendar)
        switch dayMode {
        case .day(let wanted):
            return day.day == min(max(wanted, 1), length)
        case .weekday(let ordinal, let weekday):
            guard calendar.component(.weekday, from: day.date(in: calendar)) == weekday else { return false }
            return ordinal == .last ? day.day + 7 > length : (day.day - 1) / 7 + 1 == ordinal.rawValue
        }
    }

    /// Whole days between two dates, counted on the dates alone. Counting between local midnights goes wrong
    /// where daylight saving starts at midnight (the day then starts at 01:00, e.g. America/Santiago).
    private static func days(from a: DayDate, to b: DayDate, calendar: Calendar) -> Int {
        serial(b) - serial(a)
    }

    private static func serial(_ day: DayDate) -> Int {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let date = utc.date(from: DateComponents(year: day.year, month: day.month, day: day.day))!
        return Int((date.timeIntervalSince1970 / 86_400).rounded())
    }

    /// The first day of `day`'s week, by the calendar's first weekday.
    private static func weekStart(_ day: DayDate, _ calendar: Calendar) -> DayDate {
        let weekday = calendar.component(.weekday, from: day.date(in: calendar))
        return day.adding(days: -((weekday - calendar.firstWeekday + 7) % 7), calendar: calendar)
    }

    private static func daysInMonth(_ day: DayDate, _ calendar: Calendar) -> Int {
        calendar.range(of: .day, in: .month, for: day.date(in: calendar))?.count ?? 31
    }

    // MARK: Describing

    /// "Repeats every 3 weeks on Wednesday", for the tile's tooltip.
    func summary(calendar: Calendar) -> String {
        let step = max(1, interval)
        let weekdayNames = calendar.weekdaySymbols
        func every(_ one: String, _ unit: String) -> String { step == 1 ? one : "every \(step) \(unit)" }
        switch frequency {
        case .daily:
            let base = "Repeats " + every("daily", "days")
            guard let days = dailyDays, !days.isEmpty, days.count < 7 else { return base }
            if days == [2, 3, 4, 5, 6] { return base + " on weekdays" }
            if days == [1, 7] { return base + " on weekends" }
            let firstWeekday = calendar.firstWeekday
            let ordered = days.sorted { ($0 - firstWeekday + 7) % 7 < ($1 - firstWeekday + 7) % 7 }
            return base + " on " + Self.list(ordered.map { weekdayNames[$0 - 1] })
        case .weekly:
            let firstWeekday = calendar.firstWeekday
            let ordered = weekdays.sorted { ($0 - firstWeekday + 7) % 7 < ($1 - firstWeekday + 7) % 7 }
            return "Repeats " + every("weekly", "weeks") + " on " + Self.list(ordered.map { weekdayNames[$0 - 1] })
        case .monthly:
            return "Repeats " + every("monthly", "months") + " on " + dayText(weekdayNames)
        case .yearly:
            let monthName = calendar.monthSymbols[month - 1]
            switch dayMode {
            case .day(let d): return "Repeats " + every("yearly", "years") + " on \(monthName) \(d)"
            case .weekday: return "Repeats " + every("yearly", "years") + " on " + dayText(weekdayNames) + " of \(monthName)"
            }
        }
    }

    private func dayText(_ weekdayNames: [String]) -> String {
        switch dayMode {
        case .day(let d): return "day \(d)"
        case .weekday(let ordinal, let weekday): return "the \(ordinal.name) \(weekdayNames[weekday - 1])"
        }
    }

    private static func list(_ items: [String]) -> String {
        guard items.count > 1 else { return items.first ?? "" }
        return items.dropLast().joined(separator: ", ") + " and " + items.last!
    }
}

extension RepeatRule.Ordinal {
    var name: String {
        switch self {
        case .first: "first"
        case .second: "second"
        case .third: "third"
        case .fourth: "fourth"
        case .last: "last"
        }
    }
}
