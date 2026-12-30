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

    // MARK: the translation over the words (TravelOverlay)

    private func line(_ t: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat = 30) -> TravelOverlay.Line {
        TravelOverlay.Line(text: t, box: CGRect(x: x, y: y, width: w, height: h))
    }

    func testAMenusRowsStayApartAndItsNoteTogether() {
        let menu = [
            line("本日のおすすめ", 200, 20, 400, 60),
            line("味噌ラーメン", 40, 120, 180), line("950円", 640, 121, 80),
            line("鶏の唐揚げ定食", 40, 165, 210), line("¥1,100", 640, 166, 90),
            line("カツ丼 900円", 40, 210, 200),
            line("BEER", 40, 255, 90),
            line("アレルギーをお持ちの方は、ご注文の前に", 40, 400, 570),
            line("スタッフにお知らせください。", 40, 440, 400),
        ]
        let b = TravelOverlay.blocks(menu, mine: "en", theirs: "ja")
        XCTAssertEqual(b.map(\.text), ["本日のおすすめ", "味噌ラーメン", "鶏の唐揚げ定食", "カツ丼 900円",
                                       "アレルギーをお持ちの方は、ご注文の前にスタッフにお知らせください。"])
        XCTAssertEqual(b.last?.box, CGRect(x: 40, y: 400, width: 570, height: 70))
        XCTAssertEqual(b.last?.lines, 2)
        XCTAssertEqual(b.last?.line, 30)
        XCTAssertEqual(Set(b.map(\.id)).count, b.count)
    }

    func testListsAndColumns() {
        // no prices: short entries under each other, a bullet, and two paragraphs side by side
        let list = [line("もも", 40, 0, 60), line("かわ", 40, 40, 60), line("つくね", 40, 80, 90)]
        XCTAssertEqual(TravelOverlay.blocks(list, mine: "en", theirs: "ja").count, 3)
        let dots = [line("・お酒は二十歳になってから", 40, 0, 360), line("・お車の方はご遠慮ください", 40, 36, 360)]
        XCTAssertEqual(TravelOverlay.blocks(dots, mine: "en", theirs: "ja").count, 2)
        let two = [line("Défense de fumer dans", 0, 0, 300), line("Sortie de secours au", 400, 2, 300),
                   line("tout le bâtiment", 0, 38, 220), line("fond du couloir", 400, 40, 210)]
        XCTAssertEqual(TravelOverlay.blocks(two, mine: "en", theirs: "fr").map(\.text),
                       ["Défense de fumer dans tout le bâtiment", "Sortie de secours au fond du couloir"])
        // columns from top to bottom are not each other's lines
        let columns = [line("本日休業", 0, 0, 30, 200), line("営業時間", 40, 0, 30, 200)]
        let c = TravelOverlay.blocks(columns, mine: "en", theirs: "ja")
        XCTAssertEqual(c.count, 2)
        XCTAssertTrue(c.allSatisfy(\.upright))
    }

    func testWordsThatNeedNoTranslation() {
        for t in ["950円", "OPEN", "Wi-Fi", "12:00", "★"] { XCTAssertFalse(TravelOverlay.wanted(t, mine: "en", theirs: "ja"), t) }
        for t in ["出口", "トイレ", "生ビール BEER"] { XCTAssertTrue(TravelOverlay.wanted(t, mine: "en", theirs: "ja"), t) }
        XCTAssertFalse(TravelOverlay.wanted("ラーメン", mine: "ja", theirs: "zh-CN"))
        XCTAssertTrue(TravelOverlay.wanted("Exit", mine: "ja", theirs: "en"))
        XCTAssertFalse(TravelOverlay.wanted("出口", mine: "ja", theirs: "en"))
        XCTAssertTrue(TravelOverlay.price("950円"))
        XCTAssertFalse(TravelOverlay.price("ラーメン"))
    }

    /// counts what is asked; `bad` rows come back as two lines whenever others are with them
    private actor Asked {
        var n = 0
        func answer(_ t: String, bad: String?) -> TravelOverlay.Answer {
            n += 1
            let rows = t.components(separatedBy: "\n")
            return .init(text: rows.map { $0 == bad ? "one\ntwo" : "<\($0)>" }.joined(separator: "\n"), engine: .google)
        }
    }

    func testAMenuIsOneRequest() async throws {
        let rows = (1...40).map { "料理\($0)" }
        let one = Asked()
        let r = try await TravelOverlay.translate(rows + ["料理1"]) { await one.answer($0, bad: nil) }
        let n = await one.n
        XCTAssertEqual(n, 1)
        XCTAssertEqual(r.count, 40)
        XCTAssertEqual(r["料理40"]?.text, "<料理40>")

        // a row whose answer has a line too many doesn't put the others one off
        let two = Asked()
        let q = try await TravelOverlay.translate(rows) { await two.answer($0, bad: "料理7") }
        let m = await two.n
        XCTAssertLessThan(m, 16)
        XCTAssertEqual(q.count, 40)
        XCTAssertEqual(q["料理8"]?.text, "<料理8>")
        XCTAssertEqual(q["料理7"]?.text, "one\ntwo")

        XCTAssertEqual(TravelOverlay.batches(["aaaa", "bbbb", "cc"], most: 10), [["aaaa", "bbbb"], ["cc"]])
        XCTAssertEqual(TravelOverlay.batches([]), [])
    }

    func testTheLiveCameraAsksOnceForWhatStandsStill() {
        var l = TravelOverlay.Looks()
        XCTAssertEqual(l.look(["出口", "入口"]), [])
        XCTAssertEqual(l.look(["出口", "人口"]), ["出口"])
        l.learn(["出口": .init(text: "Exit", engine: .device)])
        XCTAssertEqual(l.look(["出口", "人口"]), ["人口"])
        XCTAssertNil(l.said(["出口", "人口"]))
        XCTAssertEqual(l.said(["出口"]), .init(text: "Exit", engine: .device))

        XCTAssertEqual(l.said(["出口", "950円"]) { $0 == "950円" }?.text, "Exit\n950円")

        XCTAssertEqual(TravelOverlay.parts("味噌ラーメン 950円\nカツ丼 900円", theirs: "ja"), ["味噌ラーメン 950円", "カツ丼 900円"])
        XCTAssertEqual(TravelOverlay.parts("ここから先は関係者以外\n立ち入りをご遠慮くだ\nさい", theirs: "ja"), ["ここから先は関係者以外立ち入りをご遠慮ください"])
        let boxes = [CGRect(x: 0, y: 0, width: 10, height: 10), CGRect(x: 45, y: 45, width: 10, height: 10), CGRect(x: 60, y: 60, width: 10, height: 10)]
        XCTAssertEqual(TravelOverlay.nearest(boxes, to: CGPoint(x: 50, y: 50), most: 2), [1, 2])
    }

    func testTranslationsGrowWithoutMeeting() {
        // letters as large as the box is wide, a tenth for each of ten characters
        let fits: (Int, CGSize) -> CGFloat = { _, s in min(s.height, s.width / 10) }
        let all = CGRect(x: 0, y: 0, width: 400, height: 300)
        let rows = (0..<5).map { CGRect(x: 10, y: 10 + CGFloat($0) * 24, width: 60, height: 20) }
        let price = CGRect(x: 180, y: 10, width: 40, height: 20)
        let p = TravelOverlay.places(rows, keep: [price], within: all, least: 11, fits: fits)
        for (i, a) in p.enumerated() {
            XCTAssertGreaterThanOrEqual(a.font, 11)
            XCTAssertTrue(a.frame.contains(rows[i]) && all.contains(a.frame))
            XCTAssertFalse(a.frame.intersects(price))
            for b in p.dropFirst(i + 1) { XCTAssertFalse(a.frame.intersects(b.frame)) }
        }
        // enough room: exactly over its words
        XCTAssertEqual(TravelOverlay.places([CGRect(x: 0, y: 0, width: 200, height: 20)], keep: [], within: all, least: 11, fits: fits)[0].frame.width, 200)
        // a tilted picture's boxes lie into each other
        let t = TravelOverlay.places([CGRect(x: 0, y: 0, width: 200, height: 30), CGRect(x: 0, y: 24, width: 200, height: 30)], keep: [], within: all, least: 5, fits: fits)
        XCTAssertLessThanOrEqual(t[0].frame.maxY, t[1].frame.minY)
    }

    func testTheReadersLanguages() {
        let can = ["en-US", "fr-FR", "zh-Hans", "zh-Hant", "ja-JP", "ar-SA"]
        XCTAssertEqual(TravelOverlay.reading("ja", supported: can), ["ja-JP", "en-US"])
        XCTAssertEqual(TravelOverlay.reading("zh-CN", supported: can), ["zh-Hans", "en-US"])
        XCTAssertEqual(TravelOverlay.reading("en", supported: can), ["en-US"])
        XCTAssertEqual(TravelOverlay.reading("hi", supported: can), [])
    }
}
