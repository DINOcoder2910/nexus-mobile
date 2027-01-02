#!/usr/bin/env python3
"""Checks the UI test map (tools/ui-pick/areas.json and the // covers: lines in UITests/) and the picker's rules:

    python3 tools/ui-pick/test_pick.py

- every file in the app (Sources/, Widgets/, Resources/, NexusCore's sources, the Rust library) is in "full", "none" or a test's
  covers, so no change falls back to every test by accident;
- every test file has a covers line, and every pattern in it (or in a group) matches a file, so a renamed file can't leave a
  test covering nothing;
- the rules: full, none, a test file's own classes, iPad and iPhone classes apart."""
import contextlib
import io
import os
import pathlib
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import mode  # noqa: E402
import pick  # noqa: E402
import plan  # noqa: E402
sys.path.insert(0, os.path.join(os.path.dirname(HERE), 'ci'))
import ask_again  # noqa: E402
import ui_report  # noqa: E402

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
        self.assertLess(len(got), 30)  # 21 classes use the Rust core by Dec 22 2026: still far from every test

    def test_a_changed_test_file_runs_its_classes(self):
        got = self.pick('UITests/DropTests.swift')
        self.assertEqual(got, ['DropPhoneTests', 'DropTests'])

    def test_a_covers_only_change_runs_nothing(self):
        self.assertEqual(self.pick('UITests/DropTests.swift', covers_only=['UITests/DropTests.swift']), [])

    def test_the_rust_library_runs_the_tests_that_use_it(self):
        got = self.pick('Packages/NexusCore/Rust/NexusCoreFFI.xcframework/Info.plist', 'Packages/NexusCore/Rust/COMMIT')
        self.assertIn('TutorPanelTests', got)
        self.assertLess(len(got), 30)  # 21 classes use the Rust core by Dec 22 2026: still far from every test

    def test_the_workflow_runs_the_smoke_tests(self):
        got = self.pick('.github/workflows/ui-check.yml')
        self.assertIn('ParityPadTests', got)
        self.assertIn('ParityPhoneTests', got)

    def test_test_hooks_run_the_tests_of_the_launch_arguments_changed(self):
        text = pick.read(os.path.join(ROOT, 'Sources/Common/TestHooks.swift'))
        blocks = {name: (s, e) for s, e, name in pick.hook_blocks(text)}
        s, e = blocks['questionBank']
        # the bank's set-up names more than one argument since Dec 15 (-NexusTestBankSpace): a line in it runs the tests of them all
        self.assertIn('-NexusTestBank', pick.hook_args_for_lines(text, [e - 2]))
        line = next(n for n, l in enumerate(text.split('\n'), 1) if '"-NexusTestDrop"' in l and n < blocks['run'][1])
        self.assertEqual(pick.hook_args_for_lines(text, [line]), {'-NexusTestDrop'})
        # a line of the launch dispatcher that names no argument could change any set-up
        plain = next(n for n in range(blocks['run'][0], blocks['run'][1]) if text.split('\n')[n - 1].strip()
                     and not pick.HOOK_ARG.search(text.split('\n')[n - 1]) and 'func run' not in text.split('\n')[n - 1]
                     and not text.split('\n')[n - 1].strip().startswith(('///', '}')))
        self.assertIsNone(pick.hook_args_for_lines(text, [plain]))
        got = self.areas.pick(['Sources/Common/TestHooks.swift'], hook_args={'Sources/Common/TestHooks.swift': {'-NexusTestBank'}})[0]
        self.assertEqual(got, ['AllPapersPhoneTests', 'AllPapersTests', 'BankPhoneTests', 'BankTests', 'MistakesPhoneTests', 'MistakesTests'])
        self.assertIsNone(self.areas.pick(['Sources/Common/TestHooks.swift'], hook_args={'Sources/Common/TestHooks.swift': None})[0])
        self.assertIsNone(self.pick('Sources/Common/TestHooks.swift'))  # no diff to read: every test

    def test_braces_and_globs(self):
        self.assertEqual(pick.expand_braces('a/{b,c}.swift'), ['a/b.swift', 'a/c.swift'])
        self.assertTrue(pick.glob_re('Sources/Spanish/**').match('Sources/Spanish/x/y.swift'))
        self.assertTrue(pick.glob_re('**/*.md').match('README.md'))
        self.assertTrue(pick.glob_re('**/*.md').match('docs/a/b.md'))
        self.assertFalse(pick.glob_re('Sources/*.swift').match('Sources/Shell/Sidebar.swift'))


class ThePlan(unittest.TestCase):
    """plan.py: every class for ALL, the Dark twins left out, a big run split over Macs, a passed class not run again."""

    def plan(self, pad, phone, *extra, passed=None):
        import json
        import tempfile
        d = tempfile.mkdtemp()
        for name, items in (('pad', pad), ('phone', phone), ('passed', passed or [])):
            with open(os.path.join(d, name), 'w') as fh:
                fh.write(''.join(x + '\n' for x in items))
        args = ['--pad', os.path.join(d, 'pad'), '--phone', os.path.join(d, 'phone'), '--out', os.path.join(d, 'plan.json')]
        if passed is not None:
            args += ['--passed', os.path.join(d, 'passed')]
        subprocess.run([sys.executable, os.path.join(HERE, 'plan.py'), *args, *extra], check=True, capture_output=True)
        with open(os.path.join(d, 'plan.json')) as fh:
            return json.load(fh)

    def test_all_names_the_classes_and_splits_them(self):
        p = self.plan(['ALL'], ['ALL'], '--max-shards', '3')
        self.assertGreater(len(p['shards']), 1)
        pad = ' '.join(s['pad'] for s in p['shards']).split()
        phone = ' '.join(s['phone'] for s in p['shards']).split()
        self.assertIn('EconTests', pad)
        self.assertFalse([c for c in pad if c.endswith('PhoneTests')])
        self.assertIn('EconPhoneTests', phone)
        self.assertEqual(len(pad), len(set(pad)))

    def test_a_class_named_twice_runs_once(self):
        # (Dec 24 2026: [ui-only: ClientsTests+ClientsPhoneTests] listed the iPhone's class twice, and two Macs ran the same tests)
        two = ['ClientsPhoneTests', 'MailPhoneTests'] * 2
        p = self.plan(['ClientsTests', 'MailTests'], two, '--max-shards', '4')
        phone = ' '.join(s['phone'] for s in p['shards']).split()
        self.assertEqual(sorted(c for c in phone if c != 'NONE'), ['ClientsPhoneTests', 'MailPhoneTests'])

    def test_iphone_tests_count_and_spread_over_the_macs(self):
        # (Dec 7 2026: the iPhone tests counted 0 s, so a big run ran them all after the iPad tests on one Mac: 4 h runs)
        p = self.plan(['ALL'], ['ALL'], '--max-shards', '3')
        self.assertLess(max(s['minutes'] for s in p['shards']) - min(s['minutes'] for s in p['shards']), 30)

    def test_a_mac_runs_one_device_and_at_most_one_runs_both(self):
        p = self.plan(['ALL'], ['ALL'], '--max-shards', '4')
        both = [s for s in p['shards'] if s['pad'] != 'NONE' and s['phone'] != 'NONE']
        self.assertLessEqual(len(both), 1)

    def test_an_iphone_twin_has_its_parents_tests(self):
        tests = plan.class_tests(pick.Areas())
        self.assertEqual(tests['DropPhoneTests'], tests['DropTests'])
        self.assertEqual(tests['PaperPhotosTests'], ['testPapersFromPhotos'])  # it overrides Drop's with nothing
        self.assertFalse([c for c, t in tests.items() if not t])

    def test_a_push_leaves_the_weekly_walks_and_the_twins_nothing_names(self):
        p = self.plan(['ALL'], ['ALL'], '--no-weekly', '--named', os.path.join(HERE, 'no such file'))
        phone = ' '.join(s['phone'] for s in p['shards']).split()
        self.assertNotIn('PhoneTourPhoneTests', phone)
        self.assertNotIn('DropPhoneTests', phone)
        self.assertIn('EconPhoneTests', phone)
        every = ' '.join(s['phone'] for s in self.plan(['ALL'], ['ALL'], '--twins')['shards']).split()
        self.assertIn('PhoneTourPhoneTests', every)
        self.assertIn('DropPhoneTests', every)

    def test_light_leaves_out_the_dark_twins(self):
        p = self.plan(['EconTests'], [], '--light')
        self.assertIn('EconTests/testEconAndGradesDark', p['light'])
        self.assertNotIn('EconTests/testEconAndGradesLight', p['light'])
        self.assertIn('-skip-testing:NexusMobileUITests/EconTests/testEconAndGradesDark', p['shards'][0]['skip'])

    def test_a_class_passed_at_this_commit_is_not_run_again(self):
        head = pick.git('rev-parse', 'HEAD').strip()
        p = self.plan(['EconTests', 'BankTests'], [], passed=[f'pad:EconTests {head}', 'pad:BankTests ' + '0' * 40])
        self.assertEqual(p['skipped'], ['pad:EconTests'])
        self.assertEqual(p['shards'][0]['pad'], 'BankTests')

    def test_a_pass_on_another_branch_this_one_builds_on_counts(self):
        # a merge train: its branches' passes (commits it builds on) count even after a newer pass on a commit it doesn't build on
        head = pick.git('rev-parse', 'HEAD').strip()
        p = self.plan(['EconTests'], [], passed=['pad:EconTests ' + '1' * 40, f'pad:EconTests {head}'])
        self.assertEqual(p['skipped'], ['pad:EconTests'])


class TheMode(unittest.TestCase):
    """mode.py: an ordinary branch compiles, a train and whoever asks runs the UI tests."""

    def test_a_branch_compiles_and_a_train_tests(self):
        self.assertEqual(mode.decide('push', 'claude/project-thread-x7nfie', 'Calmer rows')['mode'], 'compile')
        got = mode.decide('push', 'claude/project-thread-train19', 'Merge x7nfie')
        self.assertEqual((got['mode'], got['pick'], got['light'], got['weekly']), ('ui', 'changed', 'yes', 'no'))

    def test_what_a_message_asks_for(self):
        self.assertEqual(mode.decide('push', 'claude/x', 'Rows [ui]')['pick'], 'changed')
        self.assertEqual(mode.decide('push', 'claude/x', 'Rows [ui-dark]')['light'], 'no')
        self.assertEqual(mode.decide('push', 'claude/x', 'Rows [ui-only: BankTests+DropTests]')['only'], 'BankTests+DropTests')
        # (Dec 26 2026: commas matched nothing, so three pushes that named their tests only compiled)
        self.assertEqual(mode.decide('push', 'claude/x', 'Rows [ui-only: BankTests, DropTests]')['only'], 'BankTests+DropTests')
        self.assertEqual(mode.decide('push', 'claude/x', 'the [ui-only: …] marker')['mode'], 'compile')
        self.assertEqual(mode.decide('push', 'claude/x', '[ui-all]')['pick'], 'all')

    def test_by_hand_and_on_sundays(self):
        self.assertEqual(mode.decide('schedule', 'main')['pick'], 'all')
        self.assertEqual(mode.decide('workflow_dispatch', 'claude/x', only='BankTests')['only'], 'BankTests')

    def test_the_intel_core_must_be_the_apps(self):
        with tempfile.TemporaryDirectory() as root:
            self.assertFalse(mode.intel_core(root))
            for d in ('tools/rust-core/intel/aaa', 'Packages/NexusCore/Rust'):
                os.makedirs(os.path.join(root, d))
            for commit, has in (('aaa', True), ('bbb', False), ('', False)):
                with open(os.path.join(root, 'Packages/NexusCore/Rust/COMMIT'), 'w') as fh:
                    fh.write(commit + '\n')
                self.assertEqual(mode.intel_core(root), has)


class AskingAgain(unittest.TestCase):
    """tools/ci/ask_again.py: only what GitHub dropped is asked for again, and not for ever."""
    GONE = {'name': 'ui (Mac 1)', 'conclusion': 'cancelled', 'runner_id': 0}
    RED = {'name': 'ui (Mac 2)', 'conclusion': 'failure', 'runner_id': 7}

    def test_what_it_does(self):
        done = {'status': 'completed', 'conclusion': 'failure'}
        for run, jobs, asked, want in (({'status': 'queued', 'conclusion': None}, [], 0, 'wait'),
                                       (done, [self.GONE, self.RED], 0, 'again'),
                                       (done, [self.GONE], ask_again.TRIES, 'stop'),
                                       (done, [self.RED], 0, 'stop'),
                                       (done, [dict(self.GONE, name='NexusCore tests')], 0, 'stop'),
                                       (dict(done, conclusion='success'), [], 0, 'stop'),
                                       (dict(done, conclusion='cancelled'), [self.GONE], 0, 'stop')):
            self.assertEqual(ask_again.decide(run, jobs, asked)[0], want, (run, jobs, asked))

    def test_a_version_to_send(self):
        done, ok = {'status': 'completed', 'conclusion': 'failure'}, {'name': 'app (macos-15-intel, try)', 'conclusion': 'success', 'runner_id': 3}
        gone, hand = dict(self.GONE, name='app (macos-26, make)'), {'name': 'hand', 'conclusion': 'skipped', 'runner_id': 0}
        for run, jobs, asked, want in (({'status': 'in_progress', 'conclusion': None}, [ok, gone], 0, 'wait'),
                                       (done, [ok, gone, hand], 0, 'again'),
                                       (done, [dict(ok, conclusion='failure'), gone], 0, 'stop'),
                                       (done, [ok, dict(gone, conclusion='failure', runner_id=4)], 0, 'stop'),
                                       (done, [ok, gone], ask_again.TRIES, 'stop')):
            self.assertEqual(ask_again.decide_app(run, jobs, asked)[0], want, (run, jobs, asked))

    def test_each_branch_s_newest_check_that_still_moves(self):
        run = lambda i, branch, made, moved: {'id': i, 'head_branch': branch, 'created_at': f'2026-12-24T{made}:00Z', 'updated_at': f'2026-12-24T{moved}:00Z'}  # noqa: E731
        runs = [run(4, 'b', '03:00', '04:00'), run(3, 'a', '02:00', '04:30'), run(2, 'a', '01:00', '04:40'), run(1, 'c', '00:10', '00:50')]
        now = 1798088400  # 2026-12-24 05:00 UTC
        self.assertEqual(sorted(r['id'] for r in ask_again.newest(runs, now)), [3, 4])

    def test_a_check_started_by_hand_is_asked_for_again_too(self):
        run = {'id': 9, 'head_branch': 'a', 'status': 'completed', 'conclusion': 'failure', 'run_attempt': 1,
               'created_at': '2026-12-26T07:37:00Z', 'updated_at': '9999-01-01T00:00:00Z'}
        asked = []

        def github(*args):
            asked.append(args[-1])
            if '/runs?' in args[-1]:
                return {'workflow_runs': [run] if 'ui-check.yml/runs?event=workflow_dispatch' in args[-1] else []}
            return {'jobs': [self.GONE]} if '/jobs' in args[-1] else {}

        with mock.patch.object(ask_again, 'api', github), mock.patch.object(sys, 'argv', ['ask_again.py', '--repo', 'o/r']), \
                contextlib.redirect_stdout(io.StringIO()):
            ask_again.main()
        self.assertEqual(asked[-1], 'repos/o/r/actions/runs/9/rerun-failed-jobs')

    def test_no_job_waits_beside_a_check(self):
        flows = pathlib.Path(__file__).resolve().parents[2] / '.github' / 'workflows'
        self.assertFalse((flows / 'ui-again.yml').exists())
        self.assertNotIn('time.sleep', (flows.parents[1] / 'tools' / 'ci' / 'ask_again.py').read_text())


class TheReport(unittest.TestCase):
    """tools/ci/ui_report.py: a test's last try counts, and a first try that failed is flaky."""
    LOG = '\n'.join([
        "Test Case '-[NexusMobileUITests.ATests testOne]' passed (3.0 seconds).",
        "Test Case '-[NexusMobileUITests.BTests testTwo]' started (Iteration 1 of 2).",
        "/x/B.swift:7: error: -[NexusMobileUITests.BTests testTwo] : XCTAssertTrue failed - no row",
        "Test Case '-[NexusMobileUITests.BTests testTwo]' failed (9.1 seconds).",
        "Test Case '-[NexusMobileUITests.BTests testTwo]' started (Iteration 2 of 2).",
        "Test Case '-[NexusMobileUITests.BTests testTwo]' passed (8.0 seconds).",
        "Test Case '-[NexusMobileUITests.CTests testThree]' failed (1.0 seconds).",
        "Test Case '-[NexusMobileUITests.CTests testThree]' failed (1.0 seconds).",
        "Test Case '-[NexusMobileUITests.CTests testFour]' passed (1.0 seconds).",
        "Test Case '-[NexusMobileUITests.DTests testFive]' skipped (0.1 seconds)."])

    def test_the_last_try_counts(self):
        tries, why = ui_report.results(self.LOG)
        self.assertEqual(ui_report.verdict(tries), (['ATests', 'BTests'], [('BTests', 'testTwo')], [('CTests', 'testThree')]))
        self.assertEqual(why[('BTests', 'testTwo')], ['B.swift:7 XCTAssertTrue failed - no row'])


if __name__ == '__main__':
    unittest.main(verbosity=1)
