import AppKit

private func day(_ y: Int, _ m: Int, _ d: Int) -> DayDate { DayDate(year: y, month: m, day: d) }

private var laCalendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
    calendar.locale = Locale(identifier: "en_US")
    return calendar
}

/// Outlook-style patterns: the next date after a given one.
func testRepeatRule(_ run: SelfTestRun) {
    let cal = laCalendar
    func rule(_ frequency: RepeatRule.Frequency, every interval: Int = 1, weekdays: Set<Int> = [],
              _ mode: RepeatRule.DayMode = .day(1), month: Int = 1, anchor: DayDate) -> RepeatRule {
        RepeatRule(frequency: frequency, interval: interval, weekdays: weekdays, dayMode: mode, month: month, anchor: anchor)
    }
    func expectSequence(_ r: RepeatRule, _ expected: [DayDate], _ name: String) {
        var got: [DayDate] = []
        var last = r.anchor
        for _ in expected {
            guard let next = r.nextOccurrence(after: last, calendar: cal) else { break }
            got.append(next)
            last = next
        }
        run.expect(got == expected, "\(name): expected \(expected), got \(got)")
    }

    expectSequence(rule(.daily, anchor: day(2026, 12, 7)), [day(2026, 12, 8), day(2026, 12, 9)], "daily")
    expectSequence(rule(.daily, every: 3, anchor: day(2026, 12, 7)), [day(2026, 12, 10), day(2026, 12, 13)], "every 3 days")
    expectSequence(rule(.weekly, weekdays: [2], anchor: day(2026, 12, 7)), [day(2026, 12, 14), day(2026, 12, 21)], "weekly Monday")
    expectSequence(rule(.weekly, weekdays: [2, 4], anchor: day(2026, 12, 7)), [day(2026, 12, 9), day(2026, 12, 14)], "Mon+Wed")
    expectSequence(rule(.weekly, every: 3, weekdays: [4], anchor: day(2026, 12, 9)),
                   [day(2026, 12, 30), day(2027, 1, 20)], "every 3 weeks on Wednesday across the year end")
    expectSequence(rule(.monthly, .day(31), anchor: day(2027, 1, 31)), [day(2027, 2, 28), day(2027, 3, 31)],
                   "day 31 falls back to the month's last day")
    expectSequence(rule(.monthly, .weekday(.first, 4), anchor: day(2026, 12, 2)), [day(2027, 1, 6), day(2027, 2, 3)],
                   "first Wednesday")
    expectSequence(rule(.monthly, .weekday(.last, 6), anchor: day(2026, 12, 25)), [day(2027, 1, 29)], "last Friday")
    expectSequence(rule(.monthly, every: 2, .day(15), anchor: day(2026, 11, 15)), [day(2027, 1, 15), day(2027, 3, 15)],
                   "every 2 months on the 15th")
    expectSequence(rule(.yearly, .day(15), month: 3, anchor: day(2026, 3, 15)), [day(2027, 3, 15)], "yearly Mar 15")
    expectSequence(rule(.yearly, .weekday(.first, 2), month: 9, anchor: day(2026, 9, 7)), [day(2027, 9, 6)],
                   "first Monday of September")

    let start = RepeatRule.starting(on: day(2026, 12, 9), calendar: cal)
    run.expect(start.frequency == .weekly && start.interval == 1 && start.weekdays == [4] && start.anchor == day(2026, 12, 9),
               "a new series defaults to weekly on the to-do's weekday, got \(start)")
    let summary = rule(.weekly, every: 3, weekdays: [4], anchor: day(2026, 12, 9)).summary(calendar: cal)
    run.expect(summary == "Repeats every 3 weeks on Wednesday", "summary, got \(summary)")
    let firstWed = rule(.monthly, .weekday(.first, 4), anchor: day(2026, 12, 2)).summary(calendar: cal)
    run.expect(firstWed == "Repeats monthly on the first Wednesday", "monthly summary, got \(firstWed)")
    let daily = rule(.daily, anchor: day(2026, 12, 7)).summary(calendar: cal)
    run.expect(daily == "Repeats daily", "daily summary, got \(daily)")
}
