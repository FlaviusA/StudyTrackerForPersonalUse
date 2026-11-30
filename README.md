# Study Tracker

A native macOS app (SwiftUI) for tracking study time, tasks, attendance and time wasted.

## Features
- **Study Log** – log sessions with subject, start time and duration; edit, sort, group by day or subject.
- **Pomodoro** – focus / short break / long break timer with macOS alert sounds or your own uploaded sound; finished sessions can be logged automatically.
- **Tasks** – to-dos with a deadline date and time, overdue / due-soon highlighting.
- **Time Stats** – day, week and month views with charts, by-subject breakdown and a study calendar.
- **Overview** – trends (time studied per day, studied vs wasted share), study, wasted-time and attendance stats.
- **Time Audit** – log time wasted on social media per week, weekly limit, and (experimental) import from a Screen Time screenshot.
- **Attendance** – per-subject attendance checkboxes with a minimum-attendance goal.
- Export to CSV, switchable time units (h & min / hours / minutes / seconds).

Data is stored locally in `~/Library/Application Support/StudyTracker/`.

## Build
Requires Xcode (macOS 14+ target) and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```sh
xcodegen generate
open StudyTracker.xcodeproj
```

To build a shareable installer (`dist/StudyTracker-<version>.dmg`):

```sh
./make-dmg.sh
```

The app is not notarized, so on first launch other Macs need: System Settings → Privacy & Security → **Open Anyway**.
