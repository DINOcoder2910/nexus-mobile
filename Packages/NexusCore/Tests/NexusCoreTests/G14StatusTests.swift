import XCTest
@testable import NexusCore

/// What runs on the G14 (G14Status), the same words as the laptop's Project status (nexus dev/unit-projectstatus.mjs "G14:").
final class G14StatusTests: XCTestCase {
    let now = ISO8601DateFormatter().date(from: "2026-12-01T14:00:00Z")!
    func iso(_ secondsAgo: Double) -> String { ISO8601DateFormatter().string(from: now.addingTimeInterval(-secondsAgo)) }

    func machine(free: Double = 2.1, running: Bool = true, current: Bool = true) throws -> JSONValue {
        let text = """
        { "memory": { "totalGB": 15.4, "freeGB": \(free) }, "cpu": { "loadPct": 41, "cores": 16 }, "bootAt": "\(iso(3 * 86400))",
          "disks": [{ "drive": "C:", "freeGB": 12.4, "sizeGB": 476 }],
          "roles": [
            { "key": "hub", "label": "Sync hub", "count": 1, "memMB": 40, "since": "\(iso(26 * 3600))", "expected": true },
            { "key": "queue", "label": "Ship queue", "count": 1, "memMB": 60, "since": "\(iso(5 * 3600))", "expected": true },
            { "key": "tests", "label": "Builds and tests", "count": 7, "memMB": 2900, "since": "\(iso(600))", "expected": false },
            { "key": "claude", "label": "Claude app and Remote Control", "count": 0, "memMB": 0, "since": null, "expected": false },
            { "key": "syncthing", "label": "Syncthing", "count": 0, "memMB": 0, "since": null, "expected": true },
            { "key": "windows", "label": "Windows itself", "count": 80, "memMB": 2100, "since": null, "expected": false }
          ],
          "other": { "count": 3, "memMB": 700, "top": [{ "name": "Creative Cloud", "count": 2, "memMB": 500 }, { "name": "ArmouryCrate", "count": 1, "memMB": 200 }] },
          "tasks": [{ "name": "Nexus hub watchdog", "state": "Ready", "lastRun": "2026-12-01T13:58:00.0000000Z", "lastResult": 0, "nextRun": "\(iso(-180))" },
                    { "name": "Nexus weekly check", "state": "Ready", "lastRun": "\(iso(3 * 86400))", "lastResult": 1, "nextRun": null }],
          "queue": { "running": \(running), "paused": false, "now": \(current ? "{ \"title\": \"Show what runs on the G14\", \"started\": \"\(iso(720))\" }" : "null"),
            "waiting": ["a", "b"], "last": [{ "name": "mhig79", "ok": true, "at": "\(iso(2400))", "mins": 9 }],
            "release": { "on": true, "lastVersion": "0.20261210.855", "lastAt": "\(iso(5 * 3600))", "pendingSince": null },
            "site": { "on": true, "lastAt": "\(iso(7200))", "lastMins": 14, "pendingSince": null },
            "memoryAtStart": { "at": "\(iso(720))", "line": "free memory 2.1 GB, 16 cpus: about 1 lanes" },
            "lastLine": { "at": "\(iso(60))", "line": "c8ghjr: screen cases 3 of 9" } } }
        """
        return try JSONValue.parse(text)
    }

    func row(_ rows: [G14Status.Row], _ prefix: String) -> G14Status.Row? { rows.first { $0.text.hasPrefix(prefix) } }

    func testTheG14InTheLaptopsWords() throws {
        let rows = G14Status.rows(try machine(), now: now)
        let mem = try XCTUnwrap(row(rows, "Memory"))
        XCTAssertEqual(mem.text, "Memory: 13.3 of 15.4 GB in use, 2.1 GB free")
        XCTAssertEqual(mem.sub, "CPU 41 % · up 3 d · C: 12 GB free")
        XCTAssertEqual(mem.tone, .warn, "under 3 GB free")
        XCTAssertEqual(row(rows, "Disk C:")?.tone, .warn)
        XCTAssertEqual(row(rows, "Shipping")?.text, "Shipping: Show what runs on the G14")
        XCTAssertEqual(row(rows, "Shipping")?.sub, "for 12 min · 2 waiting · c8ghjr: screen cases 3 of 9")
        XCTAssertEqual(row(rows, "Last run started")?.text, "Last run started with 2.1 GB free")
        XCTAssertEqual(row(rows, "Last run started")?.sub, "1 test lane · 12 min ago")
        XCTAssertEqual(G14Status.startRow("free memory 7.5 GB, 16 cpus, lanes set to 3", "now").sub, "3 test lanes · now")
        XCTAssertEqual(row(rows, "Community release")?.sub, "0.20261210.855 5 h ago")
        XCTAssertEqual(row(rows, "Website deploy")?.sub, "last 2 h ago (14 min)")
        XCTAssertEqual(row(rows, "Sync hub")?.sub, "1 program · 40 MB · up 1 d")
        XCTAssertEqual(row(rows, "Builds and tests")?.sub, "7 programs · 2.8 GB")
        XCTAssertEqual(row(rows, "Syncthing is not running")?.tone, .warn)
        XCTAssertNil(row(rows, "Claude app"), "a role with nothing running that isn't expected is left out")
        XCTAssertEqual(row(rows, "Everything else")?.sub, "Windows 2.1 GB · Creative Cloud 500 MB · ArmouryCrate 200 MB")
        XCTAssertEqual(row(rows, "Scheduled: Nexus hub watchdog")?.sub, "ran 2 min ago · next in 3 min", "PowerShell's seven decimals read")
        XCTAssertEqual(row(rows, "Scheduled: Nexus weekly check")?.tone, .warn)
    }

    func testTheShipQueueBranchByBranch() throws {
        let text = """
        { "queue": { "running": true, "now": { "title": "Show what runs on the G14", "started": "\(iso(660))" }, "branches": [
            { "name": "c8ghjr", "title": "Show what runs on the G14", "state": "running", "since": "\(iso(2400))", "first": false },
            { "name": "mhig79", "title": "Econ examples open to full explanations", "state": "queued", "since": "\(iso(1500))", "first": true },
            { "name": "w9dmk1", "title": "GitHub on project pages", "state": "queued", "since": "\(iso(5700))", "first": false },
            { "name": "s7gu6k", "title": "Every action you took, with Undo", "state": "requeued", "since": "\(iso(900))", "first": false },
            { "name": "a6qrvt", "title": "Screens live without a restart", "state": "failed", "since": "\(iso(12000))", "first": false, "why": "clash-code: desktop/src/state.ts" } ] } }
        """
        let rows = try XCTUnwrap(G14Status.queueRows(try JSONValue.parse(text), now: now))
        XCTAssertEqual(rows.map(\.sub), ["Testing now · for 11 min", "Urgent: goes first · waiting 25 min", "Waiting its turn · waiting 1 h 35 min",
                                         "Back in line after a fix · waiting 15 min", "Didn’t ship: back with its thread to fix · clash-code: desktop/src/state.ts"])
        XCTAssertEqual(rows.map(\.tone), [.busy, .busy, .quiet, .quiet, .bad])
        XCTAssertEqual(rows[1].text, "Econ examples open to full explanations")
        XCTAssertNil(G14Status.queueRows(try machine(), now: now), "a hub that doesn't list branches: no section")
        XCTAssertEqual(G14Status.queueRows(try JSONValue.parse(#"{ "queue": { "branches": [] } }"#), now: now), [])
    }

    func testTheQueueStopped_Idle_AndAnOldHub() throws {
        XCTAssertEqual(row(G14Status.rows(try machine(running: false), now: now), "Ship queue")?.text, "Ship queue is not running")
        let idle = try XCTUnwrap(row(G14Status.rows(try machine(current: false), now: now), "Ship queue"))
        XCTAssertEqual(idle.text, "Ship queue: idle")
        XCTAssertEqual(idle.sub, "2 waiting · last: mhig79 shipped 40 min ago")
        XCTAssertEqual(row(G14Status.rows(try machine(free: 6.8), now: now), "Memory")?.tone, .ok)
        XCTAssertTrue(G14Status.rows(nil, now: now).isEmpty)
        XCTAssertTrue(G14Status.rows(.null, now: now).isEmpty)
    }
}
