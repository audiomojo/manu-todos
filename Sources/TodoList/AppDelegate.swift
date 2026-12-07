import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let store = TodoStore()
    private var statusItem: NSStatusItem!
    private var windowController: TodoWindowController!
    private var midnightTimer: Timer?
    private var dayObservers: [NSObjectProtocol] = []
    private let sleepSetting = SleepSetting()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = makeMainMenu()
        LoginItem.enableOnFirstLaunch()
        store.sweepOrphans()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "checklist", accessibilityDescription: "To Do List")
            button.imagePosition = .imageLeading
            button.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
            button.target = self
            button.action = #selector(statusItemClicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        windowController = TodoWindowController(store: store)
        // The menu bar can run out of room and macOS hides the icon, so the window offers the same menu.
        windowController.contextMenu = { [unowned self] in self.makeAppMenu() }
        store.onChange = { [weak self] in self?.refresh() }
        sleepSetting.onChange = { [weak self] in self?.refresh() }

        // Recolor when the day changes: at midnight, after sleep, or when the clock or time zone changes.
        let center = NSWorkspace.shared.notificationCenter
        // These can arrive on a background thread (NSCalendarDayChanged does, at midnight), so hop to main.
        dayObservers = observeOnMainThread([NSWorkspace.didWakeNotification], center: center) { [weak self] in
            self?.dayMayHaveChanged()
        } + observeOnMainThread([.NSSystemClockDidChange, .NSSystemTimeZoneDidChange, .NSCalendarDayChanged]) {
            [weak self] in self?.dayMayHaveChanged()
        }
        dayMayHaveChanged()
        windowController.show()
    }

    /// Opening the app again (Finder, Spotlight, Dock) shows the window — the way back when the menu bar is too
    /// full for macOS to show the icon.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        windowController.show()
        return false
    }

    /// Purges old done items, redraws for today, and sets the next midnight wake-up.
    private func dayMayHaveChanged() {
        store.makeDueRecurrences()
        store.purgeDone()
        refresh()
        midnightTimer?.invalidate()
        let fire = nextMidnight(after: Date(), calendar: .current).addingTimeInterval(1)
        let timer = Timer(fire: fire, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.dayMayHaveChanged() }
        }
        RunLoop.main.add(timer, forMode: .common)
        midnightTimer = timer
    }

    private func refresh() {
        updateStatusButton()
        windowController.refresh(today: store.today)
    }

    /// The icon stays a plain template (white on a dark menu bar, black on a light one) unless something is
    /// overdue. Setting contentTintColor at all makes the menu bar draw it black, so red is baked into the image
    /// and title instead.
    private func updateStatusButton() {
        guard let button = statusItem.button else { return }
        let title = StatusMenu.statusTitle(count: store.dueOrOverdueCount)
        let symbol = NSImage(systemSymbolName: "checklist", accessibilityDescription: "To Do List")
        if store.hasOverdue {
            let red = NSImage.SymbolConfiguration(paletteColors: [.systemRed])
            let image = symbol?.withSymbolConfiguration(red)
            image?.isTemplate = false
            button.image = image
            button.attributedTitle = NSAttributedString(string: title, attributes: [
                .foregroundColor: NSColor.systemRed, .font: button.font ?? .systemFont(ofSize: NSFont.systemFontSize)])
        } else {
            button.image = symbol
            button.title = title
        }
    }

    @objc private func statusItemClicked() {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            showStatusMenu()
        } else {
            let button = statusItem.button
            let icon = button.flatMap { b in b.window.map { $0.convertToScreen(b.convert(b.bounds, to: nil)) } }
            windowController.toggle(nearIcon: icon)
        }
    }

    private func showStatusMenu() {
        // Attach the menu only for this click so left-click keeps toggling the window.
        statusItem.menu = makeAppMenu()
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    /// Done ▸, Open at Login, Quit — for the menu bar icon and the window's right-click.
    private func makeAppMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false

        let doneMenu = NSMenu()
        doneMenu.autoenablesItems = false
        let done = store.done
        if done.isEmpty {
            doneMenu.addItem(withTitle: "No done items", action: nil, keyEquivalent: "").isEnabled = false
        }
        for todo in done {
            let item = doneMenu.addItem(withTitle: StatusMenu.doneItemTitle(todo, today: store.today, calendar: .current),
                                        action: #selector(markNotDone(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = todo.id
            item.toolTip = "Mark not done"
        }
        menu.addItem(withTitle: "Done", action: nil, keyEquivalent: "").submenu = doneMenu

        menu.addItem(.separator())
        let login = menu.addItem(withTitle: "Open at Login", action: #selector(toggleOpenAtLogin), keyEquivalent: "")
        login.target = self
        login.state = LoginItem.isEnabled ? .on : .off
        menu.addItem(withTitle: "Sleep For", action: nil, keyEquivalent: "").submenu = sleepSetting.menu()
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit To Do List", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        return menu
    }

    @objc private func markNotDone(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        store.uncomplete(id)
        windowController.show()
    }

    @objc private func toggleOpenAtLogin() {
        LoginItem.setEnabled(!LoginItem.isEnabled)
    }

    /// An accessory app shows no menu bar, but the key equivalents (⌘V, ⌘W, ⌘Q…) still route through it.
    private func makeMainMenu() -> NSMenu {
        let main = NSMenu()

        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit To Do List", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        main.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = appMenu

        let fileMenu = NSMenu(title: "File")
        fileMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        main.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = fileMenu

        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        main.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = editMenu

        return main
    }
}
