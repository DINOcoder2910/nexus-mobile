#!/usr/bin/env python3
"""A box where he writes words uses the app's text editor (bold, links, the / menu), not a plain TextField or TextEditor: the laptop's
dev/unit-reuse.mjs rule 7. `python3 tools/swift-check/prose.py`

A TextEditor, or a TextField whose placeholder or identifier reads like prose, fails unless prose-allowed.txt names it with a reason:
`<File>.swift:<identifier, or the placeholder when it has none> | <why it stays plain>`."""
import glob
import os
import re
import sys

PROSE = re.compile(r"\b(notes?|comments?|repl(y|ies)|message|captions?|describe|description|ask|tell|told|say|said|what|why|how it went|"
                   r"remember|anything|something|answer|explain|feedback|thoughts?|wish|idea|instructions|correction|claude input|one line|a line)\b", re.I)
FIELD = re.compile(r'\b(TextField|TextEditor)\(')
HERE = os.path.dirname(os.path.abspath(__file__))
USE = 'use WrittenField(text:placeholder:id:) (Sources/Writing/WrittenField.swift; oneLine: false for longer words), or .writtenAsk for an alert'


def boxes(text):
    """[(line, kind, key, words)] for each plain box"""
    lines, out = text.split('\n'), []
    for n, line in enumerate(lines):
        m = FIELD.search(line)
        if not m or line.strip().startswith('//'):
            continue
        rest = line[m.end():]
        block = [rest]
        for more in lines[n + 1:n + 14]:
            if not more.strip().startswith(('.', '//')):
                break
            block.append(more)
        ident = re.search(r'accessibilityIdentifier\("((?:[^"\\]|\\.)*)"', '\n'.join(block))
        # (a literal ends at a quote that isn't escaped; the words before `text:`)
        head = rest.split(', text:')[0]
        hint = ' '.join(re.findall(r'"((?:[^"\\]|\\.)*)"', head)) if m.group(1) == 'TextField' else ''
        key = ident.group(1) if ident else hint or re.sub(r'\s+', '', rest)[:40]
        out.append((n + 1, m.group(1), key, hint + ' ' + (ident.group(1).replace('-', ' ').replace('.', ' ') if ident else '')))
    return out


def main():
    allowed = {}
    for l in open(os.path.join(HERE, 'prose-allowed.txt'), encoding='utf8'):
        if l.strip() and not l.startswith('#'):
            key, _, why = l.rpartition(' | ')
            allowed[key.strip()] = why.strip()
    bad, seen = [], set()
    for f in sorted(glob.glob('Sources/**/*.swift', recursive=True)):
        for line, kind, key, words in boxes(open(f, encoding='utf8').read()):
            name = os.path.basename(f) + ':' + key
            if kind == 'TextField' and not PROSE.search(words):
                continue
            seen.add(name)
            if not allowed.get(name):
                bad.append(f'{f}:{line}: a plain {kind} for words he writes ({name})')
    for b in bad:
        print(b)
    if bad:
        print(USE + '; a name, a number, a code, a search or a task line stays plain: add it to tools/swift-check/prose-allowed.txt with the reason')
    for k in sorted(set(allowed) - seen):
        print('prose-allowed.txt: no such box any more: ' + k)
    if not bad:
        print('every box for his words is the text editor')
    # on GitHub it only says so: another branch's new box must not hold up a train (this check stops the one who writes it)
    return 1 if bad and not os.environ.get('GITHUB_ACTIONS') else 0


if __name__ == '__main__':
    sys.exit(main())
