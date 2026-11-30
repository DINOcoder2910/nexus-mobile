#!/usr/bin/env python3
"""Checks the UI test map (tools/ui-pick/areas.json and the // covers: lines in UITests/) and the picker's rules:

    python3 tools/ui-pick/test_pick.py

- every file in the app (Sources/, Widgets/, Resources/, NexusCore's sources, the Rust library) is in "full", "none" or a test's
  covers, so no change falls back to every test by accident;
- every test file has a covers line, and every pattern in it (or in a group) matches a file, so a renamed file can't leave a
  test covering nothing;
- the rules: full, none, a test file's own classes, iPad and iPhone classes apart."""
import os
import subprocess
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import pick  # noqa: E402

ROOT = pick.ROOT
APP = ('Sources/', 'Widgets/', 'Resources/', 'Packages/NexusCore/Sources/', 'Packages/NexusCore/Rust/', 'Packages/NexusCore/Package.swift', 'project.yml')


def tracked():
    out = subprocess.run(['git', 'ls-files'], cwd=ROOT, check=True, capture_output=True, text=True).stdout.splitlines()
    return [f for f in out if os.path.exists(os.path.join(ROOT, f))]


class TheMap(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.areas = pick.Areas()
        cls.files = tracked()

    def test_every_app_file_is_mapped(self):
        a = self.areas
        missing = [f for f in self.files if f.startswith(APP) and not a.hit(a.full, f) and f not in a.hooks
                   and not any(a.hit(t['res'], f) for t in a.tests.values())]
        self.assertEqual(missing, [], 'no test covers these (name them in a // covers: line, or in "full" in areas.json)')

    def test_every_test_file_has_covers_and_classes(self):
        for f, t in self.areas.tests.items():
            self.assertTrue(t['covers'], f'{f} has no // covers: line')
            self.assertTrue(t['classes'], f'{f} has no test class')

    def test_every_pattern_matches_a_file(self):
        a = self.areas
        stale = []
        for where, res in [('full', a.full)] + [(f, t['res']) for f, t in a.tests.items()]:
            for p, r in res:
                if not any(r.match(f) for f in self.files):
                    stale.append(f'{where}: {p}')
        self.assertEqual(stale, [], 'these patterns match no file (renamed or removed?)')

    def test_class_names_are_unique(self):
        seen = {}
        for f, t in self.areas.tests.items():
            for c in t['classes']:
                self.assertNotIn(c, seen, f'{c} is in {f} and {seen.get(c)}')
                seen[c] = f


class TheRules(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.areas = pick.Areas()

    def pick(self, *files, covers_only=()):
        return self.areas.pick(list(files), set(covers_only))[0]

    def test_shared_files_run_everything(self):
        self.assertIsNone(self.pick('Sources/App.swift'))
        self.assertIsNone(self.pick('Sources/Spanish/SpanishHome.swift', 'Sources/Shell/Sidebar.swift'))
        self.assertIsNone(self.pick('Packages/NexusCore/Sources/NexusCore/YamlEdit.swift'))

    def test_a_file_no_test_covers_runs_everything(self):
        self.assertIsNone(self.pick('Sources/NewArea/Brand new.swift'))

    def test_docs_and_tools_run_nothing(self):
        self.assertEqual(self.pick('docs/ci-lessons.md', 'README.md', 'tools/rust-core/copy.sh', '.github/workflows/build.yml'), [])
        self.assertEqual(self.pick('Packages/NexusCore/Tests/NexusCoreTests/SpanishTests.swift'), [])

    def test_a_feature_runs_its_own_tests_on_both_devices(self):
        got = self.pick('Sources/Spanish/SpanishWriting.swift')
        self.assertIn('SpanishPadTests', got)
        self.assertIn('SpanishPhoneTests', got)
        self.assertNotIn('TutorPanelTests', got)
        self.assertLess(len(got), 8)

    def test_a_changed_test_file_runs_its_classes(self):
        got = self.pick('UITests/DropTests.swift')
        self.assertEqual(got, ['DropPhoneTests', 'DropTests'])

    def test_a_covers_only_change_runs_nothing(self):
        self.assertEqual(self.pick('UITests/DropTests.swift', covers_only=['UITests/DropTests.swift']), [])

    def test_the_rust_library_runs_the_tests_that_use_it(self):
        got = self.pick('Packages/NexusCore/Rust/NexusCoreFFI.xcframework/Info.plist', 'Packages/NexusCore/Rust/COMMIT')
        self.assertIn('TutorPanelTests', got)
        self.assertLess(len(got), 8)

    def test_the_workflow_runs_the_smoke_tests(self):
        got = self.pick('.github/workflows/ui-check.yml')
        self.assertIn('ParityPadTests', got)
        self.assertIn('ParityPhoneTests', got)

    def test_test_hooks_run_the_tests_of_the_launch_arguments_changed(self):
        text = pick.read(os.path.join(ROOT, 'Sources/Common/TestHooks.swift'))
        blocks = {name: (s, e) for s, e, name in pick.hook_blocks(text)}
        s, e = blocks['questionBank']
        self.assertEqual(pick.hook_args_for_lines(text, [e - 2]), {'-NexusTestBank'})
        line = next(n for n, l in enumerate(text.split('\n'), 1) if '"-NexusTestDrop"' in l and n < blocks['run'][1])
        self.assertEqual(pick.hook_args_for_lines(text, [line]), {'-NexusTestDrop'})
        # a line of the launch dispatcher that names no argument could change any set-up
        plain = next(n for n in range(blocks['run'][0], blocks['run'][1]) if text.split('\n')[n - 1].strip()
                     and not pick.HOOK_ARG.search(text.split('\n')[n - 1]) and 'func run' not in text.split('\n')[n - 1]
                     and not text.split('\n')[n - 1].strip().startswith(('///', '}')))
        self.assertIsNone(pick.hook_args_for_lines(text, [plain]))
        got = self.areas.pick(['Sources/Common/TestHooks.swift'], hook_args={'Sources/Common/TestHooks.swift': {'-NexusTestBank'}})[0]
        self.assertEqual(got, ['BankPhoneTests', 'BankTests'])
        self.assertIsNone(self.areas.pick(['Sources/Common/TestHooks.swift'], hook_args={'Sources/Common/TestHooks.swift': None})[0])
        self.assertIsNone(self.pick('Sources/Common/TestHooks.swift'))  # no diff to read: every test

    def test_braces_and_globs(self):
        self.assertEqual(pick.expand_braces('a/{b,c}.swift'), ['a/b.swift', 'a/c.swift'])
        self.assertTrue(pick.glob_re('Sources/Spanish/**').match('Sources/Spanish/x/y.swift'))
        self.assertTrue(pick.glob_re('**/*.md').match('README.md'))
        self.assertTrue(pick.glob_re('**/*.md').match('docs/a/b.md'))
        self.assertFalse(pick.glob_re('Sources/*.swift').match('Sources/Shell/Sidebar.swift'))


if __name__ == '__main__':
    unittest.main(verbosity=1)
