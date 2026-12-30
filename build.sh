#!/bin/zsh
# Builds eve.app and puts it in your Applications folder. Needs an Apple chip, macOS 26 and Apple's command line tools (xcode-select --install).
set -e; cd -- "${0:A:h}"; app=~/Applications/eve.app
stop() { echo "$1" >&2; exit 1; }
# First, whether this Mac can build it.
[[ "$(sysctl -n hw.optional.arm64 2>/dev/null)" == 1 ]] || stop "eve needs a Mac with an Apple chip (M1 or newer), and this one has an Intel chip."
os=$(sw_vers -productVersion); (( ${os%%.*} >= 26 )) || stop "eve needs macOS 26 or newer, and this Mac has macOS $os. Update it in System Settings, General, Software Update."
# Every Apple compiler on this Mac that is new enough, newest first. An older Xcode may be the chosen one while a newer compiler sits beside it.
chosen=${DEVELOPER_DIR:-$(xcode-select -p 2>/dev/null || true)}; found=(); why=""
for d in "$chosen" /Library/Developer/CommandLineTools /Applications/Xcode*.app/Contents/Developer(N) ~/Applications/Xcode*.app/Contents/Developer(N); do
  [[ -n "$d" && -d "$d" ]] && (( ! ${found[(I)* $d]} )) || continue
  v=$(DEVELOPER_DIR=$d xcrun swiftc --version 2>&1) || { why=${why:-"Apple's tools aren't ready. Open Xcode once and accept its licence (or run: sudo xcodebuild -license), then run this again."}; continue; }
  [[ "$v" =~ 'Swift version ([0-9]+)\.([0-9]+)(\.([0-9]+))?' ]] || continue
  n=$(( match[1] * 10000 + match[2] * 100 + ${match[4]:-0} )); s=$(DEVELOPER_DIR=$d xcrun --sdk macosx --show-sdk-version 2>/dev/null) || s=0
  if (( n >= 60200 && ${s%%.*} >= 26 )); then found+=("$n $d"); else why="Apple's developer tools are too old (Swift $match[1].$match[2]; eve needs 6.2 or newer with macOS 26). Update them in System Settings, General, Software Update, or update Xcode, then run this again."; fi
done
(( ${#found} )) || stop "${why:-Apple's command line tools are missing. Run: xcode-select --install, wait until it has finished, then run this again.}"
found=("${(@On)found}")

# Which release this is. Only an untouched copy has a number, and only that one updates itself, so changes of your own are never replaced.
n=0
if [[ -n "$EVE_STAGE" ]]; then n=${EVE_NUMBER:-0}
elif [[ -f RELEASE ]] && tail -n +2 RELEASE | shasum -a 256 -c --status 2>/dev/null && [[ $(ls Sources/*.swift | wc -l) -eq $(grep -c '  Sources/' RELEASE) ]]; then n=$(head -1 RELEASE | cut -d' ' -f2); fi
[[ "$n" == <-> ]] || n=0

echo "Building eve. This can take a few minutes."
A=build/eve.app; rm -rf "$A"; mkdir -p "$A/Contents/MacOS" "$A/Contents/Resources"
# Without -target, a newer compiler would mark the app as needing a newer macOS.
built=""
for f in $found; do
  # If the newest one can't build it, the next may.
  DEVELOPER_DIR=${f#* } xcrun swiftc -O -swift-version 5 -parse-as-library -target arm64-apple-macosx26.0 "$@" Sources/*.swift -o "$A/Contents/MacOS/Eve" && { built=1; break; }
done
[[ -n "$built" ]] || stop "eve didn't build. The lines with \"error:\" above say why."
cp Eve.icns Ball.png "$A/Contents/Resources/"
cat > "$A/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd"><plist version="1.0"><dict>
<key>CFBundleName</key><string>eve</string><key>CFBundleDisplayName</key><string>eve</string><key>CFBundleExecutable</key><string>Eve</string><key>CFBundleIdentifier</key><string>local.eve.app</string>
<key>CFBundleIconFile</key><string>Eve</string><key>CFBundlePackageType</key><string>APPL</string><key>CFBundleShortVersionString</key><string>1.0</string><key>CFBundleVersion</key><string>1</string>
<key>EveRelease</key><string>$n</string>
<key>LSMinimumSystemVersion</key><string>26.0</string><key>LSUIElement</key><true/><key>NSHighResolutionCapable</key><true/>
<key>NSRemindersFullAccessUsageDescription</key><string>So eve can add reminders for you when you ask.</string>
<key>NSCalendarsWriteOnlyAccessUsageDescription</key><string>So eve can add events for you when you ask. It can't see what's already in your calendar.</string>
<key>NSAppleEventsUsageDescription</key><string>So eve can play music, make notes and change simple settings when you ask.</string>
<key>NSDesktopFolderUsageDescription</key><string>So eve can find and tidy your files when you ask.</string>
<key>NSDocumentsFolderUsageDescription</key><string>So eve can find and tidy your files when you ask.</string>
<key>NSDownloadsFolderUsageDescription</key><string>So eve can find and tidy your files when you ask.</string>
<key>NSMicrophoneUsageDescription</key><string>So you can talk to eve. It only listens while it's open.</string>
</dict></plist>
P
xattr -cr "$A"
# The hardened runtime keeps other programs from loading their own code into eve and using its permissions. Under it, eve has to say what it needs.
R=build/eve.entitlements; cat > "$R" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>com.apple.security.device.audio-input</key><true/>
<key>com.apple.security.automation.apple-events</key><true/>
<key>com.apple.security.personal-information.calendars</key><true/>
</dict></plist>
P
# Signs eve with a key made on this Mac the first time, and kept only here. macOS then sees every later build as the same app, so nobody has to say yes to everything again.
K=${EVE_KEYS:-~/Library/Application\ Support/eve-signing}; KC="$K/eve.keychain-db"
newkey() {
  # Left over from a first try that was cut short: out of the way, never deleted.
  [[ -e "$KC" ]] && { mv "$KC" "$KC.old-$(date +%s)" || return 1; }
  mkdir -p "$K" && chmod 700 "$K" && (umask 077; /usr/bin/openssl rand -hex 24 > "$K/pass") || return 1
  local t; t=$(mktemp -d) || return 1
  printf '[req]\ndistinguished_name=d\nx509_extensions=x\nprompt=no\n[d]\nCN=eve on this Mac\n[x]\nkeyUsage=critical,digitalSignature\nextendedKeyUsage=critical,codeSigning\nbasicConstraints=critical,CA:false\n' > "$t/c"
  /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -sha256 -days 7300 -config "$t/c" -keyout "$t/k.pem" -out "$K/cert.pem" 2>/dev/null &&
  /usr/bin/openssl pkcs12 -export -inkey "$t/k.pem" -in "$K/cert.pem" -out "$t/k.p12" -passout file:"$K/pass" 2>/dev/null &&
  security create-keychain -p "$(<"$K/pass")" "$KC" && security set-keychain-settings "$KC" &&
  security import "$t/k.p12" -k "$KC" -P "$(<"$K/pass")" -T /usr/bin/codesign >/dev/null 2>&1 &&
  security set-key-partition-list -S apple-tool:,apple: -s -k "$(<"$K/pass")" "$KC" >/dev/null 2>&1
  local ok=$?; rm -rf "$t"; (( ok )) && rm -f "$K/cert.pem"; return $ok
}
sign() {
  [[ -s "$K/cert.pem" && -s "$K/pass" && -f "$KC" ]] || newkey || return 1
  local before h ok; before=("${(@f)$(security list-keychains -d user | sed 's/^ *"//;s/"$//')}"); before=("${(@)before:#$KC}"); before=("${(@)before:#}")
  (( ${#before} )) || return 1
  h=$(/usr/bin/openssl x509 -in "$K/cert.pem" -noout -fingerprint -sha1 | sed 's/.*=//;s/://g') || return 1
  security unlock-keychain -p "$(<"$K/pass")" "$KC" || return 1
  # On the list only while signing, then your list is put back exactly as it was.
  trap 'security list-keychains -d user -s "${before[@]}"' EXIT INT TERM
  security list-keychains -d user -s "${before[@]}" "$KC"
  codesign --force --options runtime --entitlements "$R" --timestamp=none --keychain "$KC" -s "$h" "$A" 2>/dev/null; ok=$?
  security list-keychains -d user -s "${before[@]}"; trap - EXIT INT TERM; security lock-keychain "$KC" 2>/dev/null
  return $ok
}
own=1; sign || { own=""; [[ -z "$EVE_STAGE" ]] || stop "The key could not be used."; echo "eve couldn't make its own key, so macOS may ask for the permissions again after each update."; codesign --force --options runtime --entitlements "$R" -s - "$A"; }
codesign --verify "$A" || stop "eve was built but couldn't be signed."
# An update that eve is making for itself. eve changes over when nobody is using it.
[[ -z "$EVE_STAGE" ]] || { echo "ready"; exit 0; }
if [[ "$*" == *TESTING* ]]; then echo "Test build is in $A"; exit; fi
# What macOS knows eve by. If it is the same as before, the permissions stay.
mark() { codesign -d -r- "$1" 2>/dev/null | sed -n 's/^.*designated => //p'; }
old=""; [[ -d "$app" ]] && old=$(mark "$app")
# A copy that is running is closed first. Only the one in Applications, never another app with that name.
running() { ps -xwwo pid=,comm= | awk -v p="$app/Contents/MacOS/Eve" '{ i = $1; sub(/^ *[0-9]+ +/, "") } $0 == p { print i }'; }
if [[ -n "$(running)" ]]; then
  kill $(running) 2>/dev/null || true
  for i in {1..50}; do [[ -z "$(running)" ]] && break; sleep 0.1; done
  [[ -z "$(running)" ]] || kill -9 $(running) 2>/dev/null || true
fi
mkdir -p ~/Applications; rsync -a --delete "$A/" "$app/"; open "$app"; echo "eve is in your Applications folder, and open."
# Said only when it is so: see Update.able and Update.same.
if (( n == 0 )); then echo "This copy isn't exactly the released one, so it won't update itself."
elif [[ -z "$own" ]]; then echo "Without its own key eve can't update itself, so run this again now and then to get the newest one."
elif [[ "$(defaults read local.eve.app updateOff 2>/dev/null)" == 1 ]]; then echo "Updating by itself is turned off. You can turn it on in the menu of eve's bar."
else echo "From now on eve updates itself."; fi
echo "Good to know: hold Shift for about a second to turn eve on, and again to turn it off. To use other keys, right-click its bar."
echo "Also, right-click eve's bar at the top of the screen (not the Dock icon) for its menu. Teaching it a job, using it from your phone, choosing Claude or ChatGPT and the dragon are all in there."
if [[ -n "$old" && "$old" != "$(mark "$app")" ]]; then echo "Your Mac will ask for eve's permissions one more time. After this they stay on when you update."; fi
