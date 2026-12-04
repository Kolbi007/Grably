#!/bin/zsh
# Builds Grably from source and installs it in /Applications.
#
#   scripts/build-local.sh
#
# Signing: by default the app is signed ad hoc, which works but makes macOS ask for
# Screen Recording and Microphone permission again after every rebuild. To keep the
# permissions, create a code signing certificate in Keychain Access
# (Certificate Assistant > Create a Certificate, type "Code Signing") and pass its name:
#
#   SIGN_IDENTITY="My Signing Certificate" scripts/build-local.sh
set -euo pipefail

REPO=${0:A:h:h}
DD=~/Library/Caches/grably-build
DEST=/Applications/Grably.app
SIGN_IDENTITY=${SIGN_IDENTITY:--}

# Unsigned build; the app is signed below. The hardened runtime is left off because
# Xcode signs the bundled Sparkle framework with a different identity.
xcodebuild -project $REPO/Grably.xcodeproj -scheme Grably -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath $DD CODE_SIGN_IDENTITY="-" CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM="" \
  ENABLE_HARDENED_RUNTIME=NO build | grep -E "error:|BUILD (SUCCEEDED|FAILED)"

osascript -e 'tell application id "io.github.kolbi007.Grably" to quit' 2>/dev/null || true
sleep 1
rm -rf $DEST
ditto $DD/Build/Products/Release/Grably.app $DEST
codesign --force --deep --sign "$SIGN_IDENTITY" --entitlements $REPO/Grably/Grably.entitlements $DEST
open $DEST
echo "Installed $DEST"
