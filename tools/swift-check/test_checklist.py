#!/usr/bin/env python3
"""python3 tools/swift-check/test_checklist.py: a short checklist passes, a long one fails (on GitHub it is only said), and what is long
below it doesn't count."""
import os
import subprocess
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))


def run(text, github=False):
    env = {k: v for k, v in os.environ.items() if k != 'GITHUB_ACTIONS'}
    if github:
        env['GITHUB_ACTIONS'] = 'true'
    with tempfile.TemporaryDirectory() as d:
        path = os.path.join(d, 'lessons.md')
        with open(path, 'w', encoding='utf8') as f:
            f.write(text)
        r = subprocess.run([sys.executable, os.path.join(HERE, 'checklist.py'), path], env=env, capture_output=True, text=True)
    return r.returncode, r.stdout


def lessons(rules, stories=''):
    return '# Lessons\n\n## Before you push\n\n### Every push\n\n' + rules + '\n## Compiling\n\n' + stories


class Checklist(unittest.TestCase):
    def test_short_passes_whatever_is_below(self):
        self.assertEqual(run(lessons('- a rule\n', 'x' * 50000)), (0, ''))

    def test_long_fails(self):
        code, said = run(lessons('- a rule\n' * 2000))
        self.assertEqual(code, 1)
        self.assertIn('over 14', said)
        self.assertIn('Runs since Dec 28', said)  # where the stories go

    def test_long_is_only_said_on_github(self):
        code, said = run(lessons('- a rule\n' * 2000), github=True)
        self.assertEqual(code, 0)
        self.assertIn('over 14', said)

    def test_a_missing_section_fails(self):
        self.assertEqual(run('# Lessons\n\n## Compiling\n')[0], 1)


if __name__ == '__main__':
    unittest.main()
