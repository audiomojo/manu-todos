# To Do List

A small macOS menu bar to-do list. Type a to-do, drop in the email you need to answer and the files you'll need, and the tile's border tells you how urgent it is. A sibling of [Alarm Timer](../taskbar-alarm-timer).

Requires macOS 13 (Ventura) or later.

## Using it

Click the checklist icon in the menu bar to show or hide the window. Type a description in **Add a to-do…** and press Return (or click **Add**). New to-dos are due today.

### Due dates and colors

| Border | Means |
| --- | --- |
| Green | Due tomorrow or later |
| Yellow | Due today |
| Red | Past due |

- Click the date on a tile ("Today", "Tomorrow", "Fri", "Dec 8") to pick a new one.
- Click the moon next to the date to put a to-do off: it moves the due date 2 days later (counted from its current due date, so a long-overdue item can stay red). Change the number of days in **Sleep For ▸**.
- Tiles are ordered by due date, overdue first.
- Colors update by themselves at midnight, after the Mac wakes, and when the clock or time zone changes.

### Repeating to-dos

Click the **↻** on a tile to make that to-do repeat, Outlook style:

| Repeat | Options |
| --- | --- |
| Daily | Every N days, on the days of the week you pick (e.g. untick S and S for no weekend to-dos) |
| Weekly | Every N weeks, on one or more weekdays |
| Monthly | Every N months, on day D, or on the first/second/third/fourth/last weekday |
| Yearly | On a month and day, or on e.g. the first Monday of September |

- **Show it X days before it's due** – the next to-do appears just after midnight that many days early (or when the Mac wakes).
- **Ends** – never, on a date, or after N to-dos.
- A series only ever has one upcoming to-do. Missed ones stay (red) until you check them off or delete them. After the Mac's been off for a while, you get the newest one, not one per missed day.
- New to-dos copy the text, not attachments.
- The ↻ is faint on a one-off to-do and in your accent color on one that repeats; hover it to see the pattern.
- Click a repeating to-do's ↻ to change the pattern or the text for new ones, or **Stop Repeating**. To-dos already in the list stay as they are.
- Renaming, re-dating or deleting one to-do only changes that one.

### Emails and files

Drag onto a **tile** to attach to that to-do, or onto an **empty part of the window** to make a new to-do named after what you dropped.

| Drop | Shows as | Clicking it |
| --- | --- | --- |
| An email from Outlook (or Apple Mail) | envelope + subject | Opens the email in **Outlook**, ready to Reply |
| A file from Finder | document + file name | Opens the file. It's a link, so it still works after you move or rename the file |
| An attachment dragged out of an email, an image from a browser | document + file name | Opens the app's own saved copy |

- Emails are saved as `.eml` copies and always opened with Outlook, even though Mail is the Mac's default for `.eml` files. Reply goes to the original sender in the same thread.
- A linked file that's been deleted or moved to the Trash shows dimmed; clicking it beeps.
- Apps, scripts, installers, archives and link files ask before opening (**Show in Finder**, **Open**, or **Cancel**), so a disguised email attachment can't run on one click. Saved copies are marked as downloaded, so macOS checks them too, and each chip shows the file's real icon.
- The **×** on an attachment removes it (and deletes the app's saved copy, never your own files).

### Editing and finishing

- Double-click a description, or right-click the tile and choose **Edit**, to change its text. The box grows to show all of it. Return or clicking anywhere else in the window saves; Escape cancels.
- Right-click a tile for **Delete**.
- Tick the checkbox when it's done. The tile disappears.

### Menu bar

The icon shows how many to-dos are due today or overdue, in red if any are overdue. Right-click (or Control-click) it for:

- **Done ▸** – everything you've checked off, newest first. Choose one to mark it not done; its tile comes back with its attachments. Done items are deleted for good after 30 days.
- **Open at Login** – on by default after the first launch
- **Sleep For ▸** – how many days the moon button puts a to-do off: 1, 2 (default), 3, 5 or 7
- **Quit To Do List**

### Sticky windows

The window snaps into place when you let go of it:

- **Screen edges:** within about 12 points of the left, right, top or bottom of the screen, it snaps flush against that edge.
- **Alarm Timer:** dropped against Alarm Timer's window, it snaps flush to its bottom, top or side and stays attached. The two windows also line up along their edges.
- **Following:** an attached window follows when the other one moves or changes size. For example, To Do under Alarm Timer slides down when a timer is added. It stops at the edge of the screen rather than going off it.
- **Detaching:** each window still moves on its own; drag an attached window away to detach it. Clicking the menu bar icon on another display also detaches it.
- **Reopening:** at launch the window returns to its last spot only if it fits entirely on a screen. Otherwise it goes to the upper right of the main screen, or just under Alarm Timer if Alarm Timer is already there.

The two apps tell each other where their windows are with system notifications. Each moves only its own window, so no extra permissions are needed. Either works alone.

### Things it remembers

Everything survives quitting, restarts and reboots: to-dos, done items, attachments, the Sleep For setting, and the window's position and width (its height fits the tiles).

Data lives in `~/Library/Application Support/TodoList/`:

| Path | What's there |
| --- | --- |
| `todos.json` | All to-dos. If it's ever unreadable it's moved to `todos.json.bad` and the app starts empty |
| `series.json` | Repeating series. Same safety: an unreadable one is moved to `series.json.bad` |
| `emails/<id>/` | Saved emails |
| `copies/<id>/` | Saved copies of dropped attachments |

## Building

You need the Swift toolchain (the Xcode Command Line Tools are enough).

```sh
./build.sh          # builds TodoList.app in the project folder
./build.sh --run    # builds and opens it
./install.sh        # builds, runs the self-test, and installs to /Applications
```

`install.sh` also puts a copy of the app and a zip of it in `install/` (not committed), quits any running copy, and opens the newly installed one.

### Tests

```sh
TodoList.app/Contents/MacOS/TodoList --self-test
TodoList.app/Contents/MacOS/TodoList --snapshot window.png [--dark]   # draws the window with sample to-dos
TodoList.app/Contents/MacOS/TodoList --snapshot-repeat repeat.png [--yearly] [--dark]   # draws the Repeat panel
```

The self-test covers dates and colors, the to-do store and saving, email subjects, file links, sorting drops, and tile layout and renaming. `install.sh` runs it and stops if anything fails.

### Manual checks

Drag and drop and opening in Outlook can't be self-tested. After changes there, check:

1. Add a to-do: yellow, "Today". Set it to tomorrow: green. Set it to yesterday: red and at the top.
2. Drag an Outlook email onto empty window space: new to-do named after the subject. Click the envelope: opens in Outlook (not Mail) with Reply.
3. Drag a Finder file onto a tile; it opens. Rename it in Finder; it still opens. Move it to the Trash; the chip dims and clicking beeps.
4. Drag an attachment out of an Outlook email onto a tile; it opens.
5. Double-click a description to rename it. Tick it off: it disappears and shows under **Done**. Choose it there: it comes back with its attachments.
6. The menu bar count matches the yellow and red tiles and turns red with an overdue to-do.
7. Quit and reopen: everything is back, window in the same place.
8. Leave the Mac asleep past midnight: colors and dates are right on wake.
9. With Alarm Timer running, drop To Do just under it: it snaps flush. Add a timer: To Do moves down with it. Drag To Do away: it no longer follows.
10. Drop the window near a screen edge: it snaps to it. Quit and reopen both apps: each comes back in place, still attached.

## Project layout

| Path | What's there |
| --- | --- |
| `Sources/TodoList/` | The app's Swift source |
| `DayDate.swift` | Due dates, urgency colors, "Today"/"Fri"/"Dec 8" labels |
| `Todo.swift`, `TodoStore.swift` | To-dos, attachments, saving, Done and the 30-day purge |
| `EmailFile.swift` | Reads a saved email's subject |
| `FileLink.swift` | Links to Finder files that survive moves and renames |
| `DropReceiver.swift`, `DropClassifier.swift`, `DropTargetView.swift` | Drag and drop, including New Outlook's emails |
| `AttachmentOpener.swift` | Opens emails in Outlook and everything else in its default app |
| `TodoWindowController.swift`, `TodoTileView.swift`, `AttachmentChip.swift` | The window and its tiles |
| `AppDelegate.swift`, `StatusMenu.swift`, `LoginItem.swift` | Menu bar icon, Done menu, day rollover, Open at Login |
| `SleepSetting.swift` | The Sleep For setting and its menu |
| `RepeatRule.swift`, `Series.swift`, `RepeatPanel.swift` | Repeating to-dos: pattern math, series, the ↻ panel |
| `WindowDock.swift` | Sticky windows: snapping and following Alarm Timer (same file in both repos) |
| `SelfTest*.swift` | The `--self-test` checks and `--snapshot` |
| `icon/` | App icon and the script that draws it (`make-icon.sh`) |
| `docs/superpowers/` | Design and implementation plan |

### Note on New Outlook drags

New Outlook hands over an email as a *file promise* for a `.eml`. It cancels the promise if anything else on the drag is read first, so `DropReceiver` checks only which types are present, receives the file, and classifies it by its real filename afterwards.
