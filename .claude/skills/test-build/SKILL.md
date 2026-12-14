---
name: test-build
description: Use whenever building, running, testing or finishing a change to the levelUpYourLife Mac app in this repo (xcodebuild, a compile check, launching it, making the DMG with make-dmg.sh). Builds into the scratchpad and deletes the built levelUpYourLife.app afterwards so leftover copies don't block installing from the DMG. After every finished change, rebuilds download/levelUpYourLife-macOS.dmg, commits and pushes to GitHub.
---

# Building and testing levelUpYourLife

Leftover copies of `levelUpYourLife.app` make macOS pick the wrong copy and get in the way of installing from the DMG. **Every test build gets deleted and unregistered when testing is done, in the same turn.** That includes builds made only to check that the code compiles.

## Test / compile-check build

Build into the session scratchpad, not the repo's `build/`:

```sh
DD="<scratchpad>/dd"
xcodegen generate >/dev/null
xcodebuild -project LevelUpYourLife.xcodeproj -scheme LevelUpYourLife -configuration Debug \
  -derivedDataPath "$DD" build 2>&1 | grep -E "error|BUILD"
```

The app is at `$DD/Build/Products/Debug/levelUpYourLife.app`. Launch it from there if testing needs it. It shares data.json with the installed app, so don't make changes to real data while testing.

## Clean up (always, as soon as testing is done)

```sh
LSR=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
APP="$DD/Build/Products/Debug/levelUpYourLife.app"
pkill -f "$APP/Contents/MacOS/" 2>/dev/null   # quit the test copy if it's running
"$LSR" -u "$APP" 2>/dev/null
rm -rf "$DD"
```

These paths are outside the default sandbox, so run them with the sandbox disabled if they fail.

Then check that nothing is left behind:

```sh
"$LSR" -dump | grep -E "^path:.*levelUpYourLife.*\.app" | grep -v -e Trash -e /Applications/ | sort -u
```

Only `/Applications/levelUpYourLife.app` (the one the user installed) should remain. If an old copy from the repo's `build/` or an old scratchpad shows up, unregister it and delete it too. Never touch `/Applications/levelUpYourLife.app` or the Trash.

## After every change: rebuild the download DMG and push (always)

When a change to the app is finished and compiles, without being asked again:

1. Commit the change itself (as the user, per `commit-as-me`) with a message in the repo's style, e.g. `Pomodoro: ...`.
2. Run `./make-dmg.sh` so `download/levelUpYourLife-macOS.dmg` (and its `.sha256`) has the new app. Run it with the sandbox disabled if `hdiutil` fails.
3. Commit the rebuilt DMG separately: `Rebuild the downloadable DMG with <feature>`.
4. `git push` to `origin` (the `main` branch, GitHub FlaviusA/StudyTrackerForPersonalUse).
5. Run the leftover-copy check above and report what was pushed.

The user gave standing permission for steps 1–4 in this repo (2026-12-14). No need to ask first.

## Release DMG

Run `./make-dmg.sh`. It builds Release into `build/`, packages `dist/levelUpYourLife-<version>.dmg`, copies it to `download/levelUpYourLife-macOS.dmg` with its `.sha256`, and **deletes and unregisters its own built .app** afterwards. Don't open or mount the DMG as part of testing. If you do mount it, detach it with `hdiutil detach` before finishing.

Commits that go with a DMG rebuild follow the `commit-as-me` skill (the commit is by the user only, with no Claude lines).
