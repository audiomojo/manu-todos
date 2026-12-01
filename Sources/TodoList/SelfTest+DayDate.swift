import Foundation

func testDayDate(_ run: SelfTestRun) {
    var la = Calendar(identifier: .gregorian)
    la.timeZone = TimeZone(identifier: "America/Los_Angeles")!
    var london = Calendar(identifier: .gregorian)
    london.timeZone = TimeZone(identifier: "Europe/London")!
    let us = Locale(identifier: "en_US")
    func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0, _ s: Int = 0, _ cal: Calendar) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min, second: s))!
    }
    let today = DayDate(year: 2026, month: 12, day: 1)

    // JSON: a single "yyyy-MM-dd" string.
    let json = try? JSONEncoder().encode([today])
    run.expect(json.flatMap { String(data: $0, encoding: .utf8) } == "[\"2026-12-01\"]",
               "DayDate encodes as yyyy-MM-dd, got \(json.flatMap { String(data: $0, encoding: .utf8) } ?? "nil")")
    let decoded = json.flatMap { try? JSONDecoder().decode([DayDate].self, from: $0) }
    run.expect(decoded == [today], "DayDate round trip")

    // Urgency.
    run.expect(DayDate.urgency(due: DayDate(year: 2026, month: 12, day: 2), today: today) == .later, "tomorrow is later")
    run.expect(DayDate.urgency(due: today, today: today) == .today, "today is today")
    run.expect(DayDate.urgency(due: DayDate(year: 2026, month: 11, day: 30), today: today) == .overdue, "yesterday is overdue")
    run.expect(DayDate.urgency(due: DayDate(year: 2026, month: 12, day: 1), today: DayDate(year: 2027, month: 1, day: 1)) == .overdue,
               "last year is overdue")

    // Today at the midnight boundary.
    run.expect(DayDate.today(calendar: la, now: at(2026, 12, 1, 23, 59, 59, la)) == today, "23:59:59 is still today")
    run.expect(DayDate.today(calendar: la, now: at(2026, 12, 2, 0, 0, 0, la)) == DayDate(year: 2026, month: 12, day: 2),
               "midnight is the next day")

    // Same instant, different zones.
    var utc = Calendar(identifier: .gregorian)
    utc.timeZone = TimeZone(identifier: "UTC")!
    let instant = at(2026, 12, 2, 7, 30, 0, utc)
    run.expect(DayDate.today(calendar: la, now: instant) == today, "LA day of 07:30 UTC")
    run.expect(DayDate.today(calendar: london, now: instant) == DayDate(year: 2026, month: 12, day: 2), "London day of 07:30 UTC")

    // Conversions.
    run.expect(DayDate(date: at(2026, 12, 1, 15, 0, 0, la), calendar: la) == today, "init(date:)")
    run.expect(today.date(in: la) == at(2026, 12, 1, 0, 0, 0, la), "date(in:) is start of day")
    run.expect(today.adding(days: 31, calendar: la) == DayDate(year: 2027, month: 1, day: 1), "adding across year")

    // Labels.
    func label(_ m: Int, _ d: Int, year: Int = 2026) -> String {
        dueLabel(DayDate(year: year, month: m, day: d), today: today, calendar: la, locale: us)
    }
    for (got, want) in [(label(12, 1), "Today"), (label(12, 2), "Tomorrow"), (label(12, 3), "Thu"), (label(12, 7), "Mon"),
                        (label(12, 8), "Dec 8"), (label(11, 28), "Nov 28"), (label(1, 15, year: 2027), "Jan 15, 2027"),
                        (label(11, 30), "Nov 30")] {
        run.expect(got == want, "dueLabel \(want), got \(got)")
    }

    // Next midnight, including the day DST starts (2027-03-14 in the US).
    run.expect(nextMidnight(after: at(2026, 12, 1, 15, 0, 0, la), calendar: la) == at(2026, 12, 2, 0, 0, 0, la), "next midnight")
    run.expect(nextMidnight(after: at(2027, 3, 13, 15, 0, 0, la), calendar: la) == at(2027, 3, 14, 0, 0, 0, la),
               "next midnight before DST")
    run.expect(nextMidnight(after: at(2027, 3, 14, 1, 0, 0, la), calendar: la) == at(2027, 3, 15, 0, 0, 0, la),
               "next midnight on DST day")
}
