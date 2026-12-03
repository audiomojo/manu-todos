# Sticky windows for To Do List and Alarm Timer: design

Date: 2026-12-03
Status: draft for user review
Repos: `taskbar-todo-list` (To Do, `local.todolist`) and `../taskbar-alarm-timer` (Alarm Timer, `local.alarmtimer`)

## Intent

The two menu bar tools sit next to each other on screen. The user wants them to snap together and stay arranged: drop one against a screen edge or against the other window and it sticks there. If To Do is snapped under Alarm Timer and Alarm Timer grows because a timer was added, To Do moves down to stay attached. Each comes back where it was last time, as long as that spot is fully on a screen.

## Goals

- **Snap on release.** When a drag ends near something, the window lines up flush against it:
  - a screen edge: left, right, top (under the menu bar) or bottom of the visible area;
  - the other app's window: its bottom, top, left or right side.
- **Attach.** Snapping against the other window records an attachment, such as "To Do is below Alarm Timer, left edges 0pt apart".
- **Follow.** When the window you're attached to moves or changes size, you move to keep the attachment: To Do below a growing Alarm Timer slides down.
- **Move independently.** Each window moves on its own (user decision). Dragging the window something is attached to doesn't drag the other one; the attached one follows only when the other window's edge moves. Exception: if a drag moves the attached-to edge (for example, dragging Alarm Timer down), the attached window follows, since that's the same rule. Dragging an attached window away detaches it.
- **Restore.** At launch, return to the saved position only if the whole window fits on one screen's visible area. Otherwise go to the upper-right corner of the main screen. If the other app's window already occupies that corner, go just below it and attach.
- **Symmetric.** The same rules and code in both apps; either can be attached to the other.

## Non-goals

- Moving the windows as one group.
- Snapping while dragging. Snapping happens on release; fighting a live drag feels jumpy on macOS.
- Docking any app other than these two.
- Snapping to other apps' windows.

## Anti-goals (failure even if it "works")

- Either window ends up partly or wholly off-screen.
- The two windows push each other back and forth in a loop.
- Needing an Accessibility or Screen Recording permission.
- One app crashing or misbehaving when the other isn't running or is an older build.

## Constraints

- Both apps: Swift Package Manager, AppKit, macOS 13+, no Xcode project, built-in `--self-test`.
- Each app moves only its own window. They talk through `DistributedNotificationCenter`, which needs no permissions.
- Both already keep the window's top edge fixed when the height changes (`fitHeight`), so growth is downward.

## Approaches

1. **Each app announces its frame; the other follows (chosen).** Each app posts its window frame and whether it's showing whenever it changes, and replies to a "hello" at launch. Simple, symmetric, no permissions. Cost: one shared source file kept identical in two repos.
2. **Read the other window's position from the window server (`CGWindowList`) and poll.** No messaging, but polling is laggy and wasteful, and it can't tell "closed" from "moved" cleanly. Rejected.
3. **Merge both tools into one app with two windows.** Trivial coordination, but a large rewrite and it breaks the two separate tools. Rejected.

## Design

### Shared file `WindowDock.swift` (identical in both repos)

The geometry is pure functions over rectangles, so it can be self-tested:

- `snapped(_ frame: NSRect, screens: [NSRect] /* visible frames */, other: NSRect?, threshold: CGFloat = 12) -> (frame: NSRect, attachment: Attachment?)`
  - Lines the window up with any screen edge within `threshold`.
  - If an edge of `other` is within `threshold` and the windows overlap along it, the window is placed flush against that edge and an `Attachment` is returned. While attaching, it also aligns with the other window's matching edge (left with left, top with top) if that's within `threshold`.
- `Attachment { side: below | above | leftOf | rightOf, offset: CGFloat }`
  - `offset` is the distance between the aligned edges: x for below and above, the top edges for leftOf and rightOf.
- `following(_ attachment: Attachment, other: NSRect, size: NSSize, screens: [NSRect]) -> NSRect`
  - Where the window goes when `other` changes, kept entirely on the screen it's on; it stops at the edge rather than going off it.
- `restored(saved: NSRect?, size: NSSize, screens: [NSRect], mainScreen: NSRect, other: NSRect?) -> (frame: NSRect, attachment: Attachment?)`
  - Implements the restore rule above.

### Messaging

- Notification `local.windowdock.frame`, posted with userInfo `{ app: <bundle id>, frame: <NSStringFromRect>, visible: Bool }`:
  - after any move or resize (including `fitHeight`);
  - when the window is shown or closed;
  - in reply to `local.windowdock.hello`, which each app posts at launch.
- Each app ignores its own posts and anything from bundle ids other than these two.
- Observers deliver on the main queue (see the midnight crash fix).
- A frame the app sets itself while following goes out as a normal post. The other app re-checks its attachment, sees nothing to change, and stops, so no loop.

### Behavior

- **End of a drag:** detected as `windowDidMove` with no mouse button down, or a mouse-up after moves. The app then calls `snapped`, places the window, and saves the frame and the attachment (or clears it) in `UserDefaults`.
- **Following:** when the other window's frame arrives, an attached window whose expected position differs moves to `following(...)`.
  - If the other window is hidden or closed, the attachment is kept but nothing moves. When it shows again, the window follows again.
- **Resizing:** an attached window that changes its own width keeps its attachment. Its own height changes don't move it.

### Changes per app

- To Do: `TodoWindowController` uses `WindowDock` for restore, snap and follow.
  - Its "menu bar click brings the window to the clicked display" rule stays. A window moved that way detaches.
- Alarm Timer: `TimerWindowController` gets the same wiring. Its `isOnScreen` partial-visibility rule is replaced by the fully-visible rule.

### Tests (`--self-test` in both apps)

- Snapping to each screen edge and to each side of the other window.
- Edge alignment while attaching.
- No snap beyond the threshold.
- No attaching when the windows don't overlap along the edge.
- Following a growing window, and stopping at the bottom of the screen.
- Restore rules: fully visible, partly visible, not visible, default corner already taken by the other window.
- No ping-pong: following an unchanged frame returns the same frame.

Message delivery between the two running apps is checked by hand (a README checklist in both apps).

## Left to the builder

- The threshold (12pt to start).
- Exactly how the end of a drag is detected.
- The defaults key names.
- Whether `WindowDock.swift` carries a version comment to help keep the two copies in sync.
