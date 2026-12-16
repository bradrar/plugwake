#!/bin/zsh
# Build Lid on Charger.
#
#   ./build.sh            build and install to /Applications, then launch it
#   ./build.sh --release  build the installer DMG for GitHub Releases into dist/ (no install)
#
# The app is built in a temporary folder and removed afterwards, so only one
# copy exists on disk. Two copies with the same bundle ID confuse macOS's
# "Open at Login" and can start a second instance.
set -e
cd "$(dirname "$0")"

NAME="Lid on Charger"
EXEC="LidOnCharger"
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Info.plist)
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
APP="$TMP/$NAME.app"
mkdir -p "$APP/Contents/MacOS"

# Universal binary: Apple Silicon + Intel, macOS 13 or later.
for ARCH in arm64 x86_64; do
  swiftc -O -target "$ARCH-apple-macos13.0" -o "$TMP/$EXEC-$ARCH" main.swift \
    -framework IOKit -framework ServiceManagement
done
lipo -create -output "$APP/Contents/MacOS/$EXEC" "$TMP/$EXEC-arm64" "$TMP/$EXEC-x86_64"
cp Info.plist "$APP/Contents/Info.plist"
mkdir -p "$APP/Contents/Resources"
cp AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$APP"

if [[ "$1" == "--release" ]]; then
  mkdir -p dist
  DMG="dist/Lid-on-Charger-v$VERSION.dmg"
  scripts/make-dmg.sh "$APP" "$DMG"
  $LSREGISTER -u "$APP" 2>/dev/null || true
  shasum -a 256 "$DMG"
  exit 0
fi

# Quit the running copy. It switches closed-lid mode off on quit; the new
# copy switches it back on if the charger is connected.
osascript -e "quit app \"$NAME\"" 2>/dev/null || true
sleep 2

rm -rf "/Applications/$NAME.app"
ditto "$APP" "/Applications/$NAME.app"
$LSREGISTER -u "$APP" 2>/dev/null || true

open "/Applications/$NAME.app"
echo "Installed /Applications/$NAME.app ($VERSION)"
