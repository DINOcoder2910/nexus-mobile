"""python3 -m unittest tools/laptop-mac/test_make_room.py"""
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(__file__))
from make_room import plan  # noqa: E402

MAC = ["macos-15"]
LINUX = ["ubuntu-latest"]


def run(i, event="push", *jobs):
    return {"id": i, "event": event, "jobs": [{"labels": l, "status": s, "started_at": t} for l, s, t in jobs]}


class Plan(unittest.TestCase):
    def test_runs_only_waiting_for_a_mac_go_first_and_the_newest_holder_is_picked(self):
        runs = [
            run(1, "push", (LINUX, "completed", "10:00"), (MAC, "in_progress", "10:01")),
            run(2, "push", (LINUX, "completed", "10:20"), (MAC, "in_progress", "10:21"), (MAC, "queued", None)),
            run(3, "push", (LINUX, "completed", "10:30"), (MAC, "queued", None)),
        ]
        waiting, holder = plan(runs)
        self.assertEqual([r["id"] for r in waiting], [3])
        self.assertEqual(holder["id"], 2)

    def test_a_scheduled_full_run_is_cancelled_last(self):
        runs = [run(1, "schedule", (MAC, "in_progress", "11:00")), run(2, "push", (MAC, "in_progress", "09:00"))]
        self.assertEqual(plan(runs)[1]["id"], 2)

    def test_a_pull_requests_run_is_kept_while_another_run_holds_a_mac(self):
        runs = [dict(run(1, "push", (MAC, "in_progress", "11:00")), branch="train"),
                dict(run(2, "push", (MAC, "in_progress", "09:00")), branch="feature")]
        self.assertEqual(plan(runs, frozenset({"train"}))[1]["id"], 2)
        self.assertEqual(plan(runs[:1], frozenset({"train"}))[1]["id"], 1)

    def test_runs_still_planning_or_without_a_mac_are_left_alone(self):
        runs = [run(1, "push", (LINUX, "in_progress", "10:00")), run(2, "push")]
        self.assertEqual(plan(runs), ([], None))


if __name__ == "__main__":
    unittest.main()
