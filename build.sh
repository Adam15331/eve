#!/bin/zsh
# Builds eve.app and puts it in your Applications folder. Needs macOS 26 and Apple's command line tools (xcode-select --install).
set -e; cd "$(dirname "$0")"; A=build/eve.app; rm -rf "$A"; mkdir -p "$A/Contents/MacOS" "$A/Contents/Resources"
swiftc -O -swift-version 5 -parse-as-library $@ Sources/*.swift -o "$A/Contents/MacOS/Eve"
cp Eve.icns Ball.png "$A/Contents/Resources/"
cat > "$A/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd"><plist version="1.0"><dict>
<key>CFBundleName</key><string>eve</string><key>CFBundleDisplayName</key><string>eve</string><key>CFBundleExecutable</key><string>Eve</string><key>CFBundleIdentifier</key><string>local.eve.app</string>
<key>CFBundleIconFile</key><string>Eve</string><key>CFBundlePackageType</key><string>APPL</string><key>CFBundleShortVersionString</key><string>1.0</string><key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>26.0</string><key>LSUIElement</key><true/><key>NSHighResolutionCapable</key><true/>
<key>NSRemindersFullAccessUsageDescription</key><string>So eve can add a reminder when you ask for one.</string>
<key>NSCalendarsWriteOnlyAccessUsageDescription</key><string>So eve can add something to your calendar when you ask. It can't read your calendar.</string>
<key>NSAppleEventsUsageDescription</key><string>So eve can make notes and switch between dark and light when you ask.</string>
<key>NSMicrophoneUsageDescription</key><string>So you can talk to eve. It listens while its ball is on screen, and stops when you press the square.</string>
</dict></plist>
P
xattr -cr "$A"; codesign --force -s - "$A"
if [[ "$*" == *TESTING* ]]; then echo "Test build is in $A"; exit; fi
mkdir -p ~/Applications; rsync -a --delete "$A/" ~/Applications/eve.app/; echo "eve is in your Applications folder."; open ~/Applications/eve.app
