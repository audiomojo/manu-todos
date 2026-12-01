import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let store = TodoStore()
    private var windowController: TodoWindowController!

    func applicationDidFinishLaunching(_ notification: Notification) {
        windowController = TodoWindowController(store: store)
        store.onChange = { [weak self] in
            guard let self else { return }
            self.windowController.refresh(today: self.store.today)
        }
        windowController.show()
    }
}
