import AppKit

// Shared with Alarm Timer: keep this file byte-identical in both repos.

/// Snapping, following and restoring windows (pure geometry).
func testDockGeometry(_ run: SelfTestRun) {
    let screen = NSRect(x: 0, y: 0, width: 1000, height: 800)
    let screens = [screen]
    let other = NSRect(x: 600, y: 500, width: 300, height: 200)
    func window(x: CGFloat, top: CGFloat) -> NSRect { NSRect(x: x, y: top - 150, width: 300, height: 150) }

    var result = WindowDock.snapped(window(x: 605, top: 505), screens: screens, other: other)
    run.expect(result.frame == NSRect(x: 600, y: 350, width: 300, height: 150), "snaps under the other window, left edges aligned, got \(result.frame)")
    run.expect(result.attachment == DockAttachment(side: .below, offset: 0), "attached below, got \(String(describing: result.attachment))")

    result = WindowDock.snapped(window(x: 650, top: 505), screens: screens, other: other)
    run.expect(result.frame.maxY == 500 && result.frame.minX == 650, "snaps under without aligning when far off, got \(result.frame)")
    run.expect(result.attachment == DockAttachment(side: .below, offset: 50), "below with offset 50, got \(String(describing: result.attachment))")

    result = WindowDock.snapped(window(x: 600, top: 480), screens: screens, other: other)
    run.expect(result.attachment == nil, "a 20pt gap doesn't snap, got \(String(describing: result.attachment))")

    let left = NSRect(x: 295, y: 545, width: 300, height: 150)
    result = WindowDock.snapped(left, screens: screens, other: other)
    run.expect(result.frame.maxX == 600 && result.frame.maxY == 700, "snaps left of the other window, tops aligned, got \(result.frame)")
    run.expect(result.attachment == DockAttachment(side: .leftOf, offset: 0), "attached left, got \(String(describing: result.attachment))")

    result = WindowDock.snapped(NSRect(x: 692, y: 300, width: 300, height: 150), screens: screens, other: nil)
    run.expect(result.frame.maxX == 1000 && result.attachment == nil, "snaps to the screen's right edge, got \(result.frame)")
    result = WindowDock.snapped(NSRect(x: 100, y: 8, width: 300, height: 150), screens: screens, other: nil)
    run.expect(result.frame.minY == 0, "snaps to the screen's bottom, got \(result.frame)")

    result = WindowDock.snapped(window(x: 100, top: 505), screens: screens, other: other)
    run.expect(result.attachment == nil, "no attaching when the windows don't overlap along the edge")

    let below = DockAttachment(side: .below, offset: 0)
    let size = NSSize(width: 300, height: 150)
    let grown = NSRect(x: 600, y: 400, width: 300, height: 300)
    let followed = WindowDock.following(below, other: grown, size: size, screens: screens)
    run.expect(followed == NSRect(x: 600, y: 250, width: 300, height: 150), "follows a growing window down, got \(followed)")
    let tall = NSRect(x: 600, y: 100, width: 300, height: 600)
    let clamped = WindowDock.following(below, other: tall, size: size, screens: screens)
    run.expect(clamped.minY == 0 && clamped.height == 150, "stops at the bottom of the screen, got \(clamped)")
    let attached = WindowDock.following(below, other: other, size: size, screens: screens)
    run.expect(WindowDock.following(below, other: other, size: attached.size, screens: screens) == attached,
               "following an unchanged window doesn't move")

    run.expect(WindowDock.fitsOnScreen(NSRect(x: 0, y: 0, width: 300, height: 150), screens: screens), "inside fits")
    run.expect(!WindowDock.fitsOnScreen(NSRect(x: -1, y: 0, width: 300, height: 150), screens: screens), "1pt outside doesn't fit")

    let saved = NSRect(x: 100, y: 100, width: 300, height: 150)
    var restored = WindowDock.restored(saved: saved, size: size, screens: screens, main: screen, other: nil)
    run.expect(restored.frame == saved && restored.attachment == nil, "a saved spot that fits is used, got \(restored.frame)")
    restored = WindowDock.restored(saved: NSRect(x: 701, y: 100, width: 300, height: 150), size: size, screens: screens,
                                   main: screen, other: nil)
    run.expect(restored.frame == NSRect(x: 1000 - 16 - 300, y: 800 - 16 - 150, width: 300, height: 150),
               "partly off-screen goes to the upper right, got \(restored.frame)")
    let corner = NSRect(x: 1000 - 16 - 300, y: 800 - 16 - 200, width: 300, height: 200)
    restored = WindowDock.restored(saved: nil, size: size, screens: screens, main: screen, other: corner)
    run.expect(restored.frame == WindowDock.following(below, other: corner, size: size, screens: screens)
               && restored.attachment == below, "corner taken by the other window: goes below it, got \(restored.frame)")

    let leftOf = DockAttachment(side: .leftOf, offset: -3.5)
    run.expect(DockAttachment(string: leftOf.stringValue) == leftOf, "attachment survives saving, got \(leftOf.stringValue)")
    run.expect(DockAttachment(string: "sideways:x") == nil, "garbage isn't an attachment")
}

/// Two windows in one process stand in for the two apps, talking over a private notification center.
@MainActor
func testDockController(_ run: SelfTestRun) {
    let center = NotificationCenter()
    let screens = { [NSRect(x: 0, y: 0, width: 1000, height: 800)] }
    var suites: [String] = []
    var showing = ["a": true, "b": true]
    func make(_ app: String, peer: String, frame: NSRect) -> (NSWindow, DockController) {
        let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: true)
        window.setFrame(frame, display: false)
        let suite = "DockTest-\(UUID().uuidString)"
        suites.append(suite)
        let dock = DockController(panel: window, app: app, peer: peer, center: center,
                                  defaults: UserDefaults(suiteName: suite)!, screens: screens)
        dock.isShowing = { showing[app] ?? false }
        dock.place = { window.setFrame($0, display: false); dock.announce() }
        dock.start()
        return (window, dock)
    }
    let (b, bDock) = make("b", peer: "a", frame: NSRect(x: 600, y: 500, width: 300, height: 200))
    let (a, aDock) = make("a", peer: "b", frame: NSRect(x: 605, y: 355, width: 300, height: 150))
    bDock.announce()
    aDock.snapNow()
    run.expect(aDock.attachment == DockAttachment(side: .below, offset: 0), "A attaches below B, got \(String(describing: aDock.attachment))")
    run.expect(a.frame == NSRect(x: 600, y: 350, width: 300, height: 150), "A snapped flush under B, got \(a.frame)")

    bDock.place(NSRect(x: 600, y: 400, width: 300, height: 300))
    run.expect(a.frame.maxY == 400 && a.frame.minX == 600, "A follows B as it grows, got \(a.frame)")
    let settled = a.frame
    bDock.announce()
    run.expect(a.frame == settled, "an unchanged B doesn't move A")

    showing["b"] = false
    bDock.place(NSRect(x: 100, y: 400, width: 300, height: 300))
    run.expect(a.frame == settled, "A stays put while B is hidden, got \(a.frame)")
    showing["b"] = true
    bDock.announce()
    run.expect(a.frame.minX == 100 && a.frame.maxY == 400, "A follows again when B shows, got \(a.frame)")

    a.setFrame(NSRect(x: 0, y: 0, width: 300, height: 150), display: false)
    aDock.snapNow()
    run.expect(aDock.attachment == nil, "dragging A away detaches it")

    a.setFrame(NSRect(x: 100, y: 255, width: 300, height: 150), display: false)
    aDock.snapNow()
    run.expect(aDock.attachment != nil, "A attaches again")
    b.setFrame(NSRect(x: 100, y: 160, width: 300, height: 90), display: false)
    bDock.snapNow()
    run.expect(bDock.attachment?.side == .below, "B attaches below A, got \(String(describing: bDock.attachment))")
    run.expect(aDock.attachment == nil, "A's attachment to B is cleared so they can't push each other")

    // A window attached above the other that grows must grow upward, not into the other window.
    b.setFrame(NSRect(x: 100, y: 100, width: 300, height: 100), display: false)
    bDock.detach()
    bDock.announce()
    a.setFrame(NSRect(x: 100, y: 205, width: 300, height: 150), display: false)
    aDock.snapNow()
    run.expect(aDock.attachment?.side == .above, "A attaches above B, got \(String(describing: aDock.attachment))")
    a.setFrame(NSRect(x: 100, y: 100, width: 300, height: 250), display: false)   // A grew downward (top fixed at 350)
    aDock.ownSizeChanged()
    run.expect(a.frame.minY == 200 && a.frame.height == 250, "A grows upward to stay above B, got \(a.frame)")

    let before = a.frame
    center.post(name: DockController.frameNotification, object: nil,
                userInfo: ["app": "zzz", "frame": NSStringFromRect(.zero), "visible": true, "attachedToPeer": true])
    run.expect(a.frame == before && aDock.attachment != nil, "messages from other apps are ignored")

    let restored = DockController(panel: a, app: "a", peer: "b", center: center,
                                  defaults: UserDefaults(suiteName: suites[1])!, screens: screens)
    run.expect(restored.attachment == aDock.attachment, "the attachment is remembered across launches")

    for dock in [aDock, bDock, restored] { dock.stop() }
    for suite in suites { UserDefaults.standard.removePersistentDomain(forName: suite) }
}
