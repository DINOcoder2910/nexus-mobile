#!/usr/bin/env python3
"""Runs NexusCore's own tests (Packages/NexusCore/Tests) on Linux, without a Mac.

    python3 tools/swift-check/core-tests.py [--rust <folder with libnexus_core_ffi.so>] [Class ...]

About 5 minutes the first time, under a minute after that. Needs swiftc (check.sh --get), zlib's headers, and GitHub for Yams and
Apple's swift-crypto. It copies the package to $CORE_TESTS_DIR (/tmp/core-tests) and builds the copy; nothing here is changed.

--rust: the shared Rust core for this machine, from a nexus checkout at the commit in Packages/NexusCore/Rust/COMMIT:
    cd <nexus>/core/ffi && cargo build        (then core/ffi/target/debug)
Without it the package still builds, and a class that calls the Rust core stops there: those (31 of 172 on Dec 24) are listed apart.

What Linux can't answer, so a failure there says nothing: JavaScriptCore (RichWordsTests, the .jsonl half of BoardTests), PDFKit
(SharedBackendTests is left out), CFBoolean against a number (ClaudePartsTests.testBlocks), the commit in
the shipped library (RustCoreTests.testTheLibraryIsTheCopiedCore), and a disk that ignores capitals
(SyncTests testANameInOtherCapitalsWalksTheWholeFolder, testUnsafePathsAreLeftAlone). KNOWN below holds them; they are still run and
shown, but don't fail the check. The Mac stays the judge."""
import argparse
import concurrent.futures as cf
import glob
import os
import re
import shutil
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
PKG = os.path.join(ROOT, 'Packages/NexusCore')
OUT = os.environ.get('CORE_TESTS_DIR', '/tmp/core-tests')
HOME = os.environ.get('SWIFT_HOME', '/tmp/swift')

KNOWN = {'RichWordsTests', 'BoardTests.testOnlyTouchedTilesAreWritten', 'ClaudePartsTests.testBlocks',
         'SyncTests.testANameInOtherCapitalsWalksTheWholeFolder', 'SyncTests.testUnsafePathsAreLeftAlone',
         'SyncV2Tests.testANameInOtherCapitalsWalksTheWholeFolder', 'SyncV2Tests.testUnsafePathsAreLeftAlone',
         'RustCoreTests.testTheLibraryIsTheCopiedCore'}
LEFT_OUT = {'SharedBackendTests.swift'}

# Expressions Linux's type checker gives up on (the Mac's doesn't): the same thing in steps. (file, as written, for Linux)
SLOW = [
    ('Board.swift',
     '''            + (s.isEmpty ? "" : "\\n" + s.joined(separator: ",\\n") + "\\n") + "],\\n\\"items\\":["
            + (its.isEmpty ? "" : "\\n" + its.joined(separator: ",\\n") + "\\n") + "]}\\n"
''',
     '''            + linuxLines(s) + "],\\n\\"items\\":[" + linuxLines(its) + "]}\\n"
    }
    static func linuxLines(_ a: [String]) -> String {
        if a.isEmpty { return "" }
        return "\\n" + a.joined(separator: ",\\n") + "\\n"
'''),
    ('TokenUse.swift',
     '(j["runs"]?.array ?? []).map { r in\n            RunRef', '(j["runs"]?.array ?? []).map { (r: JSONValue) -> RunRef in\n            RunRef'),
]

PACKAGE = '''// swift-tools-version:5.9
import PackageDescription
let loose: [SwiftSetting] = [.unsafeFlags(["-suppress-warnings", "-Xfrontend", "-solver-expression-time-threshold=600"])]
let package = Package(name: "NexusCore",
  dependencies: [.package(url: "https://github.com/jpsim/Yams.git", from: "5.1.0"), .package(url: "https://github.com/apple/swift-crypto.git", from: "3.0.0")],
  targets: [
    .systemLibrary(name: "nexus_core_ffiFFI", path: "Sources/FFI"), .systemLibrary(name: "CZ", path: "Sources/CZ"),
    .target(name: "Compression", dependencies: ["CZ"]), .target(name: "CryptoKit", dependencies: [.product(name: "Crypto", package: "swift-crypto")]),
    .target(name: "NexusRust", dependencies: ["nexus_core_ffiFFI"], swiftSettings: loose),
    .target(name: "NexusCore", dependencies: ["Yams", "NexusRust", "CryptoKit", "Compression"],
            resources: [.copy("Resources/richcore.js"), .copy("Resources/activitycore.js")], swiftSettings: loose),
    .testTarget(name: "NexusCoreTests", dependencies: ["NexusCore"], resources: [.copy("Fixtures")], swiftSettings: loose,
                linkerSettings: [.unsafeFlags([%s])]),
  ])
'''

OWN = {
    'Sources/CryptoKit/k.swift': '@_exported import Crypto\n',
    'Sources/CZ/module.modulemap': 'module CZ [system] {\n header "z.h"\n link "z"\n export *\n}\n',
    'Sources/CZ/z.h': '#include <zlib.h>\n',
    'Sources/Compression/c.swift': '''import CZ
public let COMPRESSION_ZLIB = 0
public func compression_decode_buffer(_ o: UnsafeMutablePointer<UInt8>, _ n: Int, _ s: UnsafePointer<UInt8>, _ m: Int, _ x: UnsafeMutableRawPointer?, _ a: Int) -> Int {
    var z = z_stream()
    inflateInit2_(&z, -15, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
    z.next_in = UnsafeMutablePointer(mutating: s); z.avail_in = UInt32(m); z.next_out = o; z.avail_out = UInt32(n)
    _ = CZ.inflate(&z, Z_FINISH)
    let made = Int(z.total_out)
    inflateEnd(&z)
    return made
}
''',
    'Tests/NexusCoreTests/OnLinux.swift': '''import Foundation
func CFGetTypeID(_ x: Any) -> Int { x is Bool ? 1 : 0 }
func CFBooleanGetTypeID() -> Int { 1 }
''',
}


def for_linux(name, text):
    """A Swift file with what only Apple has cut out."""
    text = re.sub(r'^import CoreGraphics$', 'import Foundation', text, flags=re.M)
    if name == 'SharedBackend.swift':
        text = re.sub(r'^import (PDFKit|ImageIO|UniformTypeIdentifiers)$', '', text, flags=re.M)
        text = text[:text.index('final class KitReader')] + '''final class KitReader: PdfKit, @unchecked Sendable {
    func info(path: String) -> String { "{}" }
    func pieces(path: String) -> String { "[]" }
    func pagePng(path: String, page: UInt32, width: UInt32) -> Data { Data() }
}
'''
    if name == 'MsgRich.swift':
        text = re.sub(r' +var intent: InlinePresentationIntent.*?if !intent.isEmpty \{[^\n]*\n', '', text, flags=re.S)
    if name == 'SpanishGrade.swift':   # one long line of arrays added up: one array a line
        def split(m):
            parts = re.split(r' \+ (?=x\.|\[""\]$)', m[2])
            return '\n'.join(f'{m[1]}fb += {p}' for p in parts)
        text = re.sub(r'^( +)fb \+= (\["### .*x\.next\.map.*)$', split, text, flags=re.M)
    for f, was, now in SLOW:
        if f == name:
            text = text.replace(was, now)
    if name.endswith('Tests.swift'):   # `[948, 19 * 1220 + 320]` as Doubles: Linux takes the sum for an Int, so it is worked out here
        text = re.sub(r'(?<=[\[ ])(\d+) \* (\d+)(?: \+ (\d+))?(?=[,\]])', lambda m: str(int(m[1]) * int(m[2]) + int(m[3] or 0)), text)
    return text


def put(rel, text):
    p = os.path.join(OUT, rel)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    if not os.path.exists(p) or open(p, encoding='utf-8').read() != text:   # unchanged files keep their time, so only the rest builds
        with open(p, 'w', encoding='utf-8') as f:
            f.write(text)


def copy(folder):
    want = set(k for k in OWN)
    for d, _, files in os.walk(os.path.join(PKG, folder)):
        for f in files:
            if f in LEFT_OUT:
                continue
            src = os.path.join(d, f)
            rel = os.path.relpath(src, PKG)
            want.add(rel)
            if f.endswith('.swift'):
                put(rel, for_linux(f, open(src, encoding='utf-8').read()))
            else:
                os.makedirs(os.path.dirname(os.path.join(OUT, rel)), exist_ok=True)
                shutil.copy2(src, os.path.join(OUT, rel))
    for d, _, files in os.walk(os.path.join(OUT, folder)):   # a file gone from the package goes from its copy
        for f in files:
            if os.path.relpath(os.path.join(d, f), OUT) not in want:
                os.remove(os.path.join(d, f))


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--rust', default='')
    ap.add_argument('classes', nargs='*')
    a = ap.parse_args()
    rust = os.path.abspath(a.rust) if a.rust else ''
    if rust and not os.path.exists(os.path.join(rust, 'libnexus_core_ffi.so')):
        sys.exit(f'no libnexus_core_ffi.so in {rust}')
    for folder in ('Sources/NexusCore', 'Sources/NexusRust', 'Tests/NexusCoreTests'):
        copy(folder)
    for rel, text in OWN.items():
        put(rel, text)
    os.makedirs(os.path.join(OUT, 'Rust'), exist_ok=True)
    shutil.copy2(os.path.join(PKG, 'Rust/COMMIT'), os.path.join(OUT, 'Rust/COMMIT'))
    put('Sources/FFI/nexus_core_ffiFFI.h', open(os.path.join(PKG, 'Rust/NexusCoreFFI.xcframework/macos-arm64/Headers/nexus_core_ffiFFI.h')).read())
    put('Sources/FFI/module.modulemap', 'module nexus_core_ffiFFI {\n header "nexus_core_ffiFFI.h"\n export *\n}\n')
    put('Package.swift', PACKAGE % (f'"-L{rust}", "-lnexus_core_ffi"' if rust else '"-Xlinker", "--unresolved-symbols=ignore-all"'))

    r = subprocess.run([os.path.join(HOME, 'usr/bin/swift'), 'build', '--build-tests'], cwd=OUT, capture_output=True, text=True)
    if r.returncode:
        print('\n'.join(sorted({l.replace(OUT + '/', '') for l in (r.stdout + r.stderr).splitlines() if re.search(r'\.swift:\d+:\d+: error|^error', l)})))
        sys.exit('NexusCore\'s tests do not build')
    env = dict(os.environ, LD_LIBRARY_PATH=':'.join(x for x in (rust, os.path.join(HOME, 'usr/lib/swift/linux')) if x))
    test = glob.glob(os.path.join(OUT, '.build/debug/*.xctest'))[0]
    listed = subprocess.run([test, '--list-tests'], env=env, capture_output=True, text=True).stdout
    classes = sorted(set(re.findall(r'NexusCoreTests\.(\w+)/', listed)))
    if a.classes:
        classes = [c for c in classes if c in a.classes] or sys.exit('no such class')

    def run(c):   # a process a class: a crash takes only its own class
        try:
            p = subprocess.run([test, 'NexusCoreTests.' + c], env=env, cwd=OUT, capture_output=True, text=True, errors='replace', timeout=300)
        except subprocess.TimeoutExpired:
            return c, 'timeout', ''
        return c, p.returncode, p.stdout + p.stderr
    bad = known = count = 0
    rustless = []
    with cf.ThreadPoolExecutor(os.cpu_count() or 2) as pool:
        for c, code, text in pool.map(run, classes):
            count += int((re.findall(r'Executed (\d+) test', text) or ['0'])[-1])
            if code == 0:
                continue
            if code == -11 and not rust:
                rustless.append(c)
                continue
            fails = re.findall(r'(?:^|/)(\w+\.swift:\d+|<EXPR>:0): error: (\w+\.\w+) : (.*)', text)
            if not fails:
                bad += 1
                print(f'{c}: stopped ({code}) {(re.findall(r"Fatal error.*|symbol lookup error.*", text) or [""])[0][:200]}')
            for at, name, why in fails:
                k = name in KNOWN or name.split('.')[0] in KNOWN
                known, bad = known + k, bad + (not k)
                if not k:
                    print(f'{at}: {name}: {why[:400]}')
    print(f'{count} tests in {len(classes)} classes: {bad} failed' + (f', and {known} checks only a Mac can answer' if known else ''))
    if rustless:
        print('not checked, they need --rust: ' + ' '.join(rustless))
    sys.exit(1 if bad else 0)


if __name__ == '__main__':
    main()
