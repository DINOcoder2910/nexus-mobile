#!/bin/sh
# Copies the shared cases from a nexus checkout (its dev/shared) into NexusCore's test fixtures, replacing the old copy, so
# SharedCasesTests runs the same folders as the laptop's dev/unit-shared.mjs; and the Browser's Watching mode's half in the page
# (desktop/backend/src/watch.js, one file for both apps) into Resources/Watch. Run from anywhere:
#   sh tools/shared-cases/copy.sh ../nexus
set -e
here=$(cd "$(dirname "$0")/../.." && pwd)
nexus=${1:-$here/../nexus}
src="$nexus/dev/shared"
dst="$here/Packages/NexusCore/Tests/NexusCoreTests/Fixtures/shared"
[ -f "$src/README.md" ] || { echo "no shared cases at $src (pass the nexus checkout)"; exit 1; }
rm -rf "$dst"
cp -R "$src" "$dst"
# this repo is public: the cases that name a client stay in nexus (the app reads none of them), and so do README's words on them
awk '/^- /{skip = /^- `(access|desk-link)\.json`/} /^$/{skip = 0} !skip' "$src/README.md" > "$dst/README.md"
rm -f "$dst/access.json" "$dst/desk-link.json"
for e in "$nexus"/design/editions/*.json; do
  who=$(basename "$e" .json)
  case $who in nexus|community) continue ;; esac
  if grep -rli "$who" "$dst"; then echo "a shared case names a client: leave it out here, this repo is public"; exit 1; fi
done
mkdir -p "$here/Resources/Watch"
cp "$nexus/desktop/backend/src/watch.js" "$here/Resources/Watch/watch.js"
echo "copied watch.js and $(find "$dst" -type f | wc -l | tr -d ' ') files from $src (nexus $(git -C "$nexus" rev-parse --short HEAD 2>/dev/null || echo '?'))"
