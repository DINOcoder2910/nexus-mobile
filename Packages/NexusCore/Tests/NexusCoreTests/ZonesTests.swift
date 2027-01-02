import XCTest
@testable import NexusCore

/// A time in another place: the cases shared with the laptop, then an event's line, the search and the unknown zone.
final class ZonesTests: XCTestCase {
    private func cases() throws -> JSONValue {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil)).appendingPathComponent("shared/time-zone.json")
        return try JSONValue.parse(String(contentsOf: url, encoding: .utf8))
    }

    private func list(_ c: JSONValue, _ key: String) throws -> [JSONValue] {
        let l = try XCTUnwrap(c[key]?.array, key)
        XCTAssertFalse(l.isEmpty, key)
        return l
    }

    private func s(_ v: JSONValue, _ key: String) -> String { v[key]?.string ?? "" }

    func testThePlacesAndStates() throws {
        let c = try cases()
        let places: [[String]] = try list(c, "places").map { ($0.array ?? []).compactMap(\.string) }
        XCTAssertEqual(Zones.places.map { [$0.zone, $0.name] }, places)
        var states: [String: String] = [:]
        for (k, v) in try XCTUnwrap(c["states"]?.object) { states[k] = v.string }
        XCTAssertEqual(Zones.states, states)
        XCTAssertEqual(Zones.stateZone("MA"), "America/New_York")
        XCTAssertNil(Zones.stateZone("ON"))
        XCTAssertNil(Zones.stateZone(nil))
        for p in Zones.places { XCTAssertNotNil(TimeZone(identifier: p.zone), p.zone) }
        for n in try list(c, "names") { XCTAssertEqual(Zones.placeName(s(n, "zone")), s(n, "is")) }
    }

    func testConvert() throws {
        for k in try list(cases(), "convert") {
            let want = try XCTUnwrap(k["is"])
            let got = Zones.convert(day: s(k, "day"), time: s(k, "time"), from: s(k, "from"), to: s(k, "to"))
            XCTAssertEqual(got, Zones.Clock(day: s(want, "day"), time: s(want, "time"), days: Int(want["days"]?.number ?? 99)), s(k, "about"))
        }
    }

    func testSameClock() throws {
        for k in try list(cases(), "same") {
            XCTAssertEqual(Zones.sameClock(s(k, "a"), s(k, "b"), day: s(k, "day")), k["same"]?.bool, "\(s(k, "a")) \(s(k, "b")) \(s(k, "day"))")
        }
    }

    func testWords() throws {
        let c = try cases()
        for k in try list(c, "words") {
            XCTAssertEqual(Zones.inWords(day: s(k, "day"), time: s(k, "time"), from: s(k, "from"), to: s(k, "to")), s(k, "is"), s(k, "about"))
        }
        for k in try list(c, "deadlines") {
            XCTAssertEqual(Zones.closesWords(day: s(k, "day"), zone: s(k, "zone"), here: s(k, "here")), k["is"]?.string)
        }
    }

    func testAnEventsLine() throws {
        let india = "Asia/Kolkata", ny = "America/New_York"
        func at(_ time: String) throws -> Date { try XCTUnwrap(Zones.moment(day: "2027-01-06", time: time, zone: india)) }
        XCTAssertEqual(Zones.spanWords(start: try at("20:00"), end: try at("21:00"), zone: ny, here: india), "9:30am to 10:30am in New York")
        XCTAssertEqual(Zones.spanWords(start: try at("08:00"), end: try at("08:50"), zone: ny, here: india), "Tue 9:30pm to 10:20pm in New York")
        // over midnight there: each day is named once
        XCTAssertEqual(Zones.spanWords(start: try at("10:00"), end: try at("11:00"), zone: ny, here: india), "Tue 11:30pm to Wed 12:30am in New York")
        XCTAssertEqual(Zones.spanWords(start: try at("20:00"), end: try at("20:00"), zone: ny, here: india), "9:30am in New York")
        XCTAssertNil(Zones.spanWords(start: try at("20:00"), end: try at("21:00"), zone: "Asia/Calcutta", here: india))
    }

    func testTheShiftOfItsHours() {
        XCTAssertEqual(Zones.shift("America/New_York", here: "Asia/Kolkata", day: "2027-01-06"), -630)
        XCTAssertEqual(Zones.shift("America/New_York", here: "Asia/Kolkata", day: "2027-07-06"), -570)
        XCTAssertEqual(Zones.shift("Asia/Kathmandu", here: "Asia/Kolkata", day: "2027-01-06"), 15)
        XCTAssertEqual(Zones.shift("Pacific/Auckland", here: "Pacific/Honolulu", day: "2027-01-06"), 23 * 60)
        XCTAssertNil(Zones.shift("Asia/Calcutta", here: "Asia/Kolkata", day: "2027-01-06"))
        XCTAssertNil(Zones.shift("Mars/Olympus", here: "Asia/Kolkata", day: "2027-01-06"))
    }

    func testUnknownAndBroken() {
        let ny = "America/New_York"
        XCTAssertNil(Zones.convert(day: "2027-01-06", time: "08:00", from: "Mars/Olympus", to: ny))
        XCTAssertNil(Zones.convert(day: "2027-01-06", time: "08:00", from: ny, to: ""))
        XCTAssertNil(Zones.convert(day: "soon", time: "08:00", from: ny, to: ny))
        XCTAssertNil(Zones.convert(day: "2027-01-06", time: "25:00", from: ny, to: ny))
        XCTAssertNil(Zones.inWords(day: "2027-01-06", time: "08:00", from: ny, to: "Mars/Olympus"))
        XCTAssertNil(Zones.closesWords(day: "2027-01-06", zone: "Mars/Olympus", here: ny))
        XCTAssertFalse(Zones.sameClock("Mars/Olympus", "Mars/Olympus", day: "2027-01-06"))
    }

    func testStillThere() {
        // 1:30pm and 2:30pm on 6 January in Japan: 11:30pm on the 5th in New York, then half past midnight
        func at(_ s: Double) -> Date { Date(timeIntervalSince1970: 1_799_209_800 + s) }
        XCTAssertTrue(Zones.stillThere(day: "2027-01-05", zone: "America/New_York", now: at(0)))
        XCTAssertFalse(Zones.stillThere(day: "2027-01-05", zone: "America/New_York", now: at(3600)))
        XCTAssertFalse(Zones.stillThere(day: "2027-01-05", zone: "Mars/Olympus", now: at(0)))
    }

    func testFind() {
        XCTAssertEqual(Zones.find("").count, Zones.places.count)
        XCTAssertEqual(Zones.find("india").map(\.zone), ["Asia/Kolkata"])
        XCTAssertEqual(Zones.find("kolkata").map(\.name), ["India"])
        XCTAssertEqual(Zones.find("sao").map(\.name), ["São Paulo"])
        XCTAssertEqual(Zones.find("new y").map(\.name), ["New York"])
        XCTAssertTrue(Zones.find("atlantis").isEmpty)
    }
}
