#!/usr/bin/env python3
"""Which UI test classes a push needs: the ones whose `// covers:` lines (UITests/*.swift) name a file the branch changed.

    python3 tools/ui-pick/pick.py [--base <ref>] [--files a b ...] [--out <dir>]

The changed files are the branch's whole change against main (`git diff <merge-base of base and HEAD> HEAD`), so a push that
merges main in still runs only the branch's own tests, and a run cancelled by a newer push loses nothing. The rules
(tools/ui-pick/areas.json): a file in "full" runs every test, a file in "none" runs none, a changed test file runs its own
classes, any other file runs the classes that cover it, and a file no test covers runs every test. With --out, writes pad.txt
and phone.txt there (one class a line, or the single word ALL), named.txt (the classes the files name, also when it is ALL) and why.txt; it always prints why.
Python 3 standard library only: it runs on the GitHub Mac before the build (ui-check.yml) and anywhere else (test_pick.py)."""
import argparse
import json
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
CLASS = re.compile(r'^\s*(?:final\s+)?class\s+([A-Za-z0-9_]+Tests)\b', re.M)
COVERS = re.compile(r'^//\s*covers:(.*)$', re.M)
ARG = re.compile(r'"(-Nexus[A-Za-z0-9]+)"')
HOOK_ARG = re.compile(r'[`"](-Nexus[A-Za-z0-9]+)[`"]')
# a member of the test-hooks type (one indent), not a function inside a function
MEMBER = re.compile(r'^    (?:@\w+\s+)*(?:(?:private|fileprivate|static|public|nonisolated)\s+)*(?:func|var|let)\s+(\w+)')


def split_patterns(line):
    """A covers line's patterns: split at the commas outside braces."""
    out, depth, cur = [], 0, ''
    for ch in line:
        depth += (ch == '{') - (ch == '}')
        if ch == ',' and depth == 0:
            out.append(cur); cur = ''
        else:
            cur += ch
    return [p.strip() for p in out + [cur] if p.strip()]


def read(path):
    with open(path, encoding='utf-8') as fh:
        return fh.read()


def expand_braces(pat):
    m = re.search(r'\{([^{}]*)\}', pat)
    if not m:
        return [pat]
    out = []
    for alt in m.group(1).split(','):
        out += expand_braces(pat[:m.start()] + alt.strip() + pat[m.end():])
    return out


def glob_re(pat):
    """A glob as a regex over a repo path: `**/` any folders (or none), `**` anything, `*` and `?` within one folder."""
    i, out = 0, ''
    while i < len(pat):
        if pat.startswith('**/', i):
            out += '(?:.*/)?'; i += 3
        elif pat.startswith('**', i):
            out += '.*'; i += 2
        elif pat[i] == '*':
            out += '[^/]*'; i += 1
        elif pat[i] == '?':
            out += '[^/]'; i += 1
        else:
            out += re.escape(pat[i]); i += 1
    return re.compile(out + '$')


class Areas:
    def __init__(self, root=ROOT):
        self.root = root
        cfg = json.loads(read(os.path.join(root, 'tools', 'ui-pick', 'areas.json')))
        self.aliases = cfg.get('aliases', {})
        self.groups = cfg.get('groups', {})
        self.full = self.compile(cfg.get('full', []))
        self.none = self.compile(cfg.get('none', []))
        self.hooks = cfg.get('hooks', [])
        # each test file: its classes and what it covers
        self.tests = {}
        tdir = os.path.join(root, 'UITests')
        for name in sorted(os.listdir(tdir)):
            if not name.endswith('.swift'):
                continue
            text = read(os.path.join(tdir, name))
            pats = [p for line in COVERS.findall(text) for p in split_patterns(line)]
            self.tests['UITests/' + name] = {'classes': CLASS.findall(text), 'covers': pats, 'res': self.compile(pats),
                                             'args': set(ARG.findall(text))}

    def unalias(self, pat):
        for short, long in self.aliases.items():
            if pat.startswith(short):
                return long + pat[len(short):]
        return pat

    def patterns(self, pats, seen=()):
        """Patterns with @groups and aliases spelled out, brace alternatives expanded."""
        out = []
        for p in pats:
            if p.startswith('@'):
                g = p[1:]
                if g not in self.groups:
                    raise SystemExit(f'ui-pick: no group @{g} in areas.json')
                if g not in seen:
                    out += self.patterns(self.groups[g], seen + (g,))
            else:
                out += expand_braces(self.unalias(p))
        return out

    def compile(self, pats):
        return [(p, glob_re(p)) for p in self.patterns(pats)]

    @staticmethod
    def hit(res, path):
        return next((p for p, r in res if r.match(path)), None)

    def pick(self, files, covers_only=(), hook_args=None):
        """(classes or None for every test, [why lines]). covers_only: test files whose only change is their covers line;
        hook_args: for each changed test-hooks file (areas.json "hooks"), the launch arguments its changed lines serve, or None
        when a changed line serves no one argument."""
        why, picked, full, quiet = [], set(), [], []
        hook_args = hook_args or {}
        for f in files:
            p = self.hit(self.full, f)
            if p:
                full.append(f'{f} (shared by every screen: {p})'); continue
            if f in self.hooks:
                args = hook_args.get(f)
                if not args:
                    full.append(f'{f} (a change outside the set-up of one launch argument)'); continue
                hits = sorted({c for t in self.tests.values() if t['args'] & args for c in t['classes']})
                picked.update(hits); why.append(f'{f}: the set-ups of {", ".join(sorted(args))}: {", ".join(hits) or "no test uses them"}')
                continue
            if f in covers_only:
                quiet.append(f); continue
            if f in self.tests:
                cls = self.tests[f]['classes']
                if not cls:
                    full.append(f'{f} (a test file with no test class: a helper every test may use)'); continue
                picked.update(cls); why.append(f'{f}: its own tests {", ".join(cls)}'); continue
            hits = [c for t in self.tests.values() if self.hit(t['res'], f) for c in t['classes']]
            if hits:
                picked.update(hits); why.append(f'{f}: {", ".join(sorted(set(hits)))}'); continue
            if self.hit(self.none, f):
                why.append(f'{f}: no UI test needed'); continue
            full.append(f'{f} (no test covers it: add it to a test\'s // covers: line)')
        if quiet:
            why.append(f'{len(quiet)} test file(s) changed only in their covers line, no run: ' + ', '.join(os.path.basename(f) for f in quiet))
        if full:
            return None, [f'every test, for {x}' for x in full] + why
        return sorted(picked), why


def git(*args):
    return subprocess.run(['git', *args], cwd=ROOT, check=True, capture_output=True, text=True).stdout


def changed_files(base, head='HEAD'):
    mb = git('merge-base', base, head).strip()
    return [f for f in git('diff', '--name-only', '--no-renames', mb, head).splitlines() if f], mb


def show(rev, path):
    try:
        return git('show', f'{rev}:{path}')
    except subprocess.CalledProcessError:
        return None


def without_covers(text):
    return re.sub(r'^//\s*covers:.*\n?', '', text, flags=re.M)


def covers_only_changes(files, mb, head='HEAD'):
    """The changed UI test files whose only change is their `// covers:` lines (a map edit, nothing a test does)."""
    out = set()
    for f in files:
        if not (f.startswith('UITests/') and f.endswith('.swift')):
            continue
        old, new = show(mb, f), show(head, f)
        if old is not None and new is not None and without_covers(old) == without_covers(new):
            out.add(f)
    return out


def hook_blocks(text):
    """A test-hooks file cut into its members: [(first line, last line, name)], 1-based, each block starting at the doc comment
    above its `func`, `var` or `let` (where the launch argument it serves is named) and running to the line before the next."""
    lines = text.split('\n')
    starts = []
    for i, line in enumerate(lines):
        m = MEMBER.match(line)
        if not m:
            continue
        s = i
        while s > 0 and lines[s - 1].strip().startswith(('///', '@')):
            s -= 1
        starts.append((s + 1, m.group(1)))
    blocks = []
    for k, (s, name) in enumerate(starts):
        e = starts[k + 1][0] - 1 if k + 1 < len(starts) else len(lines)
        blocks.append((s, e, name))
    return blocks


def hook_args_for_lines(text, changed):
    """The launch arguments the changed lines (1-based numbers in text) serve, or None when one of them serves none that can be
    told: a line naming an argument serves it; any other line serves the arguments its member's block names, or else those named
    on the lines that call it (`if args.contains("-NexusTestBank") { questionBank(store) }`), up to three calls away."""
    lines = text.split('\n')
    blocks = hook_blocks(text)
    block_of = lambda n: next((b for b in blocks if b[0] <= n <= b[1]), None)

    def args_of(name, depth=0):
        b = next((b for b in blocks if b[2] == name), None)
        own = set(HOOK_ARG.findall('\n'.join(lines[b[0] - 1:b[1]]))) if b else set()
        if own or depth >= 3 or name == 'run':
            return own
        out = set()
        for n, line in enumerate(lines, 1):
            caller = block_of(n)
            if not re.search(r'\b' + re.escape(name) + r'\b(?!\s*:)', line) or (caller and caller[2] == name):
                continue
            named = set(HOOK_ARG.findall(line))
            out |= named if named else (args_of(caller[2], depth + 1) if caller else set())
        return out

    found = set()
    for n in changed:
        line = lines[n - 1] if 0 < n <= len(lines) else ''
        named = set(HOOK_ARG.findall(line))
        if named:
            found |= named; continue
        if not line.strip():
            continue
        block = block_of(n)
        if block is None or block[2] == 'run':
            return None  # outside any member, or the launch dispatcher's own lines: it could change any set-up
        got = args_of(block[2])
        if not got:
            return None
        found |= got
    return found


def changed_hook_args(path, mb, head='HEAD'):
    """The launch arguments a branch's change to a test-hooks file serves (its added lines in the new file, its removed ones in the
    old), or None when that can't be told."""
    try:
        diff = git('diff', '-U0', '--no-renames', mb, head, '--', path)
    except subprocess.CalledProcessError:
        return None
    old, new = show(mb, path) or '', show(head, path) or ''
    gone, added = [], []
    for m in re.finditer(r'^@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@', diff, re.M):
        a, b, c, d = int(m.group(1)), int(m.group(2) or 1), int(m.group(3)), int(m.group(4) or 1)
        gone += range(a, a + b)
        added += range(c, c + d)
    x, y = hook_args_for_lines(old, gone), hook_args_for_lines(new, added)
    return None if x is None or y is None else x | y


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--base', default='origin/main', help='what the branch is compared with (default origin/main)')
    ap.add_argument('--head', default='HEAD', help='the branch\'s commit (default HEAD)')
    ap.add_argument('--files', nargs='*', help='these changed files instead of git\'s (a test-hooks file then runs every test)')
    ap.add_argument('--out', help='folder for pad.txt, phone.txt and why.txt')
    a = ap.parse_args()
    areas = Areas()
    covers_only, hook_args = set(), {}
    if a.files is not None:
        files, against = a.files, 'the files given'
    else:
        try:
            files, mb = changed_files(a.base, a.head)
            covers_only = covers_only_changes(files, mb, a.head)
            hook_args = {f: changed_hook_args(f, mb, a.head) for f in files if f in areas.hooks}
            against = f'{a.base} (merge base {mb[:7]})'
        except subprocess.CalledProcessError as e:
            files, against = None, f'nothing: git could not compare with {a.base} ({(e.stderr or "").strip()[:200]})'
    if files is None:
        classes, why = None, ['every test, since the change could not be worked out']
    else:
        classes, why = areas.pick(files, covers_only, hook_args)
    head = f'{len(files) if files is not None else "?"} files changed against {against}'
    named = classes or []
    if classes is None:
        pad = phone = ['ALL']
        # with a shared file every test runs; these are the ones the other files name (plan.py: which iPhone twins to add)
        named = sorted({c for f in files or [] for g, t in areas.tests.items() if g == f or areas.hit(t['res'], f) for c in t['classes']})
        summary = 'every UI test'
    else:
        pad = [c for c in classes if not c.endswith('PhoneTests')]
        phone = [c for c in classes if c.endswith('PhoneTests')]
        summary = f'{len(pad)} iPad and {len(phone)} iPhone test classes' if classes else 'no UI test'
    lines = [head, f'runs {summary}'] + ['  ' + w for w in why]
    print('\n'.join(lines))
    if a.out:
        os.makedirs(a.out, exist_ok=True)
        for name, items in (('pad.txt', pad), ('phone.txt', phone), ('named.txt', named), ('why.txt', lines)):
            with open(os.path.join(a.out, name), 'w') as fh:
                fh.write(''.join(x + '\n' for x in items))


if __name__ == '__main__':
    sys.exit(main())
