import XCTest
@testable import NexusCore

/// A person's page must match names and read Brain pages as the laptop's waitreply.rs and brain.rs do.
final class PersonPageTests: XCTestCase {
    func testNamesMatchByWholeWordsWithoutTitles() {
        XCTAssertEqual(PersonPage.nameWords("Ms Rivera"), ["rivera"])
        XCTAssertEqual(PersonPage.nameWords("Dr. J Smith"), ["smith"])
        XCTAssertEqual(PersonPage.nameWords("Mr"), [])
        let lopez = PersonPage.nameWords("Mr Lopez")
        XCTAssertTrue(PersonPage.isPerson(lopez, "Mr. Lopez"))
        XCTAssertTrue(PersonPage.isPerson(lopez, "Lopez"))
        XCTAssertTrue(PersonPage.isPerson(lopez, "l.lopez@school.org"))
        XCTAssertFalse(PersonPage.isPerson(lopez, "Lopezz"))
        XCTAssertFalse(PersonPage.isPerson(PersonPage.nameWords("Ana"), "Diana"))
        XCTAssertFalse(PersonPage.isPerson([], "Anyone"))
        XCTAssertTrue(PersonPage.matches(["Counsellor", "Mr Lopez"], "lopez"))
        XCTAssertFalse(PersonPage.matches(["Mr Lopez"], "Ms Chen"))
    }

    func testTheNextMeetingIsTheSoonestStillToComeThatNamesThem() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func at(_ hours: Double) -> Date { now.addingTimeInterval(hours * 3600) }
        let events: [PersonPage.Meeting] = [
            .init(title: "Coffee with Ms Lee", people: [], start: at(-3), end: at(-2)),
            .init(title: "Leeds trip", people: [], start: at(1), end: at(5)),
            .init(title: "College list", people: ["Joan Lee", "Murtaza"], start: at(48), end: at(49)),
            .init(title: "Lee: drafts", people: [], start: at(24), end: at(25)),
            .init(title: "Chemistry", people: [], start: at(2), end: at(3)),
        ]
        XCTAssertEqual(PersonPage.next(events, names: ["Ms Lee"], now: now), 3, "the soonest to come by its title, never an event that's over or Leeds")
        XCTAssertEqual(PersonPage.next(Array(events.prefix(3)), names: ["Ms Lee"], now: now), 2, "an attendee names her")
        XCTAssertNil(PersonPage.next(events, names: ["Mr Lopez"], now: now))
        XCTAssertNil(PersonPage.next(events, names: [], now: now))
    }

    func testTheyOweOpenTasksWaitingOnThem() {
        func task(_ id: String, on: String?, since: String?, done: Bool = false) -> NexusTask {
            var t = NexusTask(id: id, title: id.uppercased(), file: "inbox.yaml", workstream: nil)
            t.waitingOn = on
            t.waitingSince = since
            t.done = done
            return t
        }
        let tasks = [
            task("b", on: "Mr. Lopez", since: "2026-12-03"),
            task("a", on: "Lopez", since: "2026-11-28"),
            task("c", on: "Ms Chen", since: "2026-11-01"),
            task("d", on: "Mr Lopez", since: "2026-11-20", done: true),
            task("e", on: nil, since: nil),
            task("f", on: "l.lopez@school.org", since: nil),
        ]
        XCTAssertEqual(PersonPage.theyOwe(tasks, names: ["Mr Lopez"]).map(\.id), ["a", "b", "f"])
        XCTAssertEqual(PersonPage.theyOwe(tasks, names: ["Ms Chen"]).map(\.id), ["c"])
        XCTAssertEqual(PersonPage.theyOwe(tasks, names: ["Ana"]).map(\.id), [])
    }

    /// The card's "Waiting on <name>" calls them as the laptop's Person.tsx does: a title keeps the whole name, else the first name.
    func testWaitingOnCallsThemByName() {
        XCTAssertEqual(PersonPage.waitingHeading("Ms Rivera"), "Waiting on Ms Rivera")
        XCTAssertEqual(PersonPage.waitingHeading("Mr. Lopez"), "Waiting on Mr. Lopez")
        XCTAssertEqual(PersonPage.waitingHeading("Coach Dale"), "Waiting on Coach Dale")
        XCTAssertEqual(PersonPage.waitingHeading("Ana Lopez"), "Waiting on Ana")
        XCTAssertEqual(PersonPage.waitingHeading(" Ana "), "Waiting on Ana")
        XCTAssertEqual(PersonPage.callThem(""), "")
    }

    func testLastContactWords() {
        XCTAssertEqual(PersonPage.ago("2026-12-07", today: "2026-12-07"), "Today")
        XCTAssertEqual(PersonPage.ago("2026-12-06", today: "2026-12-07"), "Yesterday")
        XCTAssertEqual(PersonPage.ago("2026-12-04", today: "2026-12-07"), "3 days ago")
        XCTAssertEqual(PersonPage.ago("2026-11-20", today: "2026-12-07"), "2 weeks ago")
        XCTAssertEqual(PersonPage.ago("2026-08-01", today: "2026-12-07"), "4 months ago")
    }

    func testBrainPageIsReadAsTheLaptopWritesIt() {
        let text = "---\nkind: person\naliases: [Counsellor, \"Mr. L\"]\n---\n\n# Mr Lopez\n\nCollege counsellor. Likes a draft a day early.\n\n"
            + "## Log\n\n- 2026-12-05: Met about the Northwestern letter (recordings/2026-12-05 Lopez.md)\n- 2026-12-01: Sent the essay\n- no day here\n"
        let b = PersonPage.brain(text, name: "Mr Lopez")
        XCTAssertEqual(b.kind, "person")
        XCTAssertEqual(b.aliases, ["Counsellor", "Mr. L"])
        XCTAssertEqual(b.notes, "College counsellor. Likes a draft a day early.")
        XCTAssertEqual(b.log.count, 3)
        // a filed meeting's line ends with its recording: shown without it, kept apart
        XCTAssertEqual(b.log[0], PersonPage.LogLine(day: "2026-12-05", text: "Met about the Northwestern letter", recording: "recordings/2026-12-05 Lopez.md"))
        XCTAssertEqual(PersonPage.recordingTail("Meeting “Counsellor check-in”: Essays on track. (recordings/2026-12-05 1000 Counsellor)").recording,
                       "recordings/2026-12-05 1000 Counsellor")
        XCTAssertEqual(PersonPage.recordingTail("Lunch (with Sam)").text, "Lunch (with Sam)", "other brackets stay")
        XCTAssertEqual(b.log[1].day, "2026-12-01")
        XCTAssertEqual(b.log[2], PersonPage.LogLine(day: "", text: "no day here"))
        XCTAssertEqual(b.path, "brain/topics/Mr Lopez.md")

        let plain = PersonPage.brain("# Ms Chen\n\nPhysics teacher.\n", name: "Ms Chen")
        XCTAssertEqual(plain.kind, "topic")
        XCTAssertEqual(plain.aliases, [])
        XCTAssertEqual(plain.notes, "Physics teacher.")
        XCTAssertEqual(plain.log, [])

        let logOnly = PersonPage.brain("## Log\n\n- 2026-12-02: Asked about the lab\n", name: "Ms Chen")
        XCTAssertEqual(logOnly.notes, "")
        XCTAssertEqual(logOnly.log.map(\.day), ["2026-12-02"])

        let crlf = PersonPage.brain("---\r\nkind: person\r\naliases: Coach, Mr K\r\n---\r\n# Coach\r\nNotes\r\n\r\n## Log\r\n- 2026-12-03: Practice\r\n", name: "Coach K")
        XCTAssertEqual(crlf.kind, "person")
        XCTAssertEqual(crlf.aliases, ["Coach", "Mr K"])
        XCTAssertEqual(crlf.notes, "Notes")
        XCTAssertEqual(crlf.log, [PersonPage.LogLine(day: "2026-12-03", text: "Practice")])
    }

    func testTheBrainPageIsFoundByNameOrAlias() {
        let files = ["Mr Lopez.md", "Physics.md", ".hidden.md", "Ms Chen (conflict 1).md", "notes.txt"]
        let texts = [
            "Mr Lopez.md": "---\nkind: person\naliases: [Counsellor]\n---\n# Mr Lopez\n",
            "Physics.md": "# Physics\n",
        ]
        var read: [String] = []
        let byName = PersonPage.findBrain(files, names: ["mr lopez"]) { f in read.append(f); return texts[f] }
        XCTAssertEqual(byName?.name, "Mr Lopez")
        XCTAssertEqual(read, ["Mr Lopez.md"], "a page named by its file is read alone")
        XCTAssertEqual(PersonPage.findBrain(files, names: ["Lopez family", "counsellor"]) { texts[$0] }?.name, "Mr Lopez")
        XCTAssertNil(PersonPage.findBrain(files, names: ["Ms Chen"]) { texts[$0] })
        XCTAssertNil(PersonPage.findBrain(files, names: [""]) { texts[$0] })
    }
}
