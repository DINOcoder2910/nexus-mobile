import XCTest
@testable import NexusCore

/// A decision step's word to the counsellor (the laptop's appdecide.rs counsellor_ask, its counsellor_draft_names_the_page test)
/// and which next steps get Draft it or The facts; a task's `step:` read from its file.
final class AppsDraftTests: XCTestCase {
    func testTheCounsellorComesFromTheirPeoplePage() {
        let pages: [(name: String, role: String, people: [String])] = [
            (name: "Ana", role: "friend", people: ["ana@x.org"]),
            (name: "Mr Lopez", role: "College Counselor", people: ["@lopez", "l.lopez@school.org"]),
        ]
        XCTAssertEqual(AppsDraft.counsellor(pages), .init(name: "Mr Lopez", to: "Mr Lopez <l.lopez@school.org>"))
        XCTAssertEqual(AppsDraft.counsellor([(name: "Ms Ito", role: "counsellor", people: [])]), .init(name: "Ms Ito", to: "Ms Ito"))
        XCTAssertNil(AppsDraft.counsellor([(name: "Ana", role: "", people: [])]))
    }

    func testTheAskIsTheLaptopsWordForWord() {
        let lopez = AppsDraft.Counsellor(name: "Mr Lopez", to: "Mr Lopez <l.lopez@school.org>")
        XCTAssertEqual(AppsDraft.ask(step: "tell", title: "Tell your counsellor about Northwestern", school: "Northwestern", result: "deferred", round: "ed", counsellor: lopez),
                       "An email: Tell my college counsellor, Mr Lopez, my Northwestern Early Decision result: I was deferred to regular decision. Thank them for their help and say what I'm doing next. Start with a first line \"To: Mr Lopez <l.lopez@school.org>\" (who it is for); I'll send it myself.")
        XCTAssertEqual(AppsDraft.ask(step: "tell", title: "Tell your counsellor and recommenders about NU", school: "NU", result: "admitted", round: "ed", counsellor: nil),
                       "An email: Tell my counsellor and my recommenders my NU Early Decision result: I was admitted. Thank them for their help. Start with a first line \"To: my counsellor and recommenders\" (who it is for); I'll fill in the address and send it myself.")
        XCTAssertEqual(AppsDraft.ask(step: "midyear", title: "Ask for midyear grades", school: "NU", result: "deferred", round: "", counsellor: lopez),
                       "An email: Ask my college counsellor, Mr Lopez, to send NU my midyear grades when they are in (NU: I was deferred to regular decision). Start with a first line \"To: Mr Lopez <l.lopez@school.org>\" (who it is for); I'll send it myself.")
        XCTAssertEqual(AppsDraft.ask(step: "tell", title: "Tell your counsellor", school: "NU", result: "", round: "rd", counsellor: nil),
                       "An email: Tell my college counsellor about my NU regular decision result. Start with a first line \"To: my counsellor\" (who it is for); I'll fill in the address and send it myself.")
        XCTAssertNil(AppsDraft.ask(step: "loci", title: "Write the letter", school: "NU", result: "deferred", round: "ed", counsellor: nil))
    }

    func testWhichStepsGetWhichButton() {
        XCTAssertTrue(AppsDraft.drafts(step: "tell"))
        XCTAssertTrue(AppsDraft.drafts(step: "midyear"))
        XCTAssertFalse(AppsDraft.drafts(step: "loci"))
        XCTAssertFalse(AppsDraft.drafts(step: nil))
        XCTAssertTrue(AppsDraft.letter(step: "loci", result: "deferred"))
        XCTAssertTrue(AppsDraft.letter(step: "loci", result: "waitlisted"))
        XCTAssertFalse(AppsDraft.letter(step: "loci", result: "admitted"), "the facts only while deferred or waitlisted")
        XCTAssertFalse(AppsDraft.letter(step: "tell", result: "deferred"))
    }

    func testATasksStepIsRead() throws {
        let text = """
        tasks:
          - {id: nu01, title: Write a letter of continued interest to NU, due: 2026-12-20, step: loci}
          - id: nu02
            title: Tell your counsellor about NU
            step: tell
          - {id: nu03, title: Essays}
        """
        let p = try TaskFile.parse(text, file: "schools/nu/tasks.yaml", workstream: "nu")
        XCTAssertEqual(p.tasks.map(\.step), ["loci", "tell", nil])
    }
}
