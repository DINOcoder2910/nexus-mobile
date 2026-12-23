#!/bin/sh
# Type-checks the app's own files (Sources/, UITests/) without a Mac, against the stand-ins for Apple's modules in standins/.
#   sh tools/swift-check/app.sh [--base <ref>] [--root <checkout>] [--all]
# What it catches and what it can't: the top of app.py. Needs swiftc 6.2 (check.sh --get).
exec python3 "$(dirname "$0")/app.py" "$@"
