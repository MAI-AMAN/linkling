#!/bin/bash
# Builds Linkling.app in this folder.
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
mkdir -p Linkling.app/Contents/MacOS Linkling.app/Contents/Resources
cp .build/release/Linkling Linkling.app/Contents/MacOS/Linkling
cp Resources/* Linkling.app/Contents/Resources/
cat > Linkling.app/Contents/Info.plist <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Linkling</string>
<key>CFBundleIdentifier</key><string>app.linkling.librarian</string>
<key>CFBundleExecutable</key><string>Linkling</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>2.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
P
codesign --force --sign - Linkling.app
echo "Built Linkling.app"
