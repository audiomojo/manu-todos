import Foundation

func testStatusMenu(_ run: SelfTestRun) {
    var la = Calendar(identifier: .gregorian)
    la.timeZone = TimeZone(identifier: "America/Los_Angeles")!
    run.expect(StatusMenu.statusTitle(count: 0) == "", "no number when nothing is due")
    run.expect(StatusMenu.statusTitle(count: 3) == "3", "count shown")
    let todo = Todo(id: UUID(), text: "Book flights", due: DayDate(year: 2026, month: 12, day: 4), createdAt: Date(),
                    completedAt: Date(), attachments: [])
    let title = StatusMenu.doneItemTitle(todo, today: DayDate(year: 2026, month: 12, day: 1), calendar: la)
    run.expect(title == "Book flights — Fri", "done item title, got \(title)")
    let long = Todo(id: UUID(), text: String(repeating: "word ", count: 30), due: DayDate(year: 2026, month: 12, day: 1),
                    createdAt: Date(), completedAt: Date(), attachments: [])
    let longTitle = StatusMenu.doneItemTitle(long, today: DayDate(year: 2026, month: 12, day: 1), calendar: la)
    run.expect(longTitle.count <= 70 && longTitle.hasSuffix("… — Today"), "long titles are shortened, got \(longTitle)")
}
