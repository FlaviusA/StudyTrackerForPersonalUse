# levelUpYourLife

A native macOS app (SwiftUI) with two halves you switch between in the sidebar: **Study** and **Sport**.

## Study
- **Study Log** – log sessions with subject, start time and duration; edit, sort, group by day or subject.
- **Pomodoro** – focus / short break / long break timer with macOS alert sounds or your own uploaded sound; finished sessions can be logged automatically.
- **Tasks** – to-dos with a deadline date and time, overdue / due-soon highlighting.
- **Time Stats** – day, week and month views with charts, by-subject breakdown and a study calendar.
- **Overview** – trends (time studied per day, studied vs wasted share), study, wasted-time and attendance stats.
- **Time Audit** – log time wasted on social media per week, weekly limit, and (experimental) import from a Screen Time screenshot.
- **Attendance** – per-subject attendance checkboxes with a minimum-attendance goal.

## Sport
- **Overview** – active days, streak, totals per activity, per-day charts and recent activity.
- **Push-ups / Pull-ups** – log reps (with quick +5 / +10 / +25).
- **Plank** – log hold time.
- **Running** – log distance and time, with pace.
- **Sports** – log any sport by name (football, tennis, gym…) and duration.
- Every entry can be edited or deleted.

Export to CSV and switchable time units are available throughout.

Data is stored locally in `~/Library/Application Support/StudyTracker/` (folder name kept from the app's original name).

## Build
Requires Xcode (macOS 14+ target) and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```sh
xcodegen generate
open LevelUpYourLife.xcodeproj
```

To build a shareable installer (`dist/levelUpYourLife-<version>.dmg`):

```sh
./make-dmg.sh
```

The app is not notarized, so on first launch other Macs need: System Settings → Privacy & Security → **Open Anyway**.
