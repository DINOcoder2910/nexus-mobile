#!/bin/sh
# Your week as a film on the iPad and iPhone (Sources/WeekFilm/WeekFilmPage.swift): the laptop's own player built into one HTML file,
# Resources/Tools/weekfilm.html (nexus desktop/src/weekfilm/pad/main.tsx and desktop/tools/weekfilmpage.mjs). Run it again when the
# laptop's film changes. Needs `npm ci` in nexus and in nexus desktop/.
# Usage: sh tools/weekfilm/copy.sh ../nexus
set -e
NEXUS="${1:-../nexus}"
node "$NEXUS/desktop/tools/weekfilmpage.mjs" "$(pwd)/Resources/Tools/weekfilm.html"
