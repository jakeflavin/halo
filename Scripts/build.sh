#!/bin/zsh
# Builds Halo from the command line. Usage: Scripts/build.sh [Debug|Release]
# The app lands in .dd/Build/Products/<configuration>/Halo.app. Signing follows Config/Base.xcconfig and your
# Config/Local.xcconfig: ad hoc with no team, which runs on this Mac only.
set -euo pipefail
cd "${0:A:h:h}"
configuration=${1:-Debug}
[[ $configuration == (Debug|Release) ]] || { echo "usage: Scripts/build.sh [Debug|Release]"; exit 1; }

Scripts/bootstrap.sh
echo "==> Testing HaloKit"
swift test --package-path HaloKit 2>&1 | tail -1
echo "==> Building Halo ($configuration)"
xcodebuild -project Halo.xcodeproj -scheme Halo -configuration $configuration \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath .dd \
  -skipPackagePluginValidation build | grep -E "error:|BUILD (SUCCEEDED|FAILED)" || true
app=.dd/Build/Products/$configuration/Halo.app
[[ -d $app ]] || { echo "The build failed."; exit 1; }
echo "==> $app"
