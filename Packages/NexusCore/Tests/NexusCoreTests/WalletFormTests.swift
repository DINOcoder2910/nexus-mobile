import XCTest
@testable import NexusCore

/// The rules of the Wallet's Add and Edit, with made-up data only.
final class WalletFormTests: XCTestCase {
    private func form(_ kind: String, _ f: [String: String]) -> WalletForm {
        var out = WalletForm(kind)
        if let t = f["type"] { out["type"] = t }
        for (n, t) in f.sorted(by: { $0.key < $1.key }) where n != "type" { out[n] = t }
        return out
    }
    private func row(_ kind: String, _ fields: String, secrets: String = "[]", title: String = "Sample") throws -> WalletRow {
        try XCTUnwrap(WalletRow(JSONValue.parse(#"{"id":"x","kind":"\#(kind)","shelf":"current","title":"\#(title)","fields":\#(fields),"secrets":\#(secrets)}"#)))
    }

    func testACardsNumber() {
        XCTAssertEqual(WalletCard.grouped("0000000000001234"), "0000 0000 0000 1234")
        XCTAssertEqual(WalletCard.grouped("00000"), "0000 0")
        XCTAssertEqual(WalletCard.grouped("0000 "), "0000")
        XCTAssertEqual(WalletCard.grouped("340000000000000"), "3400 000000 00000")
        for (n, name) in [("4", "Visa"), ("51", "Mastercard"), ("2221", "Mastercard"), ("2720", "Mastercard"), ("34", "American Express"), ("6011", "Discover"),
                          ("6521", "RuPay"), ("6070", "RuPay"), ("508", "RuPay"), ("81", "RuPay"), ("3530", "JCB"), ("36", "Diners Club"), ("62", "UnionPay")] {
            XCTAssertEqual(WalletCard.network(n), name, n)
        }
        for n in ["", "0000", "5", "2", "60", "65", "2721"] { XCTAssertNil(WalletCard.network(n), n) }
        XCTAssertEqual(WalletCard.lastFour("0000 0000 0000 1234"), "1234")
        XCTAssertNil(WalletCard.lastFour("0000 0001 234"))
        XCTAssertFalse(WalletCard.looksWrong("0000 0000 0000 0000"))
        XCTAssertTrue(WalletCard.looksWrong("0000 0000 0000 0001"))
        XCTAssertFalse(WalletCard.looksWrong("0000 0000 0000 001"), "not whole yet")
    }

    func testTheNetworkFollowsTheNumberUntilHeWritesOne() {
        var f = WalletForm("card")
        f["number"] = "4000"
        XCTAssertEqual(f["network"], "Visa")
        XCTAssertEqual(f.autoTitle, "Visa card")
        f["number"] = "5100"
        XCTAssertEqual(f["network"], "Mastercard")
        f["network"] = "Sample network"
        f["number"] = "4000"
        XCTAssertEqual(f["network"], "Sample network")
        f["bank"] = "Sample Bank"
        XCTAssertEqual(f.fields["title"], "Sample Bank")
    }

    func testTheCursorStaysWhereHeTypes() {
        let f = WalletForm("card")
        XCTAssertEqual(f.typed("number", "00001", cursor: 5).cursor, 6)
        // a digit put in the middle, and the space alone taken out
        XCTAssertEqual(f.typed("number", "0090 0000", cursor: 3).cursor, 3)
        let gone = f.typed("number", "00000000", cursor: 4)
        XCTAssertEqual(gone.text, "0000 0000")
        XCTAssertEqual(gone.cursor, 4)
    }

    func testWhenACardRunsOut() {
        var shown = ""
        for c in "0331" { shown = WalletCard.expiryTyped(shown + String(c)) }
        XCTAssertEqual(shown, "03/31")
        XCTAssertEqual(WalletCard.expiryTyped("3"), "03")
        XCTAssertEqual(WalletCard.expiryTyped("03/2031"), "03/31")
        XCTAssertEqual(WalletCard.expiryTyped("03/"), "03")
        XCTAssertEqual(WalletCard.expiryStored("03/31"), "2031-03")
        XCTAssertNil(WalletCard.expiryStored("13/31"))
        XCTAssertNil(WalletCard.expiryStored("03/3"))
        XCTAssertEqual(form("card", ["expiry": "0331"]).fields["expiry"], "2031-03")
    }

    func testWhatAFormShowsFirst() {
        XCTAssertEqual(WalletForm("card").first.map(\.id), ["number", "expiry", "cvv", "pin", "title"])
        XCTAssertEqual(WalletForm("id").first.map(\.id), ["type", "number", "name", "expires"])
        XCTAssertEqual(form("id", ["type": "Aadhaar"]).first.map(\.id), ["type", "number", "name"])
        XCTAssertEqual(WalletForm("login").first.map(\.id), ["site", "user", "password"])
        XCTAssertEqual(form("pass", ["type": "hotel"]).first.map(\.id), ["type", "title", "start", "end", "checkin", "booking"])
        // the rest is under More, each box once, and the zones only there
        for k in WalletKinds.all {
            let types = k.id == "pass" ? WalletKinds.passTypes.map(\.id) : [""]
            for t in types {
                let f = form(k.id, ["type": t])
                let ids = f.first.map(\.id) + f.more.map(\.id)
                XCTAssertEqual(Set(ids).count, ids.count, "\(k.id) \(t)")
                XCTAssertEqual(Set(ids), Set(WalletKinds.asks(k.id, type: t).map(\.id)), "\(k.id) \(t)")
                XCTAssertLessThan(f.first.count, 9)
                XCTAssertFalse(f.first.contains { $0.id.hasPrefix("zone") })
            }
        }
        let more = WalletForm("pass").more.map(\.id)
        XCTAssertTrue(["zone", "zone_end", "boarding_group", "gate"].allSatisfy(more.contains))
        XCTAssertFalse((more + WalletForm("card").more.map(\.id)).contains { ["barcode", "sequence", "last4"].contains($0) })
        XCTAssertTrue(["type", "lost", "network"].allSatisfy(WalletForm("card").more.map(\.id).contains))
        XCTAssertEqual(form("card", ["lost": "0000", "bank": "Sample Bank"]).moreFilled, 2)
    }

    func testDatesAndBoarding() throws {
        let d = try XCTUnwrap(WalletTimes.date("2026-12-29T21:40"))
        XCTAssertEqual(WalletTimes.day(of: d), "2026-12-29")
        XCTAssertEqual(WalletTimes.clock(of: d), "21:40")
        XCTAssertNil(WalletTimes.clock("2026-12-29"))
        XCTAssertEqual(form("pass", ["type": "flight", "start": "2026-12-29T21:40", "boards": "20:55"]).fields["boards"], "2026-12-29T20:55")
        // it leaves just after midnight and boards the evening before
        XCTAssertEqual(form("pass", ["type": "flight", "start": "2027-01-01T00:20", "boards": "23:40"]).fields["boards"], "2026-12-31T23:40")
        XCTAssertNotNil(form("pass", ["type": "flight", "boards": "23:40"]).problem)
    }

    func testWhichEndsAreWrong() {
        func wrong(_ type: String, _ start: String, _ end: String, _ zones: (String, String)? = nil) -> Bool {
            form("pass", ["type": type, "start": start, "end": end, "zone": zones?.0 ?? "", "zone_end": zones?.1 ?? ""]).problem != nil
        }
        XCTAssertFalse(wrong("hotel", "2026-12-30", "2027-01-03"))
        XCTAssertTrue(wrong("hotel", "2026-12-30", "2026-12-29"))
        XCTAssertTrue(wrong("event", "2026-12-30T20:00", "2026-12-30T18:00"))
        // over the date line it lands before it left, by the clocks there
        XCTAssertFalse(wrong("flight", "2026-12-30T21:00", "2026-12-30T09:00"))
        XCTAssertFalse(wrong("flight", "2026-12-30T21:00", "2026-12-30T09:00", ("540", "-600")))
        XCTAssertTrue(wrong("flight", "2026-12-30T21:00", "2026-12-30T09:00", ("540", "540")))
        XCTAssertTrue(wrong("flight", "2026-12-30", "2026-12-28"))
    }

    func testZones() {
        let winter = WalletTimes.zones(on: "2026-12-29"), summer = WalletTimes.zones(on: "2026-07-01")
        XCTAssertTrue(winter.contains { $0.id == "330" && $0.label.contains("Delhi") && $0.label.hasSuffix("(UTC+5:30)") })
        XCTAssertTrue(winter.contains { $0.id == "60" && $0.label.contains("Paris") })
        XCTAssertTrue(summer.contains { $0.id == "120" && $0.label.contains("Paris") })
        XCTAssertEqual(winter.map(\.id), winter.map(\.id).sorted { Int($0)! < Int($1)! })
        XCTAssertTrue(WalletTimes.zones(on: "", keep: "825").contains { $0.id == "825" && $0.label == "UTC+13:45" })
    }

    // MARK: barcodes

    private func code(_ legs: [(String, String, String, String)]) -> String {
        func wide(_ t: String, _ n: Int) -> String { t.padding(toLength: n, withPad: " ", startingAt: 0) }
        return "M\(legs.count)" + wide("SAMPLE/SOMEONE", 20) + "E" + legs.map { from, to, line, day in
            wide("SAMPLE", 7) + from + to + wide("NX", 3) + wide(line, 5) + day + "Y" + "024A" + "0007 " + "1" + "00"
        }.joined()
    }

    func testSeveralFlightsInOneCode() throws {
        var f = WalletForm("pass")
        f["note"] = "Aisle"
        let two = f.flights(code([("DEL", "HKG", "0412", "363"), ("HKG", "HND", "0500", "364")]), format: "aztec", today: "2026-12-29")
        XCTAssertEqual(two.map { $0.fields["title"] }, ["DEL to HKG", "HKG to HND"])
        XCTAssertEqual(two.map { $0.fields["trip"] }, ["DEL to HND", "DEL to HND"])
        XCTAssertEqual(two.map { $0.fields["start"] }, ["2026-12-29", "2026-12-30"])
        XCTAssertEqual(two.map { $0.fields["line"] }, ["412", "500"])
        XCTAssertEqual(two.map { $0.fields["barcode_format"] }, ["aztec", "aztec"])
        XCTAssertEqual(two.map { $0.fields["note"] }, ["Aisle", nil])
        XCTAssertTrue(two.allSatisfy { $0.isTouched && $0.problem == nil })
        let back = WalletForm("pass").flights(code([("DEL", "BOM", "0001", "363"), ("BOM", "DEL", "0002", "364")]), format: "qr", today: "2026-12-29")
        XCTAssertEqual(back.first?.fields["trip"], "DEL to BOM")
        let four = WalletForm("pass").flights(code(Array(repeating: ("DEL", "BOM", "0001", "363"), count: 4)), format: "qr", today: "2026-12-29")
        XCTAssertEqual(four.count, 4)
    }

    func testOneFlightKeepsWhatHeTyped() {
        var f = WalletForm("pass")
        f["seat"] = "1a"
        f["start"] = "2026-12-29T21:40"
        let one = f.flights(code([("DEL", "HND", "0412", "363")]), format: "aztec", today: "2026-12-29")
        XCTAssertEqual(one.count, 1)
        XCTAssertEqual([one[0].fields["seat"], one[0].fields["start"], one[0].fields["trip"]], ["1A", "2026-12-29T21:40", nil])
        // another pass than the one read before: nothing of that one stays
        let other = one[0].flights(code([("BOM", "DEL", "0088", "364")]), format: "aztec", today: "2026-12-29")
        XCTAssertEqual([other[0].fields["title"], other[0].fields["seat"]], ["BOM to DEL", "24A"])
        XCTAssertTrue(f.flights("SAMPLE-GARDEN-0000", format: "qr").isEmpty)
        f.keep(code: "SAMPLE-GARDEN-0000", format: "qr")
        XCTAssertEqual(f.fields["barcode"], "SAMPLE-GARDEN-0000")
    }

    /// Typed, with no zone picked: the clocks at its airports. One he picked stays.
    func testATypedFlightHasItsAirportsClocks() {
        var f = WalletForm("pass")
        f["type"] = "flight"; f["from"] = "DEL"; f["to"] = "NRT"; f["start"] = "2031-05-04T01:00"; f["end"] = "2031-05-04T12:30"
        XCTAssertEqual(f.fields["zone"], "330")
        XCTAssertEqual(f.fields["zone_end"], "540")
        f["zone"] = "60"
        XCTAssertEqual(f.fields["zone"], "60")
        f["type"] = "train"; f["zone"] = ""
        XCTAssertNil(f.fields["zone"])
    }
    /// Search and a trip's name go by the city, which the form never asks for (Dec 29: it was worked out and then left out)
    func testAFlightKeepsTheCityItGoesTo() throws {
        XCTAssertEqual(form("pass", ["type": "flight", "from": "BOM", "to": "DEL"]).fields["place"], "Delhi")
        XCTAssertNil(form("pass", ["type": "train", "from": "BOM", "to": "DEL"]).fields["place"])
        let read = try XCTUnwrap(WalletPassFile.forms(WalletSample.pkpass, today: "2026-12-29").first)
        XCTAssertEqual(read.fields["place"], "Delhi")
        var e = WalletForm(try row("pass", #"{"type":"flight","from":"BOM","to":"DEL","place":"Delhi","start":"2027-03-14T09:25"}"#))
        e["seat"] = "1A"
        XCTAssertEqual(Set(e.changes.keys), ["seat"])
        e["to"] = "HND"
        XCTAssertEqual(e.changes["place"], "Tokyo")
    }

    func testTextOutsideASCII() {
        XCTAssertEqual(WalletBarcode.bytes("Zoë", format: "qr"), Data([0x5A, 0x6F, 0xEB]))
        XCTAssertNil(WalletBarcode.bytes("Zoë", format: "code128"))
        XCTAssertEqual(WalletBarcode.bytes("東", format: "qr"), Data("東".utf8))
        XCTAssertEqual(WalletBarcode.text(read: "Zoﾋ", raw: Data([0x5A, 0x6F, 0xEB])), "Zoë")
        // (UTF-8 in the code: a character for each byte, so it is drawn as the same code)
        let two = WalletBarcode.text(read: "Zoë", raw: Data("Zoë".utf8))
        XCTAssertEqual(two, "ZoÃ«")
        XCTAssertEqual(WalletBarcode.bytes(two, format: "qr"), Data("Zoë".utf8))
        XCTAssertEqual(WalletBarcode.text(read: "Zoe", raw: Data("Zoë".utf8)), "Zoe")
        XCTAssertEqual(WalletBarcode.text(read: "Zoë", raw: nil), "Zoë")
        XCTAssertEqual(WalletBarcode.text(read: "SAMPLE", raw: Data([0x40, 0xEB])), "SAMPLE")
    }

    // MARK: editing, and what may not get out

    func testAnEditChangesOnlyWhatHeChanged() throws {
        var f = WalletForm(try row("card", #"{"bank":"Sample Bank","expiry":"2031-03","network":"Visa","last4":"0000"}"#, secrets: #"["number","pin"]"#, title: "Sample Bank"))
        XCTAssertFalse(f.isTouched)
        XCTAssertTrue(f.changes.isEmpty)
        XCTAssertEqual(f["expiry"], "03/31")
        XCTAssertEqual(f["number"], "", "a secret is never filled in by itself")
        XCTAssertEqual(f["title"], "", "a name Nexus gave follows the bank")
        f["bank"] = "Other Sample Bank"
        f["expiry"] = ""
        f.change("pin")
        XCTAssertTrue(f.isTouched)
        XCTAssertEqual(f.changes, ["bank": "Other Sample Bank", "title": "Other Sample Bank", "expiry": nil], "Change with nothing typed keeps the old one")
        f["pin"] = "0000"
        XCTAssertEqual(f.changes["pin"], "0000")
        f.empty("pin")
        XCTAssertEqual(f.changes["pin"], .some(nil))
        f.keep("pin")
        XCTAssertFalse(f.changes.keys.contains("pin"))
    }

    func testAPassEditedAsItIs() throws {
        let r = try row("pass", #"{"type":"flight","from":"DEL","to":"HND","start":"2026-12-29T21:40","boards":"2026-12-29T20:55","zone":330,"barcode":"SAMPLE","barcode_format":"qr"}"#, title: "Off to see the sea")
        var f = WalletForm(r)
        XCTAssertTrue(f.changes.isEmpty)
        XCTAssertEqual([f["title"], f["boards"], f["zone"]], ["Off to see the sea", "20:55", "330"])
        // the day moves, and boarding with it
        f["start"] = "2026-12-30T21:40"
        // (and where it lands gets its city and its clock, which nobody had picked)
        XCTAssertEqual(f.changes, ["start": "2026-12-30T21:40", "boards": "2026-12-30T20:55", "zone_end": "540", "place": "Tokyo"])
    }

    func testABlankFormMayClose() {
        for k in WalletKinds.all { XCTAssertFalse(WalletForm(k.id).isTouched, k.id) }
        XCTAssertFalse(form("pass", ["type": "hotel"]).isTouched)
        XCTAssertTrue(form("note", ["title": "x"]).isTouched)
        XCTAssertEqual(form("login", ["site": "https://www.shop.example/in", "password": "SAMPLE"]).fields["title"], "shop.example")
    }

    func testWordsNeverRepeatWhatWasTyped() {
        let f = form("card", ["number": "0000 0000 0000 0472", "expiry": "1399", "pin": "7319", "cvv": "842"])
        let g = form("pass", ["type": "event", "title": "Marked", "start": "2026-12-30", "end": "2026-12-29"])
        let said = [f.problem, f.hint, g.problem, f.autoTitle].compactMap { $0 } + ["\(f)", String(reflecting: f), "\([f])", "\(Mirror(reflecting: f).children.count)"]
        XCTAssertEqual(said.count, 8)
        for t in said { for mark in ["0472", "13/", "99", "7319", "842", "Marked", "2026"] { XCTAssertFalse(t.contains(mark), t) } }
    }
}
