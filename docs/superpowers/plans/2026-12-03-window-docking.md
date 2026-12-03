# Sticky Windows Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** To Do List and Alarm Timer windows snap to screen edges and to each other on release. An attached window follows the other when it moves or grows. Each restores to its last spot only when that spot fits entirely on a screen.

**Architecture:** One shared file, `WindowDock.swift`, holds the pure geometry: snapping, following and restoring. It also has a `DockController` that wires one panel to the other app over `DistributedNotificationCenter`. The file is copied byte-identical into both repos, along with its tests in `SelfTest+Dock.swift`. Each app's window controller calls the `DockController`.

**Tech Stack:** Swift Package Manager, AppKit, macOS 13+, the apps' built-in `--self-test`.

**Spec:** `docs/superpowers/specs/2026-12-03-window-docking-design.md` (in taskbar-todo-list)

## Global Constraints

- Repos:
  - To Do: `/Users/rich/Data/source-code/taskbar-todo-list`, bundle id `local.todolist`.
  - Alarm Timer: `/Users/rich/Data/source-code/taskbar-alarm-timer`, bundle id `local.alarmtimer`.
  - Both on `main`; push to `origin/main` after each task (the user's standing practice).
- Notification names:
  - `local.windowdock.frame`, userInfo `{app: String, frame: String (NSStringFromRect), visible: Bool, attachedToPeer: Bool}`.
  - `local.windowdock.hello`, userInfo `{app: String}`.
  - userInfo values are plist types only.
- No Accessibility or Screen Recording permissions. Each app moves only its own panel.
- Observers deliver on `.main`. That rule is the cause of the midnight crash fix in To Do.
- Snap threshold 12pt. Restore requires the whole frame to fit inside one screen's `visibleFrame`. The fallback is the upper right of `NSScreen.main`'s visible frame, with a 16pt margin.
- `WindowDock.swift` and `SelfTest+Dock.swift` must stay byte-identical in both repos. Check with `cmp`.
- Each commit ends with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

## Review Focus

1. **Ping-pong.**
   - A follows B, B's reply arrives, and nothing moves again.
   - Two windows each attached to the other is impossible: attaching clears the peer's attachment through `attachedToPeer`.
2. **The other app not running, or an older build.** Nothing moves, there are no errors, and restore works alone.
3. **Following would push the window off the bottom of the screen.** It stops at `visibleFrame.minY`.
4. **Ending a drag while the mouse is still down.** No snap until the button is released.
5. **The peer window is hidden.** The attachment is kept, there's no movement while hidden, and following resumes on show.

---

### Task 1: Dock geometry (To Do repo)

**Files:**
- Create: `Sources/TodoList/WindowDock.swift` (geometry part)
- Create: `Sources/TodoList/SelfTest+Dock.swift`
- Modify: `Sources/TodoList/SelfTest.swift` (call `testDockGeometry(run)`)

**Interfaces — Produces:**
```swift
struct DockAttachment: Equatable { enum Side: String { case below, above, leftOf, rightOf }; var side: Side; var offset: CGFloat
    var stringValue: String            // "below:0"
    init?(string: String) }
enum WindowDock {
    static let threshold: CGFloat = 12
    static func snapped(_ frame: NSRect, screens: [NSRect], other: NSRect?) -> (frame: NSRect, attachment: DockAttachment?)
    static func following(_ a: DockAttachment, other: NSRect, size: NSSize, screens: [NSRect]) -> NSRect
    static func fitsOnScreen(_ frame: NSRect, screens: [NSRect]) -> Bool
    static func restored(saved: NSRect?, size: NSSize, screens: [NSRect], main: NSRect, other: NSRect?)
        -> (frame: NSRect, attachment: DockAttachment?)
}
```
`screens` are visible frames. For `below` and `above`, `offset = frame.minX - other.minX`. For `leftOf` and `rightOf`, `offset = frame.maxY - other.maxY`.

- [ ] **Step 1: Write the failing test `testDockGeometry(_ run: SelfTestRun)`**
  - Screen `S = (0,0,1000,800)`. Other window `O = (600,500,300,200)`, so its minY is 500.
  - Window `W` of size 300×150 placed at x 605, top 505: snaps to `(600,350,300,150)` with `.below` offset 0. The 5pt horizontal offset is within the threshold, so the left edges align.
  - The same window at x 650: `.below`, offset 50, not aligned.
  - At top 520 (gap 20): no attachment.
  - Left of O, with maxX 595: `.leftOf`, `frame.maxX == 600`, tops aligned.
  - With no other window, a window 8pt from the screen's right edge has `maxX == 1000`, and one 8pt above the bottom has `minY == 0`.
  - No overlap along the edge (W at x 100, below O): no attachment.
  - `following(.below 0, other: O grown to (600,400,300,300))` gives `maxY == 400`.
  - When that would put `minY < 0`, the result has `minY == 0`.
  - `following` with an unchanged O returns the same frame (no ping-pong).
  - `fitsOnScreen`: true when inside; false when 1pt outside.
  - `restored`:
    - A saved frame that fits is returned unchanged with nil attachment.
    - A saved frame 1pt off-screen gives the default upper-right corner `(1000-16-w, 800-16-h)`.
    - When the default overlaps `other`, the result is `following(.below 0, other)` with a `.below` attachment.
  - `DockAttachment(string: "leftOf:-3.5")` round-trips through `stringValue`; garbage gives nil.
- [ ] **Step 2: Run it and watch it fail.** Run `swift build`. Expected: "cannot find 'WindowDock'".
- [ ] **Step 3: Implement the geometry in `WindowDock.swift`.**
  - `snapped`:
    - Look for peer edges first: for each side, the gap between the facing edges must be ≤ threshold, and the windows must overlap by more than 0 along that edge.
    - Pick the nearest such side, put the window flush against it, and align the parallel edge if it's within the threshold.
    - Then clamp to screen edges: any edge within the threshold of the window's screen's visible edge moves flush. The window's screen is the one containing its center, else the nearest.
  - `following` positions from the attachment, then clamps fully inside the screen that contains the result's center (else the nearest).
- [ ] **Step 4: Run `swift build && .build/debug/TodoList --self-test`.** Expected: All self-tests passed.
- [ ] **Step 5: Commit.** Message: `feat: window docking geometry`. Then push.

### Task 2: DockController and To Do wiring

**Files:**
- Modify: `Sources/TodoList/WindowDock.swift` (add `DockController`)
- Modify: `Sources/TodoList/SelfTest+Dock.swift` (add `testDockController`)
- Modify: `Sources/TodoList/TodoWindowController.swift`: restore, place, the move and close delegates, and `toggle(nearIcon:)`
- Modify: `Sources/TodoList/AppDelegate.swift` if needed for `dock.start()`
- Modify: `README.md` ("Sticky windows" section and manual checks)

**Interfaces — Produces:**
```swift
@MainActor final class DockController {
    static let frameNotification = Notification.Name("local.windowdock.frame")
    static let helloNotification = Notification.Name("local.windowdock.hello")
    init(panel: NSWindow, app: String, peer: String, center: NotificationCenter = DistributedNotificationCenter.default(),
         defaults: UserDefaults = .standard, screens: @escaping () -> [NSRect] = { NSScreen.screens.map(\.visibleFrame) })
    var place: (NSRect) -> Void        // the app's own place(), which must not save-as-user-move
    private(set) var attachment: DockAttachment?   // persisted under "dockAttachment"
    private(set) var peerFrame: NSRect?            // last frame heard while the peer was visible
    func start()                      // observe both notifications, post hello
    func announce()                   // post frame (call after any frame change, show, close)
    func dragMayHaveEnded()           // from windowDidMove when not placing; debounced 0.15s, waits until no mouse button is down, then snaps
    func snapNow()                    // snap + attach/detach + save + announce (dragMayHaveEnded calls this; tests call it directly)
    func detach()
    func restoredFrame(saved: NSRect?, size: NSSize) -> NSRect  // wraps WindowDock.restored using peerFrame and NSScreen.main
}
```

On a peer frame message:
- Ignore anything from my own app or an unknown app.
- If `attachedToPeer` is true, clear my attachment. The peer has attached to me.
- If the peer is visible:
  - Store `peerFrame`.
  - If I'm attached and `following(...)` differs from my frame by more than 0.5pt, call `place(target)` and then `announce()`.
  - If I'm not attached, I was placed at the default corner this launch, and I overlap the peer: use `restored` to go below it and attach.

On hello: `announce()`.

- [ ] **Step 1: Write the failing test `testDockController(_ run:)`.**
  - Setup:
    - One plain `NotificationCenter()`.
    - Two borderless off-screen `NSWindow`s, A (`app "a"`, `peer "b"`) and B, each with its own suite `UserDefaults(suiteName: "TodoListDockTest-<uuid>")`.
    - Screens fixed to `[(0,0,1000,800)]`.
  - Checks:
    - Put B at `(600,500,300,200)` and announce. Put A at `(605,345,300,150)`, call `A.snapNow()`, and check `A.attachment == .below 0`.
    - Grow B to `(600,400,300,300)` and announce. A's frame gets `maxY == 400`, after spinning the main run loop up to 1s.
    - B announcing again leaves A's frame unchanged (no loop).
    - Hide B, announce, and move B. A doesn't move. Show B and announce: A follows.
    - Move A far away and call `snapNow()`. The attachment is nil.
    - Attach A below B, then call B's `snapNow()` next to A: B is attached and A's attachment is cleared.
    - A message with `app "zzz"` is ignored.
  - Clean up the defaults suites.
- [ ] **Step 2: Run it.** Expected: compile failure, "cannot find 'DockController'".
- [ ] **Step 3: Implement `DockController` in `WindowDock.swift`.**
  - Observers use `addObserver(forName:object:queue: .main)`.
  - Posting uses `postNotificationName(_:object:userInfo:deliverImmediately: true)` when the center is a `DistributedNotificationCenter`, otherwise `post`.
  - The attachment is saved under `"dockAttachment"`.
- [ ] **Step 4: Wire `TodoWindowController`.**
  - `dock = DockController(panel:, app: "local.todolist", peer: "local.alarmtimer")`, with `dock.place = { [unowned self] in self.place($0) }`.
  - `restoreFrame()` uses `dock.restoredFrame(saved:size:)`, then `fitHeight()`. This replaces the partial-visibility check; `isOnScreen` is kept only for `show()`'s unplugged-display case, switched to `WindowDock.fitsOnScreen`.
  - `place()` calls `dock.announce()` after `setFrame`.
  - `windowDidMove` calls `dock.dragMayHaveEnded()` when `!isPlacing`.
  - Add a `windowWillClose` delegate method and announce from `show()` and close. Use `visible: panel.isVisible`, posted after the visibility change, so dispatch async on main.
  - `toggle(nearIcon:)` calls `dock.detach()` before moving.
  - Call `dock.start()` at the end of init.
- [ ] **Step 5: Run `swift build && .build/debug/TodoList --self-test`.** Expected: All self-tests passed.
- [ ] **Step 6: Update the README.** Add a "Sticky windows" section: what snaps, following, the restore rule, and that it pairs with Alarm Timer. Add manual checks: snap below Alarm Timer and add a timer; To Do moves down; reopen in the same place.
- [ ] **Step 7: Run `./install.sh`, then commit and push.** Expected: install succeeds. Message: `feat: sticky windows that snap to edges and to Alarm Timer`.

### Task 3: Alarm Timer

**Files (in taskbar-alarm-timer):**
- Create: `Sources/AlarmTimer/WindowDock.swift` (copy)
- Create: `Sources/AlarmTimer/SelfTest+Dock.swift` (copy)
- Modify:
  - `Sources/AlarmTimer/SelfTest.swift`: make `SelfTestRun` internal (drop `private`) and add `testDockGeometry(run)` and `testDockController(run)` to the runner. If the runner isn't `@MainActor`, mark it so; check its caller in `App.swift`.
  - `Sources/AlarmTimer/TimerWindowController.swift`: the same wiring as Task 2 Step 4, with `app: "local.alarmtimer", peer: "local.todolist"`, minus `toggle(nearIcon:)`. Also add `windowWillClose` (it's already an `NSWindowDelegate`).
  - `README.md`

**Interfaces — Consumes:** `WindowDock`, `DockAttachment`, `DockController` from Tasks 1–2, unchanged.

- [ ] **Step 1: Copy the two files.** Run `cmp` against the To Do copies. Expected: no output.
- [ ] **Step 2: Add the tests to the runner and build.** Expected: compiles. The tests pass, since the shared code is already proven; the wiring is what's new.
- [ ] **Step 3: Wire `TimerWindowController`.** `place()` already funnels `fitHeight` growth, so adding a timer announces the new frame.
- [ ] **Step 4: Run `swift build && .build/debug/AlarmTimer --self-test`.** Expected: All self-tests passed.
- [ ] **Step 5: README section, as in Task 2. Then `./install.sh`, commit and push.** Message: `feat: sticky windows that snap to edges and to To Do List`.

### Task 4: Cross-app check

- [ ] **Step 1:** With both apps installed and running, check that both processes are up (`pgrep -lf "TodoList|AlarmTimer"`) and run `cmp` on the shared files again.
- [ ] **Step 2:** Ask the user to run the manual checks: snap To Do below Alarm Timer, add a timer, and see To Do move down; snap to screen edges; quit and reopen both.
