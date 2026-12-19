#!/usr/bin/env bash
# Tests Core on the Mac, then builds the app for the iOS simulator without signing.
#
# Usage: ios/build.sh [X.Y.Z]
# The version can also come from the VERSION environment variable, and may be written as the release
# tag (vX.Y.Z). Without one, the build is 0.0.0.
# The app is written to ios/build/Build/Products/Debug-iphonesimulator/PeopleFace.app.
set -euo pipefail

version=${1:-${VERSION:-0.0.0}}
version=${version#v}
if [[ ! $version =~ ^([0-9]+)\.([0-9]+)\.([0-9]+)(-[0-9A-Za-z.-]+)?$ ]]; then
  echo "build.sh: '$version' is not a version like 1.2.3" >&2
  exit 2
fi
# iOS accepts only numbers, so a prerelease suffix is left out. The build number is calculated as
# the Android versionCode is: MAJOR*10000 + MINOR*100 + PATCH, and at least 1.
marketing="${BASH_REMATCH[1]}.${BASH_REMATCH[2]}.${BASH_REMATCH[3]}"
number=$((10#${BASH_REMATCH[1]} * 10000 + 10#${BASH_REMATCH[2]} * 100 + 10#${BASH_REMATCH[3]}))
if ((number < 1)); then number=1; fi

cd "$(dirname "${BASH_SOURCE[0]}")"

xcodebuild -version
swift test --package-path Core

# The generic destination needs no particular simulator model. One architecture is enough here.
xcodebuild build \
  -project PeopleFace.xcodeproj \
  -scheme PeopleFace \
  -configuration Debug \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath build \
  -quiet \
  ARCHS="$(uname -m)" \
  MARKETING_VERSION="$marketing" \
  CURRENT_PROJECT_VERSION="$number" \
  CODE_SIGNING_ALLOWED=NO

echo "Built PeopleFace $marketing ($number): $PWD/build/Build/Products/Debug-iphonesimulator/PeopleFace.app"
