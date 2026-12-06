#!/bin/sh
# The laptop's list of every Nexus feature (nexus docs/features.json), shown here as How Nexus works › Everything Nexus can do
# (Sources/Screens/FeaturesView.swift). Run after the laptop's list changes:  sh tools/features/copy.sh ../nexus
set -e
nexus="${1:-../nexus}"
here="$(cd "$(dirname "$0")/../.." && pwd)"
cp "$nexus/docs/features.json" "$here/Resources/Tools/guide/features.json"
echo "copied $(grep -c '"id":' "$here/Resources/Tools/guide/features.json") features"
