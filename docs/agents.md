# Nexus mobile: guide for agents (read before any work in nexus-mobile)

Short on purpose: every thread that works here reads it once. The iPad and iPhone app of Nexus (one SwiftUI app, `project.yml` for XcodeGen), on the same data folder as the laptop; the laptop's repo is `DINOcoder2910/nexus` (private), whose `CLAUDE.md` and `docs/working-setup.md` hold the shared rules and machines.

## Where things are

- `Packages/NexusCore/` holds the logic without UI; its `Rust/` is the laptop's Rust core as a built library (`tools/rust-core/`). UI tests: one class per area, `…PhoneTests` for the iPhone.
- `README.md`: what each screen does and how building works (grep it, it is long). `docs/ci-lessons.md`: every past CI failure.
- Big generated files never to read: the `*Golden.swift` tests, `Resources/` HTML tools and `richcore.js`, the `.xcframework`.

## Rules

- Branch off `main`, commit each step, push your branch; a PR to `main` merges with his OK: his standing OK covers the iPad merge trains (merged when green), otherwise a "ship it" in the thread. Either way, first show screenshots of every visible change (from CI's UI tests).
- No Swift compiler in the cloud: GitHub's Mac CI builds, tests and screenshots (`build.yml`, `ui-check.yml`). Mac jobs are scarce: push in batches, and before each push go through the "Before you push" checklist at the top of `docs/ci-lessons.md`. Every CI failure gets its cause and fix added there.
- Wait for CI with `subscribe_pr_activity` on the PR (one event when a run ends), not timed check-ins: each look re-reads the whole thread (Dec 17, token cuts).
- A UI test file starts with a `// covers:` line (`tools/ui-pick/`): a push runs only the UI tests for what it changed.
- Rules both apps implement live in nexus `dev/shared/`; the copy here is `Packages/NexusCore/Tests/NexusCoreTests/Fixtures/shared` (`sh tools/shared-cases/copy.sh ../nexus`). After changing nexus `core/`: `sh tools/rust-core/test.sh ../nexus`.
- Tests and scripts never touch the user's real data folder; tests never call real Claude.

## Reading without waste

Every file, log and screenshot you open stays in the conversation and is sent again on every later step: Grep with line numbers, then Read with offset and limit; never read a file over 40 KB whole; a wide search where you need only the answer may go to an Explore subagent, but it spends tokens of its own, so a lookup one Grep can answer stays a Grep; save long CI logs to a file and grep them for `error:` or the failing class instead of reading them; look only at the screenshots you need. Find code first with `node ../nexus/tools/where.mjs <words>` (nexus beside this checkout): one call reads the view and flow maps and names the Swift files and lines; a search needing more than two rounds goes to a cheap helper (Explore, model sonnet or haiku).

Each step re-reads the whole thread, so a one-line grep costs as much as a big edit: put every lookup the next edit needs into one Bash call, send independent calls in the same response, and let checklist and memory updates ride along with a real call (Dec 21: single back-to-back lookups were a third of the big build threads' cost). A thread past ~150k that would wait over an hour for CI hands the wait to the shipping thread and stops: a wake after an hour rebuilds the whole cache at ~20x the re-read price.
