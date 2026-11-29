#!/bin/bash
# Builds the macOS installer: dist/KomaFlow-<version>.dmg (KomaFlow.app plus
# a shortcut to /Applications to drag it onto), and a .sha256 checksum.
#
#   tool/make_dmg.sh              build the committed code (HEAD), package
#   tool/make_dmg.sh --no-build   package the previous build again
#
# The release build is made from `git archive HEAD` in a neutral directory
# ($BUILD_ROOT), so the installer contains exactly the committed code and no
# paths from this machine; the app's executable is stripped of its debug
# symbol map for the same reason, and packaging stops if a home-directory
# path is still found anywhere in the app.
#
# Without a certificate the app is signed ad hoc, and macOS asks users to
# confirm the first launch (see README).
#
# With an Apple Developer ID the app and the disk image are signed for
# distribution and, if a notarytool profile is given, notarized so they
# open without that confirmation:
#
#   DEVELOPER_ID="Developer ID Application: Your Name (TEAMID)" \
#   NOTARY_PROFILE=komaflow tool/make_dmg.sh
#
# (Create the profile once with `xcrun notarytool store-credentials`.)
# The signing and notarization steps have not been run yet: no Developer ID
# was available when this script was written.
set -euo pipefail

cd "$(dirname "$0")/.."
REPO=$(pwd)
APP_NAME=KomaFlow
BUILD_ROOT=${BUILD_ROOT:-/tmp/komaflow-release}
APP=$BUILD_ROOT/build/macos/Build/Products/Release/$APP_NAME.app
VERSION=$(git show HEAD:pubspec.yaml | sed -nE 's/^version:[[:space:]]*([^+[:space:]]+).*/\1/p')
DMG=$REPO/dist/$APP_NAME-$VERSION.dmg

if [[ "${1:-}" != "--no-build" ]]; then
  if [[ -n "$(git status --porcelain)" ]]; then
    echo "note: uncommitted changes are not included (building HEAD $(git rev-parse --short HEAD))" >&2
  fi
  rm -rf "${BUILD_ROOT:?}"
  mkdir -p "$BUILD_ROOT"
  git archive HEAD | tar -x -C "$BUILD_ROOT"
  (cd "$BUILD_ROOT" && flutter pub get >/dev/null && flutter build macos --release)
fi
[[ -d "$APP" ]] || { echo "missing $APP (build first)" >&2; exit 1; }

STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
ditto "$APP" "$STAGE/$APP_NAME.app"
ln -s /Applications "$STAGE/Applications"
STAGED_APP=$STAGE/$APP_NAME.app

# The debug symbol map lists the build machine's object and source paths.
strip -S -x "$STAGED_APP/Contents/MacOS/$APP_NAME" 2>/dev/null

if [[ -n "${DEVELOPER_ID:-}" ]]; then
  echo "Signing with: $DEVELOPER_ID"
  # Inside out: nested frameworks and libraries first, then the app.
  find "$STAGED_APP/Contents/Frameworks" -depth \( -name '*.framework' -o -name '*.dylib' \) -print0 |
    while IFS= read -r -d '' item; do
      codesign --force --timestamp --options runtime --sign "$DEVELOPER_ID" "$item"
    done
  codesign --force --timestamp --options runtime \
    --entitlements "$REPO/macos/Runner/Release.entitlements" \
    --sign "$DEVELOPER_ID" "$STAGED_APP"
else
  codesign --force --sign - \
    --entitlements "$REPO/macos/Runner/Release.entitlements" "$STAGED_APP"
fi
codesign --verify --deep --strict "$STAGED_APP"

# Nothing from this machine's home directory may ship.
if /usr/bin/grep -r -a -l -F -e "$HOME/" -e "/Users/" "$STAGED_APP" >/dev/null; then
  echo "error: local paths found in the app:" >&2
  /usr/bin/grep -r -a -l -F -e "$HOME/" -e "/Users/" "$STAGED_APP" >&2
  exit 1
fi

mkdir -p "$REPO/dist"
rm -f "$DMG" "$DMG.sha256"
hdiutil create -volname "$APP_NAME $VERSION" -srcfolder "$STAGE" \
  -fs HFS+ -format UDZO -imagekey zlib-level=9 -ov "$DMG" >/dev/null 2>&1

if [[ -n "${DEVELOPER_ID:-}" ]]; then
  codesign --force --timestamp --sign "$DEVELOPER_ID" "$DMG"
  if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$DMG"
  fi
fi

hdiutil verify "$DMG" >/dev/null 2>&1
(cd "$REPO/dist" && shasum -a 256 "$(basename "$DMG")" > "$(basename "$DMG").sha256")
echo "$DMG ($(du -h "$DMG" | cut -f1)), built from $(git rev-parse --short HEAD)"
cat "$DMG.sha256"
