import XCTest
@testable import NexusCore

/// A person's one timeline and what counts as a meeting with them (the laptop's Person.tsx and person.rs).
final class PersonTimelineTests: XCTestCase {
    func testOneTimelineNewestFirst() throws {
        let v = try JSONValue.parse("""
        {"met":[{"path":"recordings/r1","title":"Essay talk","day":"2026-12-10","gist":"Two drafts"}],
         "meetings":[{"title":"Ms Rao 1:1","day":"2026-12-12","start":"15:00","allDay":false,"recording":null},
                     {"title":"Essay talk","day":"2026-12-10","start":"10:00","allDay":false,"recording":"recordings/r1"}],
         "mail":[{"id":"m1","subject":"","day":"2026-12-15","unread":true,"from":"x"}],
         "chat":{"name":"Rao","last":"2026-12-14"},
         "kept":[{"id":"k","path":"brain/k.md","title":"Mock covers redox","added":"2026-12-12T09:00"}],
         "youOwe":[{"id":"t1","title":"Send the draft","due":"2026-12-20"}],
         "lastContact":{"day":"2026-12-14","how":"WhatsApp"},"next":null}
        """)
        let a = PersonPage.Answer(v)
        XCTAssertEqual(a.youOwe.map(\.title), ["Send the draft"])
        XCTAssertEqual(a.lastHow, "WhatsApp")
        XCTAssertNil(a.nextTitle)
        let sessions = [WorkstreamText.Session(path: "p/2026-12-12 Notes.md", date: "2026-12-12", title: "Notes"), WorkstreamText.Session(path: "p/2026-12-01 First.md", date: "2026-12-01", title: "First")]
        let log = [PersonPage.LogLine(day: "2026-12-10", text: "Met", recording: "recordings/r1"), PersonPage.LogLine(day: "2026-12-11", text: "Asked for a letter")]
        let b = PersonPage.beats(a, device: [.init(title: "ms rao 1:1", day: "2026-12-12", time: "3 PM")], sessions: sessions, kept: a.kept, log: log)
        XCTAssertEqual(b.map(\.title), ["(no subject)", "WhatsApp: Rao", "Ms Rao 1:1", "Mock covers redox", "Asked for a letter", "Essay talk", "First"])
        XCTAssertEqual(b[2].session, "p/2026-12-12 Notes.md")
        XCTAssertEqual(b[2].note, "15:00")
        XCTAssertEqual(Set(b.map(\.id)).count, b.count)
    }

    func testEmptyPartsShareOneLine() {
        XCTAssertEqual(PersonPage.emptyLine("Ana Lopez", theyOwe: false, youOwe: false, last: true, next: false), "Nothing waiting on Ana, nothing you owe them, no meeting booked")
        XCTAssertEqual(PersonPage.emptyLine("Ms Rao", theyOwe: true, youOwe: true, last: false, next: true), "No contact on record")
        XCTAssertNil(PersonPage.emptyLine("Ms Rao", theyOwe: true, youOwe: true, last: true, next: true))
    }

    /// person.rs a_meeting_names_them_as_someone_met, case for case.
    func testAMeetingNamesThemAsSomeoneMet() {
        func met(_ names: [String], _ yes: [String], _ no: [String]) {
            for t in yes { XCTAssertTrue(PersonPage.metIn(t, names: names), "\(t) is a meeting with \(names[0])") }
            for t in no { XCTAssertFalse(PersonPage.metIn(t, names: names), "\(t) is not a meeting with \(names[0])") }
        }
        met(["Mr Lopez", "l.lopez@school.org"],
            ["Meeting with Mr Lopez", "Meeting w/ Mr. Lopez about essays", "Mr Lopez 1:1", "Counselling: Mr Lopez", "Lopez - check-in", "Call with Lopez and Ana", "Mr Lopez", "Coffee with Ana, Mr Lopez"],
            ["Ms Lopez 1:1", "Meeting with Ms Lopez", "Lopez questions", "Mr Lopez's office hours", "Lopezz call", "Meeting with Ana about Lopez", "Call", "Essay deadline"])
        met(["Mom", "Mum"], ["Call Mom", "Lunch with Mom", "Dinner with Mum and Dad", "Mom", "Facetime w/ mom"],
            ["Mom birthday ideas", "Mom's birthday dinner", "Dinner with Mom's friends", "Buy Mom a present", "Ideas for Mom"])
        met(["Ana"], ["Coffee with Ana"], ["Coffee with Diana", "Anatomy review"])
        met(["Ms Brown"], ["Meeting with Ms Brown"], ["Brown University visit", "Meeting with Brown University admissions"])
        met(["Mr Lopez", "Luis"], ["Coffee with Luis", "Luis 1:1"], ["Coffee with Luisa"])
    }
}
