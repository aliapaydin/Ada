#!/bin/bash
# Yeni sürüm yayınla:
#   ./release.sh 0.7 "Kısa açıklama"            → GitHub Actions derler ve yayınlar
#   ./release.sh 0.7 "Kısa açıklama" --local    → bu Mac'te derler, Ada.zip'i doğrudan yükler
#                                                 (Actions'ta macOS sunucusu bulunamazsa)
set -euo pipefail
cd "$(dirname "$0")"

VERSION="${1:?Kullanım: ./release.sh 0.7 \"açıklama\" [--local]}"
MESSAGE="${2:-Ada $VERSION}"
MODE="${3:-}"

/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" Resources/Info.plist
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $(date +%Y%m%d%H%M)" Resources/Info.plist
git add -A
git commit -m "$MESSAGE" || true
git push origin HEAD

if [ "$MODE" = "--local" ]; then
    ./build-app.sh
    rm -f build/Ada.zip
    (cd build && ditto -c -k --keepParent Ada.app Ada.zip)
    # Paketi doğrula: içinde Ada.app olmalı
    LIST="$(unzip -l build/Ada.zip)"; grep -q "Ada.app/Contents/Info.plist" <<< "$LIST" || { echo "❌ Ada.zip içinde Ada.app yok"; exit 1; }
    gh release create "v$VERSION" build/Ada.zip --title "Ada $VERSION" --notes "$MESSAGE" --target "$(git rev-parse HEAD)"
    echo "🚀 v$VERSION yerelde derlendi ve yayınlandı: https://github.com/aliapaydin/Ada/releases"
else
    git tag -a "v$VERSION" -m "$MESSAGE"
    git push origin "v$VERSION"
    echo "🚀 v$VERSION gönderildi. GitHub Actions birkaç dakika içinde Release'i oluşturacak:"
    echo "   https://github.com/aliapaydin/Ada/actions"
fi
