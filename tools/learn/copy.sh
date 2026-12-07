#!/bin/sh
# Learn on the iPad and iPhone (Sources/Learn/LearnWeb.swift): the laptop's Learn, every subject's course, built into one HTML file,
# Resources/Tools/learn.html (nexus desktop/src/learn/pad/main.tsx and desktop/tools/learnpage.mjs). Build it from a nexus that has
# every subject's Learn and the lesson side panel merged in (the merge train's nexus). Needs `npm ci` in nexus desktop/.
# Usage: sh tools/learn/copy.sh ../nexus
set -e
NEXUS="${1:-../nexus}"
node "$NEXUS/desktop/tools/learnpage.mjs" "$(pwd)/Resources/Tools/learn.html"
