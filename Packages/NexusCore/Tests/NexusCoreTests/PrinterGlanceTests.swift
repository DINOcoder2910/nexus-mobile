import XCTest
@testable import NexusCore

/// When the Second screen shows a print (PrinterGlance.swift): running, too old a report, finished 10 and 40 minutes ago, failed, closed.
final class PrinterGlanceTests: XCTestCase {
    private func at(_ s: String) -> Date { TimeLog.date(s)! }
    private func report(_ state: String, _ told: String, percent: Int = 58, left: Int = 41) -> Printer.Now {
        Printer.now(#"{"at": "\#(told)", "state": "\#(state)", "words": "Printing", "job": "Desk hook", "percent": \#(percent), "left": \#(left)}"#)!
    }
    private func ended(_ end: String, failed: Bool = false) -> Printer.Ended { Printer.Ended(name: "Desk hook", end: end, failed: failed, min: 98) }

    func testAPrintOnNow() {
        for s in ["RUNNING", "PREPARE", "PAUSE"] {
            let n = report(s, "2026-12-24T10:02")
            XCTAssertEqual(Printer.glance(n, ended: nil, closed: "", at: at("2026-12-24T10:10")), .running(n), s)
        }
        XCTAssertNil(Printer.glance(report("IDLE", "2026-12-24T10:02"), ended: nil, closed: "", at: at("2026-12-24T10:03")))
        XCTAssertNil(Printer.glance(nil, ended: nil, closed: "", at: at("2026-12-24T10:03")))
    }

    func testAnOldReportShowsNothing() {
        XCTAssertNil(Printer.glance(report("RUNNING", "2026-12-24T10:02"), ended: nil, closed: "", at: at("2026-12-24T10:40")))
        // a day-long print moves a percent every 15 minutes: a report 40 minutes old is still its last word
        let long = report("RUNNING", "2026-12-24T10:02", percent: 4, left: 1440)
        XCTAssertEqual(Printer.glance(long, ended: nil, closed: "", at: at("2026-12-24T10:42")), .running(long))
        XCTAssertNil(Printer.glance(long, ended: nil, closed: "", at: at("2026-12-24T11:02")))
        // a paused one sends nothing until it goes on
        let paused = report("PAUSE", "2026-12-24T10:02")
        XCTAssertEqual(Printer.glance(paused, ended: nil, closed: "", at: at("2026-12-24T14:02")), .running(paused))
        XCTAssertNil(Printer.glance(report("RUNNING", "?"), ended: nil, closed: "", at: at("2026-12-24T10:03")))
        // stopped telling in the middle of a print: the failed one before it doesn't come back
        XCTAssertNil(Printer.glance(report("RUNNING", "2026-12-24T10:02"), ended: ended("2026-12-24T08:00", failed: true), closed: "", at: at("2026-12-24T12:00")))
    }

    func testAPrintThatEnded() {
        let done = report("FINISH", "2026-12-24T16:40", percent: 100, left: 0)
        let e = ended("2026-12-24T16:40")
        XCTAssertEqual(Printer.glance(done, ended: e, closed: "", at: at("2026-12-24T16:50")), .ended(e), "finished 10 minutes ago")
        XCTAssertNil(Printer.glance(done, ended: e, closed: "", at: at("2026-12-24T17:20")), "finished 40 minutes ago")
        XCTAssertNil(Printer.glance(done, ended: e, closed: e.key, at: at("2026-12-24T16:50")), "closed")
        let bad = ended("2026-12-24T16:40", failed: true)
        XCTAssertEqual(Printer.glance(report("FAILED", "2026-12-24T16:40"), ended: bad, closed: "", at: at("2026-12-25T09:00")), .ended(bad), "a failed one waits")
        XCTAssertNil(Printer.glance(report("FAILED", "2026-12-24T16:40"), ended: bad, closed: "", at: at("2026-12-28T09:00")), "one from days ago is no news")
        XCTAssertNil(Printer.glance(report("FAILED", "2026-12-24T16:40"), ended: bad, closed: bad.key, at: at("2026-12-24T16:41")))
        // the laptop started again and wrote its report anew: the print's own time counts
        XCTAssertNil(Printer.glance(report("FINISH", "2026-12-24T21:00", percent: 100, left: 0), ended: e, closed: "", at: at("2026-12-24T21:01")))
        // the next print runs: it, not the last one
        let next = report("RUNNING", "2026-12-24T16:45", percent: 1, left: 90)
        XCTAssertEqual(Printer.glance(next, ended: bad, closed: "", at: at("2026-12-24T16:50")), .running(next))
    }

    func testTheLastPrintOfTheMonthsFiles() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("glance-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let d = root.appendingPathComponent("printer/prints")
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        let head = "# The prints that ended (Nexus writes this file): one a line.\nformat: nexus-prints/1\nprints:\n"
        let one = #"- {"end":"2026-12-10T17:40","error":null,"min":98,"name":"Desk hook","result":"finished"}"#
        let two = #"- {"end":"2026-12-11T10:05","error":"0300800A","min":null,"name":"Cable clip","result":"failed"}"#
        try Data((head + one + "\n" + two + "\n").utf8).write(to: d.appendingPathComponent("2026-12.yaml"))
        let e = try XCTUnwrap(Printer.lastEnded(root: root, today: "2026-12-24"))
        XCTAssertEqual(e, Printer.Ended(name: "Cable clip", end: "2026-12-11T10:05", failed: true, min: nil))
        XCTAssertEqual(Printer.lastEnded(root: root, today: "2027-01-02"), e, "early in a month, the last one's")
        XCTAssertNil(Printer.lastEnded(root: root, today: "2027-03-02"))
    }
}
