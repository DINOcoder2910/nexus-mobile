#!/bin/sh
# The calls page for the iPad and iPhone (Sources/Messages/CallWeb.swift): the laptop's call engine and panels
# (nexus desktop/src/messages/callapp.tsx) built into one HTML file, Resources/Tools/calls.html. Needs `npm ci` in nexus desktop/.
# Usage: sh tools/calls/copy.sh ../nexus
set -e
NEXUS="${1:-../nexus}"
node "$NEXUS/desktop/tools/callpage.mjs" "$(pwd)/Resources/Tools/calls.html"
