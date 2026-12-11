import XCTest
@testable import NexusCore

/// Side projects (nexus desktop/backend/src/projects.rs): the standing from workstream.yaml, the log from dated notes, a
/// question's asker and its answer written as the laptop writes it.
final class ProjectsTests: XCTestCase {
    func testStandingFromWorkstreamYaml() {
        let yaml = "id: paper-sorter\nname: Paper sorter\nstatus: active\nstage: building\ngoal: A box you drop papers into that scans and files them\nnext: Feeder prototype\nnext_due: 2026-12-13\n"
        let s = Projects.standing(yaml)
        XCTAssertEqual(s, Projects.Standing(stage: "building", goal: "A box you drop papers into that scans and files them", next: "Feeder prototype", nextDue: "2026-12-13"))
        XCTAssertEqual(Projects.standing("id: x\nname: X\n"), Projects.Standing())
        XCTAssertEqual(Projects.standing("id: x\nclaude_project: chan_01UFegjjtnBG9v7F7S9nZApE\n").claudeProject, "chan_01UFegjjtnBG9v7F7S9nZApE")
        XCTAssertEqual(Projects.standing("id: ftc\nname: FTC\nteam: Murtaza, Aisha\n").team, "Murtaza, Aisha")
    }

    /// The side panel's "How it's moving" (the laptop's ProjectPulse): entries a week over the last 8 weeks, this week last; the
    /// kinds it has with their counts, in the kinds' order.
    func testWeeksAndKindsForThePulse() {
        let e = { (d: String, k: String?) in Projects.LogEntry(path: "p/\(d)-\(k ?? "x").md", date: d, title: "t", kind: k, by: nil, text: "") }
        let log = [e("2026-12-11", "progress"), e("2026-12-05", "idea"), e("2026-12-04", "progress"), e("2026-11-01", "decision"), e("2026-10-01", "progress"), e("2026-12-20", "progress")]
        XCTAssertEqual(Projects.weeks(log, today: "2026-12-11"), [0, 0, 1, 0, 0, 0, 1, 2])
        XCTAssertEqual(Projects.kindCounts(log).map { "\($0.kind) \($0.count)" }, ["progress 4", "decision 1", "idea 1"])
        XCTAssertEqual(Projects.weeks([], today: "2026-12-11", count: 3), [0, 0, 0])
    }

    /// Log it after a timer on a side project (the laptop's timer.tsx offerLogIt): only a project's session of a minute or more,
    /// a progress line "<title>: 45m on the timer", and the notebook entry offered when the project has entries or a team.
    func testLogItAfterAProjectTimer() {
        var s = Snapshot(root: URL(fileURLWithPath: "/tmp"))
        s.workstreams["robot"] = Workstream(id: "robot", name: "Robot", kind: "project", color: nil, status: "active", aliases: [], folder: "projects/robot", group: "projects")
        s.workstreams["chem"] = Workstream(id: "chem", name: "Chemistry", kind: "class", color: nil, status: "active", aliases: [], folder: "classes/chem", group: "classes")
        s.tasks["t1"] = NexusTask(id: "t1", title: "Wire the arm", file: "projects/robot/tasks.yaml", workstream: "robot")
        s.tasks["t2"] = NexusTask(id: "t2", title: "Redox sheet", file: "classes/chem/tasks.yaml", workstream: "chem")
        XCTAssertEqual(Projects.logItProject(task: "t1", seconds: 45 * 60, in: s)?.id, "robot")
        XCTAssertEqual(Projects.logItProject(task: "study:robot", seconds: 60, in: s)?.id, "robot")
        XCTAssertNil(Projects.logItProject(task: "t1", seconds: 59, in: s))
        XCTAssertNil(Projects.logItProject(task: "t2", seconds: 3600, in: s))
        XCTAssertNil(Projects.logItProject(task: "gone", seconds: 3600, in: s))
        XCTAssertEqual(Projects.logItTitle("  ", project: "Robot"), "Robot")
        XCTAssertEqual(Projects.logItTitle(String(repeating: "a", count: 70), project: "Robot").count, 60)
        let args = Projects.logItArgs(project: "robot", title: "Wire the arm", seconds: 45 * 60)
        XCTAssertEqual(args.map { $0.0 }, ["id", "kind", "title", "text"])
        XCTAssertEqual(args[1].1.string, "progress")
        XCTAssertEqual(args[3].1.string, "Wire the arm: 45m on the timer")
        XCTAssertEqual(Projects.hours(45 * 60), "0.8")
        XCTAssertEqual(Projects.hours(90 * 60), "1.5")
        XCTAssertEqual(Projects.hours(60 * 60), "1")
        XCTAssertEqual(Projects.hours(30), "0.1")
        let entry = Projects.LogEntry(path: "p", date: "2026-12-07", title: "Drivetrain", kind: "notebook", by: "you", text: "")
        let plain = Projects.LogEntry(path: "q", date: "2026-12-07", title: "Step", kind: "progress", by: nil, text: "")
        XCTAssertFalse(Projects.keepsNotebook(Projects.Standing(), log: [plain]))
        XCTAssertTrue(Projects.keepsNotebook(Projects.Standing(), log: [plain, entry]))
        XCTAssertTrue(Projects.keepsNotebook(Projects.Standing(team: "Murtaza, Aisha"), log: []))
    }

    func testLogFromDatedNotes() {
        let files = [
            "projects/paper-sorter/notes.md",
            "projects/paper-sorter/2026-12-03 Feeder test.md",
            "projects/paper-sorter/2026-12-04 Card slips.md",
            "projects/paper-sorter/photos/2026-12-04 feeder.md",
            "projects/paper-sorter/feeder.jpg",
        ]
        let texts = [
            "projects/paper-sorter/2026-12-03 Feeder test.md": "*progress · Paper sorter Claude*\n\nThe rollers take **20 sheets**.\n",
            "projects/paper-sorter/2026-12-04 Card slips.md": "Card stock slips on the rollers.\n",
        ]
        let log = Projects.log(folder: "projects/paper-sorter", files: files) { texts[$0] }
        XCTAssertEqual(log.map(\.title), ["Card slips", "Feeder test"])
        XCTAssertEqual(log[1].kind, "progress")
        XCTAssertEqual(log[1].by, "Paper sorter Claude")
        XCTAssertEqual(log[1].text, "The rollers take **20 sheets**.")
        XCTAssertNil(log[0].kind)
        XCTAssertEqual(log[0].text, "Card stock slips on the rollers.")
        XCTAssertNil(Projects.head("**bold** first line").kind)
        XCTAssertNil(Projects.head("*mood · me*").kind)
    }

    func testNotebookEntriesAreLogEntries() {
        let note = "*notebook · you*\n\n## Goal\nA drivetrain that turns in place.\n\n## What we did\nMecanum wheels.\n\n"
            + "Team: Murtaza, Aisha · Hours: 3 · Area: Build, Testing\n\n![Drivetrain on the bench](files/2026-12-07 drivetrain 1.jpg)\n"
        let h = Projects.head(note)
        XCTAssertEqual(h.kind, "notebook")
        XCTAssertEqual(h.by, "you")
        XCTAssertTrue(h.body.hasPrefix("## Goal\nA drivetrain"))
        XCTAssertEqual(Projects.kindName("notebook"), "Engineering notebook")
        XCTAssertEqual(Projects.kindName("blocker"), "Blocker")
        let gist = Projects.gist(h.body)
        XCTAssertTrue(gist.hasPrefix("Goal\nA drivetrain that turns in place."))
        XCTAssertFalse(gist.contains("files/"))
        XCTAssertFalse(gist.contains("!["))
        XCTAssertTrue(gist.hasSuffix("Area: Build, Testing"))
    }

    func testQuestionAskerAndAnswer() {
        let note = "A stepper is quieter; DC is cheaper.\n\nAsked by Paper sorter Claude. Answer in this note, or tell Paper sorter Claude; tick it when it's settled."
        let a = Projects.asked(note)
        XCTAssertEqual(a.by, "Paper sorter Claude")
        XCTAssertEqual(a.context, "A stepper is quieter; DC is cheaper.")
        XCTAssertEqual(Projects.answered(note: note, answer: " Stepper, a NEMA 17 ", on: "2026-12-04"), note + "\n\nAnswer (2026-12-04): Stepper, a NEMA 17")
        XCTAssertEqual(Projects.answered(note: nil, answer: "Yes", on: "2026-12-04"), "Answer (2026-12-04): Yes")
    }
}
