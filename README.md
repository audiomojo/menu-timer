# Alarm Timer

A small macOS menu bar app for timers and alarms. Type `5m Tea` or `9:30am Standup`, press Return, and a countdown tile appears in a floating window. The soonest countdown also shows in the menu bar.

Requires macOS 13 (Ventura) or later.

## Using it

Click the timer icon in the menu bar to show or hide the window. Type an entry in the field and press Return (or click **Start**).

### What you can type

| Type | Examples | Result |
| --- | --- | --- |
| Duration | `5m`, `90s`, `1h30m`, `1h 30m`, `2 hours`, `20` (plain number = minutes) | Timer that counts down from now |
| Clock time | `9:30am`, `2pm`, `14:30`, `9:30` | Alarm at the next time that clock reading comes up |

- Text after the time becomes a label: `5m Flip Pancakes`, `3pm Call Sam`.
- A time without am/pm (`9:30`) means whichever 9:30 comes next.
- A time that has already passed today goes off tomorrow.
- Entering something that would go off at the same second as a running timer is ignored (you'll hear a beep).

### Drag a meeting from Outlook

Drag a meeting from Outlook's calendar onto the window to set an alarm for its start time, labeled with the meeting's subject. The tiles are outlined while a meeting is over the window. Meetings that have already started and all-day events are skipped.

### When time's up

The tile flashes red and the alarm sound repeats until you click anywhere in the window. Clicking clears the finished timers. Use the circled **×** on a tile to cancel a timer early.

### Menus and settings

Right-click (or Control-click) the menu bar icon for:

- **Stop All** – cancel every timer
- **Sound** – pick from 10 alarm sounds (each plays as a preview)
- **Tile Size** – Small, Medium or Large
- **Open at Login** – on by default after the first launch
- **Quit Alarm Timer**

Right-clicking the window offers **Sound** and **Tile Size** too.

### Sticky windows

The window snaps into place when you let go of it:

- **Screen edges:** within about 12 points of the left, right, top or bottom of the screen, it snaps flush against that edge.
- **To Do List:** dropped against [To Do List](../taskbar-todo-list)'s window, it snaps flush to its bottom, top or side and stays attached. The two windows also line up along their edges.
- **Following:** an attached window follows when the other one moves or changes size. For example, with To Do under this window, adding a timer pushes To Do down. It stops at the edge of the screen rather than going off it.
- **Detaching:** each window still moves on its own; drag an attached window away to detach it.
- **Reopening:** at launch the window returns to its last spot only if it fits entirely on a screen. Otherwise it goes to the upper right of the main screen, or just under To Do if To Do is already there.

The two apps tell each other where their windows are with system notifications. Each moves only its own window, so no extra permissions are needed. Either works alone.

### Things it remembers

- Running timers survive quitting, restarts and reboots. A timer that ran out while the app was closed rings when it opens again.
- The window's position and width (if that spot is still fully on a screen), and what it's snapped to. Its height always fits the tiles.
- Your sound and tile size choices.

## Building

You need the Swift toolchain (the Xcode Command Line Tools are enough).

```sh
./build.sh          # builds AlarmTimer.app in the project folder
./build.sh --run    # builds and opens it
./install.sh        # builds, runs the self-test, and installs to /Applications
```

`install.sh` also puts a copy of the app and a zip of it in `install/` (not committed), quits any running copy, and opens the newly installed one.

### Tests

There's no Xcode project, so tests are built into the app:

```sh
AlarmTimer.app/Contents/MacOS/AlarmTimer --self-test
```

They cover entry parsing, countdown formatting, the timer list, saving and restoring timers, reading Outlook meetings, window sizing, and sticky-window snapping and following. `install.sh` runs them and stops if any fail.

To check by hand with To Do List running: drop To Do just under this window and add a timer; To Do should move down with it.

## Project layout

| Path | What's there |
| --- | --- |
| `Sources/AlarmTimer/` | The app's Swift source |
| `EntryParser.swift` | Turns typed text into a timer or alarm |
| `TimerModel.swift` | Running timers, the clock, ringing, and saving |
| `TimerWindowController.swift` | The floating window and its placement |
| `TimerRowView.swift`, `CountdownView.swift` | One countdown tile |
| `OutlookMeeting.swift`, `MeetingDropView.swift` | Outlook drag and drop |
| `AppDelegate.swift` | Menu bar icon and menus |
| `AlarmSound.swift`, `TileSize.swift`, `LoginItem.swift` | Settings |
| `WindowDock.swift` | Sticky windows: snapping and following To Do List (same file in both repos) |
| `SelfTest.swift`, `SelfTest+Dock.swift` | The `--self-test` checks |
| `icon/` | App icon and the script that draws it (`make-icon.sh`) |
| `Info.plist` | App bundle settings (runs as a menu bar app with no Dock icon) |
