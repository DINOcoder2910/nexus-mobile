#!/bin/sh
# A book on the iPad and iPhone: the laptop's own reader, built into one HTML file, Resources/Tools/book.html (nexus
# desktop/src/books/pad/main.tsx and desktop/tools/bookpage.mjs). Needs `npm ci` in nexus desktop/.
# Usage: sh tools/books/copy.sh ../nexus
set -e
NEXUS="${1:-../nexus}"
node "$NEXUS/desktop/tools/bookpage.mjs" "$(pwd)/Resources/Tools/book.html"
