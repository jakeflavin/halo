#!/bin/zsh
# Gets a fresh clone ready to build: checks the tools and generates Halo.xcodeproj. Safe to run again.
# Usage: Scripts/bootstrap.sh
set -e
cd "${0:A:h:h}"

step() { print -P "%B==> $1%b"; }
fail() { print -P "%F{red}$1%f"; exit 1; }

step "Checking the Mac"
[[ "$(uname -m)" == "arm64" ]] || fail "Halo needs a Mac with Apple Silicon."
major=$(sw_vers -productVersion | cut -d. -f1)
(( major >= 26 )) || fail "Halo needs macOS 26 or later (this Mac has $(sw_vers -productVersion))."

step "Checking Xcode"
xcode-select -p >/dev/null 2>&1 || fail "Install Xcode 27 from the App Store, open it once, then run this again."
xver=$(xcodebuild -version | head -1 | awk '{print $2}')
(( ${xver%%.*} >= 27 )) || fail "Halo needs Xcode 27 or later (found $xver)."

step "Checking XcodeGen"
if ! command -v xcodegen >/dev/null; then
  command -v brew >/dev/null || fail "Install Homebrew (https://brew.sh) or XcodeGen (https://github.com/yonaskolb/XcodeGen), then run this again."
  brew install xcodegen
fi

step "Generating Halo.xcodeproj"
xcodegen generate --quiet

print -P "%F{green}Ready.%f Open Halo.xcodeproj, or run Scripts/build.sh."
