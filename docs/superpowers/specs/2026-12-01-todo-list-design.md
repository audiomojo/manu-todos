# To Do List: design

Date: 2026-12-01
Status: draft for user review (approach 1 approved; open questions answered)

## Intent

A simple macOS menu bar to-do list, a sibling of `../taskbar-alarm-timer` (Alarm Timer), built the same way and with the same foundations (floating window of tiles, menu bar icon, open at login, everything survives quits/restarts/reboots, built-in self-test).

Each to-do carries what's needed to act on it: emails that need a reply (dragged from New Outlook, reopened in Outlook so the user can hit Reply) and related files (dragged from Finder, opened with a click). Border color shows urgency at a glance.

## Goals

- Add a to-do by typing a description; due date defaults to today.
- Change the due date; edit the description.
- Drag an email from **New Outlook** onto the window; later click it to open that email in Outlook and Reply.
- Drag files onto the window; later click to open them in their default app.
- Border: **green** due ≥ 1 day out, **yellow** due today, **red** past due. Recolors on its own at midnight.
- Check off a to-do: it leaves the window and goes to a **Done** list in the menu bar icon's menu; picking it there marks it not done and the tile comes back (with its attachments).
- Durable across quit, restart, reboot.

## Non-goals

- No notifications, sounds, or reminders (colors do that job).
- No sync to other devices, no sharing.
- No priorities, tags, projects, subtasks, recurrence, or times of day (due date only).
- Does not modify dropped files; never moves or deletes the user's originals.
- No legacy-Outlook or Apple Mail–specific support beyond what falls out naturally.

## Anti-goals (failure even if it "works")

- Clicking an email opens Apple Mail (or prompts Mail setup) instead of Outlook.
- A reply from the opened email goes to the wrong people or loses threading.
- To-dos, attachments, or saved emails lost on quit/reboot.
- File links break because the file was moved or renamed.

## Constraints

- macOS 13+, Swift Package Manager, AppKit; no Xcode project (same as Alarm Timer). Command Line Tools only.
- `LSUIElement` menu bar app (no Dock icon).
- User runs **New Outlook for Mac** (16.115, `IsRunningNewOutlook = 1`). New Outlook has essentially no AppleScript and no public "open message by ID".

## What we verified about New Outlook (spike, 2026-12-01)

A throwaway probe app received a New Outlook message drag. Findings:

- The drag carries `com.microsoft.kOlxMessagePasteboardType` (a keyed-archive of internal `OhxRecordUID`/HxID values) — opaque, no public way to open a message with it. **Not used.**
- The drag carries an **`NSFilePromiseReceiver`-compatible file promise** for `<Subject>.eml` (suggested filename present; promise content type `public.file-url`).
- **Gotcha:** the promise is cancelled (`NSCocoaErrorDomain 3072`) if the receiver reads the pasteboard item's data types (e.g. iterating `pasteboardItems` and calling `data(forType:)`/`string(forType:)`) before calling `receivePromisedFiles`. Calling `readObjects(forClasses: [NSFilePromiseReceiver.self])` and `receivePromisedFiles(atDestination:options:operationQueue:)` first, without touching other types, **works**. The `.eml` arrived in a folder under `~/Library/Application Support/`.
- Drag source operation mask offered: `.copy`.
- The `.eml` is a full RFC 822 message (Message-ID, Thread-Index, Exchange headers).
- `open -a "Microsoft Outlook" file.eml` opens it in New Outlook, and **Reply works**: user checked the reply draft — To is the original sender, From is their work account, subject is "RE: <subject>". Double-clicking instead opens Apple Mail (default handler) — so the app must always open with Outlook explicitly.

## Approaches considered

1. **Native Swift/AppKit menu bar app, same structure as Alarm Timer** — chosen. Reuses known patterns (panel, login item, build/install scripts, self-test) and is the only option that can receive New Outlook's file-promise drag.
2. Electron / web app — rejected: can't reliably receive New Outlook's native file promise; heavier; diverges from the sibling tool.
3. Outlook web add-in — rejected: requires Microsoft add-in deployment/auth, lives inside Outlook, and can't hold Finder files.

User approved approach 1.

## Design

### Window

Floating panel like Alarm Timer (titled, closable, resizable, remembers position and width; height fits tiles up to a sensible max, then scrolls).

```
 ┌───────────────────────────────────────────┐
 │ [ Add a to-do…                    ] [Add] │
 ├───────────────────────────────────────────┤
 │ ┃red┃ ☐ Send Q4 numbers to Acme   Nov 28 │
 │       ✉ Quarterly update   📄 Q4.xlsx    │
 ├───────────────────────────────────────────┤
 │ ┃yel┃ ☐ Review contract             Today │
 │       📄 Contract-v3.pdf                  │
 ├───────────────────────────────────────────┤
 │ ┃grn┃ ☐ Book flights               Dec 4  │
 └───────────────────────────────────────────┘
```

- **Entry field + Add**: Return or Add creates a to-do with the typed description, due today. Empty input does nothing.
- **Tile**: checkbox, description, due date, attachment chips beneath. Border color per the rule above, computed from the local calendar day (not 24-hour offsets).
- **Due date label**: "Today", "Tomorrow", weekday for the next 6 days, else short date (e.g. "Nov 28", with year if not this year). Clicking it opens a popover calendar (`NSDatePicker`, graphical, date only).
- **Edit description**: double-click → inline edit; Return/click-away commits; Escape cancels; empty commit reverts.
- **Order**: by due date ascending (overdue first); ties by creation time.
- **Empty state**: a placeholder tile ("Nothing to do — type above or drop an email").
- **Midnight**: a timer fires at the next local midnight (and on wake from sleep / significant time change) to recolor and relabel.

### Attachments

- Three attachment kinds: **email**, **file** (linked Finder file), **saved copy** (app-owned copy of something that had no file on disk). Chips: `✉ <email subject>` for emails, `📄 <file name>` for files and saved copies. Click opens; a small × removes the attachment (asks no confirmation; removing an email deletes its saved `.eml`).
- **Drop targets**:
  - On a tile → attach to that to-do.
  - On the entry field or empty window area → create a new to-do (due today) and attach. Description = email subject for an email; file name (without extension) for a file. If several items are dropped together onto empty area, one to-do is made, named from the first item, with all attached.
  - While dragging, highlight the tile or window area that will receive the drop.
- **Email (New Outlook)**: receive via `NSFilePromiseReceiver` into `~/Library/Application Support/TodoList/emails/<uuid>/`, observing the gotcha above. Store subject (from suggested filename, or parsed `Subject:` header — builder's choice) and the file path. Opening: `NSWorkspace.open([url], withApplicationAt: <Outlook URL>)` (equivalent of `open -a "Microsoft Outlook"`). If Outlook isn't installed, fall back to default handler.
- **Files**: Finder drags as file URLs. Store a **security-scoped-free bookmark** (`URL.bookmarkData()`; app isn't sandboxed) plus last-known path and display name. Opening resolves the bookmark (refreshing stale bookmarks) and uses `NSWorkspace.open`. If unresolvable, chip shows as missing (dimmed) and clicking beeps / shows "File not found".
- **Saved copies** (user decision): any other file-promise drag — e.g. an attachment dragged out of an Outlook email, an image from a browser — is received into `…/TodoList/copies/<uuid>/` and attached as a saved copy. Opens with its default app. Deleted when the attachment is removed, or when its to-do is purged from Done.
- **Telling drops apart** (must respect the cancellation gotcha — decide from the promise's suggested filename / `NSFilePromiseReceiver.fileNames`/`fileTypes` before receiving, not by reading other pasteboard data): a promised file ending `.eml` → email (this includes a message dragged from Apple Mail; it still opens in Outlook); any other promised file → saved copy; file URLs → file. File URLs take precedence when a drag offers both.
- Plain text drags (non-file, non-email) are ignored.

### Done list

- Checking the checkbox marks done (records `completedAt`) and the tile disappears. No tile for done items anywhere in the window.
- The menu bar icon's menu has a **Done** submenu: done items newest-first, each showing description (and due date). Choosing one marks it not done; it reappears in the window with its attachments.
- Done items older than 30 days (by `completedAt`) are purged at launch and at midnight, deleting their saved `.eml` folders.
- Submenu shows "No done items" when empty.

### Menu bar icon

- Shows a checklist-style symbol plus a count of to-dos that are overdue or due today (no number when zero). The count/symbol is red when anything is overdue.
- Left-click: show/hide the window (as Alarm Timer).
- Right-click / Control-click menu: **Done ▸**, **Open at Login** (on by default after first launch, same as Alarm Timer's `LoginItem`), **Quit To Do List**.

### Persistence

- `~/Library/Application Support/TodoList/todos.json` holds all to-dos (open and done) with attachments; written atomically on every change. Corrupt/missing file → start empty (move a corrupt file aside as `todos.json.bad` rather than overwrite it).
- Saved emails under `…/TodoList/emails/<uuid>/`; saved copies under `…/TodoList/copies/<uuid>/`. Purge and attachment removal delete these folders.
- Window frame in `UserDefaults` (as Alarm Timer).
- Deleting a to-do isn't a feature; to-dos leave only via Done + 30-day purge. (Builder may add a "Delete" in a tile's right-click menu if trivial — it should delete saved emails too.)

### Data model (sketch)

```
Todo { id: UUID, text: String, due: DateOnly (yyyy-MM-dd), createdAt: Date,
       completedAt: Date?, attachments: [Attachment] }
Attachment { id: UUID, kind: email | file | savedCopy, title: String,
             storedPath: String?           // email / savedCopy: app-owned file
             bookmark: Data?, lastPath: String? }  // file
```

Due dates are stored as calendar dates (not instants) so time-zone changes don't shift them.

### Project layout & build

Mirror Alarm Timer: `Package.swift` (executable target `TodoList`), `Sources/TodoList/`, `Info.plist` (`LSUIElement`, bundle id `local.todolist`, display name "To Do List"), `build.sh`, `install.sh` (build → `--self-test` → install to `/Applications`, copy + zip in `install/`), `icon/` with a generated icon, `README.md`, `.gitignore`. Initialize a git repo.

### Tests (`--self-test`)

Cover: urgency color by day (including midnight boundary and time-zone shift), due-label formatting, sorting, model add/edit/complete/uncomplete/purge, JSON save/restore round trip (including corrupt file handling), attachment add/remove deleting saved emails and saved copies, drop classification (promised `.eml` vs other promise vs file URL), bookmark resolution for a moved temp file, `.eml` subject extraction. Drag-and-drop and opening in Outlook are verified manually (checklist in README).

## Left to the builder

- Exact visual styling (fonts, tile size, chip look, colors' exact shades) — should feel like Alarm Timer.
- Icon design.
- Max window height before scrolling.
- Whether subject comes from the promised filename or the `.eml` header (header preferred if easy; filename sanitization loses characters).
- Small affordances like Delete in a context menu.
