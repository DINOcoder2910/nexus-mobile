import XCTest
@testable import NexusCore

/// Travel: the currency lines the laptop answers alike (Fixtures/shared/currency-words.json), the rates, and the files that come with the app.
final class TravelTests: XCTestCase {
    private func shared() throws -> JSONValue {
        let dir = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
        return try JSONValue.parse(String(contentsOf: dir.appendingPathComponent("shared/currency-words.json"), encoding: .utf8))
    }

    private func bundled(_ name: String) throws -> Data {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { root.deleteLastPathComponent() }
        // (tools/swift-check/core-tests.py builds a copy elsewhere: NEXUS_MOBILE_REPO=<this checkout> there)
        if let r = ProcessInfo.processInfo.environment["NEXUS_MOBILE_REPO"] { root = URL(fileURLWithPath: r) }
        return try Data(contentsOf: root.appendingPathComponent("Resources/Travel/" + name))
    }

    private let rates: [String: Double] = ["USD": 1, "INR": 93.5, "JPY": 162.5, "GBP": 0.7824]

    func testTheLinesBothAppsAnswer() throws {
        let all = try shared()
        let home = try XCTUnwrap(all["home"]?.string)
        var rates: [String: Double] = [:]
        for (k, v) in all["rates"]?.object ?? [] { rates[k] = v.number }
        let cases = all["cases"]?.array ?? []
        XCTAssertFalse(cases.isEmpty)
        for c in cases {
            let text = c["in"]?.string ?? ""
            let a = TravelMoney.line(text, home: home, rates: rates)
            XCTAssertEqual(a?.amount, c["amount"]?.number, text)
            XCTAssertEqual(a?.from, c["from"]?.string, text)
            XCTAssertEqual(a?.to, c["to"]?.string, text)
            XCTAssertEqual(a?.value, c["value"]?.number, text)
        }
        let none = all["none"]?.array ?? []
        XCTAssertFalse(none.isEmpty)
        for n in none { XCTAssertNil(TravelMoney.line(n.string ?? "?", home: home, rates: rates), n.string ?? "?") }
    }

    func testOtherLines() {
        XCTAssertEqual(TravelMoney.line("rs.5000 to yen", rates: rates)?.value, 8690)
        XCTAssertEqual(TravelMoney.line("100jpy", rates: rates)?.to, "INR")
        XCTAssertEqual(TravelMoney.line("1.5m yen", rates: rates)?.amount, 1_500_000)
        for t in ["", "  ", "yen 5 yen 5", "1.2.3 yen", ",5 yen", "20 usd to", "maths p2"] { XCTAssertNil(TravelMoney.line(t, rates: rates), t) }
    }

    func testRates() throws {
        let ok = Data(#"{"result":"success","time_last_update_unix":1798502551,"rates":{"USD":1,"INR":93.5,"JPY":162.5,"XXX":0}}"#.utf8)
        let r = try XCTUnwrap(TravelMoney.fetched(ok, now: 1000))
        XCTAssertEqual(r.day, "2026-12-29")
        XCTAssertNil(r.rates["XXX"])
        XCTAssertEqual(TravelMoney.kept(try JSONEncoder().encode(r)), r)
        XCTAssertFalse(r.old(now: 1000 + 11 * 3600))
        XCTAssertTrue(r.old(now: 1000 + 13 * 3600))
        XCTAssertNil(TravelMoney.fetched(Data("<html>Sign in to the hotel's Wi-Fi</html>".utf8), now: 0))
        XCTAssertNil(TravelMoney.fetched(Data(#"{"result":"error","rates":{},"time_last_update_unix":0}"#.utf8), now: 0))
        // the ones that come with the app
        let own = try XCTUnwrap(TravelMoney.kept(try bundled("rates.json")))
        for c in TravelMoney.common { XCTAssertNotNil(own.rates[c], c) }
        XCTAssertTrue(own.old(now: 0))
        XCTAssertEqual(TravelMoney.dayName("2026-12-29"), "29 Dec")
    }

    func testWritten() {
        XCTAssertEqual(TravelMoney.money(8690.4, "JPY"), "¥8,690")
        XCTAssertEqual(TravelMoney.money(1234567.5, "INR"), "₹12,34,567.50")
        XCTAssertEqual(TravelMoney.money(1000, "INR"), "₹1,000")
        XCTAssertEqual(TravelMoney.money(20, "AED"), "AED 20")
        XCTAssertEqual(TravelMoney.rateLine(from: "JPY", to: "INR", rates), "1 JPY = 0.5754 INR")
        XCTAssertEqual(TravelMoney.rateLine(from: "USD", to: "JPY", rates), "1 USD = 162.50 JPY")
        XCTAssertEqual(TravelMoney.rounds("JPY", rates).first, 100)
        XCTAssertEqual(TravelMoney.rounds("USD", rates).last, 200)
        XCTAssertEqual(TravelMoney.amount("1,000"), 1000)
        XCTAssertEqual(TravelMoney.amount("12,5"), 12.5)
        XCTAssertNil(TravelMoney.amount("abc"))
        XCTAssertEqual(TravelMoney.pick("", rates), ["JPY", "INR", "USD", "GBP"])
        XCTAssertEqual(TravelMoney.pick("yen", rates), ["JPY"])
    }

    func testPhrases() throws {
        let book = try XCTUnwrap(TravelWords.book(try bundled("phrases-ja.json")))
        XCTAssertEqual(book.groups.map(\.title), ["Basics", "Shops and money", "Food", "Getting around", "Trouble"])
        let all = book.groups.flatMap(\.phrases)
        XCTAssertEqual(all.count, 27)
        XCTAssertEqual(Set(all.map(\.en)).count, all.count)
        for p in all {
            XCTAssertFalse(p.romaji.isEmpty, p.en)
            // Japanese in the Japanese, none of it left in the romaji
            XCTAssertTrue(p.ja.unicodeScalars.allSatisfy { $0.value > 0x2E80 }, p.en)
            XCTAssertTrue(p.romaji.unicodeScalars.allSatisfy { $0.value < 0x2E80 }, p.en)
        }
        XCTAssertEqual(book.emergency.first?.url?.absoluteString, "tel:110")
        XCTAssertEqual(book.emergency.last?.url?.absoluteString, "tel:+81662617299")
    }

    func testLanguages() {
        XCTAssertTrue(TravelWords.picked("fr", mine: false, of: ("en", "ja")) == ("en", "fr"))
        XCTAssertTrue(TravelWords.picked("ja", mine: true, of: ("en", "ja")) == ("ja", "en"))
        XCTAssertTrue(TravelWords.picked("en", mine: false, of: ("en", "ja")) == ("ja", "en"))
        for l in PhraseTranslation.languages { XCTAssertTrue(TravelWords.spoken(l).contains("-"), l) }
    }
}
