# Nexus mobile: guide for agents (read before any work in nexus-mobile)

Short on purpose: every thread that works here reads it once. The iPad and iPhone app of Nexus (one SwiftUI app, `project.yml` for XcodeGen), on the same data folder as the laptop; the laptop's repo is `DINOcoder2910/nexus` (private), whose `CLAUDE.md` and `docs/working-setup.md` hold the shared rules and machines.

## Where things are

- `Packages/NexusCore/` holds the logic without UI; its `Rust/` is the laptop's Rust core as a built library (`tools/rust-core/`). UI tests: one class per area, `…PhoneTests` for the iPhone.
- `README.md`: what each screen does and how building works (grep it, it is long). `docs/ci-lessons.md`: every past CI failure.
- Big generated files never to read: the `*Golden.swift` tests, `Resources/` HTML tools and `richcore.js`, the `.xcframework`.

## Rules

- Branch off `main`, commit each step, push your branch; a PR to `main` merges with his OK: his standing OK covers the iPad merge trains (merged when green), otherwise a "ship it" in the thread. Either way, first show screenshots of every visible change (from CI's UI tests).
- No Swift compiler in the cloud: GitHub's Mac CI builds, tests and screenshots (`build.yml`, `ui-check.yml`). Mac jobs are scarce: push in batches, and before each push go through the "Before you push" checklist at the top of `docs/ci-lessons.md`. Every CI failure gets its cause and fix added there.
- Run the tests for what you changed; once they pass, stop: no second runs of passing tests. A risky change (data format, sync) or a bug that is hard to reproduce gets as much checking as it needs. Other work worth doing that you notice goes in your report, not in the change.
- Wait for CI with `subscribe_pr_activity` on the PR (one event when a run ends), not timed check-ins: each look re-reads the whole thread. Once a branch is handed to the shipping thread, stop: never schedule a check just to see a landing or a free Mac, that thread reports those. If this thread must act on something due within hours, a small wake every 50 minutes keeps its history warm; after 60 idle minutes the whole history is paid for again, at 40 times the re-read price.
- A UI test file starts with a `// covers:` line (`tools/ui-pick/`): a push runs only the UI tests for what it changed.
- Rules both apps implement live in nexus `dev/shared/`; the copy here is `Packages/NexusCore/Tests/NexusCoreTests/Fixtures/shared` (`sh tools/shared-cases/copy.sh ../nexus`). After changing nexus `core/`: `sh tools/rust-core/test.sh ../nexus`.
- Tests and scripts never touch the user's real data folder; tests never call real Claude.

## Reading without waste

- What you open stays in the conversation, and reading new text costs 40 times as much as re-reading old text. So send independent lookups together, but only what the next edit needs: grep first, then the line ranges, each result under about 10,000 characters. An extra step is cheaper than a speculative dump.
- Find code first with `node ../nexus/tools/where.mjs <words>` (nexus beside this checkout): one call reads the view and flow maps and names the Swift files and lines. Never read a file over 40 KB whole.
- Save long CI logs to a file and grep them for `error:` or the failing class; look only at the screenshots you need.
- A long search, a big log or a CI check goes to the cheap `runner` helper, a sizeable piece of code work that stands on its own to `builder` (both from nexus `.claude/agents/`). A single grep or a small edit is quicker done yourself.
- A thread past about 150k that would wait over an hour for CI hands the wait to the shipping thread and stops.
