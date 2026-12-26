#!/bin/bash
# Assembles and signs JumpFolder.app: Developer ID, hardened runtime, not sandboxed.
#
# A stable Developer ID signature matters beyond distribution: the Accessibility grant is
# tied to the app's designated requirement, which for an ad-hoc signature includes the
# code hash and so would be revoked by every rebuild.
set -euo pipefail

APP_NAME="JumpFolder"
BUNDLE_ID="com.smanke.JumpFolder"
# The button in Finder's toolbar (a Finder Sync extension).
EXT_NAME="JumpFolderFinder"
EXT_ID="$BUNDLE_ID.FinderButton"
ROOT="$(cd "$(dirname "$0")" && pwd)"
IDENTITY="${1:-}"
BUILD="$ROOT/.build/app"
APP="$BUILD/$APP_NAME.app"
SWIFT_ARGS=(-c release --arch arm64 --arch x86_64)

# Ask SwiftPM where the product goes rather than assuming: Swift 6.4 moved it, and a
# leftover binary at the old path once shipped days-old code inside a freshly versioned
# bundle. Delete the product first and require the build to write it again, so whatever
# is packaged is provably from this build.
BIN_DIR="$(swift build "${SWIFT_ARGS[@]}" --show-bin-path)"
rm -f "$BIN_DIR/$APP_NAME" "$BIN_DIR/$EXT_NAME"
MARKER="$(mktemp)"
trap 'rm -f "$MARKER"' EXIT
sleep 1

echo "==> Building universal binary"
swift build "${SWIFT_ARGS[@]}"
for product in "$APP_NAME" "$EXT_NAME"; do
  if [ ! -x "$BIN_DIR/$product" ] || [ ! "$BIN_DIR/$product" -nt "$MARKER" ]; then
    echo "The build did not produce a fresh $BIN_DIR/$product — refusing to package." >&2
    exit 1
  fi
done
echo "    using $BIN_DIR"

echo "==> Assembling bundle"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/$APP_NAME" "$APP/Contents/MacOS/$APP_NAME"
cmp -s "$BIN_DIR/$APP_NAME" "$APP/Contents/MacOS/$APP_NAME" || { echo "Bundled binary differs from the build product." >&2; exit 1; }
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
[ -f "$ROOT/Resources/AppIcon.icns" ] && cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist")

APPEX="$APP/Contents/PlugIns/$EXT_NAME.appex"
mkdir -p "$APPEX/Contents/MacOS"
cp "$BIN_DIR/$EXT_NAME" "$APPEX/Contents/MacOS/$EXT_NAME"
cp "$ROOT/Resources/FinderButton-Info.plist" "$APPEX/Contents/Info.plist"
# macOS wants the extension's version to match the app's.
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" \
  -c "Set :CFBundleVersion $(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$APP/Contents/Info.plist")" "$APPEX/Contents/Info.plist"

echo "==> Resolving signing identity"
if [ -z "$IDENTITY" ]; then
  FOUND=$(security find-identity -v -p codesigning | grep "Developer ID Application" | head -1 || true)
  if [ -z "$FOUND" ]; then
    echo "No Developer ID Application identity found in the keychain." >&2
    exit 1
  fi
  IDENTITY=$(echo "$FOUND" | sed -E 's/.*"(.*)"$/\1/')
fi
echo "    $IDENTITY"

echo "==> HabitLens iCloud profile"
# HabitLens (the heatmap widget) reads this app's jumps per day from its CloudKit container,
# which needs Xcode's Developer ID profile for the bundle ID (made once by Xcode automatic
# signing; see HabitLens/docs/SETUP.md). Without one the app is signed as before and
# HabitPublisher stays off.
SIGN_ENTITLEMENTS="$ROOT/Resources/JumpFolder.entitlements"
PROFILE=""
PROFILE_INFO="$BUILD/profile.plist"
while IFS= read -r p; do
  security cms -D -i "$p" > "$PROFILE_INFO" 2>/dev/null || continue
  if [ "$(plutil -extract Name raw "$PROFILE_INFO" 2>/dev/null)" = "Mac Team Direct Provisioning Profile: $BUNDLE_ID" ] \
     && grep -q "<string>iCloud.com.smanke.HabitLens</string>" "$PROFILE_INFO"; then
    PROFILE="$p"; break
  fi
done < <(ls -t "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"/*.provisionprofile 2>/dev/null)
if [ -n "$PROFILE" ]; then
  TEAM=$(plutil -extract TeamIdentifier.0 raw "$PROFILE_INFO")
  cp "$PROFILE" "$APP/Contents/embedded.provisionprofile"
  SIGN_ENTITLEMENTS="$BUILD/signing.entitlements"
  cp "$ROOT/Resources/JumpFolder.entitlements" "$SIGN_ENTITLEMENTS"
  /usr/libexec/PlistBuddy \
    -c "Add :com.apple.application-identifier string $TEAM.$BUNDLE_ID" \
    -c "Add :com.apple.developer.team-identifier string $TEAM" \
    -c "Add :com.apple.developer.icloud-container-identifiers array" \
    -c "Add :com.apple.developer.icloud-container-identifiers: string iCloud.com.smanke.HabitLens" \
    -c "Add :com.apple.developer.icloud-services array" \
    -c "Add :com.apple.developer.icloud-services: string CloudKit" \
    -c "Add :com.apple.developer.icloud-container-environment string Production" \
    "$SIGN_ENTITLEMENTS" >/dev/null
  echo "    $(basename "$PROFILE")"
else
  echo "    none: HabitLens publishing stays off in this build"
fi

echo "==> Signing"
# Keep the .entitlements file free of XML comments: plutil accepts them, but codesign's
# AMFI parser rejects the file.
codesign --force --options runtime --timestamp \
  --identifier "$EXT_ID" \
  --entitlements "$ROOT/Resources/FinderButton.entitlements" \
  --sign "$IDENTITY" \
  "$APPEX"
codesign --force --options runtime --timestamp \
  --identifier "$BUNDLE_ID" \
  --entitlements "$SIGN_ENTITLEMENTS" \
  --sign "$IDENTITY" \
  "$APP"

echo "==> Verifying"
codesign --verify --deep --strict --verbose=2 "$APP"

echo
echo "Built $APP ($VERSION)"
