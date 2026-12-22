<div align="center">

<img src="docs/icon.png" width="128" alt="Perch icon: a round yellow bird sitting on a line">

# Perch

**A to-do list that lives in your Mac's menu bar.**

Type a sentence, get a task with a due date. See your whole day at a glance.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/panel-dark.png">
  <img src="docs/panel-light.png" width="384" alt="The Perch panel: a day line across the top, a text field reading 'Book flights next friday 6pm #Travel !medium', chips showing the date, list and priority it understood, and tasks grouped by Overdue, Today, Tomorrow and Next 7 days">
</picture>

</div>

## What it does

- **Opens from anywhere.** Click the menu bar icon or press <kbd>⌃</kbd><kbd>⌥</kbd><kbd>Space</kbd>. <kbd>Esc</kbd> puts you back where you were.
- **Understands dates as you type.** `Pay rent tomorrow 6pm` just works. If it reads a date you didn't mean, click the date to turn it back into text.
- **Sorts as you type.** Add `#home` for a list or `!high` for priority. New lists make themselves, each with its own colour.
- **Shows the shape of your day.** The line across the top fills as the day passes, with a dot for each timed task.
- **Reminds you.** Notifications have **Done**, **Snooze 1 hour** and **Tomorrow** buttons.
- **Keeps count.** The icon shows how many tasks are left today, and changes when one is overdue.
- **Stays on your Mac.** No account, no tracking, no network connection.

## Install

Needs **macOS 27** on **Apple silicon**.

1. Download `Perch.zip` from the [latest release](../../releases/latest) and unzip it.
2. Move **Perch** to your Applications folder and open it.
3. macOS will block it the first time, because Perch isn't notarised by Apple. Go to **System Settings → Privacy & Security**, scroll down and choose **Open Anyway**.

Perch has no Dock icon. Look for the circle near the clock.

## Things you can type

| You type | You get |
|---|---|
| `Pay rent tomorrow 6pm` | Tomorrow, 6 PM |
| `Send report by friday` | This coming Friday |
| `Dentist next friday 4pm` | Friday of next week, 4 PM |
| `Renew passport 14 jan` | 14 January |
| `Check the oven in 20 minutes` | 20 minutes from now |
| `Movie tonight` | Today, 8 PM |
| `Gym every day 7pm` | Repeats daily at 7 PM |
| `Standup every weekday 9am` | Repeats Monday to Friday |
| `Bins every monday` | Repeats weekly |
| `Rent 1 jan every month` | Repeats monthly |
| `Buy milk #home` | Goes in your Home list |
| `Send contract !high` | High priority (also `!medium` and `!low`) |

With no am or pm, 1 to 6 means afternoon and 7 to 11 means morning, or this evening if that time has already passed today.

## Keyboard

| Key | Action |
|---|---|
| <kbd>⌃</kbd><kbd>⌥</kbd><kbd>Space</kbd> | Open or close Perch |
| <kbd>↑</kbd> <kbd>↓</kbd> | Move through tasks |
| <kbd>Space</kbd> | Complete |
| <kbd>Return</kbd> | Edit |
| <kbd>Delete</kbd> | Delete |
| <kbd>→</kbd> / <kbd>←</kbd> | Open / close details: date, priority, list and notes |
| <kbd>Tab</kbd> | Finish a half-typed `#list` |
| <kbd>⌘</kbd><kbd>1</kbd> | Show everything |
| <kbd>⌘</kbd><kbd>2</kbd> to <kbd>⌘</kbd><kbd>9</kbd> | Show one list |
| <kbd>⌘</kbd><kbd>T</kbd> | Move to today |
| <kbd>⌘</kbd><kbd>Z</kbd> / <kbd>⇧</kbd><kbd>⌘</kbd><kbd>Z</kbd> | Undo / redo |
| <kbd>Esc</kbd> | Close |

## Build it yourself

You need Xcode 27.

```sh
git clone https://github.com/karthikeya-annamraju/perch.git
cd perch
open Perch.xcodeproj
```

Press <kbd>⌘</kbd><kbd>R</kbd> to run or <kbd>⌘</kbd><kbd>U</kbd> to test. `scripts/build-release.sh` runs the tests and makes `dist/Perch.zip`.

**How it's made:** SwiftUI for the interface, AppKit for the menu bar icon and floating panel, SwiftData for storage. The only dependency is [KeyboardShortcuts](https://github.com/sindresorhus/KeyboardShortcuts).

```
Perch/
  App/        launch, menu bar icon, panel, keyboard handling
  Models/     tasks, schedules, repeats
  Services/   storage, date parsing, reminders
  Views/      everything you see
  Design/     colour, motion, layout
PerchTests/   date parsing, repeats, reminders, undo, storage upgrades
```

Tasks are stored in `~/Library/Application Support/Perch`.

## Roadmap

- [x] Menu bar panel and global shortcut
- [x] Saving, editing and undo
- [x] Due dates, repeats and the day line
- [x] Reminders and live icon
- [x] Lists, priority and notes
- [ ] Settings, start at login, automatic backups

See [PLAN.md](PLAN.md) for the full plan and [CHANGELOG.md](CHANGELOG.md) for what changed in each version.

## Licence

[MIT](LICENSE)
