#!/usr/bin/env python3
"""What one ui-check run tests, and on how many Macs (since Dec 4 2026; ui-check.yml's "plan" job, on Linux).

    python3 tools/ui-pick/plan.py --pad <file> --phone <file> [--passed <file>] [--light] [--max-shards N] [--out plan.json]
    python3 tools/ui-pick/plan.py --durations-from ui.log [phone.log ...]   (refresh durations.json from a run's logs)

--pad / --phone: pick.py's pad.txt and phone.txt (classes, or ALL). The plan then:
- turns ALL into the classes themselves (the iPad's without the …PhoneTests, which only skip themselves there);
- with --passed (lines "pad:Class <sha>" or "phone:Class <sha>", what earlier runs passed, on any branch): leaves out a class
  that passed at a commit this one builds on when nothing it covers changed since (pick.py against that commit). A push that
  fixes one test then reruns that test's class, not the branch's whole pick;
- with --light: leaves out each test named …Dark that has a …Light twin (the same steps in the other look), for a branch push;
- splits what is left over up to --max-shards Macs by the seconds in durations.json (about an hour each), so a big run
  doesn't hit the job's time limit and finishes sooner.
Writes {"shards": [{"n", "pad", "phone", "skip", "core"}...], "skipped": [...], "light": [...]} and prints why."""
import argparse
import json
import math
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import pick  # noqa: E402

TEST = re.compile(r'^\s*func\s+(test[A-Za-z0-9_]*)\s*\(', re.M)
DEFAULT_SECONDS = 150
SHARD_SECONDS = 3600


def read_list(path):
    if not path or not os.path.exists(path):
        return []
    return [x.strip() for x in open(path) if x.strip()]


def class_tests(areas):
    """{class: [test methods]} from UITests/*.swift (a file's methods go to its classes; most files hold one)."""
    out = {}
    for f, t in areas.tests.items():
        text = pick.read(os.path.join(pick.ROOT, f))
        # each class's methods: the text from its declaration to the next class's
        spots = [(m.start(), m.group(1)) for m in pick.CLASS.finditer(text)]
        for i, (at, c) in enumerate(spots):
            end = spots[i + 1][0] if i + 1 < len(spots) else len(text)
            out[c] = TEST.findall(text[at:end])
    return out


def is_ancestor(sha):
    try:
        subprocess.run(['git', 'merge-base', '--is-ancestor', sha, 'HEAD'], cwd=pick.ROOT, check=True, capture_output=True)
        return True
    except (subprocess.CalledProcessError, FileNotFoundError):
        return False


def picked_since(areas, sha):
    """The classes a change from sha to HEAD needs (None: every class)."""
    files, mb = pick.changed_files(sha)
    covers_only = pick.covers_only_changes(files, mb)
    hook_args = {f: pick.changed_hook_args(f, mb) for f in files if f in areas.hooks}
    classes, _ = areas.pick(files, covers_only, hook_args)
    return classes


def durations():
    try:
        return json.load(open(os.path.join(HERE, 'durations.json')))['tests']
    except (OSError, ValueError, KeyError):
        return {}


def refresh_durations(logs):
    done = re.compile(r"Test Case '-\[NexusMobileUITests\.(\w+) (\w+)\]' (?:passed|failed) \(([\d.]+) seconds\)")
    path = os.path.join(HERE, 'durations.json')
    data = json.load(open(path))
    for log in logs:
        for m in done.finditer(open(log, errors='ignore').read()):
            data['tests'][f'{m.group(1)}/{m.group(2)}'] = int(float(m.group(3)))
    data['tests'] = dict(sorted(data['tests'].items()))
    with open(path, 'w') as fh:
        json.dump(data, fh, indent=0)
        fh.write('\n')
    print(f'{len(data["tests"])} tests in durations.json')


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--pad')
    ap.add_argument('--phone')
    ap.add_argument('--passed', help='what earlier runs of this branch passed ("pad:Class sha" a line)')
    ap.add_argument('--light', action='store_true', help='leave out each …Dark test that has a …Light twin')
    ap.add_argument('--max-shards', type=int, default=2)
    ap.add_argument('--out')
    ap.add_argument('--durations-from', nargs='+')
    a = ap.parse_args()
    if a.durations_from:
        return refresh_durations(a.durations_from)

    areas = pick.Areas()
    tests = class_tests(areas)
    every = sorted(tests)
    want = {}
    for dev, path in (('pad', a.pad), ('phone', a.phone)):
        lst = read_list(path)
        if lst == ['ALL']:
            lst = [c for c in every if c.endswith('PhoneTests') == (dev == 'phone') and tests[c]]
        want[dev] = [c for c in lst if c in tests]
    why = []

    # what already passed at a commit this one builds on (this branch's earlier runs, or, since Dec 7 2026, any branch's: a merge
    # train's branches were each tested before it merged them) and hasn't been touched since
    skipped = []
    passed = {}
    for line in read_list(a.passed):
        parts = line.split()
        if len(parts) == 2:
            passed.setdefault(parts[0], [])
            if parts[1] not in passed[parts[0]]:
                passed[parts[0]].append(parts[1])  # the newest first (the plan job lists the newest runs first)
    since = {}

    def since_of(sha):
        if sha not in since:
            try:
                since[sha] = picked_since(areas, sha) if is_ancestor(sha) else None
            except subprocess.CalledProcessError:
                since[sha] = None
        return since[sha]
    for dev in ('pad', 'phone'):
        keep = []
        for c in want[dev]:
            # (another branch's commit that this one doesn't build on can't vouch for it: only ancestors count)
            if any(since_of(sha) is not None and c not in since_of(sha) for sha in passed.get(f'{dev}:{c}', [])[:12]):
                skipped.append(f'{dev}:{c}')
                continue
            keep.append(c)
        want[dev] = keep
    if skipped:
        why.append(f'already passed at a commit this one builds on, nothing they test changed since: {", ".join(skipped)}')

    # the Dark twins
    skip, light = [], []
    if a.light:
        for dev in ('pad', 'phone'):
            for c in want[dev]:
                names = set(tests[c])
                for t in tests[c]:
                    if t.endswith('Dark') and t[:-4] + 'Light' in names:
                        skip.append(f'{c}/{t}')
        if skip:
            why.append(f'Light only on a branch push ([ui-dark] runs the Dark twins too): leaves out {len(skip)} Dark tests')
    skipset = set(skip)

    # over the Macs, by how long each class takes
    secs = durations()

    def cost(c):
        # (0 = never measured, as the iPhone tests were until Dec 7 2026: counted as unknown, not as free)
        return sum(secs.get(f'{c}/{t}') or DEFAULT_SECONDS for t in tests[c] if f'{c}/{t}' not in skipset) or DEFAULT_SECONDS

    jobs = sorted(((cost(c), dev, c) for dev in ('pad', 'phone') for c in want[dev]), reverse=True)
    total = sum(j[0] for j in jobs)
    n = max(1, min(a.max_shards, math.ceil(total / SHARD_SECONDS))) if jobs else 1
    shards = [{'n': i + 1, 'pad': [], 'phone': [], 'secs': 0} for i in range(n)]
    for s, dev, c in jobs:
        sh = min(shards, key=lambda x: x['secs'])
        sh[dev].append(c)
        sh['secs'] += s
    for sh in shards:
        sh['pad'] = ' '.join(sorted(sh['pad'])) or 'NONE'
        sh['phone'] = ' '.join(sorted(sh['phone'])) or 'NONE'
        sh['skip'] = ' '.join(f'-skip-testing:NexusMobileUITests/{x}' for x in skip
                              if x.split('/')[0] in (sh['pad'] + ' ' + sh['phone']).split())
        sh['minutes'] = round(sh.pop('secs') / 60)
    why.append(f'about {round(total / 60)} min of tests on {n} Mac{"s" if n > 1 else ""}')
    for sh in shards:
        why.append(f'  Mac {sh["n"]} (~{sh["minutes"]} min): iPad {sh["pad"]}; iPhone {sh["phone"]}')
    plan = {'shards': shards, 'skipped': skipped, 'light': skip}
    print('\n'.join(why))
    if a.out:
        with open(a.out, 'w') as fh:
            json.dump(plan, fh)


if __name__ == '__main__':
    sys.exit(main())
