# levelUpYourLife

A native macOS app (SwiftUI) with three parts you switch between in the sidebar: **Study**, **Sport** and **Life**.
Free, no account needed, and your data stays on your Mac.

## ⬇️ Download (no Xcode needed)

**[Download levelUpYourLife for macOS (.dmg, 4.6 MB)](https://github.com/FlaviusA/StudyTrackerForPersonalUse/raw/main/download/levelUpYourLife-v5.dmg)**

- Requires **macOS 14 (Sonoma) or newer**. Works on Apple Silicon and Intel Macs.
- Version 5. The iPhone app isn't included in the download (it has to be built from Xcode, see below).

**Install**
1. Open the downloaded `.dmg` and drag **levelUpYourLife** onto the **Applications** folder.
2. Open it from Applications. macOS will say it *can't verify the developer*, because the app isn't notarized by Apple (that needs a paid developer account). Click **Done**.
3. Go to **System Settings → Privacy & Security**, scroll down and click **Open Anyway** next to the levelUpYourLife message, then confirm with your password.
4. From then on it opens normally.

**Update to a new version** – run `./update-app.command` from this repo (or double-click it in Finder). It asks whether to install from the repo's `download/` folder or from GitHub, checks the DMG's checksum, quits the app, replaces it in Applications and opens the new version. Your data isn't touched. Skip the question with `--local` or `--github`. Add `--force` to reinstall the same version.

**Optional: check the download** – in Terminal, run `shasum -a 256 ~/Downloads/levelUpYourLife-v5.dmg` and compare the result with [levelUpYourLife-v5.dmg.sha256](download/levelUpYourLife-v5.dmg.sha256).

## Study
- **Study Log** – log sessions with subject, start time and duration; edit, sort, group by day or subject.
- **Pomodoro** – focus / short break / long break timer with macOS alert sounds or your own uploaded sound; finished sessions can be logged automatically.
- **Tasks** – to-dos with a deadline date and time, overdue / due-soon highlighting, repeating tasks, export to Apple Reminders.
- **Calendar** – month view of events, task deadlines and exams; repeating events; events can also create tasks and go to Reminders; import from Apple Calendar (incl. Google/Outlook accounts added to the Mac) or a Google Calendar iCal link / .ics file.
- **Exams** – countdown per exam with a study-hours target, on-track / behind status and the daily study needed.
- **Time Stats** – day, week and month views with charts, by-subject breakdown and a study calendar.
- **Overview** – trends (time studied per day, studied vs wasted share), study, wasted-time and attendance stats.
- **Time Audit** – log time wasted on social media per week, weekly limit, and (experimental) import from a Screen Time screenshot.
- **Attendance** – per-subject attendance checkboxes with a minimum-attendance goal.
- **Grades** – weighted averages per subject.

## Sport
- **Overview** – active days, streak, totals per activity, per-day charts, recent activity and personal records.
- **Workouts** – save routines and log them with one click.
- **Push-ups / Pull-ups** – log reps (with quick +5 / +10 / +25).
- **Plank** – log hold time.
- **Running** – log distance and time, with pace.
- **Sports** – log any sport by name (football, tennis, gym…) and duration.
- Every entry can be edited or deleted.

## Life
- **Dashboard** – XP and levels, today at a glance, goals, a 14-day study/sport/wasted chart and insights.
- **Weekly Review** – week vs previous week, goals, highlights, what's coming up, personal notes, export as PDF.
- **Goals** – daily / weekly / monthly targets (or limits) with progress bars.
- **Habits** – daily check-ins with current and best streaks.
- **Spending** – log money spent per day (in lei) with a category (food, entertainment, clothes, transport, education, health, home & bills, gifts, coffee & snacks, other); totals for today / week / month, breakdown by category, daily totals shown in the Calendar, CSV export.

## Everywhere
- Pomodoro timer in the menu bar, notifications (Pomodoro, study nudge, wasted-time limit, goals, exams, weekly review).
- Backup and restore (File menu or Settings), CSV export (incl. spending), switchable time units.

Data is stored locally in `~/Library/Application Support/StudyTracker/` (folder name kept from the app's original name).

## iPhone app (optional)
A companion iPhone app (`Mobile/`, target **LevelUpYourLifeMobile**) shows your stats, goals and exam countdowns and lets you log study, sport and wasted time.
It syncs through a folder in iCloud Drive (no developer account needed):
- Turn it on in the Mac app: **Settings → iPhone → Sync with the iPhone app through iCloud Drive** (off by default).
- On the iPhone: **Sync → Link iCloud folder → iCloud Drive → levelUpYourLife**.

The Mac writes `data.json` (a copy of all data); the iPhone writes `iphone-inbox.json` (new entries), which the Mac imports. Each file has one writer, so the devices never overwrite each other.

## Build
Requires Xcode (macOS 14+ target) and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```sh
xcodegen generate
open LevelUpYourLife.xcodeproj
```

To build a shareable installer (`dist/levelUpYourLife-v<version>.dmg`, also copied to `download/`):

```sh
./make-dmg.sh          # current version
./make-dmg.sh --next   # raise the version by 1 first (1 → 2 → 3 ...)
```

The app is not notarized, so on first launch other Macs need: System Settings → Privacy & Security → **Open Anyway**.
