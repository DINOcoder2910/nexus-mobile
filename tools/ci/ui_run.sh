#!/bin/bash
# The UI tests of one simulator, from the app already built for testing (ui-check.yml):
#   bash tools/ci/ui_run.sh pad|phone <simulator id> "<classes>" "<-skip-testing:... arguments>"
# Writes <pad|phone>.log, <pad|phone>.xcresult and <pad|phone>-status.txt. It always exits 0: tools/ci/ui_report.py says how it went.
#
# A test that fails is run once more straight away (-test-iterations 2 with -retry-tests-on-failure): Dec 10 to 21 2026, 4 in 5 runs
# ended red, most over one to three tests that pass on a second try, and each red run cost a new push or re-run of an hour or more.
# What needed its second try is listed as flaky in the summary, so it is seen and fixed. A test stuck for 20 minutes is stopped
# (one hung for 74 minutes on Dec 20).
DEV=$1; UDID=$2; CLASSES=$3; SKIP=$4
echo 1 > "$DEV-status.txt"
[ -n "$CLASSES" ] && [ "$CLASSES" != NONE ] || { echo "no $DEV tests for this change"; echo 0 > "$DEV-status.txt"; exit 0; }
[ -d DerivedData/Build/Products ] || { echo "the build for testing failed, so no $DEV run"; exit 0; }
xcrun simctl bootstatus "$UDID" -b > /dev/null 2>&1 || true
ONLY=""; for c in $CLASSES; do ONLY="$ONLY -only-testing:NexusMobileUITests/$c"; done
echo "running: $CLASSES"

# [ui-sample] in the push message: what every thread of the app does, 1 s in every 5 (it slows the app; for hunting a freeze). The
# app writes its own freeze reports (diagnostics/) either way.
if [ "$SAMPLE" = yes ]; then
  mkdir -p samples
  ( while true; do
      PID=$(pgrep -x NexusMobile | head -n 1)
      [ -n "$PID" ] && sudo sample "$PID" 1 -mayDie -file "samples/s-$(date +%s).txt" >/dev/null 2>&1
      sleep 4
    done ) &
  SAMPLER=$!
fi
# shellcheck disable=SC2086
xcodebuild test-without-building -project NexusMobile.xcodeproj -scheme NexusMobileUITests \
  -destination "platform=iOS Simulator,id=$UDID" -derivedDataPath DerivedData -resultBundlePath "$DEV.xcresult" \
  -retry-tests-on-failure -test-iterations 2 \
  -test-timeouts-enabled YES -default-test-execution-time-allowance 1200 \
  $ONLY $SKIP 2>&1 | tee "$DEV.log" | grep -E "Test Case .*(passed|failed|skipped)|error: |Restarting|Executed [0-9]+ test" | cut -c1-300
STATUS=${PIPESTATUS[0]}
[ -n "$SAMPLER" ] && kill "$SAMPLER"
echo "xcodebuild test exited $STATUS"
echo "$STATUS" > "$DEV-status.txt"
exit 0
