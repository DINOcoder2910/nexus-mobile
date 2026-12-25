#!/bin/sh
# Reports on the iPad and iPhone (Sources/Reports/ReportPage.swift): the laptop's own report page built into one HTML file,
# Resources/Tools/reports.html (nexus desktop/src/reports/pad/main.tsx and desktop/tools/reportspage.mjs). Run it again when the laptop's
# Reports change. Needs `npm ci` in nexus and in nexus desktop/.
# Usage: sh tools/reports/copy.sh ../nexus
set -e
NEXUS="${1:-../nexus}"
node "$NEXUS/desktop/tools/reportspage.mjs" "$(pwd)/Resources/Tools/reports.html"
node "$(dirname "$0")/plain.mjs" "$(pwd)/Resources/Tools/reports.html"
