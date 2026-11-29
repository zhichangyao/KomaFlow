#!/bin/bash
# Builds the macOS installer: dist/KomaFlow-<version>.dmg (KomaFlow.app plus
# a shortcut to /Applications to drag it onto), and a .sha256 checksum.
#
#   tool/make_dmg.sh              clean release build, then package
#   tool/make_dmg.sh --no-build   package the existing release build
#
# Without a certificate the app keeps Flutter's ad-hoc signature, and
# macOS asks users to confirm the first launch (see README).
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
APP_NAME=KomaFlow
APP=build/macos/Build/Products/Release/$APP_NAME.app
VERSION=$(sed -nE 's/^version:[[:space:]]*([^+[:space:]]+).*/\1/p' pubspec.yaml)
DMG=dist/$APP_NAME-$VERSION.dmg

if [[ "${1:-}" != "--no-build" ]]; then
  # Incremental release builds can change App.framework after the app was
  # signed, so always start clean.
  rm -rf build/macos
  flutter build macos --release
fi
[[ -d "$APP" ]] || { echo "missing $APP (build first)" >&2; exit 1; }

if [[ -n "${DEVELOPER_ID:-}" ]]; then
  echo "Signing with: $DEVELOPER_ID"
  # Inside out: nested frameworks and libraries first, then the app.
  find "$APP/Contents/Frameworks" -depth \( -name '*.framework' -o -name '*.dylib' \) -print0 |
    while IFS= read -r -d '' item; do
      codesign --force --timestamp --options runtime --sign "$DEVELOPER_ID" "$item"
    done
  codesign --force --timestamp --options runtime \
    --entitlements macos/Runner/Release.entitlements \
    --sign "$DEVELOPER_ID" "$APP"
fi
codesign --verify --deep --strict "$APP"

STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
ditto "$APP" "$STAGE/$APP_NAME.app"
ln -s /Applications "$STAGE/Applications"

mkdir -p dist
rm -f "$DMG" "$DMG.sha256"
hdiutil create -volname "$APP_NAME $VERSION" -srcfolder "$STAGE" \
  -fs HFS+ -format UDZO -imagekey zlib-level=9 -ov "$DMG" >/dev/null

if [[ -n "${DEVELOPER_ID:-}" ]]; then
  codesign --force --timestamp --sign "$DEVELOPER_ID" "$DMG"
  if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$DMG"
  fi
fi

hdiutil verify "$DMG" >/dev/null
(cd dist && shasum -a 256 "$(basename "$DMG")" > "$(basename "$DMG").sha256")
echo "$DMG ($(du -h "$DMG" | cut -f1))"
cat "$DMG.sha256"
