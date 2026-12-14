#!/bin/zsh
# Builds levelUpYourLife as a universal (Apple Silicon + Intel) app and packages it into a
# drag-to-Applications disk image: dist/levelUpYourLife-v<version>.dmg, copied to download/.
#   ./make-dmg.sh          build the current version
#   ./make-dmg.sh --next   raise the macOS app version by 1 first (1 → 2 → 3 ...), then build
set -euo pipefail
cd "$(dirname "$0")"

# The macOS target's version is the first MARKETING_VERSION in project.yml.
VERSION=$(grep 'MARKETING_VERSION' project.yml | head -1 | sed -E 's/.*"(.*)".*/\1/')
if [[ "${1:-}" == "--next" ]]; then
  VERSION=$((VERSION + 1))
  # Only the first match (the macOS target): the iPhone target keeps its own version.
  perl -0pi -e "s/MARKETING_VERSION: \"[^\"]*\"/MARKETING_VERSION: \"$VERSION\"/; s/CURRENT_PROJECT_VERSION: \"[^\"]*\"/CURRENT_PROJECT_VERSION: \"$VERSION\"/" project.yml
  echo "Version raised to $VERSION"
fi
APP_NAME="levelUpYourLife"
DMG_NAME="levelUpYourLife-v${VERSION}.dmg"
DMG="dist/$DMG_NAME"

xcodegen generate >/dev/null
xcodebuild -project LevelUpYourLife.xcodeproj -scheme LevelUpYourLife -configuration Release \
  -derivedDataPath build ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO clean build | grep -E "error|BUILD"

STAGE=$(mktemp -d)
cp -R build/Build/Products/Release/levelUpYourLife.app "$STAGE/$APP_NAME.app"
# Remove the built copy so macOS doesn't keep a second levelUpYourLife.app around that gets in the
# way of installing from the disk image (the copy inside the DMG is the one to use).
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
"$LSREGISTER" -u build/Build/Products/Release/levelUpYourLife.app 2>/dev/null || true
rm -rf build/Build/Products/Release/levelUpYourLife.app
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
hdiutil create -volname "$APP_NAME v$VERSION" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
rm -rf "$STAGE"
echo "Created $DMG"

# Keep only the newest DMG (and its checksum) in download/, and point the README at it.
mkdir -p download
rm -f download/levelUpYourLife-*.dmg download/levelUpYourLife-*.dmg.sha256
cp "$DMG" "download/$DMG_NAME"
(cd download && shasum -a 256 "$DMG_NAME" > "$DMG_NAME.sha256")
SIZE=$(du -k "download/$DMG_NAME" | awk '{printf "%.1f MB", $1/1024}')
perl -pi -e "s/levelUpYourLife-(macOS|v[0-9.]+)\.dmg/$DMG_NAME/g;
             s/\(\.dmg, [0-9.]+ MB\)/(.dmg, $SIZE)/;
             s/^- Version [0-9.]+\./- Version $VERSION./" README.md
echo "Updated download/$DMG_NAME and the README link"
