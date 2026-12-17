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
codesign --force --sign - "$APP"
echo "Aplicativo criado: $APP"
