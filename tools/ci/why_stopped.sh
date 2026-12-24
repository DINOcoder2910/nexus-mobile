#!/bin/bash
# Why the app froze or stopped in a simulator's tests, into the run's log: the freeze reports it wrote itself (HangWatch), its crash
# reports, and what the system said when the app ended (a stop without a crash report is iOS or the Mac ending it: a frozen launch,
# too much memory). usage: bash tools/ci/why_stopped.sh <pad|phone> <simulator id>. Never fails the job.
DEV=$1 UDID=$2
DATA=$(xcrun simctl get_app_container "$UDID" app.nexus.mobile data 2>/dev/null)
for f in "$DATA"/Documents/nexus-data/diagnostics/*.txt; do
  [ -f "$f" ] && { echo "=================== $DEV: $(basename "$f")"; cut -c1-220 "$f"; }
done
# only a failed test is worth the rest
[ "$(cat "$DEV-status.txt" 2>/dev/null)" = 0 ] && exit 0
for f in $(ls -t "$HOME"/Library/Logs/DiagnosticReports/NexusMobile-*.ips 2>/dev/null | head -n 3); do
  echo "=================== $DEV: $(basename "$f")"
  python3 - "$f" <<'P'
import json, sys
j = json.loads(open(sys.argv[1], errors='replace').read().split('\n', 1)[1])
print(j.get('exception'), j.get('termination'), j.get('asi'))
images = j.get('usedImages', [])
for t in j.get('threads', []):
    if not t.get('triggered'):
        continue
    for f in t['frames'][:60]:
        image = images[f['imageIndex']].get('name', '?') if f['imageIndex'] < len(images) else '?'
        print('  ', image, f.get('symbol', '')[:160], f.get('sourceFile', ''), f.get('sourceLine', ''))
P
done
echo "=================== $DEV: what the system said when the app ended"
timeout 240 xcrun simctl spawn "$UDID" log show --last 20m --style compact \
  --predicate '(process == "runningboardd" OR process == "SpringBoard" OR process == "ReportCrash" OR process == "launchd_sim") AND eventMessage CONTAINS "app.nexus.mobile" AND (eventMessage CONTAINS[c] "exit" OR eventMessage CONTAINS[c] "terminat" OR eventMessage CONTAINS[c] "kill" OR eventMessage CONTAINS[c] "watchdog" OR eventMessage CONTAINS[c] "jetsam")' \
  2>/dev/null | cut -c1-400 | tail -n 40
echo "the Mac's memory:"; memory_pressure 2>/dev/null | tail -n 1
timeout 60 log show --last 20m --style compact --predicate 'process == "kernel" AND eventMessage CONTAINS "NexusMobile"' 2>/dev/null | cut -c1-300 | tail -n 10
exit 0
