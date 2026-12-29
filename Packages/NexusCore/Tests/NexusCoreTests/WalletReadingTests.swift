import XCTest
@testable import NexusCore

/// Passes read from a page's words and barcodes. Made-up data only: no airline NX, nobody is called that.
final class WalletReadingTests: XCTestCase {
    private let today = "2026-12-20"

    /// Lines at (x, y) in parts of the page, as wide as their letters
    private func page(_ lines: [(String, Double, Double)], codes: [WalletCodeSeen] = [], height: Double = 0.02) -> WalletSheet {
        WalletSheet(words: lines.map { WalletWord(text: $0.0, x: $0.1, y: $0.2, width: 0.012 * Double($0.0.count), height: height) }, codes: codes)
    }
    private func list(_ lines: String, codes: [WalletCodeSeen] = []) -> WalletSheet {
        page(lines.split(separator: "\n").enumerated().map { (String($0.element), 0.1, 0.03 + 0.03 * Double($0.offset)) }, codes: codes)
    }
    private func read(_ s: WalletSheet...) -> [WalletForm] { WalletReading.passes(s, today: today).map(\.form) }
    private func check(_ f: WalletForm?, _ want: [String: String], file: StaticString = #filePath, line: UInt = #line) {
        guard let f else { return XCTFail("no pass", file: file, line: line) }
        for (n, t) in want.sorted(by: { $0.key < $1.key }) { XCTAssertEqual(f[n], t, n, file: file, line: line) }
        XCTAssertNil(f.problem, file: file, line: line)
    }
    private func code(name: String = "SAMPLE/SOMEONE", legs: [(String, String, String, Int, String)]) -> WalletCodeSeen {
        func wide(_ t: String, _ n: Int) -> String { t.padding(toLength: n, withPad: " ", startingAt: 0) }
        let flights = legs.map { from, to, line, day, seat in "SAMPLE " + from + to + "NX " + wide(line, 5) + String(format: "%03d", day) + "Y" + seat + "0007 " + "1" + "00" }
        return WalletCodeSeen(text: "M\(legs.count)" + wide(name, 20) + "E" + flights.joined(), format: "aztec")
    }
    private let boardingPass: [(String, Double, Double)] = [
        ("NX SAMPLE AIR", 0.05, 0.03), ("BOARDING PASS", 0.6, 0.03),
        ("PASSENGER NAME", 0.05, 0.10), ("SAMPLE/SOMEONE", 0.05, 0.13),
        ("FROM", 0.05, 0.20), ("TO", 0.5, 0.20), ("DELHI (DEL)", 0.05, 0.23), ("TOKYO (HND)", 0.5, 0.23),
        ("FLIGHT", 0.05, 0.30), ("DATE", 0.25, 0.30), ("DEPARTURE", 0.45, 0.30), ("ARRIVAL", 0.7, 0.30),
        ("NX 4I2", 0.05, 0.33), ("29DEC26", 0.25, 0.33), ("2I:40", 0.45, 0.33), ("08:55 +1", 0.7, 0.33),
        ("BOARDING", 0.05, 0.40), ("GATE", 0.25, 0.40), ("SEAT", 0.45, 0.40), ("SEQ NO", 0.7, 0.40),
        ("2O:55", 0.05, 0.43), ("11", 0.25, 0.43), ("24A", 0.45, 0.43), ("0007", 0.7, 0.43),
        ("PNR", 0.05, 0.50), ("CLASS", 0.25, 0.50), ("GROUP", 0.45, 0.50), ("TERMINAL", 0.7, 0.50),
        ("SAMPLE", 0.05, 0.53), ("ECONOMY", 0.25, 0.53), ("2", 0.45, 0.53), ("3", 0.7, 0.53),
        ("Gate closes 20 minutes before departure", 0.05, 0.60),
    ]
    private let flight = ["type": "flight", "carrier": "NX", "line": "412", "from": "DEL", "to": "HND", "place": "Tokyo", "start": "2026-12-29T21:40", "end": "2026-12-30T08:55", "boards": "20:55",
                          "gate": "11", "seat": "24A", "sequence": "7", "name": "SAMPLE/SOMEONE", "booking": "SAMPLE", "boarding_group": "2", "terminal": "3", "zone": "330", "zone_end": "540"]

    // MARK: flights

    /// The day is in the code alone, the times in the words alone, as on many paper passes (the drawn pass of the UI tests).
    func testTimesOfAPassThatPrintsNoDay() {
        func pass(_ number: String) -> WalletSheet {
            page([("BOARDING PASS", 0.05, 0.06), ("SAMPLE/SOMEONE", 0.05, 0.14), ("DEL", 0.05, 0.25), ("HND", 0.28, 0.25),
                  ("FLIGHT", 0.05, 0.42), ("SEAT", 0.23, 0.42), ("GATE", 0.40, 0.42), (number, 0.05, 0.47), ("24A", 0.23, 0.47), ("14", 0.40, 0.47),
                  ("BOARDING", 0.05, 0.59), ("DEPARTURE", 0.23, 0.59), ("20:55", 0.05, 0.64), ("21:40", 0.23, 0.64)],
                 codes: [code(legs: [("DEL", "HND", "0412", 363, "024A")])], height: 0.03)
        }
        let f = read(pass("NX 412"))
        XCTAssertEqual(f.count, 1)
        check(f.first, ["start": "2026-12-29T21:40", "boards": "20:55", "gate": "14", "seat": "24A"])
        // (another flight's times are not this one's)
        XCTAssertFalse(read(pass("NX 999")).contains { $0["line"] == "999" && !$0["start"].isEmpty })
    }

    func testABoardingPassWithItsLabelsAboveTheirValues() {
        let f = read(page(boardingPass))
        XCTAssertEqual(f.count, 1)
        check(f.first, flight.merging(["cabin": "ECONOMY", "barcode": ""]) { $1 })
        XCTAssertEqual(WalletReading.note(f), "Filled in: from, to, number, day, time, end, boarding time, seat, gate, terminal, who it's for and booking code. Not found: barcode.")
    }
    func testTheCodeWinsAndTheWordsFillTheRest() {
        // the words have another seat than the code
        let words = boardingPass.map { $0.0 == "24A" ? ("21A", $0.1, $0.2) : $0 }
        let c = code(legs: [("DEL", "HND", "0412", 363, "024A")])
        let f = read(page(words, codes: [c]))
        XCTAssertEqual(f.count, 1)
        check(f.first, flight.merging(["cabin": "Y", "barcode": c.text, "barcode_format": "aztec"]) { $1 })
        XCTAssertFalse(WalletReading.note(f).contains("Not found"))
    }
    func testACodeAloneAndItsLegs() {
        let one = read(WalletSheet(words: [], codes: [code(legs: [("DEL", "HND", "0412", 363, "024A")])]))
        check(one.first, ["start": "2026-12-29", "place": "Tokyo", "zone": "330", "zone_end": "540", "end": "", "trip": ""])
        XCTAssertEqual(WalletReading.note(one), "Filled in: from, to, number, day, seat, who it's for, booking code and barcode. Not found: time.")
        let two = read(WalletSheet(words: [], codes: [code(legs: [("BOM", "DEL", "0088", 363, "007C"), ("DEL", "HND", "0412", 364, "024A")])]))
        XCTAssertEqual(two.map { $0["line"] }, ["88", "412"])
        XCTAssertEqual(two.map { $0["start"] }, ["2026-12-29", "2026-12-30"])
        XCTAssertEqual(two.map { $0["trip"] }, ["BOM to HND", "BOM to HND"])
    }
    func testLabelsBesideTheirValuesInOneLine() {
        let f = read(list("""
        Your flight is booked
        Booking reference: SAMPLE
        Passenger: Someone Sample
        Flight: NX 88   Class: Economy
        From: Delhi   To: Mumbai (BOM)
        Departure: Sat 2 Jan, 9:15 am
        Arrival: 11:30 am
        Seat: 7C
        """))
        XCTAssertEqual(f.count, 1)
        check(f.first, ["carrier": "NX", "line": "88", "from": "DEL", "to": "BOM", "start": "2027-01-02T09:15", "end": "2027-01-02T11:30", "seat": "7C", "booking": "SAMPLE", "name": "Someone Sample", "cabin": "Economy", "place": "Mumbai"])
    }
    func testSingleWordsAsAPDFGivesThem() {
        var words: [WalletWord] = []
        for (t, x, y) in boardingPass {
            var at = x
            for w in t.split(separator: " ") { words.append(WalletWord(text: String(w), x: at, y: y, width: 0.012 * Double(w.count), height: 0.02)); at += 0.012 * Double(w.count) + 0.006 }
        }
        check(read(WalletSheet(words: words)).first, flight)
    }
    func testLabelsReadAsOneLine() {
        let f = read(page([("BOARDING PASS", 0.05, 0.03), ("SAMPLE/SOMEONE MR", 0.05, 0.07), ("Delhi (DEL) → Tokyo (HND)", 0.05, 0.12), ("Flight Date Boarding Time Gate Seat Seq", 0.05, 0.20), ("NX 412 29 Dec 2026 20:55 11 24A 0007", 0.05, 0.23), ("PNR SAMPLE", 0.05, 0.3)]))
        XCTAssertEqual(f.count, 1)
        check(f.first, ["carrier": "NX", "line": "412", "from": "DEL", "to": "HND", "start": "2026-12-29", "boards": "20:55", "gate": "11", "seat": "24A", "sequence": "7", "booking": "SAMPLE"])
    }
    func testAnItineraryWithATable() {
        let f = read(page([
            ("Electronic ticket itinerary", 0.05, 0.03), ("Airline PNR: SAMPLE", 0.05, 0.07),
            ("Passengers", 0.05, 0.12), ("Someone Sample", 0.05, 0.15),
            ("Flight", 0.05, 0.25), ("From", 0.2, 0.25), ("To", 0.4, 0.25), ("Departure", 0.6, 0.25), ("Arrival", 0.8, 0.25),
            ("NX 412", 0.05, 0.28), ("Delhi (DEL)", 0.2, 0.28), ("Tokyo (HND)", 0.4, 0.28), ("29 Dec 2026", 0.6, 0.28), ("30 Dec 2026", 0.8, 0.28), ("21:40", 0.6, 0.31), ("08:55", 0.8, 0.31),
        ]))
        XCTAssertEqual(f.count, 1)
        check(f.first, ["carrier": "NX", "line": "412", "from": "DEL", "to": "HND", "start": "2026-12-29T21:40", "end": "2026-12-30T08:55", "booking": "SAMPLE", "name": "Someone Sample"])
    }
    func testTwoPeopleOnOnePage() {
        let other = boardingPass.map { t, x, y in (t == "SAMPLE/SOMEONE" ? "SAMPLE/OTHER" : t == "24A" ? "24B" : t == "0007" ? "0008" : t, x, 0.5 + y / 2) }
        let both = page(boardingPass.map { ($0.0, $0.1, $0.2 / 2) } + other, height: 0.01)
        let f = read(both)
        XCTAssertEqual(f.map { $0["name"] }, ["SAMPLE/SOMEONE", "SAMPLE/OTHER"])
        XCTAssertEqual(f.map { $0["seat"] }, ["24A", "24B"])
        XCTAssertEqual(f.map { $0["start"] }, ["2026-12-29T21:40", "2026-12-29T21:40"])
        // and with a code each
        let c = [code(legs: [("DEL", "HND", "0412", 363, "024A")]), code(name: "SAMPLE/OTHER", legs: [("DEL", "HND", "0412", 363, "024B")])]
        let g = read(WalletSheet(words: both.words, codes: c))
        XCTAssertEqual(g.map { $0["seat"] }, ["24A", "24B"])
        XCTAssertEqual(g.map { $0["sequence"] }, ["7", "7"])
        XCTAssertEqual(g.map { $0["boards"] }, ["20:55", "20:55"])
        XCTAssertEqual(WalletReading.note(g), "2 passes found.")
    }
    func testAPassAndItsStubAreOne() {
        let stub: [(String, Double, Double)] = [("SAMPLE/SOMEO", 0.9, 0.13), ("DEL", 0.9, 0.23), ("HND", 0.96, 0.23), ("NX 412", 0.9, 0.33), ("24A", 0.9, 0.43)]
        let f = read(page(boardingPass + stub))
        XCTAssertEqual(f.count, 1)
        check(f.first, flight)
    }
    func testThereAndBack() {
        let f = read(list("""
        Booking reference: SAMPLE
        Passenger: Someone Sample
        NX 412
        DEL → HND
        Date: 29 Dec 2026
        Departs: 21:40
        Arrives: 08:55+1
        NX 413
        HND → DEL
        Date: 5 Jan 2027
        Departs: 11:00
        Arrives: 17:30
        """))
        XCTAssertEqual(f.map { $0["line"] }, ["412", "413"])
        XCTAssertEqual(f.map { $0["from"] }, ["DEL", "HND"])
        XCTAssertEqual(f.map { $0["start"] }, ["2026-12-29T21:40", "2027-01-05T11:00"])
        XCTAssertEqual(f.map { $0["end"] }, ["2026-12-30T08:55", "2027-01-05T17:30"])
        XCTAssertEqual(f.map { $0["booking"] }, ["SAMPLE", "SAMPLE"])
        XCTAssertEqual(f.map { $0["trip"] }, ["DEL to HND", "DEL to HND"])
    }
    func testTheSamePassOnTwoPagesIsOne() {
        let c = code(legs: [("DEL", "HND", "0412", 363, "024A")])
        let r = WalletReading.passes([WalletSheet(words: [], codes: [c]), page(boardingPass)], today: today)
        XCTAssertEqual(r.count, 1)
        XCTAssertEqual(r.first?.sheet, 0)
        check(r.first?.form, flight)
        // two pages, two people
        let other = page(boardingPass.map { ($0.0 == "SAMPLE/SOMEONE" ? "SAMPLE/OTHER" : $0.0 == "24A" ? "24B" : $0.0, $0.1, $0.2) })
        XCTAssertEqual(WalletReading.passes([page(boardingPass), other, list("Conditions of carriage\nThe airline is not liable for delays")], today: today).map(\.sheet), [0, 1])
    }
    func testWhenItLands() {
        func end(_ from: String, _ to: String, _ leaves: String, _ lands: String) -> String? {
            read(list("BOARDING PASS\nFlight: NX 412\n\(from) → \(to)\nDate: 2026-12-29\nDeparture: \(leaves)\nArrival: \(lands)\nSeat: 24A")).first?["end"]
        }
        XCTAssertEqual(end("DEL", "HND", "21:40", "08:55"), "2026-12-30T08:55")
        XCTAssertEqual(end("LAX", "NRT", "11:00", "15:00"), "2026-12-30T15:00")
        XCTAssertEqual(end("NRT", "HNL", "20:00", "08:00"), "2026-12-29T08:00")
        XCTAssertEqual(end("NRT", "HNL", "00:05", "12:40"), "2026-12-28T12:40")
    }

    // MARK: other journeys

    func testAnIndianTrain() {
        let f = read(page([
            ("IRCTC Electronic Reservation Slip", 0.2, 0.03),
            ("PNR", 0.05, 0.10), ("Train No./Name", 0.35, 0.10), ("Class", 0.75, 0.10),
            ("0000000000", 0.05, 0.13), ("00951 / SAMPLE RAJDHANI", 0.35, 0.13), ("AC 3 TIER (3A)", 0.75, 0.13),
            ("Boarding From", 0.05, 0.20), ("To", 0.5, 0.20), ("NEW DELHI (NDLS)", 0.05, 0.23), ("MUMBAI CENTRAL (MMCT)", 0.5, 0.23),
            ("Departure* 16:55 29-Dec-2026", 0.05, 0.30), ("Arrival* 08:35 30-Dec-2026", 0.5, 0.30),
            ("Passenger Name", 0.05, 0.40), ("Age", 0.4, 0.40), ("Current Status", 0.6, 0.40),
            ("1. SOMEONE SAMPLE", 0.05, 0.43), ("24", 0.4, 0.43), ("CNF/B2/45/LOWER", 0.6, 0.43),
        ]))
        XCTAssertEqual(f.count, 1)
        check(f.first, ["type": "train", "line": "00951", "carrier": "SAMPLE RAJDHANI", "from": "NEW DELHI (NDLS)", "to": "MUMBAI CENTRAL (MMCT)", "start": "2026-12-29T16:55", "end": "2026-12-30T08:35",
                        "booking": "0000000000", "name": "SOMEONE SAMPLE", "seat": "B2, 45", "cabin": "AC 3 TIER (3A)"])
    }
    func testAShinkansen() {
        let f = read(list("新幹線特急券\n東京 → 京都\n2026年12月30日\n9:00 → 11:15\nのぞみ12号\n5号車 12番E席"))
        check(f.first, ["type": "train", "from": "東京", "to": "京都", "start": "2026-12-30T09:00", "end": "2026-12-30T11:15", "carrier": "のぞみ", "line": "12", "seat": "CAR 5, 12E"])
        let g = read(list("SHINKANSEN TICKET\nTokyo → Kyoto\nDate: 30 Dec 2026\nDeparture: 09:00\nNOZOMI 12\nCar: 5\nSeat: 12E"))
        check(g.first, ["from": "Tokyo", "to": "Kyoto", "start": "2026-12-30T09:00", "carrier": "Nozomi", "line": "12", "seat": "CAR 5, 12E"])
    }
    func testABus() {
        let f = read(list("Sample Bus e-ticket\nFrom: Delhi\nTo: Jaipur\nDate of journey: 29/12/2026\nDeparture time: 11:15 PM\nSeat No: L4\nBooking ID: SAMPLE0000\nBoarding point: Sample Gate"))
        check(f.first, ["type": "bus", "from": "Delhi", "to": "Jaipur", "start": "2026-12-29T23:15", "seat": "L4", "booking": "SAMPLE0000"])
    }

    // MARK: stays and events

    func testAHotelMail() {
        let f = read(page([
            ("Your booking at Hotel Sample is confirmed", 0.1, 0.05),
            ("Confirmation number", 0.1, 0.12), ("0000.123.456", 0.55, 0.12),
            ("Guest name", 0.1, 0.16), ("Someone Sample", 0.55, 0.16),
            ("Check-in", 0.1, 0.20), ("Wednesday 30 December 2026", 0.55, 0.20), ("from 3 pm", 0.55, 0.23),
            ("Check-out", 0.1, 0.28), ("Sunday 3 January 2027", 0.55, 0.28), ("until 11:00", 0.55, 0.31),
            ("Address", 0.1, 0.36), ("1 Sample Street, Tokyo", 0.55, 0.36),
            ("Total price", 0.1, 0.42), ("JPY 10,000", 0.55, 0.42),
        ]))
        XCTAssertEqual(f.count, 1)
        check(f.first, ["type": "hotel", "title": "Hotel Sample", "booking": "0000.123.456", "name": "Someone Sample", "start": "2026-12-30", "end": "2027-01-03", "checkin": "15:00", "address": "1 Sample Street, Tokyo", "place": "Tokyo"])
        XCTAssertEqual(WalletReading.note(f), "Filled in: name, place, day, end, check-in time, who it's for and booking code.")
    }
    func testTwoStaysAndAFlightWithAStay() {
        let f = read(list("Hotel Sample\nCheck-in: 30 Dec 2026\nCheck-out: 2 Jan 2027\nBooking number: 00001111\nSample Inn\nCheck-in: 2 Jan 2027\nCheck-out: 5 Jan 2027\nBooking number: 00002222"))
        XCTAssertEqual(f.map { $0["title"] }, ["Hotel Sample", "Sample Inn"])
        XCTAssertEqual(f.map { $0["start"] }, ["2026-12-30", "2027-01-02"])
        XCTAssertEqual(f.map { $0["booking"] }, ["00001111", "00002222"])
        let g = read(list("Flight: NX 412\nDEL → HND\nDate: 29 Dec 2026\nDeparts: 21:40\nPNR: SAMPLE\nHotel: Hotel Sample\nCheck-in: 30 Dec 2026\nCheck-out: 2 Jan 2027\nConfirmation number: 00002222"))
        XCTAssertEqual(g.map(\.type), ["flight", "hotel"])
        check(g.first, ["start": "2026-12-29T21:40", "booking": "SAMPLE"])
        check(g.last, ["title": "Hotel Sample", "start": "2026-12-30", "end": "2027-01-02", "booking": "00002222"])
    }
    func testAnEvent() {
        let s = WalletSheet(words: [WalletWord(text: "Garden of Samples", x: 0.1, y: 0.05, width: 0.5, height: 0.05)]
            + list("\n\n\n").words + page([("Admission ticket", 0.1, 0.15), ("Venue: Sample Hall, Tokyo", 0.1, 0.2), ("Date: Sat, Jan 2", 0.1, 0.25), ("Time: 10:00", 0.1, 0.3), ("Section 3 Row C Seat 12", 0.1, 0.35)]).words,
                             codes: [WalletCodeSeen(text: "SAMPLE-GARDEN-0000", format: "qr")])
        check(read(s).first, ["type": "event", "title": "Garden of Samples", "place": "Sample Hall, Tokyo", "start": "2027-01-02T10:00", "seat": "BLOCK 3, ROW C, SEAT 12", "barcode": "SAMPLE-GARDEN-0000", "barcode_format": "qr"])
    }

    // MARK: days and times

    func testDays() {
        func day(_ t: String, _ today: String = "2026-12-20") -> [String] { WalletShapes.days(t, today: today).map(\.iso) }
        for t in ["29 Dec 2026", "29DEC26", "29DEC", "Tue, Dec 29", "Tuesday, December 29, 2026", "2026-12-29", "29/12/2026", "12/29/2026", "29.12.26", "2026年12月29日", "12月29日(火)", "29th December", "Tue 29 Dec 21:40", "29-Dec-2026", "DEC 29"] {
            XCTAssertEqual(day(t), ["2026-12-29"], t)
        }
        XCTAssertEqual(day("29 Dec – 2 Jan"), ["2026-12-29", "2027-01-02"])
        XCTAssertEqual(day("Dec 29 - Jan 2"), ["2026-12-29", "2027-01-02"])
        // over New Year, and one just past
        XCTAssertEqual(day("2 JAN", "2026-12-31"), ["2027-01-02"])
        XCTAssertEqual(day("30 DEC", "2027-01-02"), ["2026-12-30"])
        XCTAssertEqual(day("1 NOV", "2026-12-31"), ["2027-11-01"])
        // a Friday: 2027's 1 January
        XCTAssertEqual(day("Fri 1 Jan", "2026-06-01"), ["2027-01-01"])
        for t in ["", "30 Feb 2026", "NX 412", "00:55", "31/31/2026", "MARKET 12", "SAMPLE"] { XCTAssertEqual(day(t), [], t) }
        XCTAssertEqual(WalletShapes.days("03/04/2027", today: today), [.init(iso: "2027-04-03", unsure: true)])
        XCTAssertEqual(WalletShapes.days("04/04/2027", today: today), [.init(iso: "2027-04-04", unsure: false)])
    }
    func testADayThatCouldBeTwo() {
        let f = read(list("BOARDING PASS\nFlight: NX 412\nDEL → HND\nDate: 03/04/2027\nSeat: 24A"))
        check(f.first, ["start": "2027-04-03"])
        XCTAssertTrue(WalletReading.note(f).hasSuffix("Check the date: it isn't certain."))
        var g = f[0]
        g["start"] = "2027-03-04"
        XCTAssertFalse(WalletReading.note([g]).contains("Check the date"))
    }
    func testTimes() {
        func at(_ t: String, _ loose: Bool = true) -> [WalletShapes.Time] { WalletShapes.times(t, loose: loose) }
        for t in ["21:40", "9:40 PM", "9:40pm", "9.40 p.m.", "2140", "2140 hrs", "21.40", "21h40", "2I:4O", "21時40分"] { XCTAssertEqual(at(t), [.init(clock: "21:40", plus: 0)], t) }
        XCTAssertEqual(at("12:05 am"), [.init(clock: "00:05", plus: 0)])
        XCTAssertEqual(at("12 noon, 12 PM"), [.init(clock: "12:00", plus: 0)])
        for t in ["08:55 +1", "08:55+1", "08:55 (+1)"] { XCTAssertEqual(at(t), [.init(clock: "08:55", plus: 1)], t) }
        for t in ["25:00", "12:75", "13 pm", "29DEC26"] { XCTAssertEqual(at(t), [], t) }
        XCTAssertEqual(at("12.30", false), [])
        XCTAssertEqual(at("2140", false), [])
    }

    // MARK: what is no pass

    func testNotAPass() {
        let pages: [(String, String)] = [
            ("nothing", ""),
            ("a receipt", "SAMPLE STORE\nReceipt No 0000\nDate: 29/12/2026  Time: 18:42\nGarden tea  12.30\nTable: 4\nTotal: 24.60\nTicket No: 000123\nThank you"),
            ("notes", "Trip ideas\nNX 412 leaves in the evening\nDEL to HND is long\nAsk about 29 Dec\nBook a hotel in Tokyo\nBuy a train ticket"),
            ("a card", "Sample Bank\n0000 0000 0000 0000\nVALID THRU 03/31\nSOMEONE SAMPLE\nVISA"),
            ("a passport", "PASSPORT\nSurname: SAMPLE\nName: SOMEONE SAMPLE\nPassport No: SAMPLE0\nDate of birth: 01/01/2000\nPlace of birth: Delhi\nDate of issue: 14/03/2021\nDate of expiry: 13/03/2031\nP<SMPSAMPLE<<SOMEONE<<<<<<<<<<<<<<<"),
            ("a meeting", "Project meeting\nDate: 29 Dec 2026\nTime: 10:00\nVenue: Room 3\nBring your notes"),
            ("homework", "Physics homework\nA bus leaves Delhi at 9:00 and a train at 10:30\nFrom: page 12\nDate: 29 Dec\nSeat 4 people"),
            ("a timetable", "Monday\n09:00 Maths\n10:00 Physics\nRoom 12\nGate 2"),
            ("an invoice", "INVOICE\nInvoice date: 29/12/2026\nFrom: Sample Traders\nTo: Someone Sample\nOrder No: SAMPLE000\nBus parts, 4\nTotal: 500.00"),
            ("a chat", "Someone\nFlight is at 21:40 on 29 Dec\nDEL to HND?\nYes NX 412\n10:32\nWhich seat\nSee you at the gate\n10:33"),
            ("a meal", "Hotel Sample Restaurant\nDate: 29 Dec 2026\nTable 4  Guest: 2\nCheck No: 00012\nTotal: 900.00\nRoom service"),
            ("a letter", "Dear Someone Sample,\nThe event is on 29 Dec 2026 at Sample Hall.\nPlease bring your ticket and this letter.\nYours, Sample"),
            ("an exam card", "ADMIT CARD\nName: SOMEONE SAMPLE\nRoll No: 0000000\nDate: 29 Dec 2026\nTime: 10:00\nSubject: Physics"),
            ("an advert", "Fly from Delhi to Tokyo\nBook your flight today\nHotels from 5000\nOffer ends 31 Dec 2026"),
        ]
        for (name, t) in pages {
            XCTAssertTrue(read(list(t)).isEmpty, name)
            // nor does a code beside it make it one
            XCTAssertTrue(read(list(t, codes: [WalletCodeSeen(text: "https://shop.example/0000", format: "qr")])).isEmpty, name + " with a code")
        }
        XCTAssertTrue(read(WalletSheet(words: [], codes: [WalletCodeSeen(text: "https://shop.example", format: "qr")])).isEmpty)
        XCTAssertEqual(WalletReading.note([]), "No pass found here.")
    }
    func testAPageThatWantsToBeSlow() {
        let start = Date()
        let words = ["Departure", "Seat", "29 Dec 2026", "DEL", "21:40", "NX 412", "Someone Sample"]
        let many = (0..<10_000).map { WalletWord(text: words[$0 % words.count], x: Double($0 % 5) / 5, y: Double($0 / 5) / 2000, width: 0.1, height: 0.0004) }
        _ = read(WalletSheet(words: many))
        _ = read(WalletSheet(words: Array(many.prefix(2400))))
        let heap = (0..<2400).map { WalletWord(text: words[$0 % words.count], x: 0.1, y: 0.1, width: 0.1, height: 0.02) }
        _ = read(WalletSheet(words: heap))
        let odd = [WalletWord(text: String(repeating: "1:", count: 100_000), x: 0, y: 0, width: 1, height: 1), WalletWord(text: "Seat", x: .nan, y: .infinity, width: -1, height: 0)]
        XCTAssertTrue(read(WalletSheet(words: odd)).isEmpty)
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)
    }
    func testNothingIsPrinted() {
        let s = page(boardingPass, codes: [code(legs: [("DEL", "HND", "0412", 363, "024A")])])
        let r = WalletReading.passes([s], today: today)
        for t in ["\(r)", "\(s)", "\(s.words)", "\(s.codes)", String(reflecting: r), String(reflecting: s)] { XCTAssertFalse(t.contains("SAMPLE"), "a value is printed") }
        var out = ""
        dump(r, to: &out)
        dump(s, to: &out)
        XCTAssertFalse(out.contains("SAMPLE"))
    }

    // MARK: against what he has

    private func row(_ fields: [String: String], title: String = "Sample", shelf: String = "next") throws -> WalletRow {
        let f = JSONValue.object(fields.sorted { $0.key < $1.key }.map { ($0.key, .string($0.value)) }).text
        return try XCTUnwrap(WalletRow(JSONValue.parse(#"{"id":"x","kind":"pass","shelf":"\#(shelf)","title":"\#(title)","fields":\#(f)}"#)))
    }
    private func form(_ f: [String: String]) -> WalletForm {
        var out = WalletForm("pass")
        for (n, t) in f { out[n] = t }
        return out
    }
    func testThePassHeHasAlready() throws {
        let f = form(["type": "flight", "carrier": "NX", "line": "412", "start": "2026-12-29T21:40", "name": "SAMPLE/SOMEONE", "barcode": "B"])
        let has = ["type": "flight", "carrier": "NX", "line": "0412", "start": "2026-12-29"]
        func same(_ f: WalletForm, _ r: [String: String], title: String = "Sample", shelf: String = "next") throws -> Bool { WalletReading.same(f, in: [try row(r, title: title, shelf: shelf)]) != nil }
        XCTAssertTrue(try same(f, has))
        XCTAssertTrue(try same(f, ["type": "flight", "line": "NX 412", "start": "2026-12-29", "name": "Someone Sample"]))
        XCTAssertFalse(try same(f, has.merging(["name": "Other Sample"]) { $1 }))
        XCTAssertFalse(try same(f, has.merging(["start": "2026-12-30"]) { $1 }))
        XCTAssertFalse(try same(f, has, shelf: "removed"))
        XCTAssertTrue(try same(f, ["type": "flight", "barcode": "B"]))
        XCTAssertFalse(try same(f, ["type": "flight", "barcode": "B", "carrier": "NX", "line": "88"]))
        let stay = form(["type": "hotel", "title": "Hotel Sample", "start": "2026-12-30", "booking": "SAMPLE"])
        XCTAssertTrue(try same(stay, ["type": "hotel", "booking": "SAMPLE"]))
        XCTAssertTrue(try same(stay, ["type": "hotel", "start": "2026-12-30"], title: "HOTEL SAMPLE"))
        XCTAssertFalse(try same(stay, ["type": "hotel", "start": "2026-12-31"], title: "Hotel Sample"))
        XCTAssertFalse(try same(form(["type": "event", "booking": "SAMPLE", "seat": "12"]), ["type": "event", "booking": "SAMPLE", "seat": "13"]))
    }
    func testTheTripItBelongsTo() throws {
        let flight = try row(["type": "flight", "to": "HND", "place": "Tokyo", "start": "2026-12-29T21:40", "end": "2026-12-30T08:55", "booking": "SAMPLE", "trip": "Winter"])
        let stay = try row(["type": "hotel", "place": "Tokyo", "start": "2026-12-30", "end": "2027-01-03", "trip": "Winter"])
        XCTAssertEqual(WalletReading.trip(form(["type": "other", "booking": "SAMPLE"]), in: [flight]), "Winter")
        XCTAssertEqual(WalletReading.trip(form(["type": "hotel", "address": "1 Sample Street, Tokyo", "start": "2026-12-31"]), in: [flight]), "Winter")
        XCTAssertNil(WalletReading.trip(form(["type": "hotel", "place": "Tokyo", "start": "2027-01-01"]), in: [flight]))
        XCTAssertNil(WalletReading.trip(form(["type": "hotel", "place": "Mumbai", "start": "2026-12-30"]), in: [flight]))
        XCTAssertEqual(WalletReading.trip(form(["type": "event", "start": "2027-01-02T10:00"]), in: [stay]), "Winter")
        XCTAssertNil(WalletReading.trip(form(["type": "event", "start": "2027-01-04"]), in: [stay]))
        XCTAssertNil(WalletReading.trip(form(["type": "event", "start": "2027-01-02", "trip": "Mine"]), in: [stay]))
    }

    // MARK: airports

    func testAirports() {
        XCTAssertGreaterThan(WalletAirports.all.count, 200)
        XCTAssertEqual(Set(WalletAirports.all.map(\.code)).count, WalletAirports.all.count)
        for a in WalletAirports.all {
            XCTAssertNotNil(TimeZone(identifier: a.zone), a.zone)
            XCTAssertTrue(a.code.allSatisfy { $0.isASCII && $0.isUppercase } && a.code.count == 3, a.code)
        }
        XCTAssertEqual(WalletAirports.only(in: "New Delhi")?.code, "DEL")
        XCTAssertNil(WalletAirports.only(in: "Tokyo"))
        XCTAssertEqual(WalletAirports.offset("America/New_York", at: "2027-07-01T10:00"), -240)
        XCTAssertEqual(WalletAirports.offset("America/New_York", at: "2027-01-01T10:00"), -300)
    }
}
