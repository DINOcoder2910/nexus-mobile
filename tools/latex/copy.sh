#!/bin/sh
# The LaTeX editor on the iPad and iPhone (Sources/Writing/LatexView.swift): the laptop's own, built into one HTML file,
# Resources/Tools/latex.html (nexus desktop/src/latex/pad/main.tsx and desktop/tools/latexpage.mjs). Needs `npm ci` in nexus desktop/.
# Usage: sh tools/latex/copy.sh ../nexus
set -e
NEXUS="${1:-../nexus}"
node "$NEXUS/desktop/tools/latexpage.mjs" "$(pwd)/Resources/Tools/latex.html"
