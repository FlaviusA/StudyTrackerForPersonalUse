#!/bin/zsh
# Builds levelUpYourLife as a universal (Apple Silicon + Intel) app and packages it into a
# drag-to-Applications disk image: dist/levelUpYourLife-<version>.dmg
set -euo pipefail
cd "$(dirname "$0")"

VERSION=$(grep 'MARKETING_VERSION' project.yml | head -1 | sed -E 's/.*"(.*)".*/\1/')
APP_NAME="levelUpYourLife"
DMG="dist/levelUpYourLife-${VERSION}.dmg"

xcodegen generate >/dev/null
xcodebuild -project LevelUpYourLife.xcodeproj -scheme LevelUpYourLife -configuration Release \
  -derivedDataPath build ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO clean build | grep -E "error|BUILD"

STAGE=$(mktemp -d)
cp -R build/Build/Products/Release/levelUpYourLife.app "$STAGE/$APP_NAME.app"
ln -s /Applications "$STAGE/Applications"
cat > "$STAGE/READ ME FIRST.txt" <<'TXT'
Install: drag "levelUpYourLife" onto the Applications folder.

First launch: macOS will say it can't verify the developer (the app isn't
notarized by Apple). To open it anyway:
  1. Double-click levelUpYourLife, then click "Done" on the warning.
  2. Open System Settings > Privacy & Security, scroll down, and click
     "Open Anyway" next to the levelUpYourLife message.
  3. Confirm with your password. After that it opens normally.
TXT

mkdir -p dist
rm -f "$DMG"
hdiutil create -volname "$APP_NAME" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
rm -rf "$STAGE"
echo "Created $DMG"
