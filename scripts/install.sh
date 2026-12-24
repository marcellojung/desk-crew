#!/bin/bash
# 빌드한 앱을 응용 프로그램 폴더에 설치합니다. 대화와 개인 그림은 건드리지 않습니다.
set -euo pipefail
cd "$(dirname "$0")/.."
SOURCE="build/Desk Crew.app"
TARGET="/Applications/Desk Crew.app"
if pgrep -x DeskCrew >/dev/null; then
  echo "Desk Crew가 켜져 있습니다. 메뉴바 아이콘에서 종료한 뒤 다시 실행해 주세요." >&2
  exit 1
fi
if [ -e "$TARGET" ] && [ "$(defaults read "$TARGET/Contents/Info" CFBundleIdentifier)" != "local.deskcrew" ]; then
  echo "$TARGET 은 다른 앱입니다. 설치하지 않았습니다." >&2
  exit 1
fi
rm -rf "$TARGET"
ditto "$SOURCE" "$TARGET"
codesign --verify "$TARGET"
echo "설치했습니다: $TARGET"
