#!/bin/zsh
# Builds a universal (Apple silicon + Intel) Release copy of Halcyon and packages it as a
# drag-to-install DMG with a styled window, plus a SHA-256 checksum file.
#
#   zsh scripts/build-release.sh
#       → build/Halcyon-<version>.dmg, ad-hoc signed (not notarized). Fine for testing and for an
#         "unsigned" GitHub release; people opening it on another Mac must approve it once in
#         System Settings › Privacy & Security.
#
#   DEVELOPER_ID="Developer ID Application: Your Name (TEAMID)" TEAM_ID=TEAMID \
#   NOTARY_PROFILE=halcyon-notary zsh scripts/build-release.sh
#       → signed with your Developer ID, notarized by Apple and stapled: opens on any Mac with no warning.
#
# NOTARY_PROFILE is a keychain profile created once with:
#   xcrun notarytool store-credentials halcyon-notary --apple-id you@example.com --team-id TEAMID
#
# Other options (environment variables):
#   SKIP_TESTS=1        don't run the HalcyonCore test suite first
#   ARCHS="arm64"       build one architecture instead of the default universal "arm64 x86_64"
#   NOTARY_KEYCHAIN=…   keychain that holds NOTARY_PROFILE (used by the GitHub Actions workflow)
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="$PWD"
BUILD_DIR="$ROOT/build"
ARCHIVE="$BUILD_DIR/Halcyon.xcarchive"
APP="$BUILD_DIR/Halcyon.app"
VOLNAME="Halcyon"

step() { print -P "\n%F{blue}==>%f %B$1%b"; }
warn() { print -P "%F{yellow}warning:%f $1"; }

# Use Xcode's tools even when the active developer directory is the standalone Command Line Tools
# (which lack XCTest and xcodebuild's macOS app support).
if [[ -z "${DEVELOPER_DIR:-}" ]] && [[ "$(xcode-select -p 2>/dev/null)" != *.app/Contents/Developer ]]; then
  XCODE_APP=""
  [[ -d /Applications/Xcode.app ]] && XCODE_APP=/Applications/Xcode.app
  [[ -z "$XCODE_APP" ]] && XCODE_APP=$(mdfind "kMDItemCFBundleIdentifier == 'com.apple.dt.Xcode'" 2>/dev/null | head -n 1)
  if [[ -z "$XCODE_APP" ]]; then
    print -P "%F{red}error:%f Xcode wasn't found. Install Xcode from the App Store, then run this again."
    exit 1
  fi
  export DEVELOPER_DIR="$XCODE_APP/Contents/Developer"
fi
echo "Using developer tools at: ${DEVELOPER_DIR:-$(xcode-select -p)}"

rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR"

if [[ "${SKIP_TESTS:-0}" != "1" ]]; then
  step "Running the HalcyonCore test suite (SKIP_TESTS=1 to skip)"
  swift test --package-path HalcyonCore
fi

step "Archiving a Release build (${ARCHS:-arm64 x86_64})"
SIGN_ARGS=(CODE_SIGN_IDENTITY="-")
if [[ -n "${DEVELOPER_ID:-}" ]]; then
  SIGN_ARGS=(CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="$DEVELOPER_ID" OTHER_CODE_SIGN_FLAGS="--timestamp")
  [[ -n "${TEAM_ID:-}" ]] && SIGN_ARGS+=(DEVELOPMENT_TEAM="$TEAM_ID")
fi
xcodebuild -project Halcyon.xcodeproj -scheme Halcyon -configuration Release \
  -destination "generic/platform=macOS" -archivePath "$ARCHIVE" \
  ARCHS="${ARCHS:-arm64 x86_64}" ONLY_ACTIVE_ARCH=NO "${SIGN_ARGS[@]}" \
  -quiet archive

ditto "$ARCHIVE/Products/Applications/Halcyon.app" "$APP"
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist")
BUILD_NUMBER=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$APP/Contents/Info.plist")
DMG="$BUILD_DIR/Halcyon-$VERSION.dmg"
echo "Version $VERSION ($BUILD_NUMBER), architectures: $(lipo -archs "$APP/Contents/MacOS/Halcyon")"
codesign --verify --strict --verbose=2 "$APP"

step "Preparing the disk image contents"
STAGING="$BUILD_DIR/dmg-root"
mkdir -p "$STAGING/.background"
ditto "$APP" "$STAGING/Halcyon.app"
ln -s /Applications "$STAGING/Applications"
tiffutil -cathidpicheck Packaging/dmg-background.png Packaging/dmg-background@2x.png \
  -out "$STAGING/.background/background.tiff" >/dev/null
if [[ -f "$APP/Contents/Resources/AppIcon.icns" ]]; then
  cp "$APP/Contents/Resources/AppIcon.icns" "$STAGING/.VolumeIcon.icns"
fi

step "Creating and styling the disk image"
RW="$BUILD_DIR/Halcyon-rw.dmg"
# Leave room for the Finder metadata written while styling.
SIZE_MB=$(( $(du -sm "$STAGING" | cut -f1) + 40 ))
hdiutil create -volname "$VOLNAME" -srcfolder "$STAGING" -fs HFS+ -format UDRW -size "${SIZE_MB}m" -ov "$RW" >/dev/null
ATTACH_OUTPUT=$(hdiutil attach -readwrite -noverify -noautoopen "$RW")
DEVICE=$(echo "$ATTACH_OUTPUT" | grep -E '^/dev/' | head -n 1 | awk '{print $1}')
MOUNT=$(echo "$ATTACH_OUTPUT" | grep -o '/Volumes/.*' | head -n 1)
[[ -z "$MOUNT" ]] && MOUNT="/Volumes/$VOLNAME"
DISK_NAME=$(basename "$MOUNT")

if command -v SetFile >/dev/null && [[ -f "$MOUNT/.VolumeIcon.icns" ]]; then
  SetFile -a C "$MOUNT" || true
fi

# Lay out the Finder window: background picture, large icons, app on the left, Applications on the right.
# Needs permission for Terminal to control Finder (macOS asks the first time). If it's refused, the
# DMG still works; it just opens as a plain window.
if ! osascript <<APPLESCRIPT
tell application "Finder"
  tell disk "$DISK_NAME"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set the bounds of container window to {200, 120, 860, 568}
    set viewOptions to the icon view options of container window
    set arrangement of viewOptions to not arranged
    set icon size of viewOptions to 128
    set text size of viewOptions to 13
    set background picture of viewOptions to file ".background:background.tiff"
    set position of item "Halcyon.app" of container window to {170, 205}
    set position of item "Applications" of container window to {490, 205}
    close
    open
    update without registering applications
    delay 1
    close
  end tell
end tell
APPLESCRIPT
then
  warn "Couldn't style the DMG window (Finder automation was refused). The DMG still works."
fi

chmod -Rf go-w "$MOUNT" 2>/dev/null || true
sync
for attempt in 1 2 3 4 5; do
  hdiutil detach "$DEVICE" -quiet && break
  sleep 2
  [[ $attempt == 5 ]] && hdiutil detach "$DEVICE" -force -quiet
done

hdiutil convert "$RW" -format UDZO -imagekey zlib-level=9 -ov -o "$DMG" >/dev/null
rm -f "$RW"
rm -rf "$STAGING"

SIGNING="ad-hoc (not notarized)"
if [[ -n "${DEVELOPER_ID:-}" ]]; then
  step "Signing the disk image"
  codesign --sign "$DEVELOPER_ID" --timestamp "$DMG"
  SIGNING="Developer ID (not notarized)"
  if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    step "Notarizing with Apple (this usually takes a few minutes)"
    NOTARY_ARGS=(--keychain-profile "$NOTARY_PROFILE")
    [[ -n "${NOTARY_KEYCHAIN:-}" ]] && NOTARY_ARGS+=(--keychain "$NOTARY_KEYCHAIN")
    xcrun notarytool submit "$DMG" "${NOTARY_ARGS[@]}" --wait
    xcrun stapler staple "$DMG"
    spctl --assess --type open --context context:primary-signature --verbose "$DMG"
    SIGNING="Developer ID, notarized and stapled"
  fi
fi

( cd "$BUILD_DIR" && shasum -a 256 "$(basename "$DMG")" > "$(basename "$DMG").sha256" )

step "Done"
echo "  Disk image: $DMG"
echo "  Checksum:   $DMG.sha256"
echo "  Signing:    $SIGNING"
if [[ "$SIGNING" != *notarized\ and\ stapled* ]]; then
  echo
  echo "  This build is not notarized. On other Macs, macOS will block the first launch until the"
  echo "  person clicks Open Anyway in System Settings › Privacy & Security (see README › Install)."
fi
