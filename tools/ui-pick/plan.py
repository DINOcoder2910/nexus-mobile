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
- with --no-weekly: leaves out the classes of a test file marked `// weekly` (a walk that only takes pictures or measures, and
  checks nothing a push could break); Sunday's run, Run workflow and [ui-only: …] run them;
- splits what is left over up to --max-shards Macs by the seconds in durations.json (about an hour each), so a big run
  doesn't hit the job's time limit and finishes sooner. A Mac gets the iPad's tests or the iPhone's, and only one Mac both,
  because starting the second simulator took 3 minutes (19 at worst).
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
DEFAULT_SECONDS = 68  # the average of 296 unmeasured tests, Dec 30 2026 (150 split the Macs unevenly)
SHARD_SECONDS = 3600
WEEKLY = re.compile(r'^//\s*weekly\b', re.M)


def read_list(path):
    if not path or not os.path.exists(path):
        return []
    # each once: [ui-only: ATests+APhoneTests] names the iPhone's class twice, and the second took a Mac of its own (PR 230)
    return list(dict.fromkeys(x.strip() for x in open(path) if x.strip()))


PARENT = re.compile(r'^\s*(?:final\s+)?class\s+([A-Za-z0-9_]+)\s*:\s*([A-Za-z0-9_]+)', re.M)
EMPTY = re.compile(r'^\s*override\s+func\s+(test[A-Za-z0-9_]*)\s*\([^)]*\)[^{\n]*\{\s*\}', re.M)


def class_tests(areas, inherited=True):
    """{class: [test methods]} from UITests/*.swift: a class's own, and those of the class it extends (an iPhone twin such as
    `DropPhoneTests: DropTests` often has none of its own), without the ones it overrides with nothing."""
    out, parent, empty = {}, {}, {}
    for f, t in areas.tests.items():
        text = pick.read(os.path.join(pick.ROOT, f))
        # each class's methods: the text from its declaration to the next class's
        spots = [(m.start(), m.group(1)) for m in re.finditer(r'^\s*(?:final\s+)?class\s+([A-Za-z0-9_]+)\s*[:{]', text, re.M)]
        parent.update(PARENT.findall(text))
        for i, (at, c) in enumerate(spots):
            end = spots[i + 1][0] if i + 1 < len(spots) else len(text)
            out[c] = TEST.findall(text[at:end])
            empty[c] = set(EMPTY.findall(text[at:end]))
    if inherited:
        own = dict(out)
        for c in out:
            names, up, gone = list(own[c]), parent.get(c), set(empty[c])
            while up in own:
                names += [t for t in own[up] if t not in names and t not in gone]
                gone |= empty[up]
                up = parent.get(up)
            out[c] = names
    real = {c for t in areas.tests.values() for c in t['classes']}
    return {c: t for c, t in out.items() if c in real}


def weekly_classes(areas):
    """The classes in test files with a `// weekly` line."""
    return {c for f, t in areas.tests.items() if WEEKLY.search(pick.read(os.path.join(pick.ROOT, f))) for c in t['classes']}


def split(jobs, n):
    """jobs [(seconds, device, class)] over n Macs, the longest first onto the Mac with the least. Each device gets its own Macs, as
    many as its share, with one mixed Mac when the shares don't come out even: whichever way ends soonest, a second simulator
    counted as 3 minutes."""
    def fill(groups):
        out = []
        for js, k in groups:
            macs = [{'pad': [], 'phone': [], 'secs': 0} for _ in range(k)]
            for s, dev, c in sorted(js, reverse=True):
                m = min(macs, key=lambda x: x['secs'])
                m[dev].append(c)
                m['secs'] += s
            out += macs
        return out

    def ends(macs):
        return max(m['secs'] + (180 if m['pad'] and m['phone'] else 0) for m in macs)
    pad, phone = [j for j in jobs if j[1] == 'pad'], [j for j in jobs if j[1] == 'phone']
    ways = [fill([(jobs, n)])]
    if pad and phone:
        ways += [fill([(pad, k), (phone, n - k)]) for k in range(1, n)]
        # one Mac shared: each device fills its own Macs up to an even share, and the shared one takes what is left of both
        share = sum(j[0] for j in jobs) / n
        for k in range(n):
            macs = [{'pad': [], 'phone': [], 'secs': 0} for _ in range(n)]
            for s, dev, c in sorted(jobs, reverse=True):
                own = [m for m in (macs[:k] if dev == 'pad' else macs[k + 1:]) if m['secs'] + s <= share * 1.01]
                m = min(own, key=lambda x: x['secs']) if own else macs[k]
                m[dev].append(c)
                m['secs'] += s
            ways.append(macs)
    return [m for m in min(ways, key=ends) if m['pad'] or m['phone']]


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
    ap.add_argument('--named', help="pick.py's named.txt: with ALL, the iPhone twins with no test of their own that run")
    ap.add_argument('--twins', action='store_true', help='with ALL, every iPhone twin')
    ap.add_argument('--no-weekly', action='store_true', help='leave out the test files marked // weekly')
    ap.add_argument('--max-shards', type=int, default=2)
    ap.add_argument('--out')
    ap.add_argument('--durations-from', nargs='+')
    a = ap.parse_args()
    if a.durations_from:
        return refresh_durations(a.durations_from)

    areas = pick.Areas()
    tests = class_tests(areas)
    own = class_tests(areas, inherited=False)
    every = sorted(tests)
    named = set(read_list(a.named))
    want = {}
    for dev, path in (('pad', a.pad), ('phone', a.phone)):
        lst = read_list(path)
        if lst == ['ALL']:
            # an iPhone twin with no test of its own repeats the iPad's on the smaller screen: Sunday's run and Run workflow take them
            # all, a push that touches shared code only those its other files name
            lst = [c for c in every if c.endswith('PhoneTests') == (dev == 'phone') and tests[c] and (a.twins or own[c] or c in named)]
        # (each once: [ui-only: MailTests+MailPhoneTests] names the iPhone's twice, and two Macs ran the same twelve classes, Dec 24 2026)
        want[dev] = [c for c in dict.fromkeys(lst) if c in tests]
    why = []

    if a.no_weekly:
        weekly = weekly_classes(areas)
        out = [f'{dev}:{c}' for dev in want for c in want[dev] if c in weekly]
        want = {dev: [c for c in lst if c not in weekly] for dev, lst in want.items()}
        if out:
            why.append(f'marked // weekly, run on Sundays: {", ".join(out)}')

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
            why.append(f'Light only on a push ([ui-dark] runs the Dark twins too): leaves out {len(skip)} Dark tests')
    skipset = set(skip)

    # over the Macs, by how long each class takes
    secs = durations()

    def cost(c):
        # (0 = never measured, as the iPhone tests were until Dec 7 2026: counted as unknown, not as free)
        return sum(secs.get(f'{c}/{t}') or DEFAULT_SECONDS for t in tests[c] if f'{c}/{t}' not in skipset) or DEFAULT_SECONDS

    jobs = sorted(((cost(c), dev, c) for dev in ('pad', 'phone') for c in want[dev]), reverse=True)
    total = sum(j[0] for j in jobs)
    n = max(1, min(a.max_shards, math.ceil(total / SHARD_SECONDS))) if jobs else 1
    shards = split(jobs, n) if jobs else [{'pad': [], 'phone': [], 'secs': 0}]
    n = len(shards)
    for i, sh in enumerate(shards):
        sh['n'] = i + 1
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
