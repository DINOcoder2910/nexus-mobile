#!/bin/bash
# The app and its UI tests built for the simulator (ui-check.yml): bash tools/ci/build_app.sh [<simulator id>|tests [<build setting>=<value> ...]]
# Without a simulator it only proves that everything compiles. Prints the errors (all of them:
# it goes on after the first), the slowest kinds of build step, then the
# expressions and functions that took the type checker over half a second.
# "tests" for the simulator id builds it for the simulators of this Mac's kind (Intel or arm64) with none running: an Intel Mac took
# over 35 minutes with one booting beside the build, against 12 without. No id: for arm64, as the app ships.
ARCH=arm64; DEST="generic/platform=iOS Simulator"
if [ -n "$1" ]; then
  ARCH=$(uname -m)
  [ "$1" = tests ] || DEST="platform=iOS Simulator,id=$1"
  sh tools/ci/intel_core.sh || exit 1
fi
xcodebuild build-for-testing -project NexusMobile.xcodeproj -scheme NexusMobileUITests -destination "$DEST" -derivedDataPath DerivedData \
  ARCHS="$ARCH" ONLY_ACTIVE_ARCH=NO CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=- COMPILER_INDEX_STORE_ENABLE=NO \
  -IDEBuildingContinueBuildingAfterErrors=YES \
  OTHER_SWIFT_FLAGS='$(inherited) -Xfrontend -warn-long-expression-type-checking=500 -Xfrontend -warn-long-function-bodies=500' \
  -showBuildTimingSummary "${@:2}" > build.log 2>&1
STATUS=$?
grep -E "error:|\*\* " build.log | sort -u | head -n 100
sed -n '/Build Timing Summary/,$p' build.log | grep -E "seconds" | head -n 12
grep -oE "[^/ ]+\.swift:[0-9]+:[0-9]+: warning: .* took [0-9]+ms to type-check.*" build.log | sort -u |
  awk '{ match($0, /took [0-9]+/); print substr($0, RSTART + 5, RLENGTH - 5) "\t" $0 }' | sort -rn | cut -f2 | head -n 25
[ "$STATUS" = 0 ] || grep -q "error:" build.log || tail -n 60 build.log | cut -c1-300
exit "$STATUS"
