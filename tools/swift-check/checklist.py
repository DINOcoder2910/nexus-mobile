#!/usr/bin/env python3
"""The "Before you push" checklist in docs/ci-lessons.md stays short: every thread reads it before a push, and by Dec 28 2026 each
failure's story had grown it from 13 KB to 61. `python3 tools/swift-check/checklist.py [<file>]`

Fails over 14 KB. A story goes at the top of "Runs since Dec 28, newest first" below the checklist; only its rule, in one line, belongs here."""
import os
import re
import sys

LIMIT = 14 * 1024
FILE = 'docs/ci-lessons.md'


def size(text):
    """Bytes from the heading to the next one of its level; None when the heading is gone."""
    m = re.search(r'^## Before you push.*?(?=^## |\Z)', text, re.M | re.S)
    return len(m.group(0).encode()) if m else None


def main(path=FILE):
    n = size(open(path, encoding='utf8').read())
    if n is not None and n <= LIMIT:
        return 0
    print(f'{path}: ' + ('no "## Before you push" section' if n is None else
          f'the "Before you push" checklist is {n / 1024:.1f} KB, over {LIMIT // 1024}: move run stories to "Runs since Dec 28, newest first" below it, merge rules'))
    # on GitHub it only says so: another branch's long checklist must not hold up a train (as prose.py does)
    return 0 if os.environ.get('GITHUB_ACTIONS') else 1


if __name__ == '__main__':
    sys.exit(main(*sys.argv[1:]))
