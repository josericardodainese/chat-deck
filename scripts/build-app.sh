#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ "$(uname -s)" != Darwin ]]; then
  echo "ChatDeck precisa de macOS e Xcode Command Line Tools." >&2
  exit 1
fi
swift build -c release
BIN="$(swift build -c release --show-bin-path)"
APP="dist/ChatDeck.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/ChatDeck" "$APP/Contents/MacOS/ChatDeck"
cp scripts/Info.plist "$APP/Contents/Info.plist"
swift scripts/icon.swift "$APP/Contents/Resources"
iconutil -c icns "$APP/Contents/Resources/ChatDeck.iconset" -o "$APP/Contents/Resources/ChatDeck.icns"
rm -r "$APP/Contents/Resources/ChatDeck.iconset"
if [[ -n "${CHATDECK_SIGN_IDENTITY:-}" ]]; then
  codesign --force --options runtime --timestamp --sign "$CHATDECK_SIGN_IDENTITY" "$APP"
else
  codesign --force --sign - "$APP"
fi
codesign --verify --strict --verbose=2 "$APP"
if [[ -n "${CHATDECK_NOTARY_PROFILE:-}" ]]; then
  if [[ -z "${CHATDECK_SIGN_IDENTITY:-}" ]]; then
    echo "Notarização requer uma identidade Developer ID Application." >&2
    exit 1
  fi
  ARCHIVE="dist/ChatDeck-notary.zip"
  ditto -c -k --keepParent "$APP" "$ARCHIVE"
  xcrun notarytool submit "$ARCHIVE" --keychain-profile "$CHATDECK_NOTARY_PROFILE" --wait
  xcrun stapler staple "$APP"
  xcrun stapler validate "$APP"
  spctl --assess --type execute --verbose=2 "$APP"
fi
echo "Aplicativo criado: $APP"
