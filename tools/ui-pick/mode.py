#!/usr/bin/env python3
"""What a push gets checked for (ui-check.yml's plan job): only that the app builds, or the UI tests too.

    python3 tools/ui-pick/mode.py --event push --branch claude/x --message "..." [--only ATests+BTests]

An ordinary branch only has to compile: one Mac for minutes, no simulator. The UI tests run once, on the merge train (a branch with
"train" in its name), which holds the same code: Dec 10 to 21 2026, 60% of 656 Mac hours went to branches whose tests the train ran
again, and a train waited over two hours for a Mac behind them. What asks for UI tests on any branch, in the message of the push's
last commit: [ui] the tests its change needs, [ui-dark] those with their Dark twins, [ui-only: ATests+BTests] these classes,
[ui-all] every test. Run workflow runs every test (or its "only"), Sunday's schedule every test.
Prints key=value lines for GITHUB_OUTPUT: mode (compile | ui), pick (changed | all | only), only, light, fresh, weekly, and mac: the
GitHub Mac that the tests ask for. That is an Intel one, since GitHub is short of arm64 Macs (Dec 23 2026); [arm] in the message
asks for an arm64 one, and so does a branch whose Rust core has no Intel build from the same nexus commit (tools/rust-core/copy.sh)."""
import argparse
import os
import re

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
INTEL, ARM = 'macos-26-intel', 'macos-latest'

ONLY = re.compile(r'\[ui-only:\s*([A-Za-z0-9_+]*Tests)\]')


def decide(event, branch, message='', only=''):
    name = only or (ONLY.search(message).group(1) if event == 'push' and ONLY.search(message) else '')
    if name:
        # fresh: run it even when it already passed; weekly: a tour asked for by name is run
        return dict(mode='ui', pick='only', only=name, light='no', fresh='yes', weekly='yes')
    if event != 'push' or '[ui-all]' in message:
        return dict(mode='ui', pick='all', only='', light='no', fresh='yes', weekly='yes')
    dark = '[ui-dark]' in message
    if dark or '[ui]' in message or 'train' in branch.rsplit('/', 1)[-1]:
        return dict(mode='ui', pick='changed', only='', light='no' if dark else 'yes', fresh='yes' if dark else 'no', weekly='no')
    return dict(mode='compile', pick='none', only='', light='yes', fresh='no', weekly='no')


def intel_core(root=ROOT):
    """Whether the app's Rust core has an Intel build: a folder named as the nexus commit it is from."""
    try:
        with open(os.path.join(root, 'Packages/NexusCore/Rust/COMMIT')) as fh:
            commit = fh.read().strip()
    except OSError:
        return False
    return bool(commit) and os.path.isdir(os.path.join(root, 'tools/rust-core/intel', commit))


def mac(message='', intel=True):
    return INTEL if intel and '[arm]' not in message else ARM


if __name__ == '__main__':
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--event', required=True)
    ap.add_argument('--branch', required=True)
    ap.add_argument('--message', default='')
    ap.add_argument('--only', default='')
    a = ap.parse_args()
    for k, v in decide(a.event, a.branch, a.message, a.only).items():
        print(f'{k}={v}')
    print(f'mac={mac(a.message, intel_core())}')
