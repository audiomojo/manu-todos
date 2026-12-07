# Recurring to-dos: design

Date: 2026-12-07
Status: draft for user review
Repo: `taskbar-todo-list` (To Do List, `local.todolist`)

## Intent

Some to-dos come back on a schedule: a daily check, a Monday report, a timesheet every third Wednesday, a bill on the first Wednesday of the month. The user wants to turn an existing to-do into a repeating one and have the app add the next one on its own, overnight, a set number of days before it's due. The patterns should be like Outlook's recurring meetings.

## Goals

- **A repeat button on every tile.** It opens a panel to set up, change or stop the repeat.
- **Two looks.** The button is faint gray on a to-do that doesn't repeat, and filled in the accent color on a to-do that's part of a series.
- **Outlook-style patterns:**
  - Daily, every N days.
  - Weekly, every N weeks, on one or more weekdays.
  - Monthly, every N months, either on day D or on "the first/second/third/fourth/last <weekday>".
  - Yearly, on a month and day, or on "the first/…/last <weekday> of <month>".
- **Lead time.** "Show it X days before it's due" (X ≥ 0). The next to-do appears just after midnight on its show date (due date minus X).
- **End of series.** Never, on a date, or after N to-dos (as in Outlook).
- **Missed ones stay (user decision).** If an earlier to-do in the series is still open when the next one appears, both stay. The old one turns red as usual.
- **Only one upcoming at a time (user decision, as worded: "only have one instance at any time").** A series never has more than one to-do that isn't due yet. For example, a daily series shown 1 day early gives tomorrow's to-do tonight, never two days' worth.
- **Text only (user decision).** A new to-do copies the series text. Attachments are not copied.

## Non-goals

- Per-to-do edits that ripple through the series. Renaming, re-dating or deleting one to-do affects only that to-do (user approved).
- Exceptions within a series, such as skipping one date.
- Recurring with times of day. The app works in whole days.
- Syncing with Outlook or Reminders.

## Anti-goals

- A long time away (the Mac off for two weeks) floods the list with copies.
- An older build of the app loses or corrupts the to-do list after this build has run.
- Changing the repeat on one series changes another series.
- The day-change code runs UI work off the main thread (the midnight crash, fixed in an earlier session, must stay fixed).

## Approaches

1. **Series stored separately; to-dos point at their series (chosen).** A `series.json` beside `todos.json` holds each series' rule, text, lead time, end, and the due date of the last to-do it made. Each to-do gets an optional `seriesID`.
   - Checking off, deleting or renaming a to-do never loses the rule.
   - An older build ignores both the new file and the unknown field.
2. **The rule rides on the latest to-do and is copied forward.** There's no second file. But deleting or checking off the latest to-do loses the series, and "which one carries the rule" gets fiddly. Rejected.
3. **Use Apple Reminders' recurrence (EventKit).** Rejected: it needs a permission and moves the data out of the app.

## Design

### Data

- `Todo` gets `var seriesID: UUID?`. It's optional, so existing `todos.json` files decode unchanged.
- `Series` (Codable) has:
  - `id`, `text`;
  - `rule: RepeatRule`;
  - `leadDays: Int`;
  - `end: SeriesEnd`, one of `never`, `on(DayDate)` or `after(Int)`;
  - `lastCreatedDue: DayDate`, the due date of the newest to-do this series has made;
  - `createdCount: Int`;
  - `todoIDs: [UUID]`, the to-dos this series made or started from. *(My call: if an older build drops `seriesID` from `todos.json`, the links survive here, and a to-do counts as in the series if either side says so.)*
- `RepeatRule` holds:
  - `frequency`: daily, weekly, monthly or yearly;
  - `interval: Int` (≥ 1);
  - `weekdays: Set<Int>` (weekly);
  - `monthlyMode`: on a day, or on the Nth weekday (monthly and yearly);
  - `month: Int` (yearly);
  - `anchor: DayDate`, the start date the "every N" counts from.
- Saved to `<root>/series.json`. If it's unreadable, it's moved aside the same way as `todos.json`.

### Pattern math (pure functions, self-tested)

- `RepeatRule.nextOccurrence(after: DayDate, calendar:) -> DayDate?` gives the first date after the given one that matches the rule. It counts intervals from `anchor`.
  - Weekly: the weeks are counted from the anchor's week, using the calendar's first weekday.
- If day D doesn't exist in a month (31, or 30 in February), the last day of that month is used (as in Outlook).
- "Last <weekday>" is the final one in the month.

### Making a to-do recurring

- The panel opens with defaults taken from the to-do's due date: Weekly, every 1 week, on that weekday; show it 0 days before; never ends.
- On Save, a new `Series` is created with:
  - `text` = the to-do's text;
  - `anchor` = the to-do's due date;
  - `lastCreatedDue` = the to-do's due date;
  - `createdCount` = 1.
  The to-do gets the `seriesID`. Its due date is not changed, even if it doesn't fit the pattern; the pattern applies from the next one on.
- For a to-do already in a series, the panel shows that series and includes a **Text** field for the series text. Save updates the series; to-dos already in the list are not changed.
- If Save changes the pattern, `anchor` moves to `lastCreatedDue`, so "every N" counts from the latest to-do. `createdCount` keeps counting, so "After N times" means N in total. *(My call.)*
- **Stop Repeating** deletes the series and clears `seriesID` from its to-dos, which then look and act like ordinary to-dos.

### Making the next to-do

`TodoStore.makeDueRecurrences(today:)` runs:
- at launch;
- in `dayMayHaveChanged` (midnight, wake, clock or time-zone change; already on the main thread);
- right after a series is saved.

For each series:
1. Let `next = rule.nextOccurrence(after: lastCreatedDue)`. Stop if there's none, or if the series' end rules it out.
2. **Catch-up, only for dates missed entirely:** while `next` is before today and the occurrence after it has a show date on or before today, advance `next` to it. This only happens after the app wasn't running (Mac off or asleep) across the to-do's due date. After two weeks away, only the newest occurrence due to show is made. *(My call: avoids the flood. Missed ones that were already created stay, as the user chose.)* In normal daily use, no date is ever skipped, even when the lead time is longer than the gap between dates.
3. If `next`'s show date is after today, stop.
4. **One upcoming:** if `lastCreatedDue` is after today, stop. It doesn't matter whether that to-do is still open, was checked off early, or was re-dated. *(My call: "one upcoming" follows the schedule, so moving or finishing a to-do never makes an extra one or skips one.)*
   Example: a daily series shown 3 days early. Each night, the next day's to-do appears. Lead times longer than the gap act like "the day before".
5. Otherwise add a to-do with the series text, due `next`, and `seriesID`. Set `lastCreatedDue = next` and add 1 to `createdCount`.

A `createdCount` that reaches `after(N)`, or a `next` later than `on(date)`, ends the series. The series is then deleted and its to-dos become ordinary.

### Tile

- A `↻` button (SF Symbol `arrow.triangle.2.circlepath`) on the top line, left of the moon.
  - Not in a series: secondary label color.
  - In a series: accent color, with a tooltip that describes the pattern, e.g. "Repeats every 3 weeks on Wednesday".
- Clicking it opens the Repeat panel as a popover, the same way the date picker opens. The panel layout:

```
Repeat:  ○ Daily ○ Weekly ○ Monthly ○ Yearly
Every [N] day(s)/week(s)/month(s)/year(s)
Weekly:  S M T W T F S toggles
Monthly: ● On day [D]   ○ On the [first▾] [Wednesday▾]
Yearly:  ● On [Month▾] [D]   ○ On the [first▾] [Wednesday▾] of [Month▾]
Show it [X] days before it's due
Ends: ● Never  ○ On [date]  ○ After [N] times
Text: [series text]           (only when already in a series)
[Stop Repeating]       [Cancel] [Save]
```

## Tests (`--self-test`)

- **Pattern math:**
  - daily every 1 and every 3;
  - weekly on Monday, and on Mon+Wed;
  - every 3 weeks on Wednesday;
  - monthly on day 31 in February;
  - first Wednesday and last Friday of the month;
  - yearly.
- **Making the next to-do:**
  - one upcoming at a time: daily with lead 1 and lead 3, run night by night for 10 nights, makes every date exactly once with none skipped; weekly with lead 10 the same;
  - checking off or re-dating the upcoming one doesn't make an extra one;
  - an edited pattern counts from the latest to-do;
  - links survive `seriesID` being dropped from todos.json;
  - missed ones stay open alongside the new one;
  - catch-up after 14 days away makes one;
  - ends after N, and on a date;
  - a renamed or deleted to-do leaves the series alone;
  - Stop Repeating keeps the to-dos as ordinary ones.
- **Saving:**
  - series.json round-trips;
  - an old todos.json without `seriesID` loads;
  - an unreadable series.json is moved aside.
- **Tile and panel:**
  - the two button looks;
  - the button sits left of the moon without squeezing the text;
  - Save in the panel creates a series and links the to-do;
  - the panel shows an existing series' settings.
- Self-tests never touch the real data folder or settings.

## Left to the builder

- The exact panel layout and controls, within the sketch.
- The file split (e.g. `RepeatRule.swift`, `Series.swift`, `RepeatPanel.swift`).
- How the tooltip describes each pattern.
