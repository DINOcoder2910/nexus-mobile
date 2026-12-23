#!/bin/sh
# On an Intel Mac, puts the Rust core built for Intel (tools/rust-core/intel/, from the same nexus commit) where the build looks for
# it: sh tools/ci/intel_core.sh, before xcodebuild for a simulator or `swift test`. Does nothing on an arm64 Mac.
#
# Why apart: the library the app ships with (Packages/NexusCore/Rust) is for arm64 only, and stays as it is. Dec 23 2026: GitHub gave
# up on most arm64 Mac jobs for days, while an Intel one came in minutes. It changes files in the checkout, so only CI runs it.
set -e
[ "$(uname -m)" = x86_64 ] || exit 0
cd "$(dirname "$0")/../.."
from=tools/rust-core/intel
to=Packages/NexusCore/Rust/NexusCoreFFI.xcframework
[ "$(cat $from/COMMIT)" = "$(cat Packages/NexusCore/Rust/COMMIT)" ] || { echo "the Intel core is from nexus $(cat $from/COMMIT), the app's from $(cat Packages/NexusCore/Rust/COMMIT): run tools/rust-core/copy.sh"; exit 1; }
for id in ios-arm64-simulator macos-arm64; do
  python3 -c 'import lzma,shutil,sys; shutil.copyfileobj(lzma.open(sys.argv[1]), open(sys.argv[2], "wb"))' "$from/$id.a.xz" "$to/$id/libnexus_core_ffi.a"
done
# the framework's list names each library's processor
python3 - "$to/Info.plist" <<'PY'
import plistlib, sys
p = plistlib.load(open(sys.argv[1], 'rb'))
for lib in p['AvailableLibraries']:
    if lib['LibraryIdentifier'] in ('ios-arm64-simulator', 'macos-arm64'):
        lib['SupportedArchitectures'] = ['x86_64']
plistlib.dump(p, open(sys.argv[1], 'wb'))
PY
echo "the Rust core for Intel is in place ($(cat $from/COMMIT))"
