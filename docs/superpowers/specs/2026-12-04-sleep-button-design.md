# Sleep button on to-do tiles: design

Date: 2026-12-04
Status: draft for user review

## Intent

Let the user put off a to-do with one click instead of opening the date picker.

## Behavior (user decisions)

- Each to-do tile gets a sleep button with an icon.
- Clicking it moves the due date ahead by N days, counted **from the current due date** (not from today). An item a week overdue stays overdue after one click.
- N defaults to 2 and can be changed in settings.

## My calls

- **Icon and spot:** SF Symbol `moon.zzz`, borderless, on the tile's top line just left of the due date. Tooltip: "Sleep N days".
- **Settings:** the app has no settings window, so a "Sleep For ▸" submenu goes in the app menu (menu bar right-click and window right-click), next to Open at Login: 1, 2, 3, 5, 7 days, current one checked. Stored in `UserDefaults` under `sleepDays`, default 2.
- Tiles only show open to-dos, so done items never get the button.

## Approaches

1. Submenu in the existing app menu (chosen): no new window, matches Open at Login.
2. A Settings window: more room for future settings, but a whole window for one number.

## Tests (`--self-test`)

- Sleeping moves the due date by the setting from the current due date, including across a month end and from an overdue date.
- Default is 2; a changed setting is used and persists.
- The tile has the sleep button, and it sits left of the due date on the top line.
- The Sleep For submenu lists the choices with the current one checked.
