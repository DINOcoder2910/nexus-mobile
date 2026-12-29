import XCTest
@testable import NexusCore

/// Reading a second file, reading over what he typed, and a pass he has already. Made up, all of it.
final class WalletReadingIntoTests: XCTestCase {
    private func pass(_ f: [String: String]) -> WalletForm {
        var out = WalletForm("pass")
        out["type"] = f["type"] ?? "flight"
        for (n, t) in f where n != "type" && n != "barcode" { out[n] = t }
        if let c = f["barcode"] { out.keep(code: c, format: "aztec") }
        return out
    }
    private let flight = ["carrier": "NX", "line": "412", "from": "DEL", "to": "HND", "start": "2026-12-29", "name": "SOMEONE SAMPLE", "barcode": "SAMPLE-1"]

    func testWhatHeTypedStays() {
        var mine = WalletForm("pass")
        mine["seat"] = "9C"
        mine["note"] = "window"
        let r = WalletReading.put([pass(flight.merging(["seat": "24A"]) { $1 })], into: [mine], typed: true)
        XCTAssertEqual(r.at, [0])
        XCTAssertEqual(r.forms.count, 1)
        XCTAssertEqual(r.forms[0]["seat"], "9C")
        XCTAssertEqual(r.forms[0]["to"], "HND")
        XCTAssertEqual(r.forms[0]["barcode"], "SAMPLE-1")
    }

    func testAStayOverAnEmptyForm() {
        let r = WalletReading.put([pass(["type": "hotel", "title": "Hotel Sample", "start": "2026-12-30"])], into: [WalletForm("pass")], typed: true)
        XCTAssertEqual(r.forms.map(\.type), ["hotel"])
        XCTAssertEqual(r.forms[0]["title"], "Hotel Sample")
    }

    func testASecondPictureOfItAndOneOfAnother() {
        let first = WalletReading.put([pass(flight)], into: [WalletForm("pass")], typed: true).forms
        var again = flight
        again["barcode"] = nil
        again["start"] = "2026-12-29T21:40"
        let r = WalletReading.put([pass(again), pass(["carrier": "NX", "line": "88", "from": "HND", "to": "DEL", "start": "2027-01-06"])], into: first, typed: false)
        XCTAssertEqual(r.at, [0, 1])
        XCTAssertEqual(r.forms[0]["start"], "2026-12-29T21:40")
        XCTAssertEqual(r.forms[0]["barcode"], "SAMPLE-1")
        XCTAssertEqual(r.forms[1]["line"], "88")
    }

    private func row(_ f: [String: String]) throws -> WalletRow {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("wallet-into-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let at = WalletWhere(data: dir, keep: dir.appendingPathComponent("keep"))
        let s = try WalletStore.make(at, recovery: WalletStore.newKey(), device: "test")
        return try s.item(try s.add("pass", f))
    }

    func testAPassHeHasGetsWhatIsNew() throws {
        let old = try row(["type": "flight", "title": "To Tokyo", "carrier": "NX", "line": "412", "from": "DEL", "to": "HND", "start": "2026-12-29T21:40", "gate": "11", "trip": "Winter", "name": "Someone Sample"])
        let new = pass(flight.merging(["seat": "24A", "gate": "14"]) { $1 })
        XCTAssertEqual(WalletReading.same(new, in: [old])?.id, old.id)
        let c = WalletReading.changes(old, to: new)
        XCTAssertEqual(c["seat"], "24A")
        XCTAssertEqual(c["gate"], "14")
        XCTAssertEqual(c["barcode"], "SAMPLE-1")
        XCTAssertEqual(c["barcode_format"], "aztec")
        // (its time, his name for it and the trip stay)
        for n in ["start", "title", "trip", "name", "from"] { XCTAssertNil(c[n], n) }
    }

    func testAnotherPassDoesNotGoIntoTheOneHeEdits() throws {
        let mine = WalletForm(try row(flight.merging(["type": "flight", "title": "To Tokyo", "barcode_format": "aztec"]) { $1 }))
        XCTAssertNil(WalletReading.put([pass(["carrier": "NX", "line": "88", "from": "HND", "to": "DEL", "start": "2027-01-06"])], intoEdited: mine))
        XCTAssertEqual(WalletReading.put([pass(flight.merging(["seat": "24A"]) { $1 })], intoEdited: mine)?["seat"], "24A")
    }

    /// Packed (deflated), as an airline sends it
    func testThePackedPass() {
        XCTAssertTrue(WalletPassFile.isPass(WalletSample.pkpass))
        let f = WalletPassFile.forms(WalletSample.pkpass, today: "2026-12-29")
        XCTAssertEqual(f.count, 1)
        let want = ["type": "flight", "from": "BOM", "to": "DEL", "carrier": "NX", "line": "210", "start": "2027-03-14T09:25", "boards": "08:40", "seat": "12F", "gate": "7", "booking": "SAMPLE", "barcode": "SAMPLE-PASS-0000", "barcode_format": "qr"]
        for (n, t) in want { XCTAssertEqual(f.first?[n], t, n) }
    }

    func testWordsBecomeRuns() {
        func w(_ t: String, _ x: Double, _ y: Double) -> WalletWord { WalletWord(text: t, x: x, y: y, width: 0.05, height: 0.02) }
        let r = WalletSheet.runs([w("Hotel", 0.1, 0.1), w("Sample", 0.155, 0.1), w("SEAT", 0.5, 0.1), w("24A", 0.5, 0.13)], aspect: 1)
        XCTAssertEqual(r.map(\.text), ["Hotel Sample", "SEAT", "24A"])
    }
}
