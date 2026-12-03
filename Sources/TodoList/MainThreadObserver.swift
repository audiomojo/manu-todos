import Foundation

/// Observes `names` and runs `handler` on the main thread, whichever thread posts the notification.
/// (macOS posts NSCalendarDayChanged at midnight on a background queue.)
@MainActor
func observeOnMainThread(_ names: [Notification.Name], center: NotificationCenter = .default,
                         handler: @escaping @MainActor () -> Void) -> [NSObjectProtocol] {
    names.map { name in
        center.addObserver(forName: name, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { handler() }
        }
    }
}
