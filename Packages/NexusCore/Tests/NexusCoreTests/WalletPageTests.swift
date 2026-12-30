import XCTest
@testable import NexusCore

/// What a Wallet page draws (WalletPage.swift). Everything is made up.
final class WalletPageTests: XCTestCase {
    private func row(_ kind: String, _ fields: [String: String], secrets: [String] = [], shelf: String = "current", id: String = "a") throws -> WalletRow {
        let f = try String(data: JSONSerialization.data(withJSONObject: fields), encoding: .utf8)!
        let s = try String(data: JSONSerialization.data(withJSONObject: secrets), encoding: .utf8)!
        let json = #"[{"id":"\#(id)","kind":"\#(kind)","shelf":"\#(shelf)","class":"locked","title":"Sample","changed":0,"fields":\#(f),"secrets":\#(s)}]"#
        return try XCTUnwrap(WalletRow.list(json).first)
    }

    func testACardsLines() throws {
        let r = try row("card", ["title": "Sample", "network": "Visa", "last4": "0000", "expiry": "2031-03", "lost": "+00 000", "note": "x"], secrets: ["cvv", "number", "pin"])
        let l = WalletPages.lines(r)
        XCTAssertEqual(l.map(\.id), ["number", "pin", "cvv", "expiry", "lost"])
        XCTAssertEqual(l.prefix(3).map(\.value), ["", "", ""], "a secret is only named")
        XCTAssertEqual(l[3].value, "03/31")
        XCTAssertEqual(l[4].kind, .phone)
        XCTAssertEqual(WalletPages.dots(r, "number"), "•••• •••• •••• 0000")
    }

    func testAPassesFace() throws {
        let r = try row("pass", ["type": "flight", "from": "DEL", "to": "HND", "gate": "11", "seat": "24A", "boarding_group": "3", "boards": "2026-12-29T20:55",
                                 "start": "2026-12-29T21:40", "booking": "SAMPLE"], shelf: "now")
        XCTAssertEqual(WalletPages.facts(r).map { "\($0.label) \($0.value)" }, ["Gate 11", "Seat 24A", "Group 3", "Leaves 9:40 PM"])
        XCTAssertEqual(WalletPages.boards(r), "Boards 8:55 PM")
        XCTAssertEqual(WalletPages.lines(r).map(\.id), ["booking"])
        XCTAssertTrue(WalletPages.isForNow(r))
        XCTAssertFalse(WalletPages.isForNow(try row("pass", ["type": "flight"], shelf: "past")))
        let stay = try row("pass", ["type": "hotel", "start": "2026-12-30", "end": "2027-01-03", "checkin": "15:00"], shelf: "next")
        XCTAssertEqual(WalletPages.facts(stay).map(\.value), ["30 Dec", "3 Jan", "3 PM"])
    }

    func testRunningOut() throws {
        func says(_ t: String) throws -> String? { WalletPages.notice(try row("id", ["expires": t]), today: "2026-12-29") }
        XCTAssertNil(try says("2031-03-14"))
        XCTAssertEqual(try says("2027-01-10"), "Runs out in 12 days")
        XCTAssertEqual(try says("2026-12-29"), "Runs out today")
        XCTAssertEqual(try says("2025-03-14"), "Ran out 14 Mar 2025")
        // a card holds to the last day of its month
        XCTAssertEqual(WalletPages.notice(try row("card", ["expiry": "2026-12"]), today: "2026-12-29"), "Runs out in 2 days")
    }

    func testFoundWords() throws {
        XCTAssertEqual(WalletMarks.pieces("Tokyo, tonight", "tokyo"), [.init(text: "Tokyo", found: true), .init(text: ", tonight", found: false)])
        XCTAssertEqual(WalletMarks.pieces("Cafe", "x"), [.init(text: "Cafe", found: false)])
        XCTAssertEqual(WalletMarks.pieces("", "x"), [])
        XCTAssertEqual(WalletMarks.around("Phone number in Tokyo is there", "tokyo"), "Phone number in Tokyo is there")
        XCTAssertEqual(WalletMarks.around("one two three four five six", "six"), "… two three four five six")
        XCTAssertNil(WalletMarks.around("one", "six"))
    }

    func testGroups() throws {
        let rows = [try row("note", [:], id: "n"), try row("pass", [:], shelf: "past", id: "p"), try row("pass", [:], shelf: "now", id: "q"),
                    try row("login", [:], id: "l"), try row("card", [:], shelf: "removed", id: "c")]
        let g = WalletGroup.of(rows)
        XCTAssertEqual(g.map(\.label), ["Travel", "Passwords", "Notes"])
        XCTAssertEqual(g[0].rows.map(\.id), ["q", "p"], "what is over comes last")
    }
}
