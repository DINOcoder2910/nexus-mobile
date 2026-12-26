#!/usr/bin/env python3
"""Asks GitHub again for the Macs a UI check was refused (.github/workflows/ui-macs.yml, on Linux):

    GH_TOKEN=... python3 tools/ci/ask_again.py --repo owner/name [--dry]

GitHub is short of arm64 Macs: it drops a job that found none after 15 to 70 minutes ("not acquired by Runner"), and the check then
stood failed until somebody re-ran it (Dec 21 to 23 2026: trains lost most of a day). This looks once at every branch's newest check,
a push's or one started by hand (Run workflow), and where one that runs UI tests ended with a dropped job in the last 3 hours it re-runs what didn't pass, up to 12 times. A check that passed, was cancelled (a
newer push, or by hand) or failed only for real is left alone. A Mac whose tests really failed isn't used again for them: ui-check.yml's
first ui step sees that this asked, not a person, and ends the job at once. --dry: says what it would do and asks nothing."""
import argparse
import json
import subprocess
import time

TRIES, HOURS = 12, 3
# (Sunday's run of every test isn't asked for again: nobody waits for it)
EVENTS = ('push', 'workflow_dispatch')


def dropped(jobs):
    """The jobs GitHub gave no Mac: cancelled before any runner took them, in a run nobody cancelled."""
    return [j['name'] for j in jobs if j['conclusion'] == 'cancelled' and not j.get('runner_id')]


def decide(run, jobs, asked, tries=TRIES):
    """('wait' | 'again' | 'stop', why) for the check as it stands."""
    if run['status'] != 'completed':
        return 'wait', 'still going'
    if run['conclusion'] != 'failure':
        return 'stop', f'the check ended: {run["conclusion"]}'
    if not any(j['name'].startswith('ui (') for j in jobs):
        return 'stop', 'it runs no UI tests: not worth a Mac by itself'
    gone = dropped(jobs)
    if not gone:
        return 'stop', 'it failed for real, every job had its Mac'
    if asked >= tries:
        return 'stop', f'asked {asked} times, and GitHub still has no Mac for: {", ".join(gone)}'
    return 'again', f'no Mac for: {", ".join(gone)}'


def api(*args):
    """GitHub's answer, None when it gave none (a hiccup: the next look tries again)."""
    r = subprocess.run(['gh', 'api', *args], capture_output=True, text=True)
    if r.returncode:
        print('GitHub:', r.stderr.strip()[:200], flush=True)
        return None
    return json.loads(r.stdout) if r.stdout.strip() else {}


def newest(runs, now=None):
    """Each branch's newest check, if it moved in the last HOURS: an older push's isn't worth a Mac, nor one left lying."""
    since = time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime((now or time.time()) - HOURS * 3600))
    out = {}
    for r in sorted(runs, key=lambda r: r['created_at']):
        out[r['head_branch']] = r
    return [r for r in out.values() if r['updated_at'] >= since]


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--repo', required=True)
    ap.add_argument('--dry', action='store_true')
    a = ap.parse_args()
    base = f'repos/{a.repo}/actions'
    runs = []
    for event in EVENTS:
        runs += (api(f'{base}/workflows/ui-check.yml/runs?event={event}&per_page=100') or {}).get('workflow_runs') or []
    for run in newest(runs):
        if run['status'] != 'completed' or run['conclusion'] != 'failure':
            continue
        jobs = (api(f'{base}/runs/{run["id"]}/jobs?per_page=50') or {}).get('jobs')
        if jobs is None:
            continue  # (no answer: the next look has it)
        what, why = decide(run, jobs, run['run_attempt'] - 1)
        print(run['head_branch'], what, '-', why, flush=True)
        if what == 'again' and not a.dry:
            api('-X', 'POST', f'{base}/runs/{run["id"]}/rerun-failed-jobs')


if __name__ == '__main__':
    main()
