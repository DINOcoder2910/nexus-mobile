# Shared cases

Folders and files with the answers both apps must give, for the rules the laptop and the iPad / iPhone each implement. The laptop runs
them in `dev/unit-shared.mjs` (with every unit run); the iPad's CI runs the same files in nexus-mobile's
`Packages/NexusCore/Tests/NexusCoreTests/SharedCasesTests.swift` (`swift test`, on every push). So a rule can't change on one side
without failing on the other, and when the Rust core takes a rule over (the switch-over plan, step 3 on), it passes the same cases first.

## The rules

- `order/<case>/`: one task order for a day (`renderer/src/dayorder.js`, NexusCore `DayOrder.swift`): tasks with a time by time (before
  the day-start hour is that night's, so last), then your own order for the day (`nexus-day-order.yaml`), then deadline (none last), then
  file order (the task file's path, then the task's place in it). Never by name. `data/` is a whole data folder; `case.json` has `today`,
  `dayStart` and `expect`: `today` (Today's plan: planned today, plus due today and not planned) and `days` (each day's planned tasks,
  as the Planner's days, the Calendar and the iPad's Today list them).
- `day-order-file/cases.json`: reading and writing `nexus-day-order.yaml` (`read`, `write`, `set`) and reading a time for the order (`time`).
- `recordings/cases.json`: the recording format (`docs/data-format.md` "Recordings"): a time as a clock, a start time as the summary
  says it, the status from the files, Claude's answer read into a proposal, `summary.md`, a filed task's note, `teaching.md`. The old app
  has no recordings, so the Rust core (`core/tests/shared.rs`) and NexusCore run it; `dev/unit-shared.mjs` only knows the folder.

- `slipped.json`: what slipped, least late first (a passed deadline with nothing planned from today on, or planned only on earlier days): a data
  folder's files, `today` and the list. The laptop's `plan.rs` and NexusCore `TodayPlan.slipped` run it.
- `ias/cases.json`: an IA's page from its two files (`docs/data-format.md` "IAs"): which place each piece of feedback is in, the counts and
  the to-do list's groups. The laptop's `ias.rs` and NexusCore `IAs.swift` run it.
- `planning/cases.json`: Today, five days of the Planner, Find time and every Tasks lens over one small folder, by task title. The core's
  `planview.rs` runs it (`PLANNING_WRITE=1 cargo test planview` in `core/` writes what the rules answer now into it: read the change over)
  and so does NexusCore, which asks the same code through `core/ffi/src/plan.rs`: there the test is of the bridge.
- `parts/cases.json`: Claude's answers with Nexus parts (`desktop/src/claude/partslang.ts`, NexusCore `ClaudeParts.swift`): a reply cut into
  words and ```ui blocks, a block's small OpenUI Lang read into its root part (`dev/unit-claude-parts.mjs` runs them on the laptop).
- `codev-build.json`: what a co-developer's Nexus and Ali's say about a build (`docs/co-developers.md` section 5): a start, a round of three changes and
  the decision. Theirs reads it in `desktop/backend/src/codev_builds_test.rs`; his side reads it too.
- `client-access.json`: who gets what at a client (`docs/access.md`): its versions, invitations and people as both apps read them out of `access.json` and `came.json`.
- `press.json`: a press on a paired iPad (`docs/access.md`): the pairing, sealed and signed asks good and bad, the laptop's answers. Written by `dev/press_cases.py`.
- `clients.json`: a client's files in the data folder (`docs/clients.md`) and what both apps read out of them: unread, the last item, each
  computer's version and whether it is behind, how many drafts, the requests' counts, who has each update, the badge (`expect`); each person's
  drafts in order (`drafts`); and what changing a draft leaves in its file (`edits`: `was` under `id`, given `text`, is `gives` under `newId`
  or the same id). The backend's `clients::tests` runs `clientsList`, `clientPerson` and `clientDraft` on them, NexusCore's `ClientsTests.swift` `Clients.all`.
- `watch/cases.json`: the Browser's Watching mode (backend `webwatch.rs`, NexusCore `Watching.swift`): whether two addresses are one site
  (`same`), what happens to a page the site asks for (`decide`: `kind` move or window; allow, stop, here = in the tab he has, nothing),
  `nexus-watching.yaml` read and written (`read`, `write`), a place in an episode kept (`put`) and what a show's card offers (`card`).
- `repeat/`: repeating tasks (`every:`; the core's `repeat.rs`, NexusCore `Repeat` and `Planning`). `cases.json` `falls`: the rule's next
  day from a day, whether it is live and whether it falls that day (the old app's `parseEvery` runs these too); `ticks`: the `ticked:`
  list after a tick or untick of a day. `plan/`: a data folder and `case.json` with Today's plan and the days ahead with repeats on
  them (the old app lists repeats apart, so only the core and NexusCore run it).
- `capture/cases.json`: the capture line read into a task (`renderer/src/taskparse.js`, the core's `capture.rs`, NexusCore
  `CaptureParse.swift`), as `{title, ...facts, subs, flags}`; the answers are the laptop's table in `dev/unit-taskparse.mjs`.
- `deadline-hint/cases.json`: the deadline a message names ("by Friday", "due 12 Dec") as the capture box reads it after "by" (the
  core's `hint.rs`, which the laptop's Make a task asks through `deadlineHint`; NexusCore `MailBox.deadlineHint`).
- `capture-kind/cases.json`: a captured line as a task or an idea (`renderer/src/ideas.js` `captureKind`, NexusCore `Ideas.captureKind`):
  a typed "idea:" / "task:" wins and is taken off, a line with a date, time, plan or estimate is a task, one that reads like a thought is an idea.
- `capture-project/cases.json`: an idea or a Keep from the capture box goes to a project's log when its words name the project, and asks
  which project when it is about a talk, a meeting or "the project" and names none (`renderer/src/ideas.js` `captureProject`, NexusCore
  `Ideas.captureProject`). Both capture cases are also the core's (`ideas.rs`), which is what NexusCore calls.
- `study/upload.json`: a practice sheet uploaded (what Claude is told, its answer read, where the file goes, copies, study/sheets.yaml) and a
  sheet's label, by name (`desktop/backend/src/shared_upload.rs`; NexusCore StudyUpload.swift and StudySheets.swift, through `rules.rs`).
- `english/cases.json`: the laptop's English rules by name (`desktop/backend/src/shared_english.rs`: works, quotes and their deck, the skills,
  essays, the text type guides, Paper 1 texts, plans and boards): the backend's Rust and, through `core/ffi/src/rules.rs`, NexusCore's
  English.swift and EnglishPaper1.swift answer it; `NEXUS_WRITE_CASES=1 cargo test shared_cases` writes the answers again.
- `spanish/cases.json`: the laptop's Spanish rules by name (`desktop/backend/src/shared_spanish.rs`: what Claude is asked and how its answers are
  read, the log and the numbers, prompts, marks, sessions, the profile, chats, guides, cards): the backend's Rust and, through
  `core/ffi/src/spanish.rs`, NexusCore's Spanish*.swift answer it; `NEXUS_WRITE_CASES=1 cargo test shared_cases` writes the answers again.
- `study/cases.json`: a memorize deck read and asked, typed answers, review.yaml read and written back byte for byte (a damaged one is
  refused, never read as empty), units and the practice sheets: what `renderer/src/studydeck.js` and `studysheets.js` answer (written
  once from them), the core's `study/` too, which NexusCore's Study*.swift call.
- `ideas/cases.json`: nexus-ideas.yaml read, written back byte for byte, each edit, what a screen shows, the prompt for sorting a batch,
  Claude's answer put on the list and a conflict copy folded in: what `renderer/src/ideas.js` answers (written once from it), the core's
  `ideas.rs` too, which NexusCore's `Ideas.swift` calls. `"@big"` as a text is `lists.big`; no `written` means nothing changes.
- `fsrs/cases.json`: a study card after a grade (`renderer/src/studyfsrs.js`, the core's `study/fsrs.rs`, NexusCore `StudyFSRS.swift`),
  in UTC with the day starting at 4; worked from the FSRS-5 formulas.
- `tutor/cases.json`: the tutor's reply read as it streams in, one drawing step checked (`renderer/src/tutor/reply.js` and `steps.js`, the
  core's `tutor/`, NexusCore `TutorReply.swift` and `TutorSteps.swift`), and Check my maths (only the core's `tutor/maths.rs`: the laptop's
  new app and the iPad call it, so `dev/unit-shared.mjs` only reads those cases).

- `project-link/`: the words he pastes into a side project's own Claude project to link it with Nexus (`prompt.txt`, `<NAME>` its name;
  the backend's `projects.rs` reads it with `include_str!`, NexusCore `Projects.linkPrompt` keeps its own copy) and `cases.json`: the name
  filled in, where a linked project's Claude lives, where a new one is made. docs/project-claude.md's block must be the same words.

- `webvoice/cases.json`: voice that acts while he speaks, in the Browser (`desktop/backend/src/webvoice.rs`, which the iPad calls through
  the core): `cut`, one stretch step by step and the phrases finished at each; `match`, the part or tab a name means; `line`, Claude's lines.
- `talk/cases.json`: Talk to Claude (the new app's `desktop/src/voice/talkwords.ts`, NexusCore `TalkWords.swift`): `read`, what one
  stretch of speech means (words, send with what came before it, scratch, clear, stop, accept / reject while a change waits, stop
  the reading); `wake`, what came after "Hey Nexus" (laptop only); `echo`, a stretch heard during the reading that is its own voice.

- `season/cases.json`: the Applications Tracker's season (`desktop/src/apps/season.ts`, run by `dev/unit-season.mjs`; NexusCore
  `Season.swift`): `seasons`, schools as their workstream.yaml has them with their open tasks, and what stands on the line (`points`:
  kind, day, last day, each mark's id, done and total), the work under each deadline (`gates`), what has no date; `fold` and `tighten`,
  a narrow line; `place` and `columns`, where each date and each opened deadline goes. Invented school names only.


- `mail-needs/cases.json`: the time sums of Mail's Needs you (`desktop/src/mail/needstime.ts`, NexusCore `MailNeeds.swift`): `waited`, how long
  in words; `due`, the day a mail's words mean; `line`, where a time or a day stands on the line; `clusters`, those that share a place.
  How long ago is in minutes or days and a mail's time is a wall clock without a zone, so the answers hold in every time zone
  (`dev/unit-mail-needs.mjs` runs them in four).

- `memory-evidence/cases.json`: where each fact in Claude's memory came from (`docs/sync.md` "Claude's memory and its weekly tidy"; the
  backend's `claudemem.rs`, NexusCore `ClaudeMemory.swift`): `parse`, a topic file read as its facts with the source lines indented
  under each (the first where it came from, each later one a time it was seen again); `source`, the line `remember` writes (Rust only,
  since the iPad remembers through the backend).

- `translate-words.json`: Translate on a screenshot (`desktop/backend/src/translate.rs`, NexusCore `Translation.swift`): Google's answer read
  (`read`), a long text cut into pieces (`pieces`), the language it goes into (`way`), a word without its article (`bare`) and which Spanish
  words are worth a flashcard (`words`). translate.rs's own tests and `TranslationTests.swift` run it.
- `launch-tools.json`: the small tools of Alt+Space and Go anywhere (`desktop/src/launcher/tools.ts`, run by `dev/unit-launchtools.mjs`;
  NexusCore `SmallTools.swift`, `SmallToolsTests`): the word a line starts with, letter case, clean lines, counts, JSON, base64, unix time
  (a time with no zone read in `zone`), picks (`rnd` in turn for the random numbers) and each tool's answers.

nexus-mobile's runner also sends every case through the Rust core as the iPad builds it (`core/ffi`, UniFFI), so the iPad's copy of the
core passes the same answers as its own Swift.

- `task-when/cases.json`: the day a task falls on, Tasks' By day sections and its line of days (`desktop/src/screens/taskWhen.ts`, run by
  `dev/unit-task-when.mjs`; NexusCore `TaskWhen.swift`): `when`, late (past its deadline, or its planned day went by with none ahead) or
  its next day, planned or due, whichever comes first; `missed`, whether a planned day went by. `clocks` are days round a clock change.
- `school-stretch/cases.json`: one school's own stretch of the season (`desktop/src/apps/stretch.ts`, run by
  `dev/unit-school-stretch.mjs`; NexusCore `SchoolStretch.swift`): `phase`, where it stands (what its page shows); `says`, that in words
  (the bold part, the rest, whether it is late); `stops`, its days in order as `kind|day|label|under it`, `|late` when it went by.

## Adding a case or a rule

- A case: a new folder (or a new entry in a `cases.json`) with the answer worked out by hand from the rule as `docs/data-format.md`
  states it, not printed from either app. Run `node dev/unit-shared.mjs`.
- A rule: a new folder here, a runner in `dev/unit-shared.mjs` and one in `SharedCasesTests.swift` (both list the rules they know, so a
  folder neither runs fails).
- Then copy the folder to nexus-mobile: `sh tools/shared-cases/copy.sh <this nexus checkout>` there (it replaces
  `Tests/NexusCoreTests/Fixtures/shared/` with this folder), and push both branches together.
