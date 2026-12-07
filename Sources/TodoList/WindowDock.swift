import AppKit

// Shared by To Do List and Alarm Timer: keep this file byte-identical in both repos.
// Windows snap to screen edges and to each other when a drag ends; an attached window follows the other.

/// Where a window sits against the other app's window: "below" means its top edge touches the other's bottom.
struct DockAttachment: Equatable {
    enum Side: String { case below, above, leftOf, rightOf }
    var side: Side
    /// below/above: left edge minus the other's left edge. leftOf/rightOf: top edge minus the other's top edge.
    var offset: CGFloat

    var stringValue: String { "\(side.rawValue):\(Double(offset))" }

    init(side: Side, offset: CGFloat) {
        self.side = side
        self.offset = offset
    }

    init?(string: String) {
        let parts = string.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2, let side = Side(rawValue: parts[0]), let offset = Double(parts[1]),
              offset.isFinite, abs(offset) < 100_000 else { return nil }
        self.init(side: side, offset: CGFloat(offset))
    }
}

enum WindowDock {
    static let threshold: CGFloat = 12
    static let margin: CGFloat = 16

    /// Where a window dropped at `frame` ends up: flush against the other window if an edge is close
    /// (returning the attachment), and flush against any close screen edge. `screens` are visible frames.
    static func snapped(_ frame: NSRect, screens: [NSRect], other: NSRect?) -> (frame: NSRect, attachment: DockAttachment?) {
        var f = frame
        var attachment: DockAttachment?
        if let o = other {
            let overlapX = min(f.maxX, o.maxX) - max(f.minX, o.minX)
            let overlapY = min(f.maxY, o.maxY) - max(f.minY, o.minY)
            let candidates: [(DockAttachment.Side, CGFloat, Bool)] = [
                (.below, abs(f.maxY - o.minY), overlapX > 0),
                (.above, abs(f.minY - o.maxY), overlapX > 0),
                (.leftOf, abs(f.maxX - o.minX), overlapY > 0),
                (.rightOf, abs(f.minX - o.maxX), overlapY > 0),
            ]
            if let best = candidates.filter({ $0.2 && $0.1 <= threshold }).min(by: { $0.1 < $1.1 }) {
                switch best.0 {
                case .below, .above:
                    f.origin.y = best.0 == .below ? o.minY - f.height : o.maxY
                    if abs(f.minX - o.minX) <= threshold { f.origin.x = o.minX }
                    else if abs(f.maxX - o.maxX) <= threshold { f.origin.x = o.maxX - f.width }
                    attachment = DockAttachment(side: best.0, offset: f.minX - o.minX)
                case .leftOf, .rightOf:
                    f.origin.x = best.0 == .leftOf ? o.minX - f.width : o.maxX
                    if abs(f.maxY - o.maxY) <= threshold { f.origin.y = o.maxY - f.height }
                    else if abs(f.minY - o.minY) <= threshold { f.origin.y = o.minY }
                    attachment = DockAttachment(side: best.0, offset: f.maxY - o.maxY)
                }
                // No attaching to a spot that isn't fully on a screen (e.g. under a window at the bottom).
                if !fitsOnScreen(f, screens: screens) {
                    f = frame
                    attachment = nil
                }
            }
        }
        guard let v = screen(for: f, in: screens) else { return (f, attachment) }
        // Screen edges, but never along the axis that holds the attachment.
        let lockX = attachment?.side == .leftOf || attachment?.side == .rightOf
        let lockY = attachment?.side == .below || attachment?.side == .above
        if !lockX {
            if abs(f.minX - v.minX) <= threshold { f.origin.x = v.minX }
            else if abs(f.maxX - v.maxX) <= threshold { f.origin.x = v.maxX - f.width }
        }
        if !lockY {
            if abs(f.minY - v.minY) <= threshold { f.origin.y = v.minY }
            else if abs(f.maxY - v.maxY) <= threshold { f.origin.y = v.maxY - f.height }
        }
        f = clamped(f, screens: screens)
        if let o = other, let a = attachment {
            attachment = DockAttachment(side: a.side, offset: lockY ? f.minX - o.minX : f.maxY - o.maxY)
        }
        return (f, attachment)
    }

    /// Where an attached window of `size` goes when the other window is at `other`, kept fully on screen.
    static func following(_ a: DockAttachment, other o: NSRect, size: NSSize, screens: [NSRect]) -> NSRect {
        var f = NSRect(origin: .zero, size: size)
        switch a.side {
        case .below: f.origin = NSPoint(x: o.minX + a.offset, y: o.minY - size.height)
        case .above: f.origin = NSPoint(x: o.minX + a.offset, y: o.maxY)
        case .leftOf: f.origin = NSPoint(x: o.minX - size.width, y: o.maxY + a.offset - size.height)
        case .rightOf: f.origin = NSPoint(x: o.maxX, y: o.maxY + a.offset - size.height)
        }
        return clamped(f, screens: screens)
    }

    /// The whole window is inside one screen's visible area.
    static func fitsOnScreen(_ frame: NSRect, screens: [NSRect]) -> Bool {
        frame.width > 0 && frame.height > 0 && screens.contains { $0.contains(frame) }
    }

    /// Launch position: the saved top-left (with the current size) if that fits on a screen; otherwise the upper
    /// right of the main screen, or just below the other window if it's already there.
    static func restored(saved: NSRect?, size: NSSize, screens: [NSRect], main: NSRect,
                         other: NSRect?) -> (frame: NSRect, attachment: DockAttachment?) {
        if let saved {
            let frame = NSRect(x: saved.minX, y: saved.maxY - size.height, width: size.width, height: size.height)
            if fitsOnScreen(frame, screens: screens) { return (frame, nil) }
        }
        let corner = NSRect(x: main.maxX - margin - size.width, y: main.maxY - margin - size.height,
                            width: size.width, height: size.height)
        if let other, corner.intersects(other) {
            let below = DockAttachment(side: .below, offset: 0)
            return (following(below, other: other, size: size, screens: screens), below)
        }
        return (corner, nil)
    }

    /// The screen holding the window's center, else the one it overlaps most, else the first.
    static func screen(for frame: NSRect, in screens: [NSRect]) -> NSRect? {
        let center = NSPoint(x: frame.midX, y: frame.midY)
        if let hit = screens.first(where: { $0.contains(center) }) { return hit }
        func area(_ r: NSRect) -> CGFloat { let i = r.intersection(frame); return i.isNull ? 0 : i.width * i.height }
        return screens.max { area($0) < area($1) } ?? screens.first
    }

    /// A frame that could be a real window: finite, not empty, and not absurdly large or far away.
    static func isSane(_ frame: NSRect) -> Bool {
        let values = [frame.origin.x, frame.origin.y, frame.width, frame.height]
        guard values.allSatisfy(\.isFinite) else { return false }
        let limit: CGFloat = 100_000
        return frame.width > 0 && frame.height > 0 && frame.width < limit && frame.height < limit
            && abs(frame.minX) < limit && abs(frame.minY) < limit
    }

    static func clamped(_ frame: NSRect, screens: [NSRect]) -> NSRect {
        guard let v = screen(for: frame, in: screens) else { return frame }
        var f = frame
        f.origin.x = min(max(f.minX, v.minX), max(v.maxX - f.width, v.minX))
        f.origin.y = min(max(f.minY, v.minY), max(v.maxY - f.height, v.minY))
        return f
    }
}

/// Wires one app's window to the other app's: announces this window's frame, follows the other when attached,
/// and snaps when a drag ends. Each app moves only its own window; they talk over distributed notifications.
@MainActor
final class DockController {
    static let frameNotification = Notification.Name("local.windowdock.frame")
    static let helloNotification = Notification.Name("local.windowdock.hello")
    private static let attachmentKey = "dockAttachment"

    /// The app's own placement (which shouldn't count as the user moving the window).
    var place: (NSRect) -> Void
    /// Whether the window is showing; announced to the other app.
    var isShowing: () -> Bool
    /// Saves a frame the dock moved the window to, so it reopens there.
    var save: (NSRect) -> Void = { _ in }
    /// The main screen's visible frame (for the default corner).
    var mainScreen: () -> NSRect? = { NSScreen.main?.visibleFrame }
    /// Whether the other app is running at all.
    var peerIsRunning: () -> Bool
    private(set) var attachment: DockAttachment?
    /// The other window's frame, while it's showing.
    private(set) var peerFrame: NSRect?

    private weak var panel: NSWindow?
    private let app: String
    private let peer: String
    private let center: NotificationCenter
    private let defaults: UserDefaults
    private let screens: () -> [NSRect]
    private var observers: [NSObjectProtocol] = []
    private var dragTimer: Timer?
    /// Opened in the default corner this launch and hasn't heard from the other app yet.
    private var placedAtDefault = false
    /// True while announcing the end of a user drag, so an attached window detaches instead of following.
    private var announcingDrag = false

    init(panel: NSWindow, app: String, peer: String, center: NotificationCenter = DistributedNotificationCenter.default(),
         defaults: UserDefaults = .standard, screens: @escaping () -> [NSRect] = { NSScreen.screens.map(\.visibleFrame) }) {
        self.panel = panel
        self.app = app
        self.peer = peer
        self.center = center
        self.defaults = defaults
        self.screens = screens
        place = { [weak panel] in panel?.setFrame($0, display: true) }
        isShowing = { [weak panel] in panel?.isVisible ?? false }
        peerIsRunning = { !NSRunningApplication.runningApplications(withBundleIdentifier: peer).isEmpty }
        attachment = defaults.string(forKey: Self.attachmentKey).flatMap(DockAttachment.init(string:))
    }

    /// Starts listening (on the main queue) and asks the other app where its window is.
    func start() {
        observers = [
            center.addObserver(forName: Self.frameNotification, object: nil, queue: .main) { [weak self] note in
                let info = note.userInfo ?? [:]
                MainActor.assumeIsolated { self?.peerAnnounced(info) }
            },
            center.addObserver(forName: Self.helloNotification, object: nil, queue: .main) { [weak self] note in
                let from = note.userInfo?["app"] as? String
                MainActor.assumeIsolated {
                    guard let self, from == self.peer else { return }
                    // The other app just started; it's the one that moves if both are in the default corner.
                    self.placedAtDefault = false
                    self.announce()
                }
            },
            NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil,
                                                   queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.goodbye() }
            },
        ]
        post(Self.helloNotification, ["app": app])
    }

    func stop() {
        observers.forEach { center.removeObserver($0); NotificationCenter.default.removeObserver($0) }
        observers = []
        dragTimer?.invalidate()
    }

    /// Tells the other app where this window is. Call after every frame change, show and close.
    func announce() {
        guard let panel else { return }
        post(Self.frameNotification, ["app": app, "frame": NSStringFromRect(panel.frame), "visible": isShowing(),
                                      "attachedToPeer": attachment != nil, "dragged": announcingDrag])
    }

    /// Tells the other app this window is gone (the app is quitting).
    func goodbye() {
        guard let panel else { return }
        post(Self.frameNotification, ["app": app, "frame": NSStringFromRect(panel.frame), "visible": false,
                                      "attachedToPeer": attachment != nil, "dragged": false])
    }

    /// From windowDidMove: snaps once the drag is over (no mouse button down for a moment).
    func dragMayHaveEnded() {
        dragTimer?.invalidate()
        dragTimer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if NSEvent.pressedMouseButtons & 1 != 0 { self.dragMayHaveEnded() } else { self.snapNow() }
            }
        }
    }

    /// Snaps to close screen edges and to the other window, attaching or detaching.
    func snapNow() {
        guard let panel else { return }
        let result = WindowDock.snapped(panel.frame, screens: screens(), other: peerIsRunning() ? peerFrame : nil)
        setAttachment(result.attachment)
        placedAtDefault = false
        announcingDrag = true
        if result.frame != panel.frame { place(result.frame) } else { announce() }
        announcingDrag = false
        save(panel.frame)
    }

    /// From the app after it resizes its own window: keep the attachment (a window above the other grows upward).
    func ownSizeChanged() {
        guard let panel, let attachment, let other = peerFrame else { return }
        moveIfNeeded(to: WindowDock.following(attachment, other: other, size: panel.frame.size, screens: screens()))
    }

    func detach() {
        setAttachment(nil)
        placedAtDefault = false
    }

    /// Launch position for a window of `size` whose last frame was `saved`.
    func restoredFrame(saved: NSRect?, size: NSSize) -> NSRect {
        let main = mainScreen() ?? screens().first ?? NSRect(x: 0, y: 0, width: 1000, height: 800)
        let result = WindowDock.restored(saved: saved, size: size, screens: screens(), main: main, other: peerFrame)
        placedAtDefault = saved.map { !WindowDock.fitsOnScreen(NSRect(x: $0.minX, y: $0.maxY - size.height,
                                                                      width: size.width, height: size.height),
                                                               screens: screens()) } ?? true
        if let attached = result.attachment { setAttachment(attached) }
        return result.frame
    }

    private func setAttachment(_ value: DockAttachment?) {
        attachment = value
        if let value { defaults.set(value.stringValue, forKey: Self.attachmentKey) }
        else { defaults.removeObject(forKey: Self.attachmentKey) }
    }

    private func peerAnnounced(_ info: [AnyHashable: Any]) {
        guard info["app"] as? String == peer, let frameString = info["frame"] as? String, let panel else { return }
        if info["attachedToPeer"] as? Bool == true, attachment != nil { setAttachment(nil) }
        guard info["visible"] as? Bool == true else { peerFrame = nil; return }
        // Any local program can post this, so ignore frames no real window could have.
        let other = NSRectFromString(frameString)
        guard WindowDock.isSane(other) else { return }
        peerFrame = other
        let wasAtDefault = placedAtDefault
        placedAtDefault = false
        if info["dragged"] as? Bool == true {
            // The user dragged the other window: windows move on their own, so stay put and let go of it.
            if attachment != nil { setAttachment(nil) }
        } else if let attachment {
            moveIfNeeded(to: WindowDock.following(attachment, other: other, size: panel.frame.size, screens: screens()))
        } else if wasAtDefault, panel.frame.intersects(other) {
            // This app just opened in the default corner, where the other window already is: go just below it.
            let below = DockAttachment(side: .below, offset: 0)
            setAttachment(below)
            moveIfNeeded(to: WindowDock.following(below, other: other, size: panel.frame.size, screens: screens()))
        }
    }

    private func moveIfNeeded(to target: NSRect) {
        guard let panel else { return }
        guard abs(target.minX - panel.frame.minX) > 0.5 || abs(target.minY - panel.frame.minY) > 0.5 else { return }
        place(target)
        save(panel.frame)
    }

    private func post(_ name: Notification.Name, _ info: [String: Any]) {
        if let distributed = center as? DistributedNotificationCenter {
            distributed.postNotificationName(name, object: nil, userInfo: info, deliverImmediately: true)
        } else {
            center.post(name: name, object: nil, userInfo: info)
        }
    }
}
