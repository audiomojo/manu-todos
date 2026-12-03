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
        guard parts.count == 2, let side = Side(rawValue: parts[0]), let offset = Double(parts[1]) else { return nil }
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

    static func clamped(_ frame: NSRect, screens: [NSRect]) -> NSRect {
        guard let v = screen(for: frame, in: screens) else { return frame }
        var f = frame
        f.origin.x = min(max(f.minX, v.minX), max(v.maxX - f.width, v.minX))
        f.origin.y = min(max(f.minY, v.minY), max(v.maxY - f.height, v.minY))
        return f
    }
}
