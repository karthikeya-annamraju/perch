# Perch: a personal to-do app for the Mac menu bar

*("Perch" is a working name: it sits at the top of your screen. Easy to change.)*

## 1. The idea

An icon lives in the menu bar, at the top right of the screen near the clock. Click it, or press a shortcut from any app, and a panel drops down showing what needs doing and when. Add a task by typing a sentence, tick things off, and press Esc to get back to work.

**Three rules for every decision**

1. **Fast:** adding a task takes under 5 seconds and never needs the mouse.
2. **Glanceable:** you know what's due today within a second of opening it, or from the icon alone.
3. **Yours:** the look, the shortcuts and the grouping fit you. There are no accounts and no team features.

## 2. Tech stack

| Part | Choice | Why |
|---|---|---|
| Language and UI | Swift 6 + SwiftUI | Native blur, glass, animation and SF Symbols; light enough to run all day |
| Menu bar and panel | AppKit `NSStatusItem` + custom `NSPanel` | Full control over shape, animation and keyboard focus. SwiftUI's simpler `MenuBarExtra` limits all three |
| Storage | SwiftData, on your Mac | Works offline, little code |
| Reminders | `UserNotifications` | Native banners with Done and Snooze buttons |
| Date parsing | A small custom parser | Understands "tomorrow 5pm" and "every monday" offline, and every rule can be tested |
| Global shortcut | `KeyboardShortcuts` (open-source Swift package) | Lets you record your own shortcut; the only planned dependency |
| Start at login | `SMAppService` | Apple's built-in way |

**Why not Electron or Tauri?** They suit cross-platform apps. This one is Mac-only, and its appeal depends on feeling native. Electron would also keep a whole browser engine in memory for a small panel.

**Target:** macOS 27, Apple silicon. Your Mac already has Xcode 27.2 and Swift 6.4, so there is nothing to install.

## 3. Features

### Version 1: something you use every day

**Menu bar icon**
- Shows the number of tasks left today, including overdue ones
- Changes when something is overdue, and shows a checkmark when you're clear
- Left-click opens the panel; right-click gives Settings and Quit
- No Dock icon

**Quick add**
- Press `⌃⌥Space` anywhere (changeable), type and hit Return
- Understands plain text: `Pay rent tomorrow 6pm #home !high`
- Highlights the date, list and priority as you type, so you can catch a misread before saving

**Task list**
- Grouped into Overdue, Today, Tomorrow, Next 7 days, Later and No date
- Friendly due labels: "in 2 hours", "Tomorrow, 6 PM", "3 days late"
- Tick off, edit in place, reschedule, delete, undo
- Completed tasks tuck into a collapsed section

**Task details:** title, notes, due date with optional time, priority, one list, repeat (daily, weekdays, weekly, monthly)

**Reminders:** a notification at the due time, for tasks that have one, with Done, Snooze 1 hour and Tomorrow buttons

**Lists:** your own, such as Work, Home or Ideas, each with a colour and symbol

**Keyboard:** `↑↓` move, `Space` complete, `Return` edit, `⌘T` due today, `⌘Z` undo, `Esc` close

**Safety:** automatic daily local backup, plus export to JSON

### Version 2: the personal touches

- **Themes:** accent colours, panel backgrounds and icon styles
- **Focus mode:** pin one task, with its name and a timer in the menu bar
- **Subtasks** for bigger jobs
- **Search** across everything, including completed tasks
- **Progress:** a daily ring, a streak and a weekly look back
- **Morning nudge:** one notification with today's plan
- **Calendar strip:** today's events beside your tasks (read-only)

### Later, only if you miss them

- Desktop widget
- Siri and Shortcuts actions
- iPhone app with iCloud sync (needs a paid Apple Developer account)
- AI help, such as splitting a big task into steps

### Leaving out

Accounts, sharing, web version, attachments, complex projects. Each would slow down the thing that matters.

## 4. Look and feel

**Direction: calm glass.** A floating translucent panel that picks up your wallpaper, with a warm sunlight accent and generous spacing. A thin day line across the top shows how much of today has gone and when timed tasks fall.

```
              ▼ menu bar icon  ◔ 4
  ╭──────────────────────────────────────╮
  │  Tuesday                         ◔   │
  │  4 left today                   3/7  │
  │                                      │
  │  ＋  Add a task…             ⌃⌥Space │
  │                                      │
  │  OVERDUE                             │
  │  ○  Send invoice          1 day late │
  │                                      │
  │  TODAY                               │
  │  ○  Review designs        in 2 hours │
  │  ○  Call the bank               5 PM │
  │  ○  Gym                        ↻ 7 PM│
  │                                      │
  │  TOMORROW                            │
  │  ○  Pay rent                    6 PM │
  │                                      │
  │  ›  3 completed                      │
  │                                      │
  │  All   ● Work   ● Home   ● Ideas   ⚙ │
  ╰──────────────────────────────────────╯
```

- **Size:** about 380 pt wide; height grows with content, then scrolls
- **Type:** SF Pro Expanded for the header, SF Pro for tasks
- **Colour:** neutral base plus your accent. Red is used only for overdue, so it always means something
- **Motion:** the panel springs from the icon; completing a task fills the circle, draws the tick, and slides the row away
- **Reward:** clearing the day gets a short, quiet celebration. Sound is optional
- **Dark and light** both designed properly, and the Reduce Motion and Reduce Transparency settings respected

## 5. How it's put together

```
Perch/
  App/            startup, menu bar icon, panel, shortcut
  Models/         TaskItem, TaskList, RepeatRule
  Services/       TaskStore, DateParser, ReminderScheduler, Backup
  Views/          Panel, QuickAdd, TaskRow, TaskDetail, Settings
  Design/         colours, type, spacing, animations
PerchTests/       date parsing, repeats, grouping
```

**TaskItem:** id, title, notes, dueDate, hasTime, priority, list, repeatRule, createdAt, completedAt, sortOrder

`hasTime` is separate so that "due Friday" is never treated as "due Friday at midnight" and marked late too early.

## 6. Build order

Each step ends with something you can open and try.

| Step | What gets built | Done when |
|---|---|---|
| 1. Shell | Icon, floating panel, global shortcut | It opens over any app, takes typing, and closes on Esc or an outside click |
| 2. Core | Saving, add, complete, edit, delete, undo | Tasks survive a restart |
| 3. Dates | Text parsing, grouping, labels, repeats | Parser and repeat tests pass |
| 4. Reminders | Notifications, snooze, live icon count | A reminder arrives, and Snooze works with the panel closed |
| 5. Lists and priority | `#home`, `!high`, colours, notes | Tasks can be sorted into your own lists |
| 6. Polish | Final pass on animation, dark and light | It looks good enough that you want to open it |
| 7. Settle in | Settings, start at login, backup, app icon | It lives in Applications and starts with your Mac |

Then use it for a week before choosing from Version 2. What annoys you will be a better guide than this list.

## 7. Tricky parts

- **Panel focus:** typing in a floating panel without disrupting the app behind it is fiddly, so it comes first.
- **Ambiguous dates:** "Friday" typed on a Friday, or "at 5" with no am/pm. Pick one sensible rule for each, and show the result before saving.
- **Notifications and signing:** these can misbehave in unsigned builds. Sign with your Apple ID in Xcode and test early in step 4.
- **Shortcut clash:** Spotlight on this Mac already uses `⌥Space`, so the default is `⌃⌥Space`. It can be changed in Settings (step 7).
- **Notch crowding:** macOS can hide menu bar icons when space runs out. The shortcut still opens the panel.

## 8. Your call

The plan uses these defaults unless you say otherwise:

1. **Location:** the menu bar at the top, not the Dock at the bottom.
2. **Style:** calm glass. Alternatives: bold and colourful, or a minimal terminal look.
3. **Devices:** this Mac only, with no phone sync.
