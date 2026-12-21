#!/bin/sh
# What can be checked of the Swift without a Mac, in seconds (Linux: a cloud thread): every file parses, and NexusCore type-checks
# against the Rust core's header. The app itself (SwiftUI, UIKit) is type-checked only on GitHub's Mac.
#   sh tools/swift-check/check.sh        needs swiftc 6.2 on the PATH or in SWIFT_HOME; the first run gets it with --get (1 GB):
#   sh tools/swift-check/check.sh --get  into /tmp/swift (Ubuntu 24.04)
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

out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
find Sources UITests Widgets Packages/NexusCore/Sources Packages/NexusCore/Tests -name '*.swift' 2>/dev/null | tr '\n' '\0' \
  | xargs -0 -P 4 -n 60 "$swiftc" -frontend -parse > "$out/parse.txt" 2>&1 || bad=1
grep -E '^[^ ].*error:' "$out/parse.txt" || true
[ $bad = 0 ] && echo "every Swift file parses"

# NexusCore with empty stand-ins for Apple's modules; what those alone would say is left out (Zip.swift's decompression)
mkdir "$out/ffi"; cp Packages/NexusCore/Rust/NexusCoreFFI.xcframework/ios-arm64/Headers/* "$out/ffi/"
: > "$out/empty.swift"
for m in Compression JavaScriptCore Yams CryptoKit PDFKit CoreGraphics ImageIO UniformTypeIdentifiers; do
  "$swiftc" -emit-module -module-name $m -parse-as-library -o "$out/$m.swiftmodule" "$out/empty.swift"
done
"$swiftc" -emit-module -module-name NexusRust -I "$out/ffi" -parse-as-library -o "$out/NexusRust.swiftmodule" Packages/NexusCore/Sources/NexusRust/*.swift
"$swiftc" -typecheck -module-name NexusCore -I "$out" -I "$out/ffi" -parse-as-library \
  $(find Packages/NexusCore/Sources/NexusCore -name '*.swift') > "$out/core.txt" 2>&1 || true
if grep -E '^[^ ].*error:' "$out/core.txt" | grep -v '/Zip.swift:'; then bad=1; else echo "NexusCore type-checks"; fi
exit $bad
