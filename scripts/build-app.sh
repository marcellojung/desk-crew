#!/bin/bash
# build/Desk Crew.app 을 만듭니다 (로컬 서명)
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release --product DeskCrew
APP="build/Desk Crew.app"
rm -rf "$APP" build/AppIcon.iconset
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build/AppIcon.iconset
cp .build/release/DeskCrew "$APP/Contents/MacOS/DeskCrew"
cp -R Resources/Characters "$APP/Contents/Resources/Characters"
cp Resources/fields.json "$APP/Contents/Resources/fields.json"
for size in 16 32 128 256 512; do
  sips -z $size $size Resources/AppIcon.png --out "build/AppIcon.iconset/icon_${size}x${size}.png" >/dev/null
  sips -z $((size * 2)) $((size * 2)) Resources/AppIcon.png --out "build/AppIcon.iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>DeskCrew</string>
<key>CFBundleIdentifier</key><string>local.deskcrew</string>
<key>CFBundleName</key><string>Desk Crew</string>
<key>CFBundleDevelopmentRegion</key><string>ko</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$APP"
echo "완료: $APP"
