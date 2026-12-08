#!/usr/bin/env python3
"""Where a UI run's time goes: the test activities of .xcresult bundles summed by kind (a wait, a tap, a swipe, a screenshot…).

UI checks are 91% of the account's Mac hours (Nov 30 to Dec 7 2026), so this shows what to make faster before guessing.
An activity's time is until the next activity at its level starts (or its parent ends). Runs on the Mac after the tests:

  python3 tools/ui-pick/where_time_goes.py ui.xcresult phone.xcresult   > where-time-goes.txt
  python3 tools/ui-pick/where_time_goes.py --from-json activities/*.json (the JSON xcresulttool printed, for tests)
"""
import collections
import json
import re
import subprocess
import sys

TOP = 25


def kind(title):
    """'Waiting 30.0s for "change-accept" Button to exist' -> 'Waiting Ns for "…" Button to exist'"""
    t = re.sub(r'"[^"]*"', '"…"', title or "")
    t = re.sub(r"\d+(\.\d+)?", "N", t)
    return t[:90]


def walk(acts, end, out):
    """adds each activity's own time (its span minus its children's) to out; returns the activities' whole span"""
    acts = sorted((a for a in acts or [] if isinstance(a.get("startTime"), (int, float))), key=lambda a: a["startTime"])
    whole = 0.0
    for i, a in enumerate(acts):
        stop = acts[i + 1]["startTime"] if i + 1 < len(acts) else (end or a["startTime"])
        span = max(0.0, stop - a["startTime"])
        own = max(0.0, span - walk(a.get("childActivities"), stop, out))
        out[kind(a.get("title"))] += own
        out["(first word) " + ((a.get("title") or "?").split(" ")[0])] += own
        whole += span
    return whole


def add_test(doc, duration, out):
    for run in doc.get("testRuns") or []:
        acts = run.get("activities") or []
        starts = [a["startTime"] for a in acts if isinstance(a.get("startTime"), (int, float))]
        if starts:
            walk(acts, min(starts) + duration, out)


def tests_in(bundle):
    doc = json.loads(subprocess.run(["xcrun", "xcresulttool", "get", "test-results", "tests", "--path", bundle],
                                    capture_output=True, text=True, check=True).stdout)
    found = []

    def go(nodes):
        for n in nodes or []:
            if n.get("nodeType") == "Test Case" and n.get("nodeIdentifier"):
                found.append((n["nodeIdentifier"], float(n.get("durationInSeconds") or 0)))
            go(n.get("children"))
    go(doc.get("testNodes"))
    return found


def report(out, total, tests):
    lines = [f"{tests} tests, {total / 60:.0f} min in tests; activity time by kind (own time, children excluded):"]
    words = sorted(((v, k) for k, v in out.items() if k.startswith("(first word)")), reverse=True)
    rest = sorted(((v, k) for k, v in out.items() if not k.startswith("(first word)")), reverse=True)
    for v, k in words[:12]:
        lines.append(f"  {v / 60:7.1f} min  {k}")
    lines.append("by activity:")
    for v, k in rest[:TOP]:
        lines.append(f"  {v / 60:7.1f} min  {k}")
    return "\n".join(lines)


def main(argv):
    out = collections.defaultdict(float)
    total, count = 0.0, 0
    if argv[:1] == ["--from-json"]:
        for f in argv[1:]:
            doc = json.load(open(f))
            d = float(doc.get("duration") or 0)
            add_test(doc, d, out)
            total, count = total + d, count + 1
    else:
        for bundle in argv:
            try:
                tests = tests_in(bundle)
            except (subprocess.CalledProcessError, FileNotFoundError, ValueError) as e:
                print(f"{bundle}: no test results ({e})")
                continue
            for test_id, d in tests:
                r = subprocess.run(["xcrun", "xcresulttool", "get", "test-results", "activities", "--path", bundle,
                                    "--test-id", test_id], capture_output=True, text=True)
                if r.returncode == 0:
                    add_test(json.loads(r.stdout), d, out)
                total, count = total + d, count + 1
    print(report(out, total, count))


if __name__ == "__main__":
    main(sys.argv[1:])
