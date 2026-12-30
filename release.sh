#!/bin/sh
# Makes dist/Dora.dmg for a release. No Apple account is needed, and no name is put into the app.
set -e; cd "$(dirname "$0")"
[ -x Edith/speech/EdithVoice ] || ./build-voice.sh
T="$(mktemp -d "${TMPDIR:-/tmp}/edith-release.XXXXXX")"; trap 'rm -rf "$T"' EXIT
build() { xcodebuild -project Edith.xcodeproj -scheme Edith -configuration Release -derivedDataPath "$T/$1" CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= "SWIFT_ACTIVE_COMPILATION_CONDITIONS=$2" build -quiet; }
build tests TESTS
EDITH_PROFILE="$T/profile-test.md" "$T/tests/Build/Products/Release/Dora.app/Contents/MacOS/Dora" --check-policy
build app ""
A="$T/app/Build/Products/Release/Dora.app"
mkdir -p "$T/disk" dist; ditto "$A" "$T/disk/Dora.app"
cp LICENSE THIRD_PARTY.md "$T/disk/Dora.app/Contents/Resources/"; cp -R third-party "$T/disk/Dora.app/Contents/Resources/"
# Debug information names the folder the app was built in, and with it the account.
strip -S "$T/disk/Dora.app/Contents/MacOS/Dora"
if grep -rqa "$HOME" "$T/disk/Dora.app"; then echo "The app still names $HOME"; exit 1; fi
# The licences changed the app, so it is signed once more, the voice engine first.
codesign --force --options runtime --sign - "$T/disk/Dora.app/Contents/Resources/speech/EdithVoice"
codesign --force --options runtime --entitlements Edith/Edith.entitlements --sign - "$T/disk/Dora.app"
codesign --verify --deep --strict "$T/disk/Dora.app"
ln -s /Applications "$T/disk/Applications"
rm -f dist/Dora.dmg; hdiutil create -quiet -volname Dora -srcfolder "$T/disk" -format UDZO dist/Dora.dmg
(cd dist && shasum -a 256 Dora.dmg > Dora.dmg.sha256 && cat Dora.dmg.sha256)
