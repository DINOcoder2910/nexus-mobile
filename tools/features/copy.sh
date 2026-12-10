#!/bin/sh
# The laptop's list of every Nexus feature (nexus docs/features.json), shown here as How Nexus works › Everything Nexus can do
# (Sources/Screens/FeaturesView.swift), and the laptop's half of the View map with the suggestions (nexus desktop/tools/viewmap.mjs
# and docs/viewmap-proposals.json, shown in Sources/Screens/ViewMapView.swift). Run after the laptop's list changes:
#   sh tools/features/copy.sh ../nexus
# It also writes this app's own map (tools/viewmap/gen.mjs) and gives the laptop a copy of it (nexus docs/viewmap-mobile.json).
set -e
nexus="${1:-../nexus}"
here="$(cd "$(dirname "$0")/../.." && pwd)"
cp "$nexus/docs/features.json" "$here/Resources/Tools/guide/features.json"
cp "$nexus/docs/flowmap.json" "$here/Resources/Tools/guide/flowmap.json"
echo "copied $(grep -c '"id":' "$here/Resources/Tools/guide/features.json") features"
node "$here/tools/viewmap/laptop.mjs" "$nexus" "$here/Resources/Tools/guide/viewmap-laptop.json"
node "$here/tools/viewmap/gen.mjs"
cp "$here/Resources/Tools/guide/viewmap.json" "$nexus/docs/viewmap-mobile.json"
