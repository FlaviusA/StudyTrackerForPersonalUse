#!/bin/zsh
# Installs the newest levelUpYourLife, either from this repo's download/ folder or from GitHub:
# finds the newest levelUpYourLife-v<N>.dmg, checks it, quits the app, replaces
# /Applications/levelUpYourLife.app and opens it.
# Your data (~/Library/Application Support/StudyTracker) is not touched.
#
#   ./update-app.command            asks where to install from
#   ./update-app.command --local    from the download/ folder next to this script
#   ./update-app.command --github   from GitHub
#   add --force                     to reinstall even if you already have that version
#
# Can also be double-clicked in Finder (it opens in Terminal and asks).
set -euo pipefail

REPO="FlaviusA/StudyTrackerForPersonalUse"
GITHUB_BASE="https://raw.githubusercontent.com/$REPO/main/download"
LOCAL_DIR="${0:A:h}/download"
APP="/Applications/levelUpYourLife.app"
BUNDLE_ID="com.flavius.studytracker"

SOURCE=""; FORCE=0
for arg in "$@"; do
  case "$arg" in
    --local) SOURCE=local ;;
    --github) SOURCE=github ;;
    --force) FORCE=1 ;;
    *) print "Unknown option: $arg (use --local, --github, --force)" >&2; exit 2 ;;
  esac
done

# "v3", or the given fallback text when there's no version.
v() { [[ -n "$1" ]] && print -n "v$1" || print -n "$2"; }
say() { print -P "%F{cyan}==>%f $*"; }
fail() { print -P "%F{red}Error:%f $*" >&2; exit 1; }

WORK=$(mktemp -d)
MOUNT="$WORK/mnt"
cleanup() {
  [[ -d "$MOUNT" ]] && hdiutil detach "$MOUNT" -quiet 2>/dev/null || true
  rm -rf "$WORK"
}
trap cleanup EXIT

# Newest version number among names like levelUpYourLife-v<N>.dmg (read from stdin).
newest() { grep -oE 'levelUpYourLife-v[0-9]+\.dmg' | grep -oE '[0-9]+' | sort -n | tail -1; }

local_version() { ls "$LOCAL_DIR" 2>/dev/null | newest || true; }
github_version() {
  curl -fsSL --max-time 15 "https://api.github.com/repos/$REPO/contents/download" 2>/dev/null | newest || true
}

INSTALLED=""
[[ -d "$APP" ]] && INSTALLED=$(defaults read "$APP/Contents/Info.plist" CFBundleShortVersionString 2>/dev/null || true)

# 1. Choose where to install from.
if [[ -z "$SOURCE" ]]; then
  say "Looking for versions…"
  LV=$(local_version); GV=$(github_version)
  print ""
  print "  Installed now:   $(v "$INSTALLED" none)"
  print "  1) This folder:  $(v "$LV" "no DMG found")  ($LOCAL_DIR)"
  print "  2) GitHub:       $(v "$GV" "not reachable")"
  print ""
  read "choice?Install from 1 or 2 (anything else cancels): "
  case "$choice" in
    1) SOURCE=local; LATEST=$LV ;;
    2) SOURCE=github; LATEST=$GV ;;
    *) say "Cancelled. Nothing was changed."; exit 0 ;;
  esac
elif [[ "$SOURCE" == local ]]; then
  LATEST=$(local_version)
else
  say "Checking GitHub for the newest version…"
  LATEST=$(github_version)
fi

if [[ -z "$LATEST" ]]; then
  [[ "$SOURCE" == local ]] && fail "no levelUpYourLife-v<N>.dmg in $LOCAL_DIR."
  fail "couldn't find a version on GitHub. Check your internet connection."
fi
DMG_NAME="levelUpYourLife-v$LATEST.dmg"

say "Installed: $(v "$INSTALLED" none)   Newest $([[ $SOURCE == local ]] && print "in this folder" || print "on GitHub"): v$LATEST"
if [[ "$INSTALLED" == "$LATEST" && $FORCE -eq 0 ]]; then
  say "You already have v$LATEST. (Use --force to reinstall it.)"
  exit 0
fi

# 2. Get the DMG and its checksum, and verify it.
if [[ "$SOURCE" == local ]]; then
  cp "$LOCAL_DIR/$DMG_NAME" "$WORK/" || fail "couldn't read $LOCAL_DIR/$DMG_NAME."
  cp "$LOCAL_DIR/$DMG_NAME.sha256" "$WORK/" 2>/dev/null || fail "$DMG_NAME.sha256 is missing from $LOCAL_DIR."
else
  say "Downloading $DMG_NAME…"
  curl -fL --progress-bar -o "$WORK/$DMG_NAME" "$GITHUB_BASE/$DMG_NAME" || fail "download failed."
  curl -fsSL -o "$WORK/$DMG_NAME.sha256" "$GITHUB_BASE/$DMG_NAME.sha256" || fail "couldn't download the checksum."
fi
EXPECTED=$(awk '{print $1}' "$WORK/$DMG_NAME.sha256")
ACTUAL=$(shasum -a 256 "$WORK/$DMG_NAME" | awk '{print $1}')
[[ "$EXPECTED" == "$ACTUAL" ]] || fail "$DMG_NAME is damaged (checksum doesn't match). Nothing was changed."
say "Checksum OK."

# 3. Open the DMG out of sight and make sure the app is inside.
mkdir -p "$MOUNT"
hdiutil attach "$WORK/$DMG_NAME" -nobrowse -readonly -mountpoint "$MOUNT" -quiet || fail "couldn't open the DMG."
[[ -d "$MOUNT/levelUpYourLife.app" ]] || fail "the DMG doesn't contain levelUpYourLife.app. Nothing was changed."

# 4. Quit the app (normally, so it finishes saving) before replacing it.
if pgrep -f "$APP/Contents/MacOS/" >/dev/null; then
  say "Quitting levelUpYourLife…"
  osascript -e "quit app id \"$BUNDLE_ID\"" >/dev/null 2>&1 || true
  for _ in {1..20}; do pgrep -f "$APP/Contents/MacOS/" >/dev/null || break; sleep 0.5; done
  pgrep -f "$APP/Contents/MacOS/" >/dev/null && fail "levelUpYourLife didn't quit. Quit it yourself and run this again."
fi

# 5. Replace the app. The new copy goes in under a temporary name first, so a failed copy never
#    leaves you without an app.
say "Installing v$LATEST into Applications…"
NEW="/Applications/.levelUpYourLife-new.app"
rm -rf "$NEW"
ditto "$MOUNT/levelUpYourLife.app" "$NEW" || fail "couldn't copy into /Applications."
rm -rf "$APP"
mv "$NEW" "$APP"
hdiutil detach "$MOUNT" -quiet || true

# 6. Open the new version.
say "Done: levelUpYourLife v$LATEST is installed. Opening it…"
open "$APP"
