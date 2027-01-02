import XCTest
@testable import NexusCore

/// "Ask next time" (the laptop's core asknext.rs and backend asknext.rs): the same words and rules, on a folder of made-up people.
final class AskNextTests: XCTestCase {
    private var dir: URL!
    private let today = "2026-10-28"

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("ask-next-\(UUID().uuidString)")
        try put("nexus.yaml", "nexus: 2\n")
        try put("people/group.yaml", "label: People\nkind: person\n")
        try put("people/theo/workstream.yaml", "id: theo\nname: Theo\nstatus: active\npeople: [Theo Fenwick, theo@example.com]\n")
        try put("people/theo/tasks.yaml", "tasks:\n- title: Roll number\n  id: p1\n  ask: Theo Fenwick\n  added: 2026-10-20\n")
        try put("inbox.yaml", """
        tasks:
        - title: Ask Papa about the visa
          id: a1
          ask: Papa
        - title: Blood test results
          id: a2
          ask: Dr Shah
          due: 2026-10-30
        - title: Old one
          id: a3
          ask: Papa
          done: 2026-10-27
        - title: Milk
          id: m1
        - title: One day
          id: a4
          ask: Papa
          someday: true
        - title: The car
          id: a5
          ask: Mama

        """)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    private func put(_ rel: String, _ text: String) throws {
        let u = dir.appendingPathComponent(rel)
        try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: u, atomically: true, encoding: .utf8)
    }
    private func text(_ rel: String) -> String { (try? String(contentsOf: dir.appendingPathComponent(rel), encoding: .utf8)) ?? "" }
    private func book(_ brain: [(name: String, text: String)] = []) -> AskNext.Book {
        AskNext.Book(people: [.init(id: "theo", name: "Theo", aliases: [], parked: false, yaml: text("people/theo/workstream.yaml"))], brain: brain)
    }
    private func event(_ title: String, _ day: String, _ minute: Int? = 600, people: [String] = []) -> AskNext.Event {
        .init(title: title, people: people, day: day, minute: minute)
    }

    /// the laptop's own cases (asknext.rs `the_line_leaves_out_who`)
    func testTheLineLeavesOutWho() {
        for (t, who, want) in [
            ("Ask Papa about the visa", "Papa", "About the visa"), ("ask papa if he can drive", "Papa", "If he can drive"), ("Ask my dad about money", "dad", "About money"),
            ("Blood test results", "Dr Shah", "Blood test results"), ("Ask him whether it is on", "Papa", "Whether it is on"), ("Ask about the visa", "Papa", "About the visa"),
            ("Ask Papadopoulos about it", "Papa", "Ask Papadopoulos about it"), ("Ask Papa", "Papa", "Ask Papa"), ("", "Papa", ""),
        ] { XCTAssertEqual(AskNext.line(t, who: who), want, t) }
    }

    func testItWaitsOutOfEveryListButItsOwn() {
        let s = DataFolder.load(dir)
        let p = Planning(s, today: today)
        func ids(_ l: Planning.Lens) -> [String] { TaskLenses.rows(p, l).map(\.id) }
        XCTAssertEqual(Set(p.open.map(\.id)), ["a2", "m1"], "one with a deadline is an ordinary task as well")
        XCTAssertEqual(p.openCount(nil), 2)
        XCTAssertEqual(p.openCount("theo"), 0)
        XCTAssertEqual(p.top(of: "theo"), [], "nor on a page's own list")
        XCTAssertFalse(p.top(of: nil).contains { $0.id == "a1" }, "nor in To sort")
        XCTAssertEqual(ids(.asks), ["a2", "a5", "a1", "p1"], "by person")
        XCTAssertEqual(ids(.all), ["a2", "m1"])
        XCTAssertEqual(ids(.noDate), ["m1"])
        XCTAssertEqual(ids(.someday), ["a4"])
        XCTAssertEqual(ids(.done), ["a3"])
        XCTAssertEqual(Planning.Lens(laptopId: "asks"), .asks)
    }

    func testWhoseItIs() {
        let s = DataFolder.load(dir)
        let all = AskNext.waiting(s, book([("Papa", "---\nkind: person\naliases: [Dad]\n---\n\n# Papa\n")]))
        XCTAssertEqual(all.map(\.who), ["Papa", "Dr Shah", "Mama", "Theo"], "the page's own name, not the one written")
        XCTAssertEqual(all.last?.ws, "theo")
        XCTAssertTrue(all[0].names.contains("Dad"), "another name from their Brain page")
        XCTAssertEqual(AskNext.waiting(s, book(), ws: "theo", names: ["Theo"]).map(\.id), ["p1"])
        XCTAssertEqual(AskNext.waiting(s, book(), ws: nil, names: ["Papa", "Dad"]).map(\.id), ["a1"], "not the done one, nor Someday's")
        XCTAssertEqual(AskNext.waiting(s, book(), ws: nil, names: ["Theo"]).map(\.id), [], "his page has it")
    }

    func testOnlyTheNextEventWithThem() {
        let w = AskNext.waiting(DataFolder.load(dir), book())
        func who(_ e: AskNext.Event, _ all: [AskNext.Event], at now: Int = 700) -> [String] {
            AskNext.at(e, among: all, w, today: today, nowMinute: now).map(\.who)
        }
        let first = event("Lunch with Papa", "2026-10-29"), second = event("Call Papa", "2026-10-30")
        XCTAssertEqual(who(first, [first, second]), ["Papa"])
        XCTAssertEqual(who(second, [first, second]), [], "the one before it is the next time")
        XCTAssertEqual(who(second, [event("Papadopoulos", "2026-10-29"), second]), ["Papa"], "whole words")
        // one that began today was this time; one still to come today is next, and today's own always shows
        let begun = event("Breakfast with Papa", today, 480), later = event("Dinner with Papa", today, 1200)
        XCTAssertEqual(who(first, [begun, first]), ["Papa"])
        XCTAssertEqual(who(first, [later, first]), [])
        XCTAssertEqual(who(begun, [begun, later]), ["Papa"])
        XCTAssertEqual(who(event("Breakfast with Papa", "2026-10-27"), []), [], "past")
        XCTAssertEqual(who(event("Project", "2026-10-29", people: ["Theo Fenwick"]), []), ["Theo"], "by who is invited")
    }

    func testTheNoticesLine() throws {
        var s = DataFolder.load(dir)
        let meet = event("Lunch with Papa", "2026-10-29", 780)
        func line() -> String? { AskNext.notice(AskNext.at(meet, among: [meet], AskNext.waiting(s, book()), today: today, nowMinute: 0)) }
        XCTAssertEqual(line(), "Ask Papa about the visa")
        _ = try TaskEditor(root: dir).setTitle(try XCTUnwrap(s.tasks["a1"]), "The visa", in: s)
        s = DataFolder.load(dir)
        XCTAssertEqual(line(), "Ask Papa: The visa")
        _ = try TaskEditor(root: dir).setAsk(try XCTUnwrap(s.tasks["m1"]), "Papa", in: s)
        s = DataFolder.load(dir)
        XCTAssertEqual(line(), "2 things to ask Papa")
        XCTAssertNil(AskNext.notice([]))

        // on the meeting's own notice, and on no other
        var on = ReminderSettings()
        on.on = true
        let events = [ReminderEvent(id: "a", title: "Lunch with Papa", day: "2026-10-29", minute: 780, hasAlarm: false),
                      ReminderEvent(id: "b", title: "Dentist", day: "2026-10-29", minute: 900, hasAlarm: false)]
        let made = Reminders.plan(s, today: today, nowMinute: 0, events: events, settings: on, asks: AskNext.waiting(s, book()), met: [meet])
        let told = made.filter { $0.kind == .event }
        XCTAssertEqual(told.map { $0.body.hasSuffix("\n2 things to ask Papa") }, [true, false])
        XCTAssertFalse(made.contains { $0.taskIds.contains("a1") }, "no notice of its own")
    }

    func testSetAndClear() throws {
        var s = DataFolder.load(dir)
        let was = text("inbox.yaml")
        _ = try TaskEditor(root: dir).setAsk(try XCTUnwrap(s.tasks["m1"]), "  Ms Sutton ", in: s)
        s = DataFolder.load(dir)
        XCTAssertEqual(s.tasks["m1"]?.ask, "Ms Sutton")
        XCTAssertEqual(s.tasks["m1"]?.isQuietAsk, true)
        _ = try TaskEditor(root: dir).setAsk(try XCTUnwrap(s.tasks["m1"]), nil, in: s)
        // (the core writes its own indent on the first change)
        func lines(_ t: String) -> [String] { t.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) } }
        XCTAssertEqual(lines(text("inbox.yaml")), lines(was))
    }

    /// what the core reads of a line; one older than `ask` gives a plain task
    func testCapture() {
        let f = CaptureParse.facts(.object([("ask", .string("Papa"))]))
        XCTAssertEqual(f.ask, "Papa")
        XCTAssertNil(CaptureParse.facts(.object([])).ask)
        XCTAssertEqual(CaptureSpan.Kind(rawValue: "ask"), .ask)
        var p = CaptureParsed(kind: .task)
        p.facts = f
        XCTAssertEqual(CaptureParse.chips(p, landing: nil, today: today).map(\.text), ["Waits for next time with Papa"])
    }
}
