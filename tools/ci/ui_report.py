#!/usr/bin/env python3
"""What a UI check's Mac found (ui-check.yml, after tools/ci/ui_run.sh ran the iPad's and the iPhone's tests):

    python3 tools/ci/ui_report.py shots              the screenshots as small JPEGs named as the tests name them, in shots/
    python3 tools/ci/ui_report.py summary <sha>      passed.txt, flaky.txt and the summary; exits 1 when a test failed twice

shots: `<name>.jpg` a screenshot (the iPhone's have "phone" in their name), `failure-…` what the screen showed when a test failed
(UITests/Support/FailureShots.swift). The failure ones are also printed in the log as base64 (SHOT-BEGIN <name> … SHOT-END).
summary: a class passed when each of its tests' last try passed or was skipped. passed.txt ("pad:Class <sha>") is what the next
run's plan leaves out (tools/ui-pick/plan.py); flaky.txt names the tests that needed their second try."""
import base64
import json
import os
import re
import subprocess
import sys

DEVICES = ('pad', 'phone')
CASE = re.compile(r"Test Case '-\[\w+\.(\w+) (\w+)\]'.*?\b(passed|failed|skipped)\b.*?\(([\d.]+) seconds\)")
ERROR = re.compile(r"(\w+\.swift:\d+): error: -\[\w+\.(\w+) (\w+)\] : (.*)")


def results(log):
    """{(class, test): [each try's outcome]} and {(class, test): [why it failed]}"""
    tries, why = {}, {}
    for line in log.splitlines():
        m = CASE.search(line)
        if m:
            tries.setdefault((m.group(1), m.group(2)), []).append(m.group(3))
        m = ERROR.search(line)
        if m:
            why.setdefault((m.group(2), m.group(3)), []).append(f'{m.group(1)} {m.group(4)[:240]}')
    return tries, why


def verdict(tries):
    """(classes that passed, flaky tests, failed tests). A class whose tests were all skipped (the other device's) didn't pass."""
    failed = sorted(t for t, r in tries.items() if r[-1] == 'failed')
    flaky = sorted(t for t, r in tries.items() if r[-1] == 'passed' and 'failed' in r)
    bad = {c for c, _ in failed}
    ran = {c for (c, _), r in tries.items() if r[-1] == 'passed'}
    return sorted(ran - bad), flaky, failed


def read(path):
    try:
        with open(path, errors='ignore') as fh:
            return fh.read()
    except OSError:
        return ''


def summary(sha):
    passed, flaky_lines, ok = [], [], True
    for dev in DEVICES:
        tries, why = results(read(f'{dev}.log'))
        status = read(f'{dev}-status.txt').strip() or '1'
        good, flaky, failed = verdict(tries)
        # a run cut short (a crash, the step's time) leaves classes with tests that never ran: only a finished run's classes count
        finished = status == '0' or re.search(r"Test Suite 'Selected tests' (passed|failed)", read(f'{dev}.log'))
        passed += [f'{dev}:{c} {sha}' for c in good] if finished else []
        flaky_lines += [f'{dev}:{c}/{t}' for c, t in flaky]
        print(f'==== {"iPad" if dev == "pad" else "iPhone"}: {len(tries)} tests, {len(failed)} failed, {len(flaky)} flaky (exit {status})')
        for word, group in (('FAILED', failed), ('flaky, passed on its second try', flaky)):
            for t in group:
                print(f'{word}: {t[0]}/{t[1]}')
                for w in why.get(t, [])[:6]:
                    print(f'    {w}')
        if failed or status != '0':
            ok = False
            if not failed:
                print(f'no test failed, but the run ended with {status}: the log\'s end\n' + '\n'.join(x[:300] for x in read(f'{dev}.log').splitlines()[-40:]))
    for name, lines in (('passed.txt', passed), ('flaky.txt', flaky_lines)):
        with open(name, 'w') as fh:
            fh.write(''.join(x + '\n' for x in sorted(set(lines))))
    return 0 if ok else 1


def shots():
    os.makedirs('shots', exist_ok=True)
    seen, wanted = {}, []
    for dev in DEVICES:
        if not os.path.isdir(f'{dev}.xcresult'):
            continue
        out = f'raw-{dev}'
        subprocess.run(['xcrun', 'xcresulttool', 'export', 'attachments', '--path', f'{dev}.xcresult', '--output-path', out], capture_output=True)
        try:
            manifest = json.load(open(f'{out}/manifest.json'))
        except (OSError, ValueError):
            continue
        for test in manifest:
            for a in test.get('attachments', []):
                src = os.path.join(out, a.get('exportedFileName', ''))
                if not src.endswith(('.png', '.jpg', '.jpeg', '.heic')) or not os.path.exists(src):
                    continue
                # "pad-bank_0_<uuid>.png" is the test's own "pad-bank"
                name = re.sub(r'(_\d+_[0-9A-F-]{36})?\.\w+$', '', a.get('suggestedHumanReadableName', '')) or 'shot'
                name = re.sub(r'[^\w. ()-]', '-', name)
                seen[name] = seen.get(name, 0) + 1
                wanted.append((src, name if seen[name] == 1 else f'{name}~{seen[name]}'))
    running = []
    for src, name in wanted:
        running.append(subprocess.Popen(['sips', '-Z', '1600', '-s', 'format', 'jpeg', '-s', 'formatOptions', '70', src, '--out', f'shots/{name}.jpg'],
                                        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL))
        if len(running) == 3:
            running.pop(0).wait()
    for p in running:
        p.wait()
    print(f'{len(wanted)} screenshots in shots/')
    for _, name in wanted:
        path = f'shots/{name}.jpg'
        if name.startswith('failure-') and os.path.exists(path):
            data = open(path, 'rb').read()
            print(f'SHOT-BEGIN {name}.jpg {len(data)}')
            text = base64.b64encode(data).decode()
            print('\n'.join(text[i:i + 3000] for i in range(0, len(text), 3000)))
            print('SHOT-END')


if __name__ == '__main__':
    if sys.argv[1] == 'shots':
        shots()
    else:
        sys.exit(summary(sys.argv[2]))
