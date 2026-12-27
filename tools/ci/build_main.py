#!/usr/bin/env python3
"""Starts main's app build when a merge didn't (ui-macs.yml, every 15 minutes).

A `[skip ci]` in any commit of a pull request is copied into the squash merge's message, and GitHub then starts nothing for that merge:
no build, no new app for the iPad and iPhone, and no failure to see. Trains 278, 282 and 284 (Dec 27 2026) and PR #75 (Dec 1) landed
like that. This looks at what main changed since its last build and starts one (build.yml) when the app is different. A build that
failed at main's tip is left alone: that one is seen. --dry: says what it would do and starts nothing."""
import argparse
import json
import subprocess
from datetime import datetime, timezone

WAIT = 5  # minutes a merge gets to start its own build


def api(*args):
    r = subprocess.run(['gh', 'api', *args], capture_output=True, text=True)
    if r.returncode:
        raise SystemExit(f'gh api {args[-1]}: {r.stderr.strip()}')
    return json.loads(r.stdout) if r.stdout.strip() else {}


def in_app(path):
    """The same paths build.yml leaves out: a change to only these is the same app."""
    if path == '.github/workflows/build.yml':
        return True
    return not (path.endswith('.md') or path.startswith(('docs/', 'UITests/', 'tools/', '.github/workflows/')))


def last_built(runs):
    """The commit of main's newest build that worked or is still going."""
    for r in sorted(runs, key=lambda r: r['created_at'], reverse=True):
        if r['status'] != 'completed' or r['conclusion'] == 'success':
            return r['head_sha']
    return None


def needs_build(tip, runs, changed, age):
    """Why main's tip needs a build started for it, or None. `changed(since)`: the files between that commit and the tip."""
    if age < WAIT or any(r['head_sha'] == tip and r['conclusion'] != 'cancelled' for r in runs):
        return None
    since = last_built(runs)
    if since is None:
        return 'main has no build'
    files = [f for f in changed(since) if in_app(f)]
    return f'{len(files)} app files changed since {since[:7]}, such as {files[0]}' if files else None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--repo', required=True)
    ap.add_argument('--dry', action='store_true')
    a = ap.parse_args()
    base = f'repos/{a.repo}'
    head = api(f'{base}/commits/main')
    landed = datetime.fromisoformat(head['commit']['committer']['date'].replace('Z', '+00:00'))
    age = (datetime.now(timezone.utc) - landed).total_seconds() / 60
    runs = api(f'{base}/actions/workflows/build.yml/runs?branch=main&per_page=30').get('workflow_runs') or []
    why = needs_build(head['sha'], runs, lambda s: [f['filename'] for f in api(f'{base}/compare/{s}...{head["sha"]}').get('files') or []],
                      age)
    print(f'main {head["sha"][:7]}: ' + (f'starting its build: {why}' if why else 'nothing to build'))
    if why and not a.dry:
        api('-X', 'POST', f'{base}/actions/workflows/build.yml/dispatches', '-f', 'ref=main')


if __name__ == '__main__':
    main()
