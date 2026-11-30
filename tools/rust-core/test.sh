#!/bin/sh
# Tests the shared Rust core (nexus core/ and core/ffi, the code NexusCoreFFI.xcframework is built from) where it is built, on the
# Duo, the G14 or a cloud thread, instead of waiting for a GitHub Mac: nexus's own core checks (its core.yml, which runs only by
# hand since its Actions minutes ran out) plus the shared cases through the laptop's code, and whether the Swift the core makes
# matches this repo's copy. copy.sh runs it before it builds the library; run it on its own after changing nexus core/:
#   sh tools/rust-core/test.sh ../nexus          (Git Bash on Windows, or any shell with cargo and node)
# Needs rustup's cargo (with clippy) and node, and `npm ci --ignore-scripts` once in the nexus checkout (the goldens come from the
# laptop's store code). It writes only ignored files there (core/tests/golden, the cargo targets) and a temporary folder.
# The ink pictures (core/conformance/ink.mjs) need Playwright's Chromium: run when `playwright` is installed, else skipped (as
# core's own test skips them). NEXUS_CORE_QUICK=1 leaves out clippy.
set -e
here=$(cd "$(dirname "$0")/../.." && pwd)
nexus=${1:-$here/../nexus}
nexus=$(cd "$nexus" && pwd)
[ -f "$nexus/core/Cargo.toml" ] && [ -f "$nexus/core/ffi/Cargo.toml" ] || { echo "no core/ at $nexus (pass the nexus checkout)"; exit 1; }
[ -d "$nexus/node_modules/yaml" ] || { echo "run 'npm ci --ignore-scripts' in $nexus first (the goldens need the laptop's store code)"; exit 1; }
start=$(date +%s)
step() { echo; echo "== $1 ($(( $(date +%s) - start )) s)"; }
cd "$nexus"
echo "nexus $(git rev-parse --short HEAD 2>/dev/null || echo '?') $(git status --porcelain -- core 2>/dev/null | grep -q . && echo '(core/ has uncommitted changes)')"

step "the goldens from the laptop's store code"
node core/conformance/gen.mjs
if node -e "require.resolve(process.env.PLAYWRIGHT_PATH || 'playwright')" >/dev/null 2>&1; then
  step "the ink pictures (Playwright's Chromium)"
  node core/conformance/ink.mjs
else
  echo "(no playwright here: the ink pictures are skipped)"
fi

step "core: cargo test"
(cd core && cargo test --release --quiet)
if [ -z "$NEXUS_CORE_QUICK" ]; then
  step "core: clippy"
  (cd core && cargo clippy --quiet --all-targets -- -D warnings)
fi

step "core/ffi (the iPad's and iPhone's library): cargo test"
(cd core/ffi && cargo test --release --quiet)
if [ -z "$NEXUS_CORE_QUICK" ]; then
  step "core/ffi: clippy, and the core without db and watch as the iPad builds it"
  (cd core/ffi && cargo clippy --quiet --all-targets -- -D warnings && cargo clippy --quiet --no-default-features --lib --manifest-path ../Cargo.toml -- -D warnings)
fi

step "the shared cases through the laptop's code (dev/unit-shared.mjs)"
node dev/unit-shared.mjs

step "the Swift the core makes against core/ffi/swift and this repo's copy"
# as core/ffi/bindings.sh makes it, into a temporary folder (bindings.sh writes swift/ in place and looks for a .so or .dylib only)
(cd core/ffi && cargo build --release --features bindgen --quiet)
lib=""
for f in libnexus_core_ffi.so libnexus_core_ffi.dylib nexus_core_ffi.dll; do [ -f "core/ffi/target/release/$f" ] && lib="core/ffi/target/release/$f" && break; done
[ -n "$lib" ] || { echo "no built library in core/ffi/target/release"; exit 1; }
gen=core/ffi/target/release/uniffi-bindgen
[ -f "$gen" ] || gen="$gen.exe"
tmp=$(mktemp -d)
"$gen" generate --library "$lib" --language swift --out-dir "$tmp" --no-format >/dev/null
bad=0
for f in "$tmp"/*; do
  n=$(basename "$f")
  cmp -s "$f" "core/ffi/swift/$n" || { echo "core/ffi/swift/$n is out of date: run sh core/ffi/bindings.sh in nexus and commit it"; bad=1; }
done
if cmp -s "$tmp/nexus_core_ffi.swift" "$here/Packages/NexusCore/Sources/NexusRust/nexus_core_ffi.swift"; then
  echo "this repo's NexusRust Swift matches the core (library from nexus $(cat "$here/Packages/NexusCore/Rust/COMMIT" 2>/dev/null || echo '?'))"
else
  echo "note: this repo's NexusRust Swift differs from this core (library from nexus $(cat "$here/Packages/NexusCore/Rust/COMMIT" 2>/dev/null || echo '?')); sh tools/rust-core/copy.sh brings it over"
fi
rm -rf "$tmp"
[ "$bad" = 0 ]

step "the core passed"
