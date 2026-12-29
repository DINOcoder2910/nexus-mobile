@testable import NexusCore
import XCTest

/// Home's Needs you and Coming up (HomeNeeds.swift, HomeComing.swift), on the laptop's own cases (NeedsYou.tsx, Home.tsx, home.rs).
final class HomeNeedsTests: XCTestCase {
    private func json(_ s: String) throws -> JSONValue { try JSONValue.parse(s) }

    func testNothingWaits() {
        XCTAssertEqual(HomeNeeds.rows(.init()), [])
    }

    func testTheOrder() throws {
        var i = HomeNeeds.Input()
        i.home = try json(#"{"dueToday":1,"dueNames":["Integration worksheet"],"slipped":5,"apps":{"count":8,"next":{"name":"Northwestern","days":5}},"waits":{"quiet":[{"title":"x"}]}}"#)
        i.side = try json(#"{"counts":{"recordings":2},"groups":[{"subjects":[{"id":"ch","name":"Chemistry HL","studyDue":3},{"id":"es","name":"Spanish","studyDue":9}]}]}"#)
        i.inbox = ["Sign the field trip permission slip", "Reply to the robotics club email", "Chem lab write-up", "Buy a stapler"]
        i.replies = [.init(mail: true, from: "Ms Rao"), .init(mail: false, from: "Maths AA HL"), .init(mail: true, from: "Ms Rao")]
        i.confirm = [.init(from: "mail", title: "Redox worksheet", dated: true), .init(from: "schoology", title: "Quiz", dated: true)]
        i.asks = ["Which paper size?", "Keep the old photos?"]
        i.morning = .draft
        i.slipped = ["Old essay"]
        let rows = HomeNeeds.rows(i)
        // what slipped and the waits gone quiet are on the sky by day
        XCTAssertEqual(rows.map(\.id), ["morning", "due", "reply", "confirm", "projects", "apps", "inbox", "cards", "recordings"])
        func row(_ id: String) -> HomeNeeds.Row { rows.first { $0.id == id }! }
        XCTAssertEqual(row("due").title, "1 due today")
        XCTAssertEqual(row("reply").sub, "2 emails and 1 chat: Ms Rao, Maths AA HL")
        XCTAssertEqual(row("confirm").title, "2 deadlines to confirm")
        XCTAssertEqual(row("confirm").sub, "from Mail, Schoology: Redox worksheet, Quiz")
        XCTAssertEqual(row("projects").sub, "Which paper size? and 1 more")
        XCTAssertEqual(row("apps").title, "Application due in 5 days")
        XCTAssertEqual(row("apps").sub, "Northwestern, and 7 more open")
        XCTAssertEqual(row("inbox").title, "4 in the Inbox to file")
        XCTAssertEqual(row("inbox").sub, "Sign the field trip permission slip, Reply to the robotics club email and 2 more")
        XCTAssertEqual(row("inbox").does, "File them")
        XCTAssertEqual(row("cards").sub, "Spanish 9, Chemistry HL 3")
        XCTAssertEqual(HomeNeeds.mostCards(i.side), "es")
        i.night = true
        XCTAssertEqual(HomeNeeds.rows(i).first?.title, "1 slipped from earlier days")
    }

    func testTheClass() throws {
        var i = HomeNeeds.Input()
        i.home = try json(#"{"dueToday":1,"dueNames":["A"]}"#)
        i.school = try json(#"{"today":"2026-12-28","ended":{"ws":{"id":"ch","name":"Chemistry HL"},"day":"2026-12-28","start":"09:00","end":"10:00","unit":{"code":"R3.2","title":"Electron transfer reactions","status":"partial"}}}"#)
        var rows = HomeNeeds.rows(i)
        XCTAssertEqual(rows.map(\.id), ["class", "due"])
        XCTAssertEqual(rows[0].text, "Chemistry HL ended at 10am")
        XCTAssertEqual(rows[0].sub, "Taught: Electron transfer reactions")
        XCTAssertEqual(rows[0].does, "Mark covered")
        // an exam today leads the page instead
        i.paperToday = true
        XCTAssertEqual(HomeNeeds.rows(i).map(\.id), ["due"])
        i.paperToday = false
        // the next one stands last, and tomorrow's only with something due for it
        i.school = try json(#"{"today":"2026-12-28","next":{"ws":{"id":"m","name":"Maths AA HL"},"day":"2026-12-29","start":"11:00","homework":[{"id":"a","title":"Worksheet"},{"id":"b","title":"Quiz"}]}}"#)
        rows = HomeNeeds.rows(i)
        XCTAssertEqual(rows.map(\.id), ["due", "class"])
        XCTAssertEqual(rows[1].text, "Maths AA HL tomorrow at 11am")
        XCTAssertEqual(rows[1].sub, "Worksheet and 1 more due for it")
        i.school = try json(#"{"today":"2026-12-28","next":{"ws":{"id":"m","name":"Maths AA HL"},"day":"2026-12-29","start":"11:00","homework":[]}}"#)
        XCTAssertEqual(HomeNeeds.rows(i).map(\.id), ["due"])
    }

    func testConfirmAndClip() {
        var i = HomeNeeds.Input()
        i.linked = 1
        XCTAssertEqual(HomeNeeds.rows(i).first?.title, "A deadline met a task you already had")
        i.confirm = [.init(from: "sweep", title: "Ask about the trip", dated: false)]
        XCTAssertEqual(HomeNeeds.rows(i).first?.title, "1 thing to confirm")
        XCTAssertEqual(HomeNeeds.clip("Lab report — draft two"), "Lab report")
        XCTAssertEqual(HomeNeeds.clip("A title that runs on well past the forty letters it may have"), "A title that runs on well past the…")
        XCTAssertEqual(HomeNeeds.rows({ var m = HomeNeeds.Input(); m.morning = .kept("07:10"); return m }()).first?.does, "Undo")
    }

    func testHowManyStand() throws {
        var i = HomeNeeds.Input()
        i.home = try json(#"{"dueToday":1,"dueNames":["A"],"apps":{"count":1,"next":{"name":"B","days":0}}}"#)
        i.side = try json(#"{"counts":{"recordings":1},"groups":[{"subjects":[{"id":"ch","name":"Chemistry HL","studyDue":1}]}]}"#)
        i.inbox = ["C"]; i.asks = ["D?"]; i.confirm = [.init(from: "mail", title: "E", dated: true)]; i.replies = [.init(mail: true, from: "F")]
        let rows = HomeNeeds.rows(i)
        XCTAssertEqual(rows.count, 8)
        XCTAssertEqual(HomeNeeds.shown(rows, all: false, open: nil).count, 6)
        XCTAssertEqual(HomeNeeds.shown(rows, all: false, open: "recordings").map(\.id).last, "recordings")
        XCTAssertEqual(HomeNeeds.shown(rows, all: true, open: nil).count, 8)
    }

    // MARK: Coming up

    private func task(_ id: String, _ title: String, due: String, key: Bool = false) -> NexusTask {
        var t = NexusTask(id: id, title: title, file: "inbox.yaml", workstream: nil)
        t.due = due
        t.key = key
        return t
    }

    func testTheSevenDays() {
        let all = [task("a", "Redox problem set 6", due: "2026-12-28"), task("b", "Unit test on bonding", due: "2026-12-28", key: true),
                   task("c", "Meeting with Mr Lopez", due: "2026-12-30"), task("d", "Too far", due: "2027-01-04")]
        let days = HomeComing.days(today: "2026-12-27", due: { day in all.filter { $0.due == day } }, events: { day in
            day == "2026-12-30" ? [.init(id: "e1", title: "meeting with  Mr Lopez", start: 630), .init(id: "e2", title: "Weekend trip", start: nil)] : []
        })
        XCTAssertEqual(days.map(\.date), ["2026-12-28", "2026-12-30"], "only the days with something, seven ahead")
        XCTAssertEqual(days.map(\.name), ["Tomorrow", "Wed"])
        XCTAssertEqual(days[1].short, "30 Dec")
        XCTAssertEqual(days[0].things.map(\.title), ["Unit test on bonding", "Redox problem set 6"], "the starred first")
        // a task and an event of the same name are one thing, with the event's time
        XCTAssertEqual(days[1].things.map(\.id), ["task-c", "event-e2"])
        XCTAssertEqual(days[1].things.map(\.after), ["10:30am", "all day"])
    }

    func testHowManyOnALine() {
        let short = (0..<4).map { HomeComing.Thing(id: "\($0)", title: "Tutoring", at: "5pm") }
        XCTAssertEqual(HomeComing.onLine(short, width: 460), 3, "never more than three")
        XCTAssertEqual(HomeComing.onLine(short, width: 220), 2)
        XCTAssertEqual(HomeComing.onLine([.init(id: "a", title: String(repeating: "x", count: 80))], width: 100), 1, "one always shows")
        XCTAssertEqual(HomeComing.onLine([], width: 100), 0)
    }

    func testKeyDates() throws {
        XCTAssertEqual([-2, -1, 0, 1, 6].map(HomeComing.inDays), ["2 days late", "1 day late", "today", "tomorrow", "in 6 days"])
        XCTAssertEqual(HomeComing.later(try json(#"{"apps":{"next":{"name":"Oberlin","days":20}}}"#))?.days, 20)
        XCTAssertNil(HomeComing.later(try json(#"{"apps":{"next":{"name":"Oberlin","days":7}}}"#)))
    }
}
