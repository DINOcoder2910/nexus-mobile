import XCTest
@testable import NexusCore

/// The study watch's counting (StudyWatch.swift) and its small file.
final class StudyWatchCoreTests: XCTestCase {
    private let since = TimeLog.date("2026-12-28T10:00:00+00:00")!
    private func at(_ minutes: Double) -> Date { since.addingTimeInterval(minutes * 60) }

    private func entry(_ task: String, _ from: Double, _ to: Double?) -> TimeLog.Entry {
        TimeLog.Entry(task: task, title: "", start: TimeLog.stamp(at(from)), end: to.map { TimeLog.stamp(at($0)) })
    }

    private var folder: Snapshot {
        var s = Snapshot(root: URL(fileURLWithPath: "/tmp/none"))
        for (id, kind) in [("physics-hl", "class"), ("nexus", "project")] {
            s.workstreams[id] = Workstream(id: id, name: id, kind: kind, color: nil, status: "active", aliases: [], folder: id, group: "g")
        }
        s.tasks["p1"] = NexusTask(id: "p1", title: "Physics", file: "physics-hl/tasks.yaml", workstream: "physics-hl")
        s.tasks["n1"] = NexusTask(id: "n1", title: "Code", file: "nexus/tasks.yaml", workstream: "nexus")
        s.tasks["i1"] = NexusTask(id: "i1", title: "Inbox", file: "inbox.yaml", workstream: nil)
        return s
    }

    private func watch(_ entries: [TimeLog.Entry], now: Double) -> StudyWatch {
        StudyWatch(.init(from: "2026-12-28T10:00:00+00:00"), entries: entries, in: folder, now: at(now))
    }

    func testWhatCounts() {
        let w = watch([entry("p1", 0, 25), entry("study:physics-hl", 30, 40), entry("study:nexus", 50, 90), entry("study:", 40, 45), entry("n1", 50, 90), entry("i1", 50, 90), entry("gone", 50, 90)], now: 200)
        XCTAssertEqual(w.seconds, 40 * 60)
        XCTAssertEqual(w.n, 1.6, accuracy: 1e-9)
        XCTAssertEqual(w.step, 2)
        XCTAssertFalse(w.live)
    }

    func testClippedToSinceAndNow() {
        // over the start, before it, ahead of now, and a running one
        let w = watch([entry("p1", -30, 10), entry("p1", -90, -60), entry("p1", 95, 130), entry("p1", 80, nil)], now: 100)
        XCTAssertEqual(w.seconds, (10 + 5 + 20) * 60)
        XCTAssertTrue(w.live)
        XCTAssertFalse(watch([entry("n1", 80, nil)], now: 100).live)
        // before it starts nothing counts
        let early = watch([entry("p1", -90, nil)], now: -10)
        XCTAssertEqual(early.seconds, 0)
        XCTAssertFalse(early.live)
        XCTAssertEqual(early.step, 1)
    }

    func testFinished() {
        XCTAssertEqual(watch([entry("p1", 0, 325)], now: 400).step, 14)
        XCTAssertFalse(watch([entry("p1", 0, 349)], now: 400).finished)
        let w = watch([entry("p1", 0, 350), entry("p1", 360, nil)], now: 400)
        XCTAssertTrue(w.finished)
        XCTAssertEqual(w.n, 14)
        XCTAssertEqual(w.step, 14)
        XCTAssertFalse(w.live)
    }

    func testTheFile() {
        let first = StudyWatch.File()
        for t in [nil, "", "# words\n", "from: soon\n", "- a\n", "from: [\n"] as [String?] { XCTAssertEqual(StudyWatch.read(t), first, t ?? "no file") }
        XCTAssertEqual(first.start, TimeLog.date("2026-12-27 00:00"))
        // quoted or not, a day alone or a stamp
        XCTAssertEqual(StudyWatch.read("from: 2026-12-28T10:00:00+00:00\n").start, since)
        XCTAssertEqual(StudyWatch.read("from: '2026-12-30'\n").start, TimeLog.date("2026-12-30 00:00"))
        XCTAssertEqual(StudyWatch.read("from: 2026-12-30\nfinished:\n  - a\n  - b\n").finished, ["a", "b"])
    }

    func testAnother() {
        let now = TimeLog.stamp(at(0)), later = TimeLog.stamp(at(500))
        let one = StudyWatch.another(nil, now: at(0))
        XCTAssertEqual(StudyWatch.read(one), .init(from: now, finished: [now]))
        XCTAssertEqual(StudyWatch.read(StudyWatch.another(one, now: at(500))), .init(from: later, finished: [now, later]))
        // his own lines stay, whichever way the list is written
        let mine = "# mine\nfinished:\n- 'a'\n  # b was the best\n- b\nfrom: 2026-12-28\nnote: gold hands\n"
        let two = StudyWatch.another(mine, now: at(0))
        XCTAssertEqual(StudyWatch.read(two), .init(from: now, finished: ["a", "b", now]))
        XCTAssertTrue(two.hasPrefix("# mine\nfrom: \""), two)
        XCTAssertTrue(two.contains("\nnote: gold hands\n"), two)
    }
}
