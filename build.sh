#!/bin/zsh
# Builds eve.app and puts it in your Applications folder. Needs an Apple chip, macOS 26 and Apple's command line tools (xcode-select --install).
set -e; cd -- "${0:A:h}"; app=~/Applications/eve.app
stop() { echo "$1" >&2; exit 1; }
# First, whether this Mac can build it.
[[ "$(sysctl -n hw.optional.arm64 2>/dev/null)" == 1 ]] || stop "eve needs a Mac with an Apple chip (M1 or newer), and this one has an Intel chip."
os=$(sw_vers -productVersion); (( ${os%%.*} >= 26 )) || stop "eve needs macOS 26 or newer, and this Mac has macOS $os. Update it in System Settings, General, Software Update."
xcode-select -p >/dev/null 2>&1 && xcrun --find swiftc >/dev/null 2>&1 || stop "Apple's command line tools are missing. Run: xcode-select --install, wait until it has finished, then run this again."
v=$(xcrun swiftc --version 2>&1) || stop "Apple's tools aren't ready. Open Xcode once and accept its licence (or run: sudo xcodebuild -license), then run this again."
[[ "$v" =~ 'Swift version ([0-9]+)\.([0-9]+)' ]] || stop "Apple's Swift compiler didn't answer. Run: xcode-select --install, then run this again."
sdk=$(xcrun --sdk macosx --show-sdk-version 2>/dev/null) || sdk=0
(( match[1] * 100 + match[2] >= 602 && ${sdk%%.*} >= 26 )) || stop "Apple's developer tools are too old (Swift $match[1].$match[2]; eve needs 6.2 or newer with macOS 26). Update them in System Settings, General, Software Update, or update Xcode, then run this again."

echo "Building eve. This can take a few minutes."
A=build/eve.app; rm -rf "$A"; mkdir -p "$A/Contents/MacOS" "$A/Contents/Resources"
# Without -target, a newer compiler would mark the app as needing a newer macOS.
xcrun swiftc -O -swift-version 5 -parse-as-library -target arm64-apple-macosx26.0 "$@" Sources/*.swift -o "$A/Contents/MacOS/Eve" || stop "eve didn't build. The lines with \"error:\" above say why."
cp Eve.icns Ball.png "$A/Contents/Resources/"
cat > "$A/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd"><plist version="1.0"><dict>
<key>CFBundleName</key><string>eve</string><key>CFBundleDisplayName</key><string>eve</string><key>CFBundleExecutable</key><string>Eve</string><key>CFBundleIdentifier</key><string>local.eve.app</string>
<key>CFBundleIconFile</key><string>Eve</string><key>CFBundlePackageType</key><string>APPL</string><key>CFBundleShortVersionString</key><string>1.0</string><key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>26.0</string><key>LSUIElement</key><true/><key>NSHighResolutionCapable</key><true/>
<key>NSRemindersFullAccessUsageDescription</key><string>So eve can add reminders for you when you ask.</string>
<key>NSCalendarsWriteOnlyAccessUsageDescription</key><string>So eve can add events for you when you ask. It can't see what's already in your calendar.</string>
<key>NSAppleEventsUsageDescription</key><string>So eve can make notes and change simple settings when you ask.</string>
<key>NSMicrophoneUsageDescription</key><string>So you can talk to eve. It only listens while it's open.</string>
</dict></plist>
P
xattr -cr "$A"; codesign --force -s - "$A"
if [[ "$*" == *TESTING* ]]; then echo "Test build is in $A"; exit; fi
# macOS ties permissions to the exact build, so it matters whether this one differs from the one it replaces.
mark() { codesign -dvvv "$1" 2>&1 | sed -n 's/^CDHash=//p'; }
old=""; [[ -d "$app" ]] && old=$(mark "$app")
# A copy that is running is closed first. Only the one in Applications, never another app with that name.
running() { ps -xwwo pid=,comm= | awk -v p="$app/Contents/MacOS/Eve" '{ i = $1; sub(/^ *[0-9]+ +/, "") } $0 == p { print i }'; }
if [[ -n "$(running)" ]]; then
  kill $(running) 2>/dev/null || true
  for n in {1..50}; do [[ -z "$(running)" ]] && break; sleep 0.1; done
  [[ -z "$(running)" ]] || kill -9 $(running) 2>/dev/null || true
fi
mkdir -p ~/Applications; rsync -a --delete "$A/" "$app/"; open "$app"; echo "eve is in your Applications folder, and open."
if [[ -n "$old" && "$old" != "$(mark "$app")" ]]; then echo "This is a new build, so macOS forgets eve's permissions: when eve asks, switch it off and on again in System Settings, Privacy & Security."; fi
