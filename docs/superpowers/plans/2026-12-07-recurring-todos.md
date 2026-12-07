# Recurring To-Dos Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A ↻ button on each tile that turns a to-do into an Outlook-style repeating series. The app adds the next to-do just after midnight, X days before it's due.

**Architecture:**
- Pure pattern math lives in `RepeatRule`.
- `Series` records are saved in `series.json` beside `todos.json`.
- Each to-do points at its series through `seriesID`, and each series lists its `todoIDs`.
- `TodoStore.makeDueRecurrences()` runs at launch, on day change and after a save.
- The tile gets a button that opens a `RepeatPanel` popover.

**Tech Stack:** Swift Package Manager, AppKit, macOS 13+, `--self-test`.

**Spec:** `docs/superpowers/specs/2026-12-07-recurring-todos-design.md`

## Global Constraints

- Weekdays use `Calendar` numbering: 1 = Sunday … 7 = Saturday.
- All dates are `DayDate`, and all calendar math goes through an injected `Calendar`.
- Self-tests use `run.tempDir()` stores and `selfTestDefaults()`, never the real data folder.
- Day-change work runs on the main thread (via the existing `observeOnMainThread` and `dayMayHaveChanged`).
- Old `todos.json` (no `seriesID`) must load. An unreadable `series.json` is moved aside like `todos.json`.

## Review Focus

- **Lead longer than the interval in normal nightly use:** every date is made exactly once and none are skipped.
- **Day 29, 30 or 31 in short months, and "last <weekday>":** these fall back to the month's last day or last matching weekday.
- **Week counting for "every 3 weeks" across a year end:** it counts from the anchor's week.
- **Ending after N, or on a date:** the series stops cleanly and its to-dos become ordinary.
- **The popover:** opening it while the tile is being rebuilt, and saving from it, must not crash or duplicate to-dos.

---

### Task 1: Pattern math

**Files:** Create `Sources/TodoList/RepeatRule.swift` and `Sources/TodoList/SelfTest+Repeat.swift`. Modify `SelfTest.swift`.

**Produces:**
```swift
struct RepeatRule: Codable, Equatable {
    enum Frequency: String, Codable, CaseIterable { case daily, weekly, monthly, yearly }
    enum Ordinal: Int, Codable, CaseIterable { case first = 1, second, third, fourth, last = -1 }
    enum DayMode: Codable, Equatable { case day(Int); case weekday(Ordinal, Int) }
    var frequency: Frequency
    var interval: Int          // ≥ 1
    var weekdays: Set<Int>     // weekly
    var dayMode: DayMode       // monthly, yearly
    var month: Int             // yearly, 1...12
    var anchor: DayDate
    static func starting(on due: DayDate, calendar: Calendar) -> RepeatRule  // weekly, every 1, on due's weekday
    func nextOccurrence(after: DayDate, calendar: Calendar) -> DayDate?
    func summary(calendar: Calendar) -> String   // "Repeats every 3 weeks on Wednesday"
}
```

- [ ] **Step 1:** Write `testRepeatRule(run)`. Each case pairs an anchor with the expected next dates, using the Los Angeles calendar:
  - **Daily:** every 1 from 2026-12-07 → 12-08, 12-09. Every 3 → 12-10, 12-13.
  - **Weekly:**
    - Monday, anchor Mon 2026-12-07 → 12-14, 12-21.
    - Mon+Wed → 12-09, 12-14.
    - Every 3 weeks on Wed, anchor Wed 12-09 → 12-30, then 2027-01-20 (this crosses the year end).
  - **Monthly:**
    - Day 31, anchor 2027-01-31 → 02-28, 03-31.
    - First Wednesday, anchor 2026-12-02 → 2027-01-06, 02-03.
    - Last Friday, anchor 2026-12-25 → 2027-01-29.
  - **Yearly:** Mar 15, anchor 2026-03-15 → 2027-03-15. First Monday of September → 2027-09-06.
  - **`starting(on:)`:** for Wed 12-09, gives weekly, interval 1, weekdays [4].
  - **`summary`:** every 3 weeks on Wed reads "Repeats every 3 weeks on Wednesday".
- [ ] **Step 2:** Build. Expected: it fails to compile, because there's no `RepeatRule` yet.
- [ ] **Step 3:** Implement `nextOccurrence`. Walk candidate days, or for monthly and yearly candidate periods, after `after`. Accept a candidate when its period index counted from the anchor's period (day, week by `calendar.firstWeekday`, month, year) is divisible by `interval` and it matches the day rule. Cap the search at 400 periods and return nil past that.
- [ ] **Step 4:** Run the self-test. Expected: all pass.
- [ ] **Step 5:** Commit `feat: repeat rule pattern math`.

### Task 2: Series in the store

**Files:** Create `Sources/TodoList/Series.swift`. Modify `Todo.swift`, `TodoStore.swift` and `SelfTest+Repeat.swift`.

**Consumes:** Task 1.

**Produces:**
```swift
enum SeriesEnd: Codable, Equatable { case never, on(DayDate), after(Int) }
struct Series: Codable, Identifiable, Equatable {
    let id: UUID; var text: String; var rule: RepeatRule; var leadDays: Int; var end: SeriesEnd
    var lastCreatedDue: DayDate; var createdCount: Int; var todoIDs: [UUID]
}
// Todo: var seriesID: UUID? (decodes when missing)
// TodoStore:
private(set) var series: [Series]
func series(for todoID: UUID) -> Series?
@discardableResult func startSeries(from todoID: UUID, rule: RepeatRule, leadDays: Int, end: SeriesEnd) -> Series?
func updateSeries(_ id: UUID, text: String, rule: RepeatRule, leadDays: Int, end: SeriesEnd)
func stopSeries(_ id: UUID)
func makeDueRecurrences()
```

- [ ] **Step 1:** Write `testSeriesStore(run)`. The store uses a mutable `now` and steps one day at a time.
  - **Daily, lead 1:** start from a to-do due today, then run 10 nights. Each night adds exactly the next day's to-do; there are 10 new to-dos with consecutive dates.
  - **Daily, lead 3:** the same results, with every date made exactly once.
  - **Weekly on Monday, lead 10:** each Monday is made once, about 7 days ahead, with none skipped.
  - **Missed ones stay:** with daily lead 0, leaving to-dos open still adds the next one each day, and the old ones stay open.
  - **Catch-up:** jumping 14 days at once adds exactly 1 to-do, due today.
  - **Checking off early:** checking tomorrow's to-do off early, then running again the same day, adds nothing.
  - **Ends after 3:** the series disappears after the 3rd to-do, and that to-do's `seriesID` is cleared.
  - **Ends on a date:** nothing is added past the date.
  - **Changing the pattern:** `updateSeries` with a new pattern moves `anchor` to `lastCreatedDue` and keeps `createdCount`.
  - **`stopSeries`:** removes the series and clears `seriesID`. The to-dos stay.
  - **Reloading:** `series.json` round-trips through a new store at the same root.
  - **Lost links:** `todos.json` with `seriesID` stripped still reports `series(for:)` through `todoIDs`.
  - **Bad file:** garbage `series.json` is moved to `series.json.bad`, and the store starts with no series.
- [ ] **Step 2:** Build. Expected: it fails to compile.
- [ ] **Step 3:** Implement the algorithm from the spec section "Making the next to-do". When a series ends, remove it and clear its to-dos' `seriesID`. Save `series.json` with the same encoder as `todos.json`.
- [ ] **Step 4:** Run the self-test. Expected: all pass.
- [ ] **Step 5:** Commit `feat: recurring series in the store`.

### Task 3: Tile button, Repeat panel, wiring

**Files:** Create `Sources/TodoList/RepeatPanel.swift`. Modify `TodoTileView.swift`, `TodoWindowController.swift`, `AppDelegate.swift`, `SelfTest+Repeat.swift` and `README.md`.

**Consumes:** Tasks 1 and 2.

**Produces:**
- **Tile (`TodoTileView`):**
  - `var series: Series?`, which sets the button's look and tooltip;
  - `var isRepeating: Bool`;
  - `var repeatFrame: NSRect`;
  - `var repeatTint: NSColor?`;
  - `func clickRepeat()`, a test hook;
  - `var onRepeat: (() -> Void)?`.
- **`RepeatPanel: NSViewController`:**
  - `init(rule:leadDays:end:text:)`, where `text` is nil when not yet in a series;
  - `var onSave: ((RepeatRule, Int, SeriesEnd, String?) -> Void)?`;
  - `var onStop: (() -> Void)?`;
  - test hooks `setFrequency(_:)`, `setInterval(_:)`, `setWeekdays(_:)`, `setLeadDays(_:)`, `save()`, `stop()`;
  - readable state `frequency`, `interval`, `leadDays`, `showsStop`.
- **Window controller:** opens the panel from the tile's button and calls `startSeries`, `updateSeries` or `stopSeries`, then `makeDueRecurrences`.
- **AppDelegate:** calls `store.makeDueRecurrences()` at the top of `dayMayHaveChanged()`.

- [ ] **Step 1:** Write `testRepeatButton(run)`:
  - **Placement:** the tile's repeat button sits left of the moon on the top line, doesn't overlap the description, and the description is wider than 150.
  - **Look:** a plain to-do shows `isRepeating == false` with a secondary tint. With a series, `isRepeating == true`, the tint is the accent color, and the tooltip is the summary.
  - **The panel, new series:** for a to-do due Wed 12-09, it opens with weekly, 1 and lead 0. `showsStop` is false. `setInterval(3)`, `setLeadDays(2)` and `save()` call `onSave` with an every-3-weeks rule and lead 2.
  - **The panel, existing series:** it shows that series' values, and `showsStop` is true.
  - **Whole window:** in a controller with a temp store, `clickRepeat` followed by the panel's `save()` makes a series and links the to-do. The tile shows `isRepeating`. `stop()` clears it.
- [ ] **Step 2:** Build. Expected: it fails to compile.
- [ ] **Step 3:** Implement the panel controls from the spec sketch (radio buttons, steppers or number fields, weekday toggles, ordinal and weekday pop-ups, an end choice with a date picker or count). Show it as a transient popover from the button, like the date picker. Then wire everything up.
- [ ] **Step 4:** Run the self-test, plus `--snapshot` in light and dark. Expected: all pass, and the ↻ looks right in both.
- [ ] **Step 5:** Add a README section "Repeating to-dos" and a row in the layout table. Commit `feat: repeat button and panel`.
