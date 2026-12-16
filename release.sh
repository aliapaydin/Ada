#!/bin/bash
# Yeni sürüm yayınla: ./release.sh 0.6 "Kısa açıklama"
set -euo pipefail
cd "$(dirname "$0")"

VERSION="${1:?Kullanım: ./release.sh 0.6 \"açıklama\"}"
MESSAGE="${2:-Ada $VERSION}"

/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" Resources/Info.plist
git add -A
git commit -m "$MESSAGE" || true
git tag -a "v$VERSION" -m "$MESSAGE"
git push origin HEAD
git push origin "v$VERSION"

echo "🚀 v$VERSION gönderildi. GitHub Actions birkaç dakika içinde Release'i oluşturacak:"
echo "   https://github.com/aliapaydin/Ada/actions"
