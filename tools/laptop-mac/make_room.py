#!/usr/bin/env python3
"""Make room on a Mac for a Community release's Mac build (laptop-mac.yml, publish).

The account runs at most 5 macOS jobs at once and GitHub has no priority between workflows: on Dec 7 2026 a release's
Mac build waited about an hour behind iPad UI checks holding all 5. This runs on Linux beside the release's `mac` job.
While that job is still queued it cancels UI check runs that only wait for a Mac (nothing lost), then, if the job still
waits, the UI check run holding a Mac that started last (the least work lost; a pull request's run, such as an iPad
merge train, only when nothing else holds one, and a scheduled full run last of all). Once
the release's job has a Mac, every cancelled run is started again (re-run), so no check is dropped.

  python3 tools/laptop-mac/make_room.py            (in the workflow: GH_TOKEN, GITHUB_REPOSITORY, GITHUB_RUN_ID)
"""
import json
import os
import subprocess
import sys
import time

UI_WORKFLOW = "ui-check.yml"
FIRST_WAIT = 45        # a Mac may be free anyway
STEP_WAIT = 40         # after a cancel: the Mac winds down and goes to the next queued job
GIVE_UP = 25 * 60
# the job's own cap is 35 min (laptop-mac.yml): everything, re-runs included, ends before it, or the run ends "cancelled" and the
# nexus release called a good Mac build failed (Dec 16 22:35Z: no line printed, 35 min, the release failed though mac passed)
DEADLINE = 30 * 60
GH_TIMEOUT = 60


def is_mac(job):
    return any("macos" in (l or "").lower() for l in job.get("labels") or [])


def plan(runs, keep=frozenset()):
    """runs: [{id, event, branch, jobs: [{labels, status, started_at}]}]. Returns (waiting, holder): the runs whose Mac jobs
    all still wait for a Mac, and the one run holding a Mac to cancel if those aren't enough (None when there is none).
    keep: branches with an open pull request (an iPad merge train): their runs holding a Mac are cancelled only when no
    other run holds one, and a scheduled full run goes last of all."""
    waiting, holders = [], []
    for r in runs:
        macs = [j for j in r.get("jobs") or [] if is_mac(j)]
        if any(j.get("status") == "in_progress" for j in macs):
            holders.append(r)
        elif any(j.get("status") in ("queued", "waiting", "pending") for j in macs):
            waiting.append(r)

    def newest(r):
        started = [j.get("started_at") or "" for j in r["jobs"] if is_mac(j) and j.get("status") == "in_progress"]
        return (r.get("event") != "schedule", r.get("branch") not in keep, max(started or [""]))

    holder = max(holders, key=newest) if holders else None
    return waiting, holder


def gh(*args, method=None):
    cmd = ["gh", "api"] + (["-X", method] if method else []) + list(args)
    try:
        out = subprocess.run(cmd, capture_output=True, text=True, timeout=GH_TIMEOUT)
    except subprocess.TimeoutExpired:
        raise RuntimeError(f"gh api {' '.join(args)}: no answer in {GH_TIMEOUT} s")
    if out.returncode != 0:
        raise RuntimeError(f"gh api {' '.join(args)}: {out.stderr.strip()[:300]}")
    return json.loads(out.stdout) if out.stdout.strip() else {}


def ui_runs(repo):
    runs = []
    for status in ("queued", "in_progress"):
        for r in gh(f"repos/{repo}/actions/workflows/{UI_WORKFLOW}/runs?status={status}&per_page=50").get("workflow_runs", []):
            jobs = gh(f"repos/{repo}/actions/runs/{r['id']}/jobs?per_page=100").get("jobs", [])
            runs.append({"id": r["id"], "event": r.get("event"), "branch": r.get("head_branch"), "jobs": jobs})
    return runs


def mac_job_waits(repo, run_id):
    jobs = gh(f"repos/{repo}/actions/runs/{run_id}/jobs?per_page=100").get("jobs", [])
    macs = [j for j in jobs if is_mac(j) or j.get("name") == "mac"]
    return any(j.get("status") in ("queued", "waiting", "pending") for j in macs)


def mac_job_waits_safe(repo, run_id):
    try:
        return mac_job_waits(repo, run_id)
    except RuntimeError as e:
        print(f"::warning::{e}", flush=True)
        return True


def cancel(repo, r, cancelled):
    try:
        gh(f"repos/{repo}/actions/runs/{r['id']}/cancel", method="POST")
        cancelled.append(r["id"])
        print(f"cancelled UI check run {r['id']} ({r.get('branch')}) to free a Mac for the release; it is re-run after")
    except RuntimeError as e:
        print(f"::warning::could not cancel run {r['id']}: {e}")


def rerun(repo, run_id, until=None):
    for _ in range(12):
        if until is not None and time.time() > until:
            break
        try:
            if gh(f"repos/{repo}/actions/runs/{run_id}").get("status") == "completed":
                break
        except RuntimeError:
            pass
        time.sleep(10)
    try:
        gh(f"repos/{repo}/actions/runs/{run_id}/rerun", method="POST")
        print(f"re-ran UI check run {run_id}")
    except RuntimeError as e:
        print(f"::warning::UI check run {run_id} was cancelled for the release and could not be re-run ({e}): "
              f"re-run it from https://github.com/{repo}/actions/runs/{run_id}")


def main():
    repo, me = os.environ["GITHUB_REPOSITORY"], os.environ["GITHUB_RUN_ID"]
    start = time.time()
    time.sleep(FIRST_WAIT)
    cancelled = []
    keep = frozenset(p["head"]["ref"] for p in gh(f"repos/{repo}/pulls?state=open&base=main&per_page=100"))
    while time.time() - start < GIVE_UP and mac_job_waits_safe(repo, me):
        try:
            waiting, holder = plan(ui_runs(repo), keep)
        except RuntimeError as e:
            print(f"::warning::{e}", flush=True)
            time.sleep(STEP_WAIT)
            continue
        for r in waiting:
            cancel(repo, r, cancelled)
        if waiting:
            time.sleep(STEP_WAIT)
            if not mac_job_waits(repo, me):
                break
        if holder is not None:
            cancel(repo, holder, cancelled)
        time.sleep(STEP_WAIT)
    waited = round((time.time() - start) / 60, 1)
    print(f"the release's Mac build {'still waits' if mac_job_waits_safe(repo, me) else 'has a Mac'} after {waited} min; "
          f"{len(cancelled)} UI check run(s) made room")
    for run_id in cancelled:
        if time.time() - start > DEADLINE:
            print(f"::warning::out of time: UI check run {run_id} was cancelled for the release and not re-run: "
                  f"re-run it from https://github.com/{repo}/actions/runs/{run_id}", flush=True)
            continue
        rerun(repo, run_id, until=start + DEADLINE)
    return 0


if __name__ == "__main__":
    sys.exit(main())
