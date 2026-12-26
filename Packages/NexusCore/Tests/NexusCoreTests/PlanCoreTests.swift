import XCTest
@testable import NexusCore

/// Planning through the laptop's rules (PlanCore.swift): the shared cases, a snapshot made in code, and one still held after a change.
final class PlanCoreTests: XCTestCase {
    private var dir: URL!
    override func setUp() { dir = FileManager.default.temporaryDirectory.appendingPathComponent("nexus-plan-\(UUID().uuidString)") }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    private func put(_ rel: String, _ text: String) throws {
        let u = dir.appendingPathComponent(rel)
        try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: u, atomically: true, encoding: .utf8)
    }

    /// planning/cases.json: Today, five days of the Planner, Find time and every lens, as the laptop's core has them.
    func testTheSharedCases() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/shared/planning/cases.json")
        let c = try JSONValue.parse(String(contentsOf: file, encoding: .utf8))
        for (rel, text) in c["files"]?.object ?? [] { try put(rel, text.string ?? "") }
        let read = DataFolder.load(dir)
        var made = read
        made.tasks = read.tasks // set by hand: planned from the tasks as they are, not from the files
        XCTAssertNotNil(read.plan)
        XCTAssertNil(made.plan)
        for k in c["cases"]?.array ?? [] {
            for s in [read, made] { try check(k, s, (s.plan == nil ? "made: " : "") + (k["name"]?.string ?? "")) }
        }
    }

    private func check(_ k: JSONValue, _ s: Snapshot, _ name: String) throws {
        func n(_ f: String) -> Int { Int(k[f]?.number ?? 0) }
        func str(_ v: [String]) -> JSONValue { .array(v.map { .string($0) }) }
        func num(_ v: Int) -> JSONValue { .number(Double(v)) }
        func titles(_ v: [NexusTask]) -> JSONValue { str(v.map(\.title)) }
        func span(_ v: TodayPlan.Span) -> [JSONValue] { [num(v.start), num(v.end)] }
        XCTAssertEqual([n("from"), n("to")], [TodayPlan.dayFrom, TodayPlan.dayTo])
        func events(_ d: String) -> [TodayPlan.Span] {
            (k["events"]?[d]?.array ?? []).map { TodayPlan.Span(Int($0.array?[0].number ?? 0), Int($0.array?[1].number ?? 0)) }
        }
        let today = k["today"]?.string ?? "", now = n("now")
        var s = s
        s.daysOff = Set((k["off"]?.array ?? []).compactMap(\.string))
        let p = Planning(s, today: today, dayStart: n("dayStart"))
        let v = TodayPlan.day(p, now: now, events: events)
        let start = Days.add(today, -1)
        let w = WeekPlan.week(p, start: start, now: now, days: 5, events: events)
        var got: [String: JSONValue] = [:]
        got["list"] = titles(v.list)
        got["done"] = titles(v.done)
        got["estLeft"] = num(v.estLeft)
        got["freeLeft"] = num(v.freeLeft)
        got["gaps"] = .array(v.gaps.map { .array(span($0)) })
        got["next"] = v.next.map { .string($0.title) } ?? .null
        got["suggestions"] = .array(v.suggestions.map { .array([.string($0.title)] + span($0.span)) })
        got["keyDates"] = .array(v.keyDates.map { .array([.string($0.task.title), num($0.days)]) })
        got["slipped"] = .array(v.slipped.map { str([$0.task.title, $0.was, $0.late ? "late" : "carry"]) })
        got["sometime"] = titles(v.sometime)
        got["dueFromOthers"] = titles(v.dueFromOthers)
        got["lanes"] = .array(w.lanes.map { l in .array([l.workstream.map { .string($0) } ?? .null, .array(l.days.map { num($0.count) })]) })
        got["bank"] = titles(w.bank)
        got["bankSlipped"] = titles(w.bank.filter { w.slipped.contains($0.id) })
        got["findTime"] = .array(WeekPlan.findTime(p, start: start, now: now, minutes: 240, days: 5, events: events).map { .array([.string($0.day)] + span($0.span)) })
        let e = k["expect"]
        for (part, value) in got { XCTAssertEqual(value.text, e?[part]?.text, "\(name): \(part)") }
        let t = e?["tomorrow"]
        XCTAssertEqual(titles(v.tomorrow.list).text, t?["list"]?.text, name)
        XCTAssertEqual([v.tomorrow.planned, v.tomorrow.free], [Int(t?["planned"]?.number ?? -1), Int(t?["free"]?.number ?? -1)], name)
        XCTAssertEqual(v.tomorrow.longest.map { JSONValue.array(span($0)).text }, t?["longest"]?.text, name)
        XCTAssertEqual(w.days.count, e?["week"]?.array?.count, name)
        for (d, x) in zip(w.days, e?["week"]?.array ?? []) {
            XCTAssertEqual(d.date, x["date"]?.string, name)
            XCTAssertEqual(titles(d.planned).text, x["planned"]?.text, "\(name): \(d.date)")
            XCTAssertEqual(titles(d.deadlines).text, x["deadlines"]?.text, "\(name): \(d.date)")
            XCTAssertEqual([d.load, d.free], [Int(x["load"]?.number ?? -1), Int(x["free"]?.number ?? -1)], "\(name): \(d.date)")
            XCTAssertEqual(d.past, x["past"]?.bool, name)
            if !d.past { XCTAssertEqual(p.dayRows(on: d.date), d.planned, "a day on its own is the Planner's") }
        }
        XCTAssertEqual(e?["lenses"]?.object?.count, Planning.Lens.allCases.count, name)
        for l in Planning.Lens.allCases { XCTAssertEqual(titles(p.tasks(l)).text, e?["lenses"]?[TaskLenses.name(l)]?.text, "\(name): \(l)") }
        // the ones asked for alone are the same lists
        XCTAssertEqual(p.todayPlan, v.list)
        XCTAssertEqual(TodayPlan.slipped(p), v.slipped)
        XCTAssertEqual(p.keyDates, v.keyDates.map(\.task))
        XCTAssertEqual(p.dueFromOthers(on: today), v.dueFromOthers)
        XCTAssertEqual(p.bank, w.bank)
    }

    /// A load after one file changed gives the new answer, and the snapshot from before it still gives its own.
    func testASnapshotAnswersFromItsOwnFiles() throws {
        let day = "2026-11-20"
        func list(_ s: Snapshot) -> [String] { Planning(s, today: day).todayPlan.map(\.title) }
        try put("nexus.yaml", "nexus: 2\n")
        try put("classes/chem/workstream.yaml", "id: chem\nname: Chemistry\n")
        try put("classes/chem/tasks.yaml", "tasks:\n  - {id: a, title: One, plan: ['2026-11-20']}\n")
        try put("inbox.yaml", "tasks:\n  - title: No id\n    plan: ['2026-11-20']\n")
        let first = DataFolder.load(dir)
        XCTAssertEqual(list(first), ["One", "No id"])
        XCTAssertTrue(DataFolder.load(dir).plan?.index === first.plan?.index, "nothing changed: the same index")
        try put("classes/chem/tasks.yaml", "tasks:\n  - {id: b, title: New, plan: ['2026-11-20']}\n  - {id: a, title: One, plan: ['2026-11-20']}\n")
        let second = DataFolder.load(dir)
        XCTAssertEqual(list(second), ["New", "One", "No id"])
        XCTAssertEqual(list(first), ["One", "No id"], "the one before is as it was")
        // a new subject has its place in the file order, before the Inbox
        try put("classes/bio/workstream.yaml", "id: bio\nname: Biology\n")
        try put("classes/bio/tasks.yaml", "tasks:\n  - {id: c, title: Cells, due: 2026-11-19}\n")
        try put("inbox.yaml", "tasks:\n  - {id: d, title: Late too, due: 2026-11-19}\n")
        let third = DataFolder.load(dir)
        XCTAssertEqual(Planning(third, today: day).slipped.map(\.title), ["Cells", "Late too"])
        // a file that stops parsing is left out, here as in the snapshot; and it is back when it is mended
        try put("classes/chem/tasks.yaml", "tasks: [a, b\n")
        XCTAssertEqual(list(DataFolder.load(dir)), [])
        try put("classes/chem/tasks.yaml", "tasks:\n  - {id: a, title: One, plan: ['2026-11-20']}\n")
        XCTAssertEqual(list(DataFolder.load(dir)), ["One"])
        try FileManager.default.removeItem(at: dir.appendingPathComponent("classes/chem"))
        XCTAssertEqual(list(DataFolder.load(dir)), [])
    }

    /// The order files are read in is the laptop's walk: folder by folder by name, so "classes" comes before "classes-old".
    func testFileOrder() {
        XCTAssertEqual(PlanKeeper.inOrder(["zed/a/tasks.yaml", "classes-old/b/tasks.yaml", "inbox.yaml", "classes/b/tasks.yaml", "classes/a/tasks.yaml"]),
                       ["classes/a/tasks.yaml", "classes/b/tasks.yaml", "classes-old/b/tasks.yaml", "inbox.yaml", "zed/a/tasks.yaml"])
    }
}
