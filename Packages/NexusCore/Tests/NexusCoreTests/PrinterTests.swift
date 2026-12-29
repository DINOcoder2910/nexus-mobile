import XCTest
@testable import NexusCore

final class PrinterTests: XCTestCase {
    func testReadsTheLaptopsLastReport() throws {
        let text = ##"{"at": "2026-12-13T10:02", "state": "RUNNING", "words": "Printing", "job": "Desk hook", "percent": 58, "left": 41, "eta": {"day": "2026-12-13", "time": "10:43"}, "layer": 88, "layers": 150, "nozzle": 220, "nozzleTarget": 220, "bed": 65, "bedTarget": 65, "error": null, "filament": [{"slot": "A1", "type": "PLA", "name": "", "color": "#161616", "remain": 70, "active": true}], "hms": [{"code": "0700_2000_0003_0001", "level": 3, "words": "Check when you can", "link": "https://e.bambulab.com/x"}]}"##
        let n = try XCTUnwrap(Printer.now(text))
        XCTAssertTrue(n.busy)
        XCTAssertEqual(n.percent, 58)
        XCTAssertEqual(n.eta, "10:43")
        XCTAssertEqual(n.filament.first?.slot, "A1")
        XCTAssertEqual(n.hms.first?.code, "0700_2000_0003_0001")
        XCTAssertFalse(n.spot, "watching for problems is off until he turns it on")
        XCTAssertTrue(n.problems.isEmpty)
        XCTAssertNil(Printer.now("{}"))
    }

    func testWatchingForProblemsIsOneSwitchInTheDataFolder() throws {
        XCTAssertFalse(Printer.spotOn(nil), "no file: off")
        XCTAssertTrue(Printer.spotOn(Printer.spotSettings(true)))
        XCTAssertFalse(Printer.spotOn(Printer.spotSettings(false)))
        let text = ##"{"at": "2026-12-13T10:02", "state": "PAUSE", "words": "Paused", "job": "Desk hook", "spot": true, "problems": [{"title": "Print paused", "words": "The printer paused Desk hook.", "when": "2026-12-13T10:05"}]}"##
        let n = try XCTUnwrap(Printer.now(text))
        XCTAssertTrue(n.spot)
        XCTAssertEqual(n.problems.first?.title, "Print paused")
    }

    func testReadsTheArchiveNewestFirst() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("printer-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        for (folder, json) in [
            ("2026-12-10 Desk hook", #"{"format": "nexus-print-archive/1", "name": "Desk hook", "day": "2026-12-10", "picture": "picture.png", "project": "ftc-robot", "projectName": "FTC robot", "files": [{"file": "Desk hook.gcode.3mf", "kind": "model", "size": 1000}, {"file": "Timelapse 2026-12-10 1602.avi", "kind": "timelapse", "size": 5000}], "prints": [{"start": "2026-12-10T16:02", "end": "2026-12-10T17:40", "result": "finished", "min": 98, "timelapse": "Timelapse 2026-12-10 1602.avi"}]}"#),
            ("2026-12-11 Cable clip", #"{"name": "Cable clip", "day": "2026-12-11", "files": [], "prints": [{"start": "2026-12-11T09:30", "timelapse": "x.avi"}]}"#),
        ] {
            let d = root.appendingPathComponent("printer/archive/\(folder)")
            try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
            try Data(json.utf8).write(to: d.appendingPathComponent("print.json"))
        }
        let a = Printer.archive(root: root)
        XCTAssertEqual(a.map(\.name), ["Cable clip", "Desk hook"])
        XCTAssertEqual(a[1].id, "printer/archive/2026-12-10 Desk hook")
        XCTAssertEqual(a[1].timelapses, ["Timelapse 2026-12-10 1602.avi"])
        XCTAssertEqual(a[1].size, 6000)
        XCTAssertEqual(a[1].projectName, "FTC robot")
    }

    func testTheCameraLoginAndItsPictures() {
        let login = Printer.cameraLogin(code: "12345678")
        XCTAssertEqual(login.count, 80)
        XCTAssertEqual([UInt8](login.prefix(4)), [0x40, 0, 0, 0])
        XCTAssertEqual(String(decoding: login[16..<20], as: UTF8.self), "bblp")
        XCTAssertEqual(String(decoding: login[48..<56], as: UTF8.self), "12345678")
        func frame(_ k: UInt8) -> Data {
            let jpg: [UInt8] = [0xFF, 0xD8, k, 0xFF, 0xD9]
            var d = Data([UInt8(jpg.count), 0, 0, 0])
            d.append(Data(repeating: 0, count: 12))
            d.append(contentsOf: jpg)
            return d
        }
        var r = Printer.CameraReader()
        let all = frame(1) + frame(2) + frame(3)
        // in pieces, as the network brings them
        var got: [UInt8] = []
        for piece in [all.prefix(10), all.dropFirst(10).prefix(20), all.dropFirst(30)] { got += r.add(Data(piece)).map { $0[2] } }
        XCTAssertEqual(got, [1, 2, 3])
        XCTAssertFalse(r.failed)
        _ = r.add(Data(repeating: 0, count: 16))
        XCTAssertTrue(r.failed, "a zero size isn't a picture")
    }

    func testTheFramesOfAMotionJpegTimelapse() {
        func chunk(_ id: String, _ body: Data) -> Data {
            var d = Data(id.utf8)
            withUnsafeBytes(of: UInt32(body.count).littleEndian) { d.append(contentsOf: $0) }
            d.append(body)
            if body.count & 1 == 1 { d.append(0) }
            return d
        }
        let jpgs = (0..<3).map { k in Data([0xFF, 0xD8, 0xFF, 0xE0, UInt8(k), 0xFF, 0xD9]) }
        let movi = Data("movi".utf8) + jpgs.map { chunk("00dc", $0) }.reduce(Data(), +)
        let avi = Data("AVI ".utf8) + chunk("LIST", Data("hdrl".utf8) + chunk("avih", Data(count: 56))) + chunk("LIST", movi) + chunk("idx1", Data())
        let file = chunk("RIFF", avi)
        let f = Printer.mjpegFrames(file)
        XCTAssertEqual(f.count, 3)
        XCTAssertEqual(file[f[2]], jpgs[2])
        // no AVI around them: found by their marks
        XCTAssertEqual(Printer.mjpegFrames(jpgs[0] + jpgs[1]).count, 2)
    }

    // MARK: the print queue

    private func sample() throws -> Printer.Queue {
        Printer.queue(try JSONValue.parse("""
        {"projects": [{"id": "lamp", "name": "Desk lamp"}], "queue": [
          {"id": "a", "name": "Desk hook", "note": "", "link": "", "added": "2026-12-20", "done": "", "printed": null, "needsLoad": false},
          {"id": "b", "name": "Old", "done": "2026-12-21", "printed": null, "material": "PETG", "needsLoad": false},
          {"id": "c", "name": "Arm", "note": "4 walls", "project": "lamp", "projectName": "lamp", "part": "arm", "material": "PETG", "done": "", "printed": null, "needsLoad": true},
          {"id": "d", "name": "Clips", "material": "PLA", "note": "ten of them", "done": "", "printed": null, "needsLoad": false},
          {"id": "e", "name": "Foot", "done": "", "printed": "2026-12-22T10:00"}]}
        """))
    }

    func testReadsThePrintQueue() throws {
        let q = try sample()
        XCTAssertEqual(q.projects.map(\.name), ["Desk lamp"])
        XCTAssertEqual(q.done.map(\.id), ["b", "e"], "ticked by him, or a print of its name finished")
        XCTAssertEqual(q.done.map(\.overDay), ["2026-12-21", "2026-12-22"])
        XCTAssertEqual(q.waiting(without: nil).map(\.id), ["a", "c", "d"])
        XCTAssertEqual(q.items[2].line, "for Desk lamp, arm, 4 walls", "its filament is on the chip, not here")
        XCTAssertEqual(q.items[3].line, "PLA, ten of them")
        XCTAssertEqual(q.items[0].line, "")
        let now = try XCTUnwrap(Printer.now(#"{"state": "RUNNING", "job": "Desk_hook_plate_1.gcode.3mf", "left": 72, "eta": {"time": "16:01"}}"#))
        XCTAssertEqual(q.running(now)?.id, "a")
        XCTAssertEqual(q.waiting(without: "a").map(\.id), ["c", "d"])
        XCTAssertEqual(Printer.nowLine(now), "1h 12m left, done at 16:01")
        let idle = try XCTUnwrap(Printer.now(#"{"state": "FINISH", "job": "Desk hook"}"#))
        XCTAssertNil(q.running(idle), "a print that ended isn't running")
        XCTAssertEqual(Printer.queue(.null), Printer.Queue(items: [], projects: []))
    }

    func testTheQueuesOrder() throws {
        let was = ["a", "b", "c", "d"]
        XCTAssertNil(Printer.movedTo(was, was).map(\.id))
        for id in was {
            for to in was.indices {
                var now = was.filter { $0 != id }
                now.insert(id, at: to)
                guard now != was else { continue }
                let m = try XCTUnwrap(Printer.movedTo(was, now))
                var again = was.filter { $0 != m.id }
                again.insert(m.id, at: m.to)
                XCTAssertEqual(again, now, "the move the file gets makes the same order")
            }
        }
        let q = try sample()
        XCTAssertEqual(q.moved("d", to: 0).ids, ["d", "a", "b", "c", "e"])
        XCTAssertEqual(q.moved("a", to: 99).ids, ["b", "c", "d", "e", "a"])
        XCTAssertEqual(q.moved("gone", to: 0).ids, q.ids)
        let rows = [60.0, 60, 80, 60]
        XCTAssertEqual(Printer.dropRow(from: 1, by: 20, heights: rows), 1)
        XCTAssertEqual(Printer.dropRow(from: 1, by: 45, heights: rows), 2)
        XCTAssertEqual(Printer.dropRow(from: 1, by: 115, heights: rows), 3)
        XCTAssertEqual(Printer.dropRow(from: 1, by: -999, heights: rows), 0)
        XCTAssertEqual(Printer.dropRow(from: 0, by: 999, heights: rows), 3)
    }

    func testTheJobIsAQueuedPrint() throws {
        XCTAssertTrue(Printer.sameJob("Planet_carrier - Plate 2.gcode.3mf", name: "Planet carrier"))
        XCTAssertTrue(Printer.sameJob("arm.3mf", name: "The long arm", part: "Arm"))
        XCTAssertFalse(Printer.sameJob("", name: ""))
        XCTAssertFalse(Printer.sameJob("Desk hook", name: "Desk hooks"))
        XCTAssertEqual(Printer.jobName("Desk hook.gcode.3mf"), "Desk hook")
        XCTAssertEqual(Printer.jobName(""), "A print")
        let n = try XCTUnwrap(Printer.now(#"{"state": "RUNNING", "problems": [{"title": "Print not moving"}]}"#))
        XCTAssertEqual(Printer.trouble(n, spot: false), "")
        XCTAssertEqual(Printer.trouble(n, spot: true), "Print not moving")
    }
}
