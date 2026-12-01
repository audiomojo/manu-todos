import Foundation

/// Text for the menu bar icon and its Done menu.
enum StatusMenu {
    /// The number of to-dos due today or overdue; nothing when there are none.
    static func statusTitle(count: Int) -> String { count == 0 ? "" : "\(count)" }

    /// "Book flights — Fri"; long descriptions are shortened so the menu stays narrow.
    static func doneItemTitle(_ todo: Todo, today: DayDate, calendar: Calendar) -> String {
        let limit = 50
        var text = todo.text.replacingOccurrences(of: "\n", with: " ")
        if text.count > limit {
            text = String(text.prefix(limit)).trimmingCharacters(in: .whitespaces) + "…"
        }
        return "\(text) — \(dueLabel(todo.due, today: today, calendar: calendar))"
    }
}
