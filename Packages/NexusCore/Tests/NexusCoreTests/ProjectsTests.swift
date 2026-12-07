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
        XCTAssertEqual(Projects.kindName("notebook"), "Notebook")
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
