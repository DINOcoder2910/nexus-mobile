import XCTest
@testable import NexusCore

/// A trip's page: the cases shared with the laptop (shared/trips.json), then Today's line, the clocks and the answer's new fields.
final class TripRulesTests: XCTestCase {
    private func cases(_ key: String) throws -> JSONValue {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil)).appendingPathComponent("shared/trips.json")
        return try XCTUnwrap(JSONValue.parse(String(contentsOf: url, encoding: .utf8))[key], key)
    }
    private func list(_ key: String) throws -> [JSONValue] {
        let l = try XCTUnwrap(cases(key).array)
        XCTAssertFalse(l.isEmpty, key)
        return l
    }
    private func trip(_ v: JSONValue?) -> TripRules.Trip {
        TripRules.Trip(name: v?["name"]?.string ?? "", start: v?["start"]?.string ?? "", end: v?["end"]?.string ?? "",
                       zone: v?["zone"]?.string, words: v?["words"]?.string)
    }

    func testStanding() throws {
        for c in try list("standing") {
            let today = c["today"]?.string ?? ""
            XCTAssertEqual(TripRules.standing(trip(c["trip"]), today: today), c["is"]?.string, today)
        }
    }

    func testCurrent() throws {
        let c = try cases("current")
        let trips = (c["trips"]?.array ?? []).map { trip($0) }
        let on = c["on"]?.array ?? []
        XCTAssertFalse(on.isEmpty)
        for pair in on {
            let p = pair.array ?? []
            XCTAssertEqual(TripRules.current(trips, today: p[0].string ?? "") { $0 }?.name, p[1].string, p[0].string ?? "")
        }
        XCTAssertNil(TripRules.current([TripRules.Trip](), today: "2027-01-01") { $0 })
    }

    func testPlan() throws {
        for c in try list("plan") {
            let events = (c["events"]?.array ?? []).map { e in
                TripRules.Event(id: e["id"]?.string ?? "", title: e["title"]?.string ?? "", day: e["day"]?.string ?? "", endDay: e["endDay"]?.string ?? "",
                                start: e["start"]?.string, end: e["end"]?.string, allDay: e["allDay"]?.bool ?? false,
                                declined: e["myStatus"]?.string == "declined")
            }
            let days = TripRules.plan(trip(c["trip"]), events, here: c["here"]?.string ?? "")
            let got: [[String]] = days.map { d in
                [d.day] + d.rows.map { [$0.event.id, $0.start ?? "-", $0.end ?? "-", $0.till ?? "-"].joined(separator: " ") }
            }
            let want: [[String]] = (c["is"]?.array ?? []).map { d in
                let pair = d.array ?? []
                let rows = pair[1].array ?? []
                return [pair[0].string ?? ""] + rows.map { r in (r.array ?? []).map { $0.string ?? "-" }.joined(separator: " ") }
            }
            XCTAssertEqual(got, want, c["about"]?.string ?? "")
        }
    }

    func testPasses() throws {
        for c in try list("passes") {
            var fields: [String: String] = [:]
            for (k, v) in c["fields"]?.object ?? [] { if let s = v.string { fields[k] = s } }
            XCTAssertEqual(TripRules.passIsFor(trip(c["trip"]), fields), c["is"]?.bool, c["about"]?.string ?? "")
        }
    }

    func testSearch() throws {
        for c in try list("search") {
            XCTAssertEqual(TripRules.bookingSearch(trip(c["trip"])), c["is"]?.string, c["about"]?.string ?? "")
        }
    }

    func testTodaysLine() {
        let t = TripRules.Trip(name: "Lisbon", start: "2027-03-10", end: "2027-03-19")
        XCTAssertNil(TripRules.line(t, today: "2027-02-23", packed: 0, of: 0))
        XCTAssertEqual(TripRules.line(t, today: "2027-02-24", packed: 0, of: 0), "Lisbon in 14 days")
        XCTAssertEqual(TripRules.line(t, today: "2027-03-07", packed: 4, of: 12), "Lisbon in 3 days, 4 of 12 packed")
        XCTAssertEqual(TripRules.line(t, today: "2027-03-09", packed: 4, of: 12), "Lisbon, tomorrow, 4 of 12 packed")
        XCTAssertEqual(TripRules.line(t, today: "2027-03-15", packed: 4, of: 12), "Lisbon, day 6 of 10")
        XCTAssertEqual(TripRules.line(t, today: "2027-03-19", packed: 0, of: 0), "Lisbon, last day")
        XCTAssertNil(TripRules.line(t, today: "2027-03-20", packed: 0, of: 0))
    }

    func testItsClock() throws {
        let t = TripRules.Trip(name: "Osaka", start: "2027-03-01", end: "2027-03-08", zone: "Asia/Tokyo")
        let at = try XCTUnwrap(Zones.moment(day: "2027-03-03", time: "21:00", zone: "Asia/Kolkata"))
        let now = TripRules.now(t, at: at, here: "Asia/Kolkata")
        XCTAssertEqual([now.day, now.time, now.here], ["2027-03-04", "00:30", "21:00"])
        XCTAssertEqual(TripRules.standing(t, today: now.day), "Day 4 of 8")
        XCTAssertTrue(TripRules.away(t, here: "Asia/Kolkata"))
        XCTAssertFalse(TripRules.away(t, here: "Asia/Seoul"))
        XCTAssertFalse(TripRules.away(TripRules.Trip(name: "Goa", start: "2027-03-01", end: "2027-03-08"), here: "Asia/Kolkata"))
    }

    func testTheAnswersFields() throws {
        let v = try JSONValue.parse(#"""
            {"home": "INR", "today": "2027-03-04", "months": [], "trips": [
              {"id": "osaka", "name": "Osaka", "start": "2027-03-01", "end": "2027-03-08", "currency": "JPY", "zone": "Asia/Tokyo",
               "words": "Kyoto", "packing": "t1", "mails_hidden": ["m1", "m2"]},
              {"id": "goa", "name": "Goa", "start": "2027-05-01", "end": "2027-05-02", "currency": "", "zone": null}]}
            """#)
        let trips = try XCTUnwrap(Spending.page(v)).trips
        XCTAssertEqual(trips[0].zone, "Asia/Tokyo")
        XCTAssertEqual(trips[0].words, "Kyoto")
        XCTAssertEqual(trips[0].packing, "t1")
        XCTAssertEqual(trips[0].mailsHidden, ["m1", "m2"])
        XCTAssertNil(trips[1].zone)
        XCTAssertEqual(trips[1].mailsHidden, [])
        XCTAssertEqual(trips[0].rules, TripRules.Trip(name: "Osaka", start: "2027-03-01", end: "2027-03-08", zone: "Asia/Tokyo", words: "Kyoto"))
    }
}
