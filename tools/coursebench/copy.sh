#!/bin/sh
# A course's workbench on the iPad and iPhone (CourseBenchView in Sources/Study/CourseraSection.swift): the laptop's Robot and Six
# Sigma workbenches built into one HTML file, Resources/Tools/coursebench.html (nexus desktop/tools/coursebenchpage.mjs). Needs
# `npm ci` in nexus desktop/.
# Usage: sh tools/coursebench/copy.sh ../nexus
set -e
NEXUS="${1:-../nexus}"
node "$NEXUS/desktop/tools/coursebenchpage.mjs" "$(pwd)/Resources/Tools/coursebench.html"
