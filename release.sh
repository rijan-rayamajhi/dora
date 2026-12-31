#!/bin/sh
# Makes dist/Dora.dmg for a release. No Apple account is needed, and no name is put into the app.
set -e; cd "$(dirname "$0")"
[ -x Dora/speech/DoraVoice ] || ./build-voice.sh
T="$(mktemp -d "${TMPDIR:-/tmp}/dora-release.XXXXXX")"; trap 'rm -rf "$T"' EXIT
build() { xcodebuild -project Dora.xcodeproj -scheme Dora -configuration Release -derivedDataPath "$T/$1" CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= "SWIFT_ACTIVE_COMPILATION_CONDITIONS=$2" build -quiet; }
build tests TESTS
DORA_PROFILE="$T/profile-test.md" "$T/tests/Build/Products/Release/Dora.app/Contents/MacOS/Dora" --check-policy
build app ""
A="$T/app/Build/Products/Release/Dora.app"
mkdir -p "$T/disk" dist; ditto "$A" "$T/disk/Dora.app"
cp LICENSE THIRD_PARTY.md "$T/disk/Dora.app/Contents/Resources/"; cp -R third-party "$T/disk/Dora.app/Contents/Resources/"
# Debug information names the folder the app was built in, and with it the account.
strip -S "$T/disk/Dora.app/Contents/MacOS/Dora"
if grep -rqa "$HOME" "$T/disk/Dora.app"; then echo "The app still names $HOME"; exit 1; fi
# The licences changed the app, so it is signed once more, the voice engine first.
codesign --force --options runtime --sign - "$T/disk/Dora.app/Contents/Resources/speech/DoraVoice"
codesign --force --options runtime --entitlements Dora/Dora.entitlements --sign - "$T/disk/Dora.app"
codesign --verify --deep --strict "$T/disk/Dora.app"
ln -s /Applications "$T/disk/Applications"
# Without a paid Apple account macOS stops the first start, so the way past it lies next to the app.
cat > "$T/disk/If macOS blocks Dora.txt" <<'TEXT'
1. Drag Dora into Applications and open her there.
2. macOS says it could not verify her. Choose Done.
3. Open System Settings, Privacy & Security, scroll down and choose Open Anyway.

You need to do this once. macOS asks because Dora is made without a paid Apple developer account.
She also needs Claude Code, signed in with your own account: https://code.claude.com/docs/en/setup
TEXT
rm -f dist/Dora.dmg; hdiutil create -quiet -volname Dora -srcfolder "$T/disk" -format UDZO dist/Dora.dmg
(cd dist && shasum -a 256 Dora.dmg > Dora.dmg.sha256 && cat Dora.dmg.sha256)
