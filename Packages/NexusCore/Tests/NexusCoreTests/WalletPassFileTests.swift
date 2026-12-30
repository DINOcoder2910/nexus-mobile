import XCTest
@testable import NexusCore

/// Apple Wallet's files, made here with made-up data only.
final class WalletPassFileTests: XCTestCase {
    private let today = "2026-12-20"

    /// A zip whose files are stored as they are. `claims`: the size it says a file has unpacked.
    private func zip(_ files: [(String, Data)], claims: Int? = nil) -> Data {
        func le(_ n: Int, _ bytes: Int) -> [UInt8] { (0..<bytes).map { UInt8((n >> (8 * $0)) & 0xFF) } }
        var out: [UInt8] = [], list: [UInt8] = []
        for (name, d) in files {
            let n = Array(name.utf8), size = le(d.count, 4) + le(claims ?? d.count, 4)
            list += le(0x0201_4b50, 4) + le(20, 2) + le(20, 2) + le(0, 2) + le(0, 2) + le(0, 4) + le(0, 4) + size + le(n.count, 2) + le(0, 12) + le(out.count, 4) + n
            out += le(0x0403_4b50, 4) + le(20, 2) + le(0, 2) + le(0, 2) + le(0, 4) + le(0, 4) + size + le(n.count, 2) + le(0, 2) + n + [UInt8](d)
        }
        let end = le(0x0605_4b50, 4) + le(0, 4) + le(files.count, 2) + le(files.count, 2) + le(list.count, 4) + le(out.count, 4) + le(0, 2)
        return Data(out + list + end)
    }
    private func pass(_ json: String, _ more: [(String, Data)] = []) -> Data { zip([("pass.json", Data(json.utf8))] + more) }
    private func forms(_ json: String, _ more: [(String, Data)] = []) -> [WalletForm] { WalletPassFile.forms(pass(json, more), today: today) }
    private func check(_ f: WalletForm?, _ want: [String: String], file: StaticString = #filePath, line: UInt = #line) {
        guard let f else { return XCTFail("no pass", file: file, line: line) }
        for (n, t) in want.sorted(by: { $0.key < $1.key }) { XCTAssertEqual(f[n], t, n, file: file, line: line) }
        XCTAssertNil(f.problem, file: file, line: line)
    }
    private let code = WalletSample.barcode(day: "2026-12-29")

    func testAFlightByApplesOwnTags() {
        let f = forms(#"""
        {"formatVersion":1,"organizationName":"Sample Air","description":"Boarding pass","voided":true,"expirationDate":"2020-01-01T00:00:00Z",
         "barcodes":[{"format":"PKBarcodeFormatEAN13","message":"0"},{"format":"PKBarcodeFormatAztec","message":"\#(code)","messageEncoding":"iso-8859-1"}],
         "semantics":{"airlineCode":"NX","flightNumber":412,"departureAirportCode":"DEL","destinationAirportCode":"HND","originalDepartureDate":"2026-12-29T21:10+05:30","currentDepartureDate":"2026-12-29T16:10:00Z",
           "currentBoardingDate":"2026-12-29T20:55+05:30","currentArrivalDate":"2026-12-30T08:55:00+09:00","departureTerminal":"3","boardingGroup":"2","confirmationNumber":"SAMPLE","seats":[{"seatRow":"24","seatNumber":"A"}]},
         "boardingPass":{"transitType":"PKTransitTypeAir","headerFields":[{"key":"gate","label":"GATE","value":"11","semantics":{"departureGate":"12"}}],
           "auxiliaryFields":[{"key":"pax","label":"Passenger","value":"Someone Sample","semantics":{"passengerName":{"givenName":"Someone","familyName":"Sample"}}}]}}
        """#)
        XCTAssertEqual(f.count, 1)
        // (its leaving is written in UTC, and shown on Delhi's clocks)
        check(f.first, ["type": "flight", "carrier": "NX", "line": "412", "from": "DEL", "to": "HND", "start": "2026-12-29T21:40", "zone": "330", "boards": "20:55", "end": "2026-12-30T08:55", "zone_end": "540", "gate": "12", "terminal": "3",
                        "boarding_group": "2", "seat": "24A", "booking": "SAMPLE", "name": "Someone Sample", "sequence": "7", "place": "Tokyo", "barcode": code, "barcode_format": "aztec"])
    }
    func testAFlightByItsWords() {
        let f = forms(#"""
        {"relevantDate":"2026-12-29T20:55+05:30","barcode":{"format":"PKBarcodeFormatPDF417","message":"\#(code)"},
         "boardingPass":{"transitType":"PKTransitTypeAir","headerFields":[{"key":"g","label":"GATE","value":"11"}],
           "primaryFields":[{"key":"origin","label":"Delhi","value":"DEL"},{"key":"destination","label":"Tokyo","value":"HND"}],
           "secondaryFields":[{"key":"p","label":"PASSENGER","value":"Someone Sample"}],
           "auxiliaryFields":[{"key":"boardingTime","label":"","value":"8:55 PM"},{"key":"departureTime","label":"","value":"9:40 PM"},{"key":"s","label":"SEAT","value":"24A"}],
           "backFields":[{"key":"t","label":"Ticket number","value":"000 0000000000"},{"key":"terms","label":"Terms","value":"See https://air.example"}]}}
        """#)
        check(f.first, ["start": "2026-12-29T21:40", "boards": "20:55", "zone": "330", "zone_end": "540", "gate": "11", "seat": "24A", "from": "DEL", "to": "HND", "line": "412", "name": "Someone Sample", "ticket": "000 0000000000", "barcode_format": "pdf417"])
        XCTAssertTrue(f[0].unsure.isEmpty)
        // only the moment it wants to be shown: may be the boarding
        let g = forms(#"{"relevantDates":[{"date":"2026-12-29T21:40+05:30"}],"boardingPass":{"transitType":"PKTransitTypeAir","primaryFields":[{"key":"a","value":"DEL"},{"key":"b","value":"HND"}],"auxiliaryFields":[{"key":"flight","label":"FLIGHT","value":"NX412"}]}}"#)
        check(g.first, ["start": "2026-12-29T21:40", "line": "412", "from": "DEL"])
        XCTAssertTrue(WalletReading.note(g).contains("Check the date"))
    }
    func testACodeWithTwoFlights() {
        let two = "M2" + "SAMPLE/SOMEONE".padding(toLength: 20, withPad: " ", startingAt: 0) + "ESAMPLE BOMDELNX 0088 363Y007C0007 100SAMPLE DELHNDNX 0412 364Y024A0003 100"
        let f = forms(#"{"barcodes":[{"format":"PKBarcodeFormatAztec","message":"\#(two)"}],"semantics":{"airlineCode":"NX","flightNumber":412,"departureGate":"11","currentDepartureDate":"2026-12-30T21:40+05:30"},"boardingPass":{"transitType":"PKTransitTypeAir"}}"#)
        XCTAssertEqual(f.map { $0["line"] }, ["88", "412"])
        XCTAssertEqual(f.map { $0["gate"] }, ["", "11"])
        XCTAssertEqual(f.map { $0["start"] }, ["2026-12-29", "2026-12-30T21:40"])
        XCTAssertEqual(f.map { $0["seat"] }, ["7C", "24A"])
        XCTAssertEqual(f.map { $0["trip"] }, ["BOM to HND", "BOM to HND"])
        // one file with a pass for each of them, both with the whole code
        let a = pass(#"{"barcode":{"format":"PKBarcodeFormatAztec","message":"\#(two)"},"boardingPass":{"transitType":"PKTransitTypeAir"}}"#)
        XCTAssertEqual(WalletPassFile.forms(zip([("1.pkpass", a), ("2.pkpass", a), ("notes.txt", Data())]), today: today).count, 2)
        XCTAssertTrue(WalletPassFile.isPass(zip([("1.pkpass", a)])))
    }
    func testATrainAndABus() {
        let f = forms(#"""
        {"barcode":{"format":"PKBarcodeFormatQR","message":"SAMPLE-RAIL-é"},
         "semantics":{"transitProvider":"Sample Rail","vehicleNumber":"9014","departureStationName":"London","destinationStationName":"Paris","departurePlatform":"5","carNumber":"8","seats":[{"seatNumber":"61"}],
           "originalDepartureDate":"2026-12-29T09:31+00:00","originalArrivalDate":"2026-12-29T12:47+01:00"},"boardingPass":{"transitType":"PKTransitTypeTrain"}}
        """#)
        check(f.first, ["type": "train", "carrier": "Sample Rail", "line": "9014", "from": "London", "to": "Paris", "start": "2026-12-29T09:31", "end": "2026-12-29T12:47", "zone": "0", "zone_end": "60", "gate": "5", "seat": "CAR 8, 61", "barcode": "SAMPLE-RAIL-é", "barcode_format": "qr"])
        let g = forms(#"{"boardingPass":{"transitType":"PKTransitTypeBus","primaryFields":[{"key":"from","label":"From","value":"Delhi"},{"key":"to","label":"To","value":"Jaipur"}],"secondaryFields":[{"key":"d","label":"Date","value":"29 Dec 2026"},{"key":"t","label":"Departs","value":"23:15"},{"key":"s","label":"Seat","value":"L4"}]}}"#)
        check(g.first, ["type": "bus", "from": "Delhi", "to": "Jaipur", "start": "2026-12-29T23:15", "seat": "L4"])
    }
    func testAnEventAndItsLanguages() {
        let json = #"""
        {"logoText":"Sample Tickets","relevantDate":"2027-01-02T10:00:00+09:00","barcode":{"format":"PKBarcodeFormatCode128","message":"SAMPLE-0000"},
         "eventTicket":{"primaryFields":[{"key":"event","label":"event_label","value":"event_value"}],"secondaryFields":[{"key":"v","label":"venue_label","value":"Sample Hall"}],"auxiliaryFields":[{"key":"r","label":"ROW","value":"C"},{"key":"s","label":"SEAT","value":12}]}}
        """#
        let en = "/* words */\n\"event_label\" = \"EVENT\";\n\"event_value\" = \"The \\\"Garden\\\"\";\n\"venue_label\" = \"VENUE\"; // where\n"
        let ja = "\"event_label\" = \"公演名\";\n\"event_value\" = \"庭園\";\n\"venue_label\" = \"会場\";"
        let utf16 = Data([0xFF, 0xFE]) + (en.data(using: .utf16LittleEndian) ?? Data())
        let want = ["type": "event", "place": "Sample Hall", "start": "2027-01-02T10:00", "zone": "540", "seat": "ROW C, SEAT 12", "barcode_format": "code128"]
        check(forms(json, [("ja.lproj/pass.strings", Data(ja.utf8)), ("en.lproj/pass.strings", utf16)]).first, want.merging(["title": "The \"Garden\""]) { $1 })
        check(forms(json, [("ja.lproj/pass.strings", Data(ja.utf8))]).first, want.merging(["title": "庭園"]) { $1 })
        let tags = forms(#"{"semantics":{"eventName":"Garden","venueName":"Sample Hall","eventStartDate":"2027-01-02T10:00+09:00","eventEndDate":"2027-01-02T12:00+09:00","venueEntrance":"West","seats":[{"seatSection":"3","seatRow":"C","seatNumber":"12"}]},"eventTicket":{}}"#)
        check(tags.first, ["title": "Garden", "end": "2027-01-02T12:00", "gate": "WEST", "seat": "BLOCK 3, ROW C, SEAT 12"])
    }
    func testAStayAndACard() {
        let f = forms(#"{"organizationName":"Hotel Sample","generic":{"primaryFields":[{"key":"in","label":"CHECK-IN","value":"2026-12-30T15:00+09:00","dateStyle":"PKDateStyleShort"}],"secondaryFields":[{"key":"checkOut","label":"","value":"3 Jan 2027"},{"key":"c","label":"CONFIRMATION","value":"SAMPLE0000"}],"backFields":[{"key":"a","label":"Address","value":"1 Sample Street, Tokyo"}]}}"#)
        check(f.first, ["type": "hotel", "title": "Hotel Sample", "start": "2026-12-30", "end": "2027-01-03", "checkin": "15:00", "booking": "SAMPLE0000", "place": "Tokyo"])
        let g = forms(#"{"logoText":"Sample Coffee","barcode":{"format":"PKBarcodeFormatQR","message":"SAMPLE"},"storeCard":{"primaryFields":[{"key":"balance","label":"BALANCE","value":0}]}}"#)
        check(g.first, ["type": "other", "title": "Sample Coffee", "barcode": "SAMPLE"])
        let ship = forms(#"{"boardingPass":{"transitType":"PKTransitTypeBoat","primaryFields":[{"key":"a","value":"Sample Bay"},{"key":"b","value":"Sample Island"}]}}"#)
        check(ship.first, ["type": "other", "title": "Sample Bay to Sample Island"])
    }

    func testWhatIsNoPassOrBroken() {
        let good = pass(#"{"barcode":{"format":"PKBarcodeFormatAztec","message":"\#(code)"},"boardingPass":{"transitType":"PKTransitTypeAir"}}"#)
        XCTAssertTrue(WalletPassFile.isPass(good))
        for n in stride(from: 0, to: good.count, by: 7) { XCTAssertEqual(WalletPassFile.forms(good.prefix(n), today: today).count, 0) }
        // (a slice, whose first byte is not at 0)
        XCTAssertEqual(WalletPassFile.forms((Data([1, 2, 3]) + good).dropFirst(3), today: today).count, 1)
        XCTAssertFalse(WalletPassFile.isPass(zip([("notes.txt", Data("SAMPLE".utf8))])))
        XCTAssertFalse(WalletPassFile.isPass(Data("%PDF-1.7".utf8)))
        XCTAssertFalse(WalletPassFile.isPass(Data()))
        for t in ["", "{", "[]", "null", "{}", #"{"boardingPass":[]}"#, #"{"boardingPass":7,"semantics":"x","barcodes":{"a":1}}"#, String(repeating: "[", count: 200_000)] { XCTAssertTrue(forms(t).isEmpty, String(t.prefix(40))) }
        // wrong kinds everywhere, and it still answers
        XCTAssertEqual(forms(#"{"barcodes":[3,{"message":4}],"semantics":{"seats":"24A","passengerName":3,"currentDepartureDate":"soon","flightNumber":[]},"relevantDates":"x","boardingPass":{"transitType":3,"primaryFields":[1,{"value":null}],"headerFields":{}}}"#).count, 1)
        // it says it is 3 GB unpacked
        let json = Data(#"{"boardingPass":{"transitType":"PKTransitTypeAir"}}"#.utf8)
        XCTAssertTrue(WalletPassFile.forms(zip([("pass.json", json)], claims: 3 << 30), today: today).isEmpty)
        XCTAssertTrue(WalletPassFile.forms(zip([("pass.json", Data(count: WalletPassFile.most + 1))]), today: today).isEmpty)
    }
    func testAnyByteChangedNeverStopsIt() {
        let good = [UInt8](pass(#"{"barcode":{"format":"PKBarcodeFormatAztec","message":"\#(code)"},"boardingPass":{"transitType":"PKTransitTypeAir"}}"#, [("en.lproj/pass.strings", Data("\"a\" = \"b\\".utf8))]))
        for i in good.indices {
            var bad = good
            bad[i] ^= 0xFF
            _ = WalletPassFile.forms(Data(bad), today: today)
        }
        XCTAssertEqual(WalletPassFile.strings(Data("\"a\" = \"\\U00e9\"; \"c\"; \"d\" = \"e\";".utf8)), ["a": "é", "d": "e"])
    }
}
