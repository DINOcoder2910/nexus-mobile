import XCTest
@testable import NexusCore

/// His automations as the iPad reads them (the laptop's automate.rs): what starts one and its steps in the laptop's words, the runs of
/// every computer with what Undo would take back, the next time of a timed one, and the switch, which moves `since` so nothing that
/// came in while it was off is done after the fact.
final class AutomationsTests: XCTestCase {
    private let tutor = #"{"id":"tutor-worksheets-ab12cd","name":"Tutor worksheets","words":"when my tutor emails a worksheet, file it and make flashcards","on":true,"when":{"kind":"mail","from":"Ms Rao","about":"worksheet","files":true},"steps":[{"do":"save","subject":"chemistry-hl"},{"do":"flashcards","how":"only the hard ones"},{"do":"tell"}],"made":1000,"since":1000,"extra":"kept"}"#
    private let sunday = #"{"id":"sunday-look-ef34gh","name":"Sunday look","words":"every Sunday at 6 PM tell me the week","on":true,"when":{"kind":"time","at":"18:00","days":["sun"]},"steps":[{"do":"tell"}],"model":"opus","made":1,"since":1}"#
    private var utc: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }
    private func day(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }

    private func items(runs: [String: String] = [:], undone: Set<String> = []) -> [Automations.Item] {
        let files = ["tutor-worksheets-ab12cd.json": tutor, "sunday-look-ef34gh.json": sunday, "broken.json": "{", "Bad Id.json": #"{"id":"Bad Id","when":{}}"#,
                     "sunday-look-ef34gh (conflict iPad 2026-12-21 0815).json": sunday]
        return Automations.list(files: files, runs: runs, undone: undone, now: day("2026-12-21T10:00:00Z"), calendar: utc) { $0 == "chemistry-hl" ? "Chemistry HL" : $0 }
    }

    func testEachInTheLaptopsWords() {
        let l = items()
        XCTAssertEqual(l.map(\.name), ["Sunday look", "Tutor worksheets"], "a broken file and a conflict copy are left out")
        let t = l[1]
        XCTAssertEqual(t.whenWords, "an email from Ms Rao about worksheet with a file comes in")
        XCTAssertEqual(t.stepWords, "File it, flashcards, tell you")
        XCTAssertEqual(t.steps.first?.subject, "Chemistry HL")
        XCTAssertEqual(t.steps[1].how, "only the hard ones")
        XCTAssertNil(t.next, "it waits for a mail, not a time")
        XCTAssertEqual(l[0].whenWords, "every Sunday at 18:00")
        XCTAssertEqual(l[0].next, "2026-12-27 18:00")
        XCTAssertEqual(l[0].model, "opus")
    }

    func testTheOtherWaysToStart() throws {
        func words(_ s: String) throws -> String { Automations.whenWords(try JSONValue.parse(s)) { _ in "Maths AA HL" } }
        XCTAssertEqual(try words(#"{"kind":"mail"}"#), "an email comes in")
        XCTAssertEqual(try words(#"{"kind":"whatsapp","chat":"Physics group","about":"homework"}"#), "Physics group writes on WhatsApp about homework")
        XCTAssertEqual(try words(#"{"kind":"file","subject":"maths"}"#), "a new file lands in Maths AA HL")
        XCTAssertEqual(try words(#"{"kind":"time","at":"07:00","days":"weekdays"}"#), "every weekday at 07:00")
        XCTAssertEqual(try words(#"{"kind":"time","at":"07:00","days":"day"}"#), "every day at 07:00")
        XCTAssertEqual(try words(#"{"kind":"time","at":"09:30","monthday":1}"#), "on day 1 of every month at 09:30")
    }

    func testTheNextTime() throws {
        func next(_ s: String, _ now: String) throws -> String? { Automations.next(try JSONValue.parse(s), after: day(now), utc) }
        // Dec 21 2026 is a Monday
        XCTAssertEqual(try next(#"{"at":"18:00","days":"day"}"#, "2026-12-21T17:59:00Z"), "2026-12-21 18:00")
        XCTAssertEqual(try next(#"{"at":"18:00","days":"day"}"#, "2026-12-21T18:00:00Z"), "2026-12-22 18:00")
        XCTAssertEqual(try next(#"{"at":"07:00","days":"weekdays"}"#, "2026-12-25T08:00:00Z"), "2026-12-28 07:00")
        XCTAssertEqual(try next(#"{"at":"09:30","monthday":31}"#, "2026-12-31T10:00:00Z"), "2027-01-31 09:30")
        XCTAssertNil(try next(#"{"at":"soon","days":"day"}"#, "2026-12-21T17:59:00Z"))
    }

    func testEveryComputersRunsNewestFirstAndWhatUndoTakesBack() {
        let g14 = #"{"upto":1,"runs":[{"id":"r1","at":100,"label":"Old one","fits":true,"did":[{"words":"Added “Old”","change":"c0"}],"left":[]},{"id":"r3","at":300,"label":"Redox worksheet","link":"nexus://mail/1","fits":true,"why":"a worksheet from your tutor","did":[{"words":"Filed Redox.pdf","change":"c1"},{"words":"Made 8 flashcards","change":"c2"},{"words":"Drafted a reply"}],"left":["It names no day"]}]}"#
        let duo = #"{"runs":[{"id":"r2","at":200,"label":"A newsletter","fits":false,"why":"not a worksheet","did":[],"left":[]},{"id":"r4","at":400,"label":"Kinetics","fits":false,"did":[],"left":[],"error":"Claude is busy"}]}"#
        let runs = ["tutor-worksheets-ab12cd-lostconnection.json": g14, "tutor-worksheets-ab12cd-duo.json": duo, "sunday-look-ef34gh-duo.json": #"{"runs":[]}"#]
        let t = items(runs: runs, undone: ["c0", "c2"])[1]
        XCTAssertEqual(t.runs.map(\.id), ["r4", "r3", "r2", "r1"])
        XCTAssertEqual(t.last?.error, "Claude is busy")
        XCTAssertEqual(t.runs[1].standing, ["c1"], "one of its two changes still stands")
        XCTAssertFalse(t.runs[1].undone)
        XCTAssertEqual(t.runs[1].left, ["It names no day"])
        XCTAssertTrue(t.runs[3].undone, "all of it was taken back")
        XCTAssertFalse(t.runs[2].undone, "it changed nothing, so nothing was taken back")
        XCTAssertEqual(items(runs: runs)[1].runs[1].standing, ["c2", "c1"], "the last change is taken back first")
        XCTAssertTrue(items(runs: runs)[0].runs.isEmpty)
    }

    func testTheChangeLogsUndos() {
        let logs = ["{\"id\":\"c1\",\"action\":\"add\"}\n{\"undid\":\"c1\",\"by\":\"ipad\",\"kept\":[]}\n", "not json \"undid\"\n{\"undid\":\"c9\"}"]
        XCTAssertEqual(Automations.undone(logs), ["c1", "c9"])
    }

    func testTheSwitchMovesSinceAndKeepsTheRest() throws {
        let now = day("2026-12-21T10:00:00Z")
        let off = try JSONValue.parse(try XCTUnwrap(Automations.switched(tutor, on: false, now: now)))
        XCTAssertEqual(off["on"]?.bool, false)
        XCTAssertEqual(off["since"]?.number, 1_797_847_200_000)
        XCTAssertEqual(off["extra"]?.string, "kept", "a key the iPad doesn't know stays")
        XCTAssertEqual(off["steps"]?.array?.count, 3)
        XCTAssertEqual(Automations.switched(tutor, on: true, now: now), tutor, "already on: nothing changes, since least of all")
        XCTAssertNil(Automations.switched("{", on: true, now: now))
    }
}
