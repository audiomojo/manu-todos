import AppKit

/// How many days the tile's sleep button pushes a to-do later, chosen in the app menu's Sleep For ▸.
@MainActor
final class SleepSetting: NSObject {
    static let choices = [1, 2, 3, 5, 7]
    static let defaultDays = 2
    private static let key = "sleepDays"

    var onChange: (() -> Void)?
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var days: Int {
        get {
            let stored = defaults.integer(forKey: Self.key)
            return Self.choices.contains(stored) ? stored : Self.defaultDays
        }
        set { defaults.set(newValue, forKey: Self.key) }
    }

    /// "1 Day", "2 Days" … with the current choice checked.
    func menu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        for choice in Self.choices {
            let item = menu.addItem(withTitle: choice == 1 ? "1 Day" : "\(choice) Days",
                                    action: #selector(choose(_:)), keyEquivalent: "")
            item.target = self
            item.tag = choice
            item.state = choice == days ? .on : .off
        }
        return menu
    }

    @objc private func choose(_ sender: NSMenuItem) {
        days = sender.tag
        onChange?()
    }
}

func sleepTooltip(days: Int) -> String {
    days == 1 ? "Sleep 1 day" : "Sleep \(days) days"
}
