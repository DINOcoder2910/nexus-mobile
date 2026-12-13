# Nexus mobile: guide for agents

Short on purpose: it loads into every session and every subagent. The iPad and iPhone app of Nexus (one SwiftUI app, `project.yml` for XcodeGen), on the same data folder as the laptop; the laptop's repo is `DINOcoder2910/nexus` (private), whose `CLAUDE.md` and `docs/working-setup.md` hold the shared rules and machines.

## Where things are

- `Sources/` the app by area (`Boards`, `Study`, `Spanish`, `Screens`, `Shell`, `Sync`, `Tutor`, …); `Widgets/`, `UITests/` (one class per area, `…PhoneTests` for the iPhone).
- `Packages/NexusCore/` the logic without UI (`Sources/NexusCore/<Area>.swift`, tests in `Tests/NexusCoreTests`); `Packages/NexusCore/Rust/` the laptop's Rust core as a built library (`tools/rust-core/`).
- `README.md`: what each screen does and how building works (grep it, it is long). `docs/ci-lessons.md`: every past CI failure.
- Big generated files never to read: the `*Golden.swift` tests, `Resources/` HTML tools and `richcore.js`, the `.xcframework`.

## Rules

- Branch off `main`, commit each step, push your branch; a PR to `main` merges with his OK: his standing OK covers the iPad merge trains (merged when green), otherwise a "ship it" in the thread. Either way, first show screenshots of every visible change (from CI's UI tests).
- No Swift compiler in the cloud: GitHub's Mac CI builds, tests and screenshots (`build.yml`, `ui-check.yml`). Mac jobs are scarce: push in batches, and before each push go through the "Before you push" checklist at the top of `docs/ci-lessons.md`. Every CI failure gets its cause and fix added there.
- A UI test file starts with a `// covers:` line (`tools/ui-pick/`): a push runs only the UI tests for what it changed.
- Rules both apps implement live in nexus `dev/shared/`; the copy here is `Packages/NexusCore/Tests/NexusCoreTests/Fixtures/shared` (`sh tools/shared-cases/copy.sh ../nexus`). After changing nexus `core/`: `sh tools/rust-core/test.sh ../nexus`.
- Write the test that defines done before the code, as CI's pass/fail target (no CI run just to see it fail: Mac jobs are scarce).
- Tests and scripts never touch the user's real data folder; tests never call real Claude.

## Reading without waste

Every file, log and screenshot you open stays in the conversation and is sent again on every later step: Grep with line numbers, then Read with offset and limit; never read a file over 40 KB whole; wide searches go to an Explore subagent; save long CI logs to a file and grep them for `error:` or the failing class instead of reading them; look only at the screenshots you need.
