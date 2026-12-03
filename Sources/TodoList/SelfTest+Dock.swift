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
