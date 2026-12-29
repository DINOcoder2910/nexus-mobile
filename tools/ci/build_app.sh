#!/bin/bash
# The app and its UI tests built for the simulator (ui-check.yml): bash tools/ci/build_app.sh [<simulator id> [<build setting>=<value> ...]]
# Without a simulator it only proves that everything compiles. Prints the errors (all of them:
# it goes on after the first), the slowest kinds of build step, then the
# expressions and functions that took the type checker over half a second.
# An expression the type checker can't finish in 90 seconds is an error that names its line, and a build still going after 38 minutes is
# stopped here, before the job's own 45: on Dec 28 one ran into those and left no log, so nobody knew which file it was.
if [ -n "$1" ]; then DEST="platform=iOS Simulator,id=$1"; else DEST="generic/platform=iOS Simulator"; fi
# (the packages come from GitHub: a clone it dropped is asked for again, before anything is built)
for WAIT in 15 45 0; do
  xcodebuild -resolvePackageDependencies -project NexusMobile.xcodeproj -scheme NexusMobileUITests -derivedDataPath DerivedData > packages.log 2>&1 && break
  tail -n 3 packages.log | cut -c1-300
  sleep "$WAIT"
done
STOPPED=$(mktemp -u)
xcodebuild build-for-testing -project NexusMobile.xcodeproj -scheme NexusMobileUITests -destination "$DEST" -derivedDataPath DerivedData \
  ARCHS=arm64 ONLY_ACTIVE_ARCH=NO CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=- COMPILER_INDEX_STORE_ENABLE=NO \
  -IDEBuildingContinueBuildingAfterErrors=YES \
  OTHER_SWIFT_FLAGS='$(inherited) -Xfrontend -warn-long-expression-type-checking=500 -Xfrontend -warn-long-function-bodies=500 -Xfrontend -solver-expression-time-threshold=90' \
  -showBuildTimingSummary "${@:2}" > build.log 2>&1 &
BUILD=$!
( sleep "${BUILD_LIMIT:-2280}"; touch "$STOPPED"; ps -axo etime,command | grep "[s]wift-frontend" | grep -oE "^ *[0-9:-]+|-primary-file [^ ]+" | tail -n 40 >> "$STOPPED"; kill "$BUILD" ) > /dev/null 2>&1 &
WATCH=$!
wait "$BUILD"
STATUS=$?
if [ -e "$STOPPED" ]; then
  echo "error: the build was still going after $(( ${BUILD_LIMIT:-2280} / 60 )) minutes, so it was stopped; it was compiling:"
  cat "$STOPPED"
  STATUS=1
else
  pkill -P "$WATCH" 2> /dev/null; kill "$WATCH" 2> /dev/null
fi
grep -E "error:|\*\* " build.log | sort -u | head -n 100
sed -n '/Build Timing Summary/,$p' build.log | grep -E "seconds" | head -n 12
grep -oE "[^/ ]+\.swift:[0-9]+:[0-9]+: warning: .* took [0-9]+ms to type-check.*" build.log | sort -u |
  awk '{ match($0, /took [0-9]+/); print substr($0, RSTART + 5, RLENGTH - 5) "\t" $0 }' | sort -rn | cut -f2 | head -n 25
[ "$STATUS" = 0 ] || grep -q "error:" build.log || tail -n 60 build.log | cut -c1-300
exit "$STATUS"
