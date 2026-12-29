#!/bin/bash
# Builds "Kana Orbit.app" for Apple silicon and Intel. Needs Xcode or its command line tools.
set -euo pipefail
cd "$(dirname "$0")"
rm -rf build; app="build/Kana Orbit.app"; mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" build/KanaOrbit.iconset
for arch in arm64 x86_64; do
  swiftc -O -swift-version 5 -target $arch-apple-macos14.0 Sources/*.swift -o build/$arch &
  pids="${pids:-} $!"
done
for p in $pids; do wait "$p"; done
lipo -create build/arm64 build/x86_64 -output "$app/Contents/MacOS/KanaOrbit"
cat > "$app/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Kana Orbit</string>
<key>CFBundleIdentifier</key><string>io.github.marksleblanc85.KanaOrbit</string>
<key>CFBundleExecutable</key><string>KanaOrbit</string>
<key>CFBundleIconFile</key><string>KanaOrbit</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
P
"$app/Contents/MacOS/KanaOrbit" --icon build/KanaOrbit.iconset
iconutil -c icns build/KanaOrbit.iconset -o "$app/Contents/Resources/KanaOrbit.icns"
codesign --force --sign - "$app"
ditto -c -k --keepParent "$app" build/KanaOrbit-mac.zip
echo "Built $app"
