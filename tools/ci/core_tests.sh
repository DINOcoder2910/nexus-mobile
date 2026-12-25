#!/bin/bash
# The NexusCore tests with a limit of their own (CORE_LIMIT seconds, 20 minutes), shorter than the job's: GitHub keeps no log of a job it
# stops, so a test that hung twice left nothing to read (PR 228, Dec 24 2026). Past the limit this says whether it was building or
# testing, the last lines, the test it stood in and where each thread was, and fails.
#   bash tools/ci/core_tests.sh
set -m # each job in a process group of its own, so stopping it stops what it started
cd "$(dirname "$0")/../.."
LIMIT=${CORE_LIMIT:-1200}
END=$((SECONDS + LIMIT))
LOG=test.log
: > "$LOG"

run() { # <name> <command...>
  local name=$1; shift
  local from=$SECONDS
  "$@" >> "$LOG" 2>&1 &
  local pid=$!
  while kill -0 "$pid" 2>/dev/null; do
    if [ "$SECONDS" -ge "$END" ]; then
      echo "::error::$name took too long ($((SECONDS - from)) s; $LIMIT s for all) and was stopped"
      echo "the test it stood in: $(grep -E "Test Case .* started" "$LOG" | tail -n 1)"
      echo "---- the last lines"; tail -n 40 "$LOG"
      if command -v sample > /dev/null; then
        for p in $(pgrep -g "$pid"); do echo "---- $(ps -o command= -p "$p" | cut -c1-160)"; sample "$p" 2 -mayDie 2>/dev/null | head -n 90; done
      fi
      kill -TERM -- "-$pid" 2>/dev/null; sleep 3; kill -KILL -- "-$pid" 2>/dev/null
      return 124
    fi
    sleep 2
  done
  wait "$pid"; local status=$?
  echo "$name: $((SECONDS - from)) s, exit $status"
  return $status
}

run "building the tests" ${CORE_BUILD:-swift build --build-tests --package-path Packages/NexusCore} && run "the tests" ${CORE_TEST:-swift test --skip-build --package-path Packages/NexusCore}
STATUS=$?
grep -E "error:|failed \(" "$LOG" | head -n 80
grep -E "Executed [0-9]+ tests" "$LOG" | tail -n 1
exit $STATUS
