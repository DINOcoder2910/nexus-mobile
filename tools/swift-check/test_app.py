#!/usr/bin/env python3
"""Checks the app's type check (app.py) on a tiny checkout of its own:

    python3 tools/swift-check/test_app.py

- a planted fault is found, on its line, and the exit says so; a clean file passes; a fault in a file nobody changed is not looked at;
- something of Apple's that the stand-ins lack is told apart, not called a fault, nor is what the compiler then says of the same line;
- a UI test's fault is found too."""
import os
import shutil
import subprocess
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
SWIFT = shutil.which('swiftc') or os.path.join(os.environ.get('SWIFT_HOME', '/tmp/swift'), 'usr/bin/swiftc')

CORE = '''import Foundation
public struct Task { public var title: String; public init(title: String) { self.title = title } }
'''
OLD = '''import SwiftUI
struct Old: View { var body: some View { Text(1, 2, 3) } }
'''
CLEAN = '''import SwiftUI
import NexusCore
struct Clean: View {
    @State private var on = false
    let task: Task
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(task.title).font(.headline).foregroundStyle(.secondary)
            if on { Button("Off") { on = false }.buttonStyle(.plain) }
        }
        .padding(.horizontal, 12)
        .onAppear { on = true }
    }
}
final class Pad: UIView {
    override func layoutSubviews() { super.layoutSubviews(); layer.cornerRadius = 4 }
    @objc func tapped() {}
    func watch() { addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped))) }
}
'''
FAULT = '''import SwiftUI
import NexusCore
struct Fault: View {
    let task: Task
    var body: some View {
        Text(task.titel)
    }
}
'''
GAP = '''import SwiftUI
import MapKit
final class Where: UIView {
    func show() {
        let map = MKMapView(frame: bounds)
        map.mapType = .satellite
        addSubview(map)
    }
}
'''
UITEST = '''import XCTest
final class PlantedTests: XCTestCase {
    func testIt() { let app = XCUIApplication(); app.launch(); app.buttons["Go"].tap(sideways: true) }
}
'''


def git(root, *args):
    subprocess.run(['git', '-C', root, '-c', 'user.name=t', '-c', 'user.email=t@t', '-c', 'commit.gpgsign=false', *args], check=True, capture_output=True)


@unittest.skipUnless(os.path.exists(SWIFT), 'no swiftc (check.sh --get)')
class App(unittest.TestCase):
    def setUp(self):
        self.root = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, self.root, ignore_errors=True)
        git(self.root, 'init', '-q', '-b', 'main')
        self.put('Packages/NexusCore/Sources/NexusCore/Task.swift', CORE)
        self.put('Sources/Old.swift', OLD)
        self.put('UITests/Nothing.swift', 'import XCTest\n')
        git(self.root, 'add', '-A')
        git(self.root, 'commit', '-qm', 'base')

    def put(self, path, text):
        at = os.path.join(self.root, path)
        os.makedirs(os.path.dirname(at), exist_ok=True)
        with open(at, 'w') as f:
            f.write(text)

    def check(self):
        r = subprocess.run([sys.executable, os.path.join(HERE, 'app.py'), '--root', self.root, '--base', 'main'], capture_output=True, text=True)
        return r.returncode, r.stdout + r.stderr

    def test_a_clean_file_passes_and_the_rest_is_left_alone(self):
        self.put('Sources/Clean.swift', CLEAN)
        code, out = self.check()
        self.assertEqual(code, 0, out)
        self.assertIn('0 errors in 1 changed files', out)

    def test_planted_faults_are_found(self):
        self.put('Sources/Fault.swift', FAULT)
        self.put('UITests/PlantedTests.swift', UITEST)
        code, out = self.check()
        self.assertEqual(code, 1, out)
        self.assertIn("Sources/Fault.swift:6: error: value of type 'Task' has no member 'titel'", out)
        self.assertIn('UITests/PlantedTests.swift:3: error:', out)
        self.assertNotIn('Old.swift', out)

    def test_a_querys_word_asked_of_an_element_is_a_fault(self):
        self.put('Sources/Clean.swift', CLEAN)
        self.put('UITests/AllTests.swift', '''import XCTest
final class AllTests: XCTestCase {
    func testAll() { print(XCUIApplication().staticTexts["Tasks"].allElementsBoundByIndex.count) }
}
''')
        code, out = self.check()
        self.assertEqual(code, 1, out)
        self.assertIn("UITests/AllTests.swift:3: error: value of type 'XCUIElement' has no member 'allElementsBoundByIndex'", out)

    def test_what_a_stand_in_lacks_is_told_apart(self):
        self.put('Sources/Where.swift', GAP)
        code, out = self.check()
        self.assertEqual(code, 0, out)
        self.assertIn('unknown to the stand-ins, and new to the app', out)
        self.assertIn("  Sources/Where.swift:5: cannot find 'MKMapView' in scope", out)


if __name__ == '__main__':
    unittest.main()
