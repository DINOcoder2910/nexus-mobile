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
