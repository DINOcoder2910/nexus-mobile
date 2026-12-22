#!/bin/sh
# The Xcode project from project.yml, on a GitHub Mac. XcodeGen comes as its own release zip (3 seconds): `brew install` first
# updates Homebrew, which took 2.9 minutes on the median Mac (Dec 10 to 21 2026). brew stays as the fallback.
set -e
V=2.49.1
T=${RUNNER_TEMP:-/tmp}/xg
if ! command -v xcodegen >/dev/null; then
  if curl -fsSL --retry 3 -o "$T.zip" "https://github.com/yonaskolb/XcodeGen/releases/download/$V/xcodegen.zip" && unzip -q -o "$T.zip" -d "$T"; then
    PATH="$T/xcodegen/bin:$PATH"
  else
    HOMEBREW_NO_AUTO_UPDATE=1 brew install xcodegen
  fi
fi
xcodegen generate
