#!/usr/bin/env python3
"""Type-checks the app's changed Swift files on Linux, with stand-ins (standins/*.swift) for SwiftUI, UIKit and the rest of Apple's modules.

    sh tools/swift-check/app.sh [--base <ref>] [--root <checkout>] [--all]

The files changed since --base (default origin/main) are checked; every other file is there for them to refer to. NexusCore is built from
the same checkout. Prints `file:line: error: ...` for what looks like a fault, then apart, as "unknown to the stand-ins", what only means a
stand-in lacks something of Apple's: first the names the app never used before (worth a look in Apple's documentation), and only a count of
the ones it did. Exit 1 when there is a fault.

It can't see: an API newer than the app's iOS version, an expression too slow for the Mac's compiler, @objc rules, availability, how
anything behaves; and little inside the code on a framework that has no stand-in at all (AVFoundation, EventKit, Charts, AppIntents ...).
A gap can also hide a fault next to it. --raw prints everything the compiler said.

A stand-in takes its signatures from Apple's documentation, never bent until an error goes. What they still get wrong of code the Mac
compiled is in known.txt: --all --learn on such a commit writes it again."""
import argparse
import concurrent.futures
import hashlib
import io
import os
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
STANDINS = os.path.join(HERE, 'standins')
# in the order they build: a later one may import an earlier one
ORDER = ['CoreGraphics', 'UniformTypeIdentifiers', 'UIKit', 'PDFKit', 'PencilKit', 'WebKit', 'SwiftUI', 'PhotosUI', 'QuickLook', 'VisionKit', 'Translation', 'XCTest']
LANES = 4
PATIENCE = 20     # seconds the compiler may think about one expression


def swiftc():
    home = os.environ.get('SWIFT_HOME', '/tmp/swift')
    found = shutil.which('swiftc') or os.path.join(home, 'usr/bin/swiftc')
    if not os.path.exists(found):
        sys.exit('no swiftc: run  sh tools/swift-check/check.sh --get  once')
    # a link on the PATH leads to the toolchain, whose own swiftc is a link to swift-driver: that one goes by the name it is called with
    return os.path.join(os.path.dirname(os.path.realpath(found)), 'swiftc')


def swift_files(root, *folders):
    out = []
    for folder in folders:
        for at, _, names in os.walk(os.path.join(root, folder)):
            out += [os.path.relpath(os.path.join(at, n), root) for n in names if n.endswith('.swift')]
    return sorted(out)


def digest(root, files, *more):
    h = hashlib.sha256('\0'.join(more).encode())
    for f in files:
        h.update(f.encode() + b'\0')
        with open(os.path.join(root, f), 'rb') as r:
            h.update(r.read())
    return h.hexdigest()[:16]


def compile_module(swift, name, files, into, search, flags=(), cwd=None):
    cmd = [swift, '-frontend', '-emit-module', '-module-name', name, '-swift-version', '5', '-parse-as-library', '-suppress-warnings',
           '-diagnostic-style', 'llvm', '-o', os.path.join(into, name + '.swiftmodule')]
    for s in search:
        cmd += ['-I', s]
    return subprocess.run(cmd + list(flags) + files, cwd=cwd, capture_output=True, text=True)


def built(cache, key, build):
    """A folder in the cache, made once: build(folder) fills a temporary one, which is then moved into place."""
    at = os.path.join(cache, key)
    if not os.path.isdir(at):
        os.makedirs(cache, exist_ok=True)
        tmp = tempfile.mkdtemp(dir=cache)
        try:
            build(tmp)
            os.rename(tmp, at)
        except OSError:
            if not os.path.isdir(at):
                raise
        finally:
            shutil.rmtree(tmp, ignore_errors=True)
    return at


def imports(root, files):
    names = set()
    for f in files:
        with open(os.path.join(root, f), encoding='utf-8') as r:
            names |= set(re.findall(r'^(?:@\w+ )*import (?:struct |class |enum |func )?(\w+)', r.read(), re.M))
    return names


def build_standins(swift, cache, wanted):
    files = sorted(f for f in os.listdir(STANDINS) if f.endswith('.swift'))
    here = [m for m in ORDER if m + '.swift' in files]
    here += [f[:-6] for f in files if f[:-6] not in here]
    empty = sorted(wanted - set(here))

    def build(tmp):
        nothing = os.path.join(tmp, 'empty.swift')
        open(nothing, 'w').close()
        for m in empty:
            compile_module(swift, m, [nothing], tmp, [tmp])
        for m in here:
            r = compile_module(swift, m, [os.path.join(STANDINS, m + '.swift')], tmp, [tmp])
            if r.returncode:
                print(r.stderr[:4000])
                raise SystemExit(f'the stand-in {m} does not compile')
    return built(cache, 'apple-' + digest(STANDINS, files, swift, *empty), build)


def build_core(swift, cache, root, apple):
    src = 'Packages/NexusCore/Sources'
    header = os.path.join(root, 'Packages/NexusCore/Rust/NexusCoreFFI.xcframework/ios-arm64/Headers')
    core, rust = swift_files(root, src + '/NexusCore'), swift_files(root, src + '/NexusRust')

    def build(tmp):
        if os.path.isdir(header):
            shutil.copytree(header, os.path.join(tmp, 'ffi'))
        search = [tmp, os.path.join(tmp, 'ffi'), apple]
        loose = ['-experimental-allow-module-with-compiler-errors', '-experimental-skip-non-inlinable-function-bodies']
        if rust:
            compile_module(swift, 'NexusRust', rust, tmp, search, loose, root)
        r = compile_module(swift, 'NexusCore', core, tmp, search, loose, root)
        if not os.path.exists(os.path.join(tmp, 'NexusCore.swiftmodule')):
            print(r.stderr[:4000])
            raise SystemExit('NexusCore does not build: run  sh tools/swift-check/check.sh')
    return built(cache, 'core-' + digest(root, core + rust, apple), build)


def for_linux(text):
    """What Linux has no word for, put so the compiler can read it. Never adds or takes a line, so the line numbers stay true."""
    text = re.sub(r'@objc(?:\(\w+\))?(?=\s)', '', text)
    text = text.replace('#selector(', '_selector(')
    text = re.sub(r'\bNSPredicate\(format:', '_predicate(format:', text)
    text = re.sub(r'^import UIKit\.\w+', 'import UIKit', text, flags=re.M)
    return re.sub(r'^import (Foundation|SwiftUI|UIKit)$', r'import \1; import Foundation; import FoundationNetworking; import Observation', text, count=1, flags=re.M)


ERROR = re.compile(r'^(\S+\.swift):(\d+):(\d+): error: (.*)$')


def check(swift, tree, module, everything, primary, search):
    """The errors in the primary files, compiled LANES at a time in batches."""
    n = min(len(primary), max(LANES * 2, len(primary) // 12))
    size = {f: os.path.getsize(os.path.join(tree, f)) for f in primary}
    batches = [[] for _ in range(n)]
    for f in sorted(primary, key=lambda f: -size[f]):
        min(batches, key=lambda b: sum(size[x] for x in b)).append(f)
    plugins = os.path.join(os.path.dirname(os.path.dirname(swift)), 'lib/swift/host/plugins')

    def run(batch):
        cmd = [swift, '-frontend', '-typecheck', '-swift-version', '5', '-parse-as-library', '-plugin-path', plugins, '-module-name', module,
               '-suppress-warnings', '-diagnostic-style', 'llvm', '-solver-expression-time-threshold=%d' % PATIENCE]
        for s in search:
            cmd += ['-I', s]
        these = set(batch)
        for f in everything:
            cmd += ['-primary-file', f] if f in these else [f]
        try:
            r = subprocess.run(cmd, cwd=tree, capture_output=True, text=True, timeout=240)
            text, ok = r.stderr, r.returncode in (0, 1)
        except subprocess.TimeoutExpired:
            text, ok = '', False
        if not ok and len(batch) > 1:       # the compiler itself gave up: halve until the file it was is alone
            half = len(batch) // 2
            return run(batch[:half]) + run(batch[half:])
        found = [(m[1], int(m[2]), m[4]) for m in map(ERROR.match, text.splitlines()) if m and m[1] in these]
        if not ok:
            found.append((batch[0], 0, 'CRASH the compiler gave up on this file: not checked'))
        return found
    out = set()
    with concurrent.futures.ThreadPoolExecutor(LANES) as pool:
        for found in pool.map(run, batches):
            out |= set(found)
    return sorted(out)


# --- a fault, or something the stand-ins lack? ---

APPLE = re.compile(r'^(UI|NS|CG|CA|CF|CT|CI|CV|CM|CS|CL|PDF|PK|PH|WK|AV|UN|EK|VN|SF|NW|NL|HK|GC|GK|BG|SK|MK|ML|QL|LA|LP|MF|SCN|SK|MTL|Sec|XC)[A-Z]|^k[A-Z][A-Z]?[A-Za-z]|^(objc|class|method|object|imp|protocol|sec|mach|vm|simd|matrix|kern|pthread|task|thread|dispatch|os)_|^errSec')
SCOPE = re.compile(r"^cannot find (?:type |operator )?'([^']+)' in scope")
MEMBER = re.compile(r"^(?:static member|instance member|value of (?:optional )?type|type) '(.+?)'(?: \(aka '.*?'\))? has no (?:dynamic )?member '([^']+)'")
NESTED = re.compile(r"^'([^']+)' is not a member type of \w+ '([^']+)'")
# what the compiler says of an expression when one name inside it was unknown
FOLLOWS = re.compile(r"contextual (?:base|type)|could not be inferred|^cannot infer|requires a contextual type|^ambiguous use|^type of expression is ambiguous|^no exact matches|^failed to produce diagnostic")
OVERRIDE = re.compile(r"does not override any|no superclass|only permitted in properties|^unknown attribute|does not conform to (?:protocol|expected type)|type '.*' cannot conform to|is annotated with '@main'")


def bare(text):
    """The code without its comments and strings, for asking which names it uses."""
    return re.sub(r'//[^\n]*|/\*.*?\*/|"(?:\\.|[^"\\\n])*"', ' ', text, flags=re.S)


def names_in(texts):
    declared, used = set(), set()
    for t in texts:
        t = bare(t)
        used.update(re.findall(r'[A-Za-z_]\w*', t))
        declared.update(re.findall(r'\b(?:struct|class|enum|protocol|actor|typealias|associatedtype|func|var|let|macro)\s+`?([A-Za-z_]\w*)', t))
        for line in re.findall(r'\bcase\s+([a-z][^\n:=]*)', t):
            declared.update(re.findall(r'(?:^|,)\s*`?([A-Za-z_]\w*)', line))
    return declared, used


def fingerprint(message, line):
    return hashlib.sha256(f'{message}|{line.strip()}'.encode()).hexdigest()[:12]


class Judge:
    """Tells a fault from a gap. A gap is said when the name it is about is Apple's and the stand-ins don't have it, or when the very same
    line got the very same error in an app the Mac compiled (known.txt, written by --learn)."""

    def __init__(self, sources, before, bare_modules):
        self.sources = sources                                      # path -> text
        self.mine, _ = names_in(sources.values())
        self.before = before                                        # the names used in the code the Mac compiled
        self.bare_modules = bare_modules                            # Apple's modules that have no stand-in at all
        self.stood_in = set()                                       # the types the stand-ins declare
        for f in os.listdir(STANDINS):
            if f.endswith('.swift'):
                self.stood_in.update(re.findall(r'^(?:@\w+ )*(?:public |open )(?:final )?(?:struct|class|enum|protocol|typealias) ([A-Z]\w*)', read(STANDINS, f), re.M))
        self.of_tests = names_in([read(STANDINS, 'XCTest.swift')])[0]  # what XCTest's stand-in has, whichever type has it
        self.lines = {f: t.split('\n') for f, t in sources.items()}
        known = os.path.join(HERE, 'known.txt')
        self.known = set(open(known).read().split()) if os.path.exists(known) else set()

    def uses_bare_module(self, f):
        return bool(set(re.findall(r'^(?:@\w+ )*import (\w+)', self.sources[f], re.M)) & self.bare_modules)

    def orphans(self, f):
        """The classes in this file whose superclass is one of Apple's that no stand-in has: everything they inherit is unknown."""
        found = re.findall(r'\bclass\s+(\w+)(?:<[^>]*>)?\s*:\s*(\w+)', self.sources[f])
        return {c for c, above in found if above not in self.mine and above not in self.stood_in}

    def apples(self, f, name):
        name = name.strip('$`').split('.')[0]
        if name in self.mine:
            return False
        return bool(APPLE.match(name)) or name in self.before or (name[:1].isupper() and self.uses_bare_module(f))

    def root(self, f, message):
        """True: a gap. False: a fault. None: can't be said from the message alone."""
        m = SCOPE.match(message)
        if m:
            return self.apples(f, m[1]) or (m[1][:1].islower() and m[1] in self.before and bool(self.orphans(f)))
        m = NESTED.match(message)
        if m:
            return m[1] not in self.mine
        m = re.match(r"^value of type '(\w+)' has no subscripts", message)
        if m:
            return m[1] in self.stood_in
        m = MEMBER.match(message)
        if m:
            kind, member = m[1], m[2]
            if kind in ('XCUIElement', 'XCUIElementQuery') and member in self.of_tests:
                return False                           # an element's word asked of a query, or the other way round
            types = set(re.findall(r'[A-Za-z_]\w*', kind)) - self.stood_in
            if types & self.orphans(f):
                return True
            if member in self.mine and types & self.mine:
                return False
            if types & self.mine and 'some' not in types:
                return member in self.before        # a type of ours that inherits from one of Apple's
            return member not in self.mine or bool(APPLE.match(kind)) and member in self.before
        return None

    def sort(self, errors):
        """(file, line, message) -> faults, gaps the app already used, gaps with a name new to the app"""
        faults, old, new = [], [], []
        gaps = {}
        verdicts = {}
        for e in errors:
            f, n, message = e
            line = self.lines[f][n - 1] if 0 < n <= len(self.lines[f]) else ''
            known = fingerprint(message, line) in self.known
            verdicts[e] = True if known else self.root(f, message)
            if verdicts[e]:
                gaps.setdefault(f, []).append(n)
        for e in errors:
            f, n, message = e
            gap = verdicts[e]
            if gap is None:
                near = min((abs(n - g) for g in gaps.get(f, [])), default=10 ** 6)
                follows = bool(FOLLOWS.search(message))
                gap = near <= (15 if follows else 2) or follows and f in gaps and self.uses_bare_module(f) or bool(OVERRIDE.search(message)) and (
                    self.uses_bare_module(f) or 'override' in message or near < 10 ** 6)
            if not gap:
                faults.append(e)
                continue
            m = SCOPE.match(message) or MEMBER.match(message)
            name = m[m.re.groups].strip('$`') if m else ''
            (new if name and name not in self.before else old).append(e)
        return faults, old, new


def read(root, f):
    with open(os.path.join(root, f), encoding='utf-8') as r:
        return r.read()


def names_before(root, base):
    """The names in the app's own code at the base, which the Mac compiled."""
    at = subprocess.run(['git', '-C', root, 'merge-base', base, 'HEAD'], check=True, capture_output=True, text=True).stdout.strip()
    tar = subprocess.run(['git', '-C', root, 'archive', at, 'Sources', 'UITests'], check=True, capture_output=True).stdout
    with tarfile.open(fileobj=io.BytesIO(tar)) as t:
        return names_in(t.extractfile(m).read().decode() for m in t if m.isfile() and m.name.endswith('.swift'))[1]


def bare_modules(apple):
    have = {f[:-6] for f in os.listdir(STANDINS)}
    return {f[:-12] for f in os.listdir(apple) if f.endswith('.swiftmodule')} - have


def changed_since(root, base):
    git = ['git', '-C', root]
    at = subprocess.run(git + ['merge-base', base, 'HEAD'], capture_output=True, text=True)
    if at.returncode:
        sys.exit(f'no common commit with {base}: {at.stderr.strip()}')
    out = subprocess.run(git + ['diff', '--name-only', '--diff-filter=d', at.stdout.strip(), '--', 'Sources', 'UITests'], check=True, capture_output=True, text=True).stdout
    out += subprocess.run(git + ['ls-files', '--others', '--exclude-standard', '--', 'Sources', 'UITests'], check=True, capture_output=True, text=True).stdout
    return {f for f in out.splitlines() if f.endswith('.swift')}


def main():
    p = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    p.add_argument('--base', default='origin/main', help='check what changed since this (default origin/main)')
    p.add_argument('--root', default=os.path.dirname(os.path.dirname(HERE)), help='the checkout to check (default this one)')
    p.add_argument('--all', action='store_true', help='every file, not only the changed ones')
    p.add_argument('--raw', action='store_true', help="every error as the compiler gave it, unsorted")
    p.add_argument('--learn', action='store_true', help='with --all, on a commit the Mac compiled: write what the stand-ins get wrong to known.txt')
    p.add_argument('--unlearned', action='store_true', help='leave known.txt out')
    a = p.parse_args()
    root, swift, start = os.path.abspath(a.root), swiftc(), time.time()
    cache = os.environ.get('SWIFT_CHECK_CACHE', '/tmp/swift-check-cache')
    parts = {'Nexus': swift_files(root, 'Sources'), 'NexusUITests': swift_files(root, 'UITests')}
    changed = None if a.all else changed_since(root, a.base)
    core = swift_files(root, 'Packages/NexusCore/Sources')
    own = {'NexusCore', 'NexusRust', 'nexus_core_ffiFFI', 'Foundation', 'FoundationNetworking', 'Observation', 'Glibc'}
    apple = build_standins(swift, cache, imports(root, parts["Nexus"] + parts["NexusUITests"] + core) - own)
    lib = build_core(swift, cache, root, apple)
    found, count, sources = [], 0, {}
    for module, files in parts.items():
        for f in files:
            with open(os.path.join(root, f), encoding='utf-8') as r:
                sources[f] = r.read()
        primary = [f for f in files if changed is None or f in changed]
        if not primary:
            continue
        count += len(primary)
        with tempfile.TemporaryDirectory() as tree:
            for f in files:
                os.makedirs(os.path.dirname(os.path.join(tree, f)), exist_ok=True)
                with open(os.path.join(tree, f), 'w', encoding='utf-8') as w:
                    w.write(for_linux(sources[f]))
            found += check(swift, tree, module, files, primary, [apple, lib, os.path.join(lib, 'ffi')])
    said = lambda e: '%s:%d: error: %s' % e
    if a.raw:
        print('\n'.join(map(said, found)))
    if a.learn:
        lines = {f: t.split('\n') for f, t in sources.items()}
        with open(os.path.join(HERE, 'known.txt'), 'w') as w:
            w.write('\n'.join(sorted({fingerprint(m, lines[f][n - 1] if n else '') for f, n, m in found})) + '\n')
        print(f'known.txt: {len(found)} errors of the stand-ins in {count} files, {time.time() - start:.0f} s')
        return
    judge = Judge({**sources, **{f: read(root, f) for f in core}}, names_before(root, a.base), bare_modules(apple))
    if a.unlearned:
        judge.known = set()
    faults, old, new = judge.sort(found)
    for e in faults:
        print(said(e))
    if new:
        print('unknown to the stand-ins, and new to the app (look them up in Apple\'s documentation):')
        seen = {}
        for f, n, message in new:
            seen.setdefault(message, []).append(f'{f}:{n}')
        for message, places in seen.items():
            print(f'  {places[0]}: {message}' + (f' (and {len(places) - 1} more)' if len(places) > 1 else ''))
    print(f'{len(faults)} errors in {count} changed files; unknown to the stand-ins: {len(new)} new to the app, {len(old)} the app already used; {time.time() - start:.0f} s')
    sys.exit(1 if faults else 0)


if __name__ == '__main__':
    main()
