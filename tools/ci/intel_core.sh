#!/bin/sh
# On an Intel Mac, puts the Rust core built for Intel (tools/rust-core/intel/<nexus commit>/, the commit of the app's own core) where
# `swift test` looks for it: sh tools/ci/intel_core.sh. Does nothing on an arm64 Mac. It changes files in the checkout, so only CI
# runs it; the library the app ships with is for arm64 only and stays as it is.
set -e
[ "$(uname -m)" = x86_64 ] || exit 0
cd "$(dirname "$0")/../.."
commit=$(cat Packages/NexusCore/Rust/COMMIT)
from=tools/rust-core/intel/$commit/libnexus_core_ffi.a.xz
to=Packages/NexusCore/Rust/NexusCoreFFI.xcframework
[ -f "$from" ] || { echo "no Intel build of the app's core ($commit) in tools/rust-core/intel: run tools/rust-core/copy.sh"; exit 1; }
python3 - "$from" "$to" <<'PY'
import lzma, plistlib, shutil, sys
src, to = sys.argv[1:]
with lzma.open(src) as a, open(f'{to}/macos-arm64/libnexus_core_ffi.a', 'wb') as b:
    shutil.copyfileobj(a, b)
# the framework's list names each library's processor
with open(f'{to}/Info.plist', 'rb') as fh:
    p = plistlib.load(fh)
for lib in p['AvailableLibraries']:
    if lib['LibraryIdentifier'] == 'macos-arm64':
        lib['SupportedArchitectures'] = ['x86_64']
with open(f'{to}/Info.plist', 'wb') as fh:
    plistlib.dump(p, fh)
PY
echo "the Rust core for Intel is in place ($commit)"
