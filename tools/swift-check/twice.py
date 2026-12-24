#!/usr/bin/env python3
"""A property or function written twice in one type: what a merge leaves when both sides added it in different places (Dec 23 2026, a
UI test's `page`; it parses, so only the Mac said so, after 15 minutes). `python3 tools/swift-check/twice.py [<folder> ...]`

Reads the members four spaces in, of types that start at the margin. Members inside #if are left out (one name for each branch), and
functions count as the same only with the same whole first line, so overloads pass."""
import glob
import re
import sys

TYPE = re.compile(r'^(?:@\w+(?:\([^)]*\))?\s+)*(?:(?:public|final|private|fileprivate|open|indirect)\s+)*(?:class|struct|enum|extension|actor)\s+[\w.]+.*\{\s*$')
WORDS = r'(?:(?:@\w+(?:\([^)]*\))?|public|private|fileprivate|internal|override|final|lazy|mutating|nonisolated|weak|private\(set\))\s+)*'
MEMBER = re.compile(r'^    ' + WORDS + r'(static\s+|class\s+)?' + WORDS + r'(var|let|func)\s+(\w+)(.*)$')


def twice(text):
    """[(line, name, line of the first one)]"""
    out, seen, inside, conditional, quoted = [], {}, False, 0, False
    for n, line in enumerate(text.split('\n'), 1):
        if line.count('"""') % 2:
            quoted = not quoted
            continue
        if quoted:
            continue
        word = line.strip()
        if word.startswith('#if'):
            conditional += 1
        elif word.startswith('#endif'):
            conditional -= 1
        elif TYPE.match(line):
            inside, seen = True, {}
        elif line.startswith('}'):
            inside = False
        elif inside and not conditional:
            m = MEMBER.match(line)
            if not m:
                continue
            key = (bool(m[1]), m[3], ' '.join(m[4].split()) if m[2] == 'func' else '')
            if m[2] == 'func' and '{' not in m[4]:
                continue
            if key in seen:
                out.append((n, m[3], seen[key]))
            seen.setdefault(key, n)
    return out


if __name__ == '__main__':
    bad = 0
    for folder in sys.argv[1:] or ['Sources', 'UITests', 'Widgets', 'Packages/NexusCore/Sources/NexusCore']:
        for path in sorted(glob.glob(folder + '/**/*.swift', recursive=True)):
            with open(path, encoding='utf-8') as f:
                for n, name, first in twice(f.read()):
                    print(f"{path}:{n}: error: '{name}' is already declared in this type, on line {first}")
                    bad = 1
    sys.exit(bad)
