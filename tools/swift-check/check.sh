#!/bin/sh
# What can be checked of the Swift without a Mac (Linux: a cloud thread, or ui-check.yml's plan job): every file parses (5 seconds),
# and NexusCore type-checks against the Rust core's header (about 45 seconds). The app's own files (SwiftUI, UIKit) are app.sh's work,
# beside this: it type-checks the ones a branch changed against stand-ins for Apple's modules. Only GitHub's Mac has the real ones.
#   sh tools/swift-check/check.sh           needs swiftc 6.2 on the PATH or in SWIFT_HOME; the first run gets it with --get (1 GB):
#   sh tools/swift-check/check.sh --get     into /tmp/swift (Ubuntu 24.04)
#   sh tools/swift-check/check.sh --parse   only the parsing, and no member written twice in a type (what CI stops a push for)
set -e
root=$(cd "$(dirname "$0")/../.." && pwd)
home=${SWIFT_HOME:-/tmp/swift}
if [ "$1" = "--get" ] && [ ! -x "$home/usr/bin/swiftc" ]; then
  mkdir -p "$home"
  curl -fsS https://download.swift.org/swift-6.2-release/ubuntu2404/swift-6.2-RELEASE/swift-6.2-RELEASE-ubuntu24.04.tar.gz | tar xz --strip-components=1 -C "$home"
fi
swiftc=$(command -v swiftc || echo "$home/usr/bin/swiftc")
[ -x "$swiftc" ] || { echo "no swiftc: run this with --get once"; exit 1; }
cd "$root"
bad=0
# a screen that draws its own task row, chip, undo bar, spinner line or colour (tools/reuse/check.mjs: what to use instead)
if command -v node > /dev/null; then node tools/reuse/check.mjs || bad=1; fi

out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
find Sources UITests Widgets Packages/NexusCore/Sources Packages/NexusCore/Tests -name '*.swift' 2>/dev/null | tr '\n' '\0' \
  | xargs -0 -P 4 -n 60 "$swiftc" -frontend -parse > "$out/parse.txt" 2>&1 || bad=1
at='^[^ ]*\.swift:[0-9]*:[0-9]*: error:'
grep "$at" "$out/parse.txt" || true
[ $bad = 0 ] && echo "every Swift file parses"
python3 tools/swift-check/twice.py || bad=1
python3 tools/swift-check/prose.py || bad=1
# the checklist every thread reads before a push stays short (docs/ci-lessons.md)
python3 tools/swift-check/checklist.py || bad=1
[ "$1" = "--parse" ] && exit $bad

# NexusCore with empty stand-ins for Apple's modules. What a file that imports one of them says is left out, since the stand-in lacks
# what it uses. Without -continue-building-after-errors swiftc stops at the first batch of files with an error, which hid the rest.
stubs="Compression JavaScriptCore Yams CryptoKit PDFKit CoreGraphics ImageIO UniformTypeIdentifiers"
mkdir "$out/ffi"; cp Packages/NexusCore/Rust/NexusCoreFFI.xcframework/ios-arm64/Headers/* "$out/ffi/"
: > "$out/empty.swift"
for m in $stubs; do
  "$swiftc" -emit-module -module-name $m -parse-as-library -o "$out/$m.swiftmodule" "$out/empty.swift"
done
"$swiftc" -emit-module -module-name NexusRust -I "$out/ffi" -parse-as-library -o "$out/NexusRust.swiftmodule" Packages/NexusCore/Sources/NexusRust/*.swift
"$swiftc" -typecheck -continue-building-after-errors -j 4 -module-name NexusCore -I "$out" -I "$out/ffi" -parse-as-library \
  $(find Packages/NexusCore/Sources/NexusCore -name '*.swift') > "$out/core.txt" 2>&1 || true
grep -lE "^(@[a-z]+ )?import ($(echo $stubs | tr ' ' '|'))" $(find Packages/NexusCore/Sources/NexusCore -name '*.swift') > "$out/apple.txt" || true
# (Linux's Foundation has no InlinePresentationIntent, and there some long expressions run out of the type checker's time)
echo Packages/NexusCore/Sources/NexusCore/MsgRich.swift >> "$out/apple.txt"
if grep "$at" "$out/core.txt" | grep -v "in reasonable time" | grep -vFf "$out/apple.txt"; then bad=1; else echo "NexusCore type-checks (but for $(wc -l < "$out/apple.txt" | tr -d ' ') files on Apple's own modules)"; fi
# not failed here (Linux gives up on some the Mac takes), but one in a file you wrote fails the Mac build too: write it in steps
grep "$at" "$out/core.txt" | grep "in reasonable time" | sort -u | sed 's/ error: .*/ too long for the type checker, write it in steps/' || true
# A thread that has written its iPad half would now wait hours for a Mac with its whole history. Its hooks don't run in the cloud and it
# can't see its own size, so this says it here (nexus tools/queue-tip.mjs says the same once a laptop branch is queued).
id=${CLAUDE_CODE_REMOTE_SESSION_ID#*_}
[ $bad = 0 ] && [ -n "$id" ] && echo "Written and pushed? Hand over (message_coordinator: branch, what to check, left) and stop: one finishing thread takes the Mac runs. Waiting for a run yourself: subscribe_pr_activity plus a send_later every 50 minutes (the history is kept for 60). Your size now: list_events session_id=session_$id kinds=[\"assistant\"] limit=3, the last usage's cache_read + cache_creation; past about 150k hand over whatever is left too."
exit $bad
