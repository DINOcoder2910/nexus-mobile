import XCTest
@testable import NexusCore

/// A school's result, portal and offer as the laptop's Applications write them (nexus desktop/src/apps/logic.ts normDecision,
/// normOffer, netOf; apps.rs offer_value), read from the school's workstream.yaml and typed into the offer sheet.
final class AppsResultsTests: XCTestCase {
    private func doc(_ yaml: String) throws -> JSONValue { try YamlValue.document(yaml) }

    func testTheResultPortalAndOfferReadAsTheLaptopWritesThem() throws {
        let d = try doc("""
        name: Northwestern
        applying: true
        round: ed
        decision: {result: admitted, at: 2026-12-15, round: ed}
        portal: https://apply.northwestern.edu/portal
        offer:
          cost: 92000
          need: 40000
          merit: 5000
          loans: 5500
          reply: 2027-01-05
          note: Aid letter in the portal

        """)
        XCTAssertEqual(AppsResults.decision(d), AppsResults.Decision(result: "admitted", at: "2026-12-15", round: "ed"))
        XCTAssertEqual(AppsResults.portal(d), "https://apply.northwestern.edu/portal")
        let o = try XCTUnwrap(AppsResults.offer(d))
        XCTAssertEqual(o.cost, 92000)
        XCTAssertEqual(o.grants, 45000)
        XCTAssertEqual(o.net, 47000, "loans are never taken off")
        XCTAssertEqual(o.reply, "2027-01-05")
        XCTAssertEqual(o.note, "Aid letter in the portal")
        XCTAssertEqual(o.typed("cost"), "92000")
        XCTAssertEqual(o.typed("work"), "")
    }

    func testOddValuesReadAsTheLaptopReadsThem() throws {
        let d = try doc("name: X\ndecision: {result: Rejected}\nportal: apply.example.edu\n")
        XCTAssertEqual(AppsResults.decision(d)?.result, "denied", "rejected is stored as denied")
        XCTAssertNil(AppsResults.decision(d)?.round)
        XCTAssertNil(AppsResults.portal(d), "a portal is a web link")
        XCTAssertNil(AppsResults.decision(try doc("name: X\ndecision: {result: maybe}\n")))
        XCTAssertNil(AppsResults.offer(try doc("name: X\n")))
        XCTAssertEqual(AppsResults.label("denied"), "Not admitted")
        XCTAssertEqual(AppsResults.results.map { $0.id }, ["admitted", "deferred", "waitlisted", "denied", "withdrawn"])
    }

    /// Round 4 (Dec 7): the results day as the laptop keeps it (logic.ts resultsOn / resultsAt, AppsOffers.tsx ResultsDay) and what
    /// the iPad's box sends to appsSet.
    func testTheResultsDayAsTheLaptopKeepsIt() throws {
        let d = try doc("name: NU\nshort: NU\napplying: true\nresults_on: 2026-12-15\nresults_at: '19:00'\n")
        XCTAssertEqual(AppsResults.resultsDay(d), AppsResults.ResultsDay(on: "2026-12-15", at: "19:00"))
        XCTAssertEqual(AppsResults.resultsDay(try doc("name: X\nresults_on: 2026-12-15\nresults_at: 7pm\n")), AppsResults.ResultsDay(on: "2026-12-15"), "a time not HH:MM is left out")
        XCTAssertNil(AppsResults.resultsDay(try doc("name: X\nresults_on: mid December\n")))
        XCTAssertNil(AppsResults.resultsDay(try doc("name: X\n")))
        let day = try XCTUnwrap(AppsResults.resultsDay(d))
        XCTAssertEqual(AppsResults.resultsLine(day, today: "2026-12-07"), "Results come out Tue 15 Dec at 7pm · 8 days left")
        XCTAssertEqual(AppsResults.resultsLine(AppsResults.ResultsDay(on: "2026-12-08"), today: "2026-12-07"), "Results come out Tue 8 Dec · 1 day left")
        XCTAssertEqual(AppsResults.resultsLine(AppsResults.ResultsDay(on: "2026-12-07", at: "09:30"), today: "2026-12-07"), "Results come out Mon 7 Dec at 9:30am · today")
        XCTAssertEqual(AppsResults.resultsLine(AppsResults.ResultsDay(on: "2026-12-05"), today: "2026-12-07"), "Results come out Sat 5 Dec · 2 days ago")
        XCTAssertTrue(AppsResults.waitsForResult(nil))
        XCTAssertTrue(AppsResults.waitsForResult(AppsResults.Decision(result: "deferred")), "a deferral is not the last word")
        XCTAssertFalse(AppsResults.waitsForResult(AppsResults.Decision(result: "admitted")))
        XCTAssertEqual(AppsResults.clockAp("12:00"), "12pm")
        XCTAssertEqual(AppsResults.clockAp("00:15"), "12:15am")
    }

    func testTheResultsDayBoxSendsAppsSetValues() {
        XCTAssertEqual(AppsResults.clock("19:00"), "19:00")
        XCTAssertEqual(AppsResults.clock("7pm"), "19:00")
        XCTAssertEqual(AppsResults.clock("7:30 PM"), "19:30")
        XCTAssertEqual(AppsResults.clock("12am"), "00:00")
        XCTAssertEqual(AppsResults.clock("9"), "09:00")
        XCTAssertNil(AppsResults.clock("25:00"))
        XCTAssertNil(AppsResults.clock("13pm"))
        XCTAssertNil(AppsResults.clock("soon"))
        let set = AppsResults.resultsDayValues(day: "2026-12-15", time: "7pm", today: "2026-12-07")
        XCTAssertNil(set.problem)
        XCTAssertEqual(set.values.map { $0.0 }, ["results_on", "results_at"])
        XCTAssertEqual(set.values[0].1, JSONValue.string("2026-12-15"))
        XCTAssertEqual(set.values[1].1, JSONValue.string("19:00"))
        XCTAssertEqual(AppsResults.resultsDayValues(day: "2026-12-15", time: "", today: "2026-12-07").values[1].1, JSONValue.null, "no time: no reminder")
        let none = AppsResults.resultsDayValues(day: " ", time: "19:00", today: "2026-12-07")
        XCTAssertEqual(none.values.map { $0.1 }, [JSONValue.null, JSONValue.null], "no day parks the key date")
        XCTAssertEqual(AppsResults.resultsDayValues(day: "someday", time: "", today: "2026-12-07").problem, "\"someday\" is not a date Nexus can read.")
        XCTAssertEqual(AppsResults.resultsDayValues(day: "2026-12-15", time: "evening", today: "2026-12-07").problem, "\"evening\" is not a time Nexus can read (19:00 or 7pm).")
        XCTAssertTrue(AppsResults.keepsResultsDay(.object([("before", .array([])), ("movedTasks", .number(0)), ("resultsTasks", .array([]))])))
        XCTAssertFalse(AppsResults.keepsResultsDay(.object([("before", .array([])), ("movedTasks", .number(0))])), "an older core")
        XCTAssertFalse(AppsResults.keepsResultsDay(nil))
    }

    func testAmountsAndMoney() {
        XCTAssertEqual(AppsResults.amount("$45,000"), 45000)
        XCTAssertEqual(AppsResults.amount("12 500"), 12500)
        XCTAssertNil(AppsResults.amount("lots"))
        XCTAssertNil(AppsResults.amount("-5"))
        XCTAssertEqual(AppsResults.money(92000), "$92,000")
        XCTAssertEqual(AppsResults.money(500), "$500")
        XCTAssertEqual(AppsResults.money(1234567), "$1,234,567")
    }

    func testTheOfferSheetSendsOnlyWhatChanged() throws {
        var was = AppsResults.Offer()
        was.cost = 92000
        was.need = 40000
        let typed: [(key: String, text: String)] = [("cost", "92000"), ("need", ""), ("merit", "$5,000"), ("reply", "2027-01-05"), ("note", " ")]
        let r = AppsResults.offerValues(typed, was: was, today: "2026-12-15")
        XCTAssertNil(r.problem)
        XCTAssertEqual(r.values.map { $0.0 }, ["need", "merit", "reply"], "the cost is unchanged and the note was empty before")
        XCTAssertEqual(r.values.first { $0.0 == "need" }?.1, JSONValue.null, "an emptied field takes it away")
        XCTAssertEqual(r.values.first { $0.0 == "merit" }?.1, JSONValue.number(5000))
        XCTAssertEqual(r.values.first { $0.0 == "reply" }?.1, JSONValue.string("2027-01-05"))
        let bad = AppsResults.offerValues([("cost", "a lot")], was: nil, today: "2026-12-15")
        XCTAssertTrue(bad.values.isEmpty)
        XCTAssertEqual(bad.problem, "Cost of attendance a year: \"a lot\" is not an amount in dollars.")
    }
}
