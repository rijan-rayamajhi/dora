#!/bin/sh
# Builds Dora and installs it in your Applications folder (~/Applications).
set -e; cd "$(dirname "$0")"
./build-voice.sh
B="${TMPDIR:-/tmp}/edith-build"
T="${TMPDIR:-/tmp}/edith-tests"
# The copy with the test commands is checked first and then removed; it is never installed.
trap 'rm -rf "$T"' EXIT
xcodebuild -project Edith.xcodeproj -scheme Edith -configuration Release -derivedDataPath "$T" SWIFT_ACTIVE_COMPILATION_CONDITIONS=TESTS build -quiet
EDITH_PROFILE="$T/profile-test.md" "$T/Build/Products/Release/Dora.app/Contents/MacOS/Dora" --check-policy
xcodebuild -project Edith.xcodeproj -scheme Edith -configuration Release -derivedDataPath "$B" build -quiet
A="$HOME/Applications/Dora.app"; OLD="$HOME/Applications/Edith.app" # her name before
running() { pgrep -f "^$1/Contents/MacOS/(Dora|Edith)$" >/dev/null; }
WAS=new
for X in "$OLD" "$A"; do
  [ -d "$X" ] || continue
  [ "$WAS" = open ] || WAS=closed
  running "$X" || continue
  WAS=open # ask this exact copy to quit, and wait until it has
  osascript -l JavaScript -e 'ObjC.import("AppKit"); function run(a) { $.NSWorkspace.sharedWorkspace.runningApplications.js.filter(x => x.bundleURL.js && x.bundleURL.path.js === a[0]).forEach(x => x.terminate) }' "$X" >/dev/null 2>&1 || true
  for i in 1 2 3 4 5 6 7 8 9 10; do running "$X" || break; sleep 0.5; done
  if running "$X"; then echo "Dora is still open. Quit it, then run this again."; exit 1; fi
done
# Two apps with the same id would confuse macOS, so the old one goes to the Trash.
if [ -d "$OLD" ]; then mv -n "$OLD" "$HOME/.Trash/Edith (now Dora) $(date +%Y-%m-%d-%H%M%S).app"; fi
mkdir -p "$HOME/Applications"; rm -rf "$A"
ditto "$B/Build/Products/Release/Dora.app" "$HOME/Applications/Dora.app"
if [ "$WAS" = closed ]; then echo "Installed. Dora was closed, so she stays closed until you open her."; else open "$HOME/Applications/Dora.app"; fi
