#!/bin/sh
set -eu
cd "$(dirname "$0")"
app="Orca Pets.app"
mkdir -p .build "$app/Contents/MacOS" "$app/Contents/Resources"
for arch in arm64 x86_64; do
  swiftc -O -target "$arch-apple-macosx13.0" native/main.swift native/Library.swift -o ".build/$arch"
done
lipo -create .build/arm64 .build/x86_64 -output "$app/Contents/MacOS/OrcaPets"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>OrcaPets</string>
<key>CFBundleIdentifier</key><string>local.orcapets.desktop</string>
<key>CFBundleName</key><string>Orca Pets</string>
<key>CFBundleDisplayName</key><string>Orca Pets</string>
<key>CFBundleVersion</key><string>5</string>
<key>CFBundleShortVersionString</key><string>1.1.0</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$app"
codesign --verify --strict --all-architectures "$app"
