#!/bin/bash
# The app and its UI tests built for the simulator (ui-check.yml): bash tools/ci/build_app.sh [<simulator id>]
# Without a simulator it only proves that everything compiles. Prints the errors, then the slowest kinds of build step.
if [ -n "$1" ]; then DEST="platform=iOS Simulator,id=$1"; else DEST="generic/platform=iOS Simulator"; fi
xcodebuild build-for-testing -project NexusMobile.xcodeproj -scheme NexusMobileUITests -destination "$DEST" -derivedDataPath DerivedData \
  ARCHS=arm64 ONLY_ACTIVE_ARCH=NO CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=- COMPILER_INDEX_STORE_ENABLE=NO \
  -showBuildTimingSummary > build.log 2>&1
STATUS=$?
grep -E "error:|\*\* " build.log | sort -u | head -n 100
sed -n '/Build Timing Summary/,$p' build.log | grep -E "seconds" | head -n 12
[ "$STATUS" = 0 ] || grep -q "error:" build.log || tail -n 60 build.log | cut -c1-300
exit "$STATUS"
