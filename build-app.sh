#!/bin/bash
# Ada.app paketini oluşturur: ./build-app.sh
set -euo pipefail
cd "$(dirname "$0")"

# SwiftUI makroları (@State vb.) yalnızca tam Xcode'da var; Command Line Tools'ta yok.
if [ -z "${DEVELOPER_DIR:-}" ] && [[ "$(xcode-select -p 2>/dev/null)" == *CommandLineTools* ]]; then
  XCODE="$(ls -d /Applications/Xcode.app /Applications/Xcode*.app 2>/dev/null | head -n 1 || true)"
  if [ -n "$XCODE" ]; then
    export DEVELOPER_DIR="$XCODE/Contents/Developer"
    echo "→ Xcode kullanılıyor: $XCODE"
  else
    echo "⚠️  Xcode bulunamadı. App Store'dan Xcode'u kur."
  fi
fi

swift build -c release
BIN="$(swift build -c release --show-bin-path)/Ada"

APP="build/Ada.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Ada"
cp Resources/Info.plist "$APP/Contents/Info.plist"

# Uygulama ikonu
iconutil -c icns Resources/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"

# Ad-hoc imza (kendi Mac'inde çalışması için yeterli)
codesign --force --sign - "$APP"

echo "✅ Hazır: $APP  (sürüm $(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist))"
echo "   Çalıştır: open $APP"
