#!/bin/sh
# The study watch on the iPad's and iPhone's Time screen (Sources/Time/StudyWatchCard.swift): the laptop's own picture built into one HTML
# file, Resources/Tools/studywatch.html (nexus desktop/src/studywatch/pad/main.tsx and desktop/tools/studywatchpage.mjs). Run it again when
# the laptop's watch changes. Needs `npm ci` in nexus and in nexus desktop/.
# Usage: sh tools/studywatch/copy.sh ../nexus
set -e
NEXUS="${1:-../nexus}"
node "$NEXUS/desktop/tools/studywatchpage.mjs" "$(pwd)/Resources/Tools/studywatch.html"
