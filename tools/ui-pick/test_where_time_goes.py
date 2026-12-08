"""python3 -m unittest tools/ui-pick/test_where_time_goes.py"""
import collections
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(__file__))
from where_time_goes import add_test, kind  # noqa: E402


class WhereTimeGoes(unittest.TestCase):
    def test_own_time_by_kind_children_excluded(self):
        doc = {"testRuns": [{"activities": [
            {"title": "Start Test at 2026-12-07", "startTime": 100.0},
            {"title": 'Tap "today" Button', "startTime": 101.0, "childActivities": [
                {"title": "Wait for app to idle", "startTime": 101.0},
                {"title": 'Find the "today" Button', "startTime": 104.0}]},
            {"title": 'Waiting 30.0s for "x" Button to exist', "startTime": 106.0}]}]}
        out = collections.defaultdict(float)
        add_test(doc, 20, out)
        self.assertEqual(out['Waiting Ns for "…" Button to exist'], 14)
        self.assertEqual(out["Wait for app to idle"], 3)
        self.assertEqual(out['Find the "…" Button'], 2)
        self.assertEqual(out['Tap "…" Button'], 0)
        self.assertEqual(out["(first word) Start"], 1)

    def test_kind_hides_names_and_numbers(self):
        self.assertEqual(kind('Swipe up "list" 3 times'), 'Swipe up "…" N times')


if __name__ == "__main__":
    unittest.main()
