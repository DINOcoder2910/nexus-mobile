#!/usr/bin/env python3
"""Asks GitHub again for the Macs a UI check was refused (.github/workflows/ui-again.yml, on Linux, beside each check):

    GH_TOKEN=... python3 tools/ci/ask_again.py --repo owner/name --sha <commit>

GitHub is short of arm64 Macs: it drops a job that found none after 15 to 70 minutes ("not acquired by Runner"), and the check then
stood failed until somebody re-ran it (Dec 21 to 23 2026: trains lost most of a day). This looks every 3 minutes, and when the check
has ended with a dropped job it re-runs what didn't pass, up to 12 times. It stops when the check passed, was cancelled (a newer push,
or by hand), or failed only for real. A Mac whose tests really failed isn't used again for them: ui-check.yml's first ui step sees
that this asked, not a person, and ends the job at once."""
import argparse
import json
import subprocess
import time

EVERY, TRIES = 180, 12


def dropped(jobs):
    """The jobs GitHub gave no Mac: cancelled before any runner took them, in a run nobody cancelled."""
    return [j['name'] for j in jobs if j['conclusion'] == 'cancelled' and not j.get('runner_id')]


def decide(run, jobs, asked, tries=TRIES):
    """('wait' | 'again' | 'stop', why) for the check as it stands."""
    if run['status'] != 'completed':
        return 'wait', 'still going'
    if run['conclusion'] != 'failure':
        return 'stop', f'the check ended: {run["conclusion"]}'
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


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--repo', required=True)
    ap.add_argument('--sha', required=True)
    a = ap.parse_args()
    base, asked, none = f'repos/{a.repo}/actions', 0, 0
    while True:
        got = api(f'{base}/workflows/ui-check.yml/runs?head_sha={a.sha}&event=push&per_page=1')
        run = (got or {}).get('workflow_runs') or []
        if not run:
            none += 1
            if none > 5:
                print('no UI check for this commit')
                return
        else:
            run = run[0]
            jobs = (api(f'{base}/runs/{run["id"]}/jobs?per_page=50') or {}).get('jobs') if run['status'] == 'completed' else []
            if jobs is not None:
                what, why = decide(run, jobs, asked)
                if what != 'wait':
                    print(time.strftime('%H:%M'), what, '-', why, flush=True)
                if what == 'stop':
                    return
                if what == 'again' and api('-X', 'POST', f'{base}/runs/{run["id"]}/rerun-failed-jobs') is not None:
                    asked += 1
        time.sleep(EVERY)


if __name__ == '__main__':
    main()
