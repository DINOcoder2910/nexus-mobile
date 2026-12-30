#!/usr/bin/env python3
"""A property or function written twice in one type: what a merge leaves when both sides added it in different places (Dec 23 2026, a
UI test's `page`; it parses, so only the Mac said so, after 15 minutes). `python3 tools/swift-check/twice.py [<folder> ...]`

Reads the members four spaces in, of types that start at the margin. Members inside #if are left out (one name for each branch), and
functions count as the same only with the same whole first line, so overloads pass.

And a type named twice in one folder (one target): two that every file sees, or a file's private one with the name of one that every file
sees, which is ambiguous in that file (Dec 23 2026, `StudioPieceView`). And a type of the app's with the name of a public one in
NexusCore that the app uses: the app's own wins in every file, so the others stop building (Dec 30 2026, `PhoneTabs`)."""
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


NAMED = re.compile(r'^((?:(?:@\w+(?:\([^)]*\))?|public|final|private|fileprivate|internal|open|indirect)\s+)*)(?:class|struct|enum|actor|protocol|typealias)\s+(\w+)')


def types_twice(files):
    """{path: text} -> [(path, line, name, where the other is)]"""
    seen_by_all, own, out = {}, [], []
    for path, text in files.items():
        conditional, quoted = 0, False
        for n, line in enumerate(text.split('\n'), 1):
            if line.count('"""') % 2:
                quoted = not quoted
            conditional += line.strip().startswith('#if') - line.strip().startswith('#endif')
            m = None if quoted or conditional else NAMED.match(line)
            if not m:
                continue
            if 'private' in m[1]:
                own.append((path, n, m[2]))
            elif m[2] in seen_by_all:
                out.append((path, n, m[2], seen_by_all[m[2]]))
            else:
                seen_by_all[m[2]] = f'{path}:{n}'
    return out + [(path, n, name, seen_by_all[name]) for path, n, name in own if name in seen_by_all]


def hides_core(app, core):
    """{path: text} twice -> [(path, line, name, where NexusCore's is)] for the app's types that take a name NexusCore's public ones have"""
    public = {}
    for path, text in core.items():
        for n, line in enumerate(text.split('\n'), 1):
            m = NAMED.match(line)
            if m and 'public' in m[1]:
                public[m[2]] = f'{path}:{n}'
    out = []
    for path, text in app.items():
        for n, line in enumerate(text.split('\n'), 1):
            m = NAMED.match(line)
            if m and 'private' not in m[1] and m[2] in public:
                out.append((path, n, m[2], public[m[2]]))
    return out


def read(folder):
    out = {}
    for path in sorted(glob.glob(folder + '/**/*.swift', recursive=True)):
        with open(path, encoding='utf-8') as f:
            out[path] = f.read()
    return out


if __name__ == '__main__':
    bad = 0
    if not sys.argv[1:]:
        for path, n, name, other in hides_core(read('Sources'), read('Packages/NexusCore/Sources/NexusCore')):
            print(f"{path}:{n}: error: the type '{name}' hides NexusCore's at {other}")
            bad = 1
    for folder in sys.argv[1:] or ['Sources', 'UITests', 'Widgets', 'Packages/NexusCore/Sources/NexusCore']:
        files = {}
        for path in sorted(glob.glob(folder + '/**/*.swift', recursive=True)):
            with open(path, encoding='utf-8') as f:
                files[path] = f.read()
            for n, name, first in twice(files[path]):
                print(f"{path}:{n}: error: '{name}' is already declared in this type, on line {first}")
                bad = 1
        # Xcode refuses two files of one name in a target ("Filename used twice"), and Linux doesn't mind
        named = {}
        for path in files:
            other = named.setdefault(path.rsplit('/', 1)[-1], path)
            if other != path:
                print(f"{path}:1: error: the file name is also at {other}")
                bad = 1
        for path, n, name, other in types_twice(files):
            print(f"{path}:{n}: error: the type '{name}' is also at {other}")
            bad = 1
    sys.exit(bad)
