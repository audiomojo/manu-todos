# Sleep Button Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A moon button on each to-do tile that pushes its due date N days later (N from a "Sleep For ▸" menu setting, default 2).

**Architecture:** A small `SleepSetting` (UserDefaults-backed, also builds its submenu) plus `TodoStore.sleep(_:days:)`. The tile gets a button and an `onSleep` callback; the window controller wires it to the store using the setting.

**Tech Stack:** Swift Package Manager, AppKit, macOS 13+, `--self-test`.

**Spec:** `docs/superpowers/specs/2026-12-04-sleep-button-design.md`

## Global Constraints

- Counted from the current due date, not today.
- Default 2 days; choices 1, 2, 3, 5, 7; key `sleepDays`.
- Icon SF Symbol `moon.zzz`, left of the due date on the top line; tooltip "Sleep N days" ("Sleep 1 day" for 1).
- Self-tests never touch the real `UserDefaults.standard` (use `selfTestDefaults()`).

## Review Focus

- A stored `sleepDays` outside the choices (hand-edited, older build) → falls back to 2.
- Sleeping across month/year ends and DST → exact calendar days.
- A long description still leaves the button and date unsqueezed.
- Changing the setting updates already-shown tiles' tooltips.
- Sleep button click must not start editing or be swallowed by the tile's drop/click handling.

---

### Task 1: Setting, store and menu

**Files:**
- Create: `Sources/TodoList/SleepSetting.swift`, `Sources/TodoList/SelfTest+Sleep.swift`
- Modify: `Sources/TodoList/TodoStore.swift`, `Sources/TodoList/AppDelegate.swift`, `Sources/TodoList/SelfTest.swift`

**Interfaces:**
- Produces: `final class SleepSetting: NSObject { init(defaults: UserDefaults = .standard); static let choices: [Int]; var days: Int { get set }; var onChange: (() -> Void)?; func menu() -> NSMenu }`, `TodoStore.sleep(_ id: UUID, days: Int)`, `func sleepTooltip(days: Int) -> String`.

- [ ] **Step 1: Write `testSleep(_ run:)`** in `SelfTest+Sleep.swift`:
  - fresh defaults → `days == 2`; set 5 → a new `SleepSetting` on the same defaults reads 5; stored 4 → reads 2.
  - `menu()` items titled "1 Day", "2 Days", "3 Days", "5 Days", "7 Days"; only the current one `.on`; performing an item's action sets `days` and calls `onChange`.
  - store: due 2026-12-30 sleep 2 → 2027-01-01; overdue 2026-11-20 sleep 2 → 2026-11-22.
  - `sleepTooltip(days: 1) == "Sleep 1 day"`, `sleepTooltip(days: 2) == "Sleep 2 days"`.
- [ ] **Step 2:** `swift build && .build/debug/TodoList --self-test` → FAIL to compile (no `SleepSetting`).
- [ ] **Step 3:** Implement; add "Sleep For" submenu after Open at Login in `makeAppMenu()`; `onChange` refreshes the window.
- [ ] **Step 4:** Self-test → all pass.
- [ ] **Step 5:** Commit `feat: sleep setting and store sleep`.

### Task 2: Tile button

**Files:**
- Modify: `Sources/TodoList/TodoTileView.swift`, `Sources/TodoList/TodoWindowController.swift`, `Sources/TodoList/SelfTest+Sleep.swift`

**Interfaces:**
- Consumes: Task 1.
- Produces: `TodoTileView.onSleep: (() -> Void)?`, `var sleepDays: Int` (sets tooltip), `var sleepFrame: NSRect`, `func clickSleep()` (test hook); controller passes `SleepSetting(defaults:)`'s days.

- [ ] **Step 1: Write `testSleepButton(_ run:)`:** tile laid out like `testTileLayout` with a long description → `sleepFrame` non-empty, `sleepFrame.maxX <= dueFrame.minX`, does not intersect description; `sleepDays = 3` → tooltip "Sleep 3 days"; `clickSleep()` calls `onSleep`. Controller with a temp store and `selfTestDefaults()` set to 3 → clicking a tile's sleep moves its due 3 days.
- [ ] **Step 2:** Run → FAIL to compile.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Self-test → all pass; snapshot light + dark look right.
- [ ] **Step 5:** Commit `feat: sleep button on to-do tiles`; README note.
