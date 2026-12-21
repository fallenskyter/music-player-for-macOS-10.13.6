#!/bin/bash
# Для macOS 10.13.6: сборка на Mac или в GitHub Actions
set -e
cd "$(dirname "$0")"
APP="Fallen Player.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
xcrun -sdk macosx swiftc -O -swift-version 4.2 -target x86_64-apple-macosx10.13 -Xlinker -rpath -Xlinker @executable_path/../Frameworks \
  main.swift RetroWavePlayer.swift Views.swift -o "$APP/Contents/MacOS/RetroWave"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>RetroWave</string>
<key>CFBundleIdentifier</key><string>local.retrowave.player</string>
<key>CFBundleName</key><string>Fallen Player</string>
<key>CFBundleIconFile</key><string>icon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>3.0</string>
<key>LSMinimumSystemVersion</key><string>10.13</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
# High Sierra не содержит Swift, поэтому кладём его библиотеки внутрь .app
LIB="$(dirname "$(xcrun -f swiftc)")/../lib"
SRC="$LIB/swift-5.0/macosx"
[ -d "$SRC" ] || SRC="$LIB/swift/macosx"
xcrun swift-stdlib-tool --copy --platform macosx --source-libraries "$SRC" \
  --scan-executable "$APP/Contents/MacOS/RetroWave" --destination "$APP/Contents/Frameworks"
test -f "$APP/Contents/Frameworks/libswiftCore.dylib" || { echo "Нет библиотек Swift"; exit 1; }
mkdir -p "$APP/Contents/Resources"
cp icon.icns "$APP/Contents/Resources/icon.icns"
codesign --force --deep -s - "$APP"
echo "Готово: $APP"
