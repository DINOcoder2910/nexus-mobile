import XCTest
@testable import NexusCore

/// The days a project's stages began and its log as one stream. The stage cases are the laptop's (nexus projects.rs
/// `each_stage_keeps_the_day_it_began`), one for one.
final class ProjectPageTests: XCTestCase {
    private var root: URL!
    private let rel = "projects/waterer/workstream.yaml"
    private let plain = "id: waterer\nname: plant_waterer\nkind: project\n# kept\nstatus: active\nstage: idea\n"

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("project-page-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("projects/waterer"), withIntermediateDirectories: true)
        try "nexus: 2\ngroups:\n  - id: projects\n    label: Projects\n    kind: project\n".write(to: root.appendingPathComponent("nexus.yaml"), atomically: true, encoding: .utf8)
        try plain.write(to: root.appendingPathComponent(rel), atomically: true, encoding: .utf8)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: root) }

    private func text() throws -> String { try String(contentsOf: root.appendingPathComponent(rel), encoding: .utf8) }
    private func days() throws -> [String: String] {
        Dictionary(uniqueKeysWithValues: ProjectStages.days(Projects.standing(try text()).stageDates).map { ($0.stage, $0.day) })
    }
    @discardableResult
    private func set(_ day: String, _ stage: String) throws -> Change {
        let s = DataFolder.load(root)
        return try WorkstreamEditor(root: root).stage(try XCTUnwrap(s.workstreams["waterer"]), stage, today: day, in: s)
    }

    func testEachStageKeepsTheDayItBegan() throws {
        XCTAssertEqual(try days(), [:], "a stage from before this has no day")
        try set("2026-12-04", "designing")
        try set("2026-12-09", "building")
        XCTAssertEqual(try days(), ["designing": "2026-12-04", "building": "2026-12-09"])
        // paused forgets nothing, going on keeps the day it began, and a step back opens what came after it
        try set("2026-12-11", "paused")
        XCTAssertEqual(try days()["building"], "2026-12-09")
        try set("2026-12-12", "building")
        XCTAssertEqual(try days(), ["designing": "2026-12-04", "building": "2026-12-09"])
        try set("2026-12-13", "designing")
        XCTAssertEqual(try days(), ["designing": "2026-12-04"])
        let before = try text()
        let c = try set("2026-12-13", "testing")
        XCTAssertEqual(try days()["testing"], "2026-12-13")
        XCTAssertEqual(c.before, before, "Undo puts both lines back as they were")
        XCTAssertEqual(c.after, try text())
        XCTAssertTrue(before.contains("# kept\n"))
    }

    func testUndoTakesTheLineOutAgain() throws {
        let c = try set("2026-12-04", "designing")
        XCTAssertTrue(try text().contains("stage: designing\nstage_dates: "))
        try TaskEditor(root: root).undo(c)
        XCTAssertEqual(try text(), plain)
    }

    func testStagesOfAVenture() throws {
        let d = try YamlValue.document("venture: v1\nstage: trying\n")
        XCTAssertEqual(ProjectStages.of(d), ProjectStages.venture)
        XCTAssertEqual(ProjectStages.line("idea 2026-12-01, trying 2026-12-05", stages: ProjectStages.venture, to: "learning", today: "2026-12-09"),
                       "idea 2026-12-01, learning 2026-12-09")
        XCTAssertThrowsError(try set("2026-12-04", "live"), "not one of a project's stages") { XCTAssertTrue("\($0)".contains("A stage is one of"), "\($0)") }
    }

    func testTheLine() {
        let dates = "idea 2026-12-01, building 2026-12-13"
        let on = ProjectStages.steps(stage: "building", dates: dates, stages: ProjectStages.usual)
        XCTAssertEqual(on.map(\.stage), ["idea", "designing", "building", "testing", "using", "done"], "Paused isn't on it")
        XCTAssertEqual(on.map(\.at), [.past, .past, .here, .ahead, .ahead, .ahead])
        XCTAssertEqual(on.map(\.day), ["1 December", nil, "since 13 December", nil, nil, nil])
        let held = ProjectStages.steps(stage: "paused", dates: dates + ", paused 2026-12-20", stages: ProjectStages.usual)
        XCTAssertEqual(held.map(\.at), [.past, .past, .held, .ahead, .ahead, .ahead])
        XCTAssertEqual(held[2].day, "13 December")
        XCTAssertEqual(ProjectStages.steps(stage: nil, dates: nil, stages: ProjectStages.usual).first?.at, .here)
    }

    func testMilestone() throws {
        let s = DataFolder.load(root), w = try XCTUnwrap(s.workstreams["waterer"])
        _ = try WorkstreamEditor(root: root).milestone(w, goal: "Keep a pot wet", next: "Runs three days", due: "2027-01-08", in: s)
        var now = Projects.standing(try text())
        XCTAssertEqual([now.goal, now.next, now.nextDue, now.stage], ["Keep a pot wet", "Runs three days", "2027-01-08", "idea"])
        _ = try WorkstreamEditor(root: root).milestone(w, goal: "Keep a pot wet", next: " ", due: "2027-01-08", in: s)
        now = Projects.standing(try text())
        XCTAssertNil(now.next)
        XCTAssertNil(now.nextDue, "no milestone, no day")
    }

    private func entry(_ day: String, _ title: String, _ kind: String?, by: String? = nil, _ text: String = "") -> Projects.LogEntry {
        .init(path: "projects/waterer/\(day) \(title).md", date: day, title: title, kind: kind, by: by, text: text)
    }

    func testTheStream() {
        let log = [entry("2026-12-28", "Pump", "progress"), entry("2026-12-25", "Jump", "blocker"), entry("2026-12-18", "Bench", "notebook", "![a](files/a%20b.jpg) ![x](https://x.example/y.png) ![z](../z.png)")]
        let decisions = [WorkstreamText.Decision(date: "2026-12-28", text: "Capacitive"), .init(date: nil, text: "Undated")]
        let all = ProjectLog.items(log, decisions, tab: "all")
        XCTAssertEqual(all.map(\.date), ["2026-12-28", "2026-12-28", "2026-12-25", "2026-12-18", nil])
        XCTAssertEqual(all.map(\.kind), ["progress", "decision", "blocker", "notebook", "decision"])
        XCTAssertEqual(all.map(\.opensDay), [true, false, true, true, false], "a day is said once")
        XCTAssertEqual(ProjectLog.items(log, decisions, tab: "decision").count, 2)
        XCTAssertEqual(ProjectLog.items(log, decisions, tab: "blocker").count, 1)
        let t = ProjectLog.tabs(log, decisions: 2)
        XCTAssertEqual(t.tabs.map(ProjectLog.tabName), ["Everything", "Decisions", "Problems", "Engineering notebook", "Photos"])
        XCTAssertEqual(t.more, ["progress"])
        XCTAssertEqual(ProjectLog.photos(log).map(\.path), ["projects/waterer/files/a b.jpg"], "only its own folder's")
        XCTAssertEqual(ProjectLog.tabs([], decisions: 0).tabs, ["all"])
    }

    func testWords() {
        let its = "plant_waterer Claude"
        var w = ProjectLog.words(entry("2026-12-28", "The pump fills 40 ml…", "progress", by: "you", "The pump fills 40 ml in **6 seconds**."), project: "plant_waterer")
        XCTAssertEqual(w, .init(text: "The pump fills 40 ml in **6 seconds**.", more: "", quiet: "progress"), "its first words are its title: said once")
        w = ProjectLog.words(entry("2026-12-18", "Tube holder", "blocker", by: its, "Second size\nfits."), project: "plant_waterer")
        XCTAssertEqual(w, .init(text: "Tube holder", more: "Second size fits.", quiet: "problem, by its Claude"))
        w = ProjectLog.words(.init(date: nil, text: "Capacitive, not metal (\(its))."), project: "plant_waterer")
        XCTAssertEqual(w, .init(text: "Capacitive, not metal", more: "", quiet: "decided, by its Claude"))
        XCTAssertEqual(ProjectLog.words(.init(date: nil, text: "Foam (softer)"), project: "p").text, "Foam (softer)")
        XCTAssertEqual(ProjectLog.day("2026-12-25", today: "2026-12-28"), "Fri 25 Dec")
        XCTAssertEqual(ProjectLog.day("2026-12-27", today: "2026-12-28"), "Yesterday")
    }

    func testBrief() {
        XCTAssertEqual(ProjectLog.brief("# Waterer\n\nIt waters.\n\n## Decisions\n- 2026-12-01 Foam\n\n## Parts\nA pump.\n"), "It waters.\n\n## Parts\nA pump.")
    }
}
