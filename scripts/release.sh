#!/bin/zsh
# Publishes a new version of Grably on GitHub, including the update feed that installed
# copies check.
#
#   scripts/release.sh 1.3 notes.md
#
# Needs, in the login keychain: the "Grably Signing" certificate and the Sparkle key
# (account "grably"). See docs/MAINTAINING.md.
set -euo pipefail

VERSION=${1:?Usage: scripts/release.sh <version> <release-notes.md>}
NOTES=${2:?Usage: scripts/release.sh <version> <release-notes.md>}
REPO=${0:A:h:h}
PROJECT=$REPO/Grably.xcodeproj/project.pbxproj
SPARKLE_BIN=~/Library/Caches/grably-build/SourcePackages/artifacts/sparkle/Sparkle/bin
WORK=$(mktemp -d)

[[ -f $NOTES ]] || { echo "No release notes at $NOTES"; exit 1; }
[[ -z $(git -C $REPO status --porcelain) ]] || { echo "Commit or stash your changes first"; exit 1; }

# Sparkle compares the build number, so it must go up with every release
BUILD=$(( $(grep -m1 -o 'CURRENT_PROJECT_VERSION = [0-9]*' $PROJECT | grep -o '[0-9]*$') + 1 ))
sed -i '' "s/MARKETING_VERSION = [0-9.]*;/MARKETING_VERSION = $VERSION;/g; s/CURRENT_PROJECT_VERSION = [0-9]*;/CURRENT_PROJECT_VERSION = $BUILD;/g" $PROJECT
echo "Version $VERSION, build $BUILD"

SIGN_IDENTITY="Grably Signing" $REPO/scripts/build-local.sh

mkdir -p $WORK/archives
ditto -c -k --sequesterRsrc --keepParent /Applications/Grably.app $WORK/archives/Grably.zip
$SPARKLE_BIN/generate_appcast --account grably \
  --download-url-prefix "https://github.com/Kolbi007/Grably/releases/download/v$VERSION/" \
  -o $WORK/appcast.xml $WORK/archives

git -C $REPO commit -qam "chore: release $VERSION"
git -C $REPO push -q
gh release create "v$VERSION" $WORK/archives/Grably.zip $WORK/appcast.xml \
  --repo Kolbi007/Grably --title "Grably $VERSION" --notes-file $NOTES --target main
