#!/bin/zsh
set -eu
cd "$(dirname "$0")"
mkdir -p build
temp="$(mktemp -d build/mira.XXXXXX)"
app="$temp/bundle/Contents"
mkdir -p "$app/MacOS" "$app/Resources" "$temp/Mira.iconset"
swift Icon.swift "$temp/Mira.iconset"
iconutil -c icns "$temp/Mira.iconset" -o "$app/Resources/Mira.icns"
cat > "$app/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Mira</string>
<key>CFBundleExecutable</key><string>Mira</string>
<key>CFBundleIdentifier</key><string>io.github.mira.androidviewer</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIconFile</key><string>Mira</string>
<key>CFBundleShortVersionString</key><string>1.6.2</string>
<key>CFBundleVersion</key><string>10</string>
<key>CFBundleDevelopmentRegion</key><string>es</string>
<key>NSCameraUsageDescription</key><string>Mira muestra tu cámara en Stream cuando la activás y usa la entrada USB para ver la pantalla del iPhone o iPad.</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
swiftc -target arm64-apple-macosx14.0 -O -whole-module-optimization -file-prefix-map "$PWD"=. -swift-version 5 ReturnPanel.swift Layers.swift Studio.swift AppleInput.swift Controls.swift Wall.swift Apple.swift Files.swift Stream.swift Model.swift Mira.swift -o "$app/MacOS/Mira"
strip -x "$app/MacOS/Mira"
codesign --force --sign - "$temp/bundle"
codesign --verify --strict "$temp/bundle"
mkdir -p build/Mira.app
cp -RX "$app" build/Mira.app/
codesign --verify build/Mira.app
