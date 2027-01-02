import XCTest
@testable import NexusCore

/// Money › Spending's answers read, its words, and a receipt's rows (every shop and amount is made up).
final class SpendingModelTests: XCTestCase {
    private func json(_ s: String) throws -> JSONValue { try JSONValue.parse(s) }

    func testPage() throws {
        let p = try XCTUnwrap(Spending.page(json("""
            {"today":"2027-01-02","home":"INR","month":"2027-01","trip":null,
             "months":[{"month":"2027-01","now":true,"total":1265.5,"count":3,"uncounted":{"CHF":20},
                        "cats":[{"id":"food","name":"Food","total":690,"count":1,"share":0.545}]}],
             "trips":[{"id":"t1","name":"Japan","start":"2026-12-28","end":"2027-01-09","currency":"JPY","days":13,"soFar":6,"day":210.9,
                       "now":true,"total":1265.5,"count":3,"cats":[],"uncounted":{}}],
             "list":[{"id":"a","date":"2027-01-02","what":"lunch","amount":1200,"currency":"JPY","category":"food","categoryName":"Food",
                      "worth":{"amount":690,"currency":"INR","day":"2027-01-02"},"counted":690,"trip":{"id":"t1","name":"Japan"},"photo":"income/receipts/x.jpg"},
                     {"id":"b","date":"2027-01-02","what":"fondue","amount":20,"currency":"CHF","category":"food","categoryName":"Food","worth":null,"counted":null,"trip":null,"photo":null},
                     {"id":"c","date":"2027-01-01","what":"bus","amount":575.5,"currency":"INR","category":"transport","categoryName":"Transport","worth":null,"counted":575.5,"trip":null,"photo":null}],
             "categories":[{"id":"food","name":"Food"},{"id":"other","name":"Other"}]}
            """)))
        XCTAssertEqual(p.months[0].name, "January 2027")
        XCTAssertEqual(p.months[0].sum.cats[0].share, 0.545)
        XCTAssertEqual(Spending.uncounted(p.months[0].sum)?.contains("20"), true)
        XCTAssertNil(Spending.uncounted(p.trips[0].sum))
        XCTAssertEqual(Spending.when(p.trips[0]).hasSuffix("day 6 of 13"), true)
        XCTAssertEqual(p.list[0].tripName, "Japan")
        XCTAssertEqual(p.list[0].worth?.amount, 690)
        XCTAssertEqual(p.list.map(\.counted), [true, false, true])
        XCTAssertEqual(Spending.days(p.list).map(\.entries.count), [2, 1])
        XCTAssertEqual(p.categories.map(\.id), ["food", "other"])
        XCTAssertEqual(Spending.currencies("CHF", p).prefix(3), ["CHF", "INR", "JPY"])
        XCTAssertNil(Spending.page(.null))
    }

    func testReading() throws {
        let r = try XCTUnwrap(Spending.reading(json("""
            {"amount":1200,"currency":"JPY","what":"lunch","date":"2027-01-02","category":"food","categoryName":"Food",
             "trip":{"id":"t1","name":"Japan"},"worth":{"amount":690,"currency":"INR","day":"2027-01-02"},"home":"INR"}
            """)))
        XCTAssertEqual(Spending.words(r), "Lunch · ¥1,200 · ₹690 · Food · Japan")
        XCTAssertTrue(r.unsure.isEmpty)
        // a receipt whose total wasn't found: the amount is empty and marked
        let q = try XCTUnwrap(Spending.reading(json("""
            {"amount":null,"currency":"JPY","what":null,"date":"2027-01-02","category":"other","categoryName":"Other","trip":null,"worth":null,
             "home":"INR","sure":{"amount":false,"currency":true,"date":true,"what":false,"category":false}}
            """)))
        XCTAssertNil(q.amount)
        XCTAssertEqual(q.unsure, ["amount", "what", "category"])
        XCTAssertNil(Spending.reading(.null))
    }

    func testJoined() throws {
        XCTAssertEqual(try Spending.joined(json(#"{"joined":3,"left":0}"#)), "3 entries joined it")
        XCTAssertEqual(try Spending.joined(json(#"{"joined":0,"left":1}"#)), "1 entry left it")
        XCTAssertNil(try Spending.joined(json(#"{"joined":0,"left":0}"#)))
    }

    /// the built core itself: a trip, a yen line read, logged and taken back, and a receipt's rows read
    func testThroughTheCore() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("spending-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let today = Days.today()
        try SampleFolder.make(at: root, today: today)
        let core = SharedBackend()
        func call(_ cmd: String, _ args: [(String, JSONValue)]) throws -> JSONValue { try core.call(cmd, args, folder: root) }
        let more: [(String, JSONValue)] = [("bare", .string("home")), ("rates", Spending.rates(.init(day: today, rates: ["USD": 1, "INR": 90, "JPY": 150])))]
        _ = try call("spendTrip", [("name", .string("Japan")), ("start", .string(today)), ("end", .string(Days.add(today, 5))), ("currency", .string("JPY"))])
        let r = try XCTUnwrap(Spending.reading(try call("spendRead", [("line", .string("lunch 1200 yen"))] + more)))
        XCTAssertEqual(Spending.words(r), "Lunch · ¥1,200 · ₹720 · Food · Japan")
        XCTAssertNil(Spending.reading(try call("spendRead", [("capture", .string("buy milk ¥200"))] + more)))
        let made = try call("uniSpend", [("line", .string("lunch 1200 yen"))] + more)
        var p = try XCTUnwrap(Spending.page(try call("spending", [])))
        XCTAssertEqual(p.list.map(\.amount), [1200])
        XCTAssertEqual(p.trips.first?.sum.total, 720)
        _ = try call("actionUndo", [("id", try XCTUnwrap(made["action"]?["id"]))])
        p = try XCTUnwrap(Spending.page(try call("spending", [])))
        XCTAssertTrue(p.list.isEmpty)
        let paper = ReceiptRows.text([self.p("喫茶 かぜまち", 200, 40), self.p("¥1,200", 400, 142), self.p("合計", 60, 140)])
        let q = try XCTUnwrap(Spending.reading(try call("spendRead", [("receipt", .string(paper))] + more)))
        XCTAssertEqual(q.amount, 1200)
        XCTAssertEqual(q.currency, "JPY")
    }

    // MARK: rows

    private func p(_ t: String, _ x: Double, _ y: Double, w: Double = 100, h: Double = 20, lean: Double = 0) -> ReceiptRows.Piece {
        .init(text: t, x: x, y: y, width: w, height: h, lean: lean)
    }

    func testALabelAndItsAmountAreOneRow() {
        let got = ReceiptRows.rows([p("¥1,200", 400, 142), p("月見亭", 200, 40), p("合計", 60, 140), p("小計", 60, 114), p("¥1,100", 400, 113)])
        XCTAssertEqual(got, ["月見亭", "小計 ¥1,100", "合計 ¥1,200"])
    }

    func testLargePrintBesideSmall() {
        XCTAssertEqual(ReceiptRows.rows([p("合計", 60, 100, h: 18), p("¥830", 400, 109, h: 44), p("現金", 60, 150, h: 18)]), ["合計 ¥830", "現金"])
    }

    /// held a little askew: the amount at the right stands a whole row lower than its label
    func testALeaningPhoto() {
        let k = 0.08
        func at(_ t: String, _ x: Double, _ y: Double) -> ReceiptRows.Piece { p(t, x, y + k * x, lean: k) }
        let got = ReceiptRows.rows([at("Coffee", 60, 100), at("4.50", 460, 100), at("Cake", 60, 128), at("3.00", 460, 128), at("TOTAL", 60, 156), at("7.50", 460, 156)])
        XCTAssertEqual(got, ["Coffee 4.50", "Cake 3.00", "TOTAL 7.50"])
    }

    func testLinesSetCloseStayApart() {
        XCTAssertEqual(ReceiptRows.rows([p("first", 100, 100), p("second", 105, 111)]), ["first", "second"])
        XCTAssertEqual(ReceiptRows.text([]), "")
    }
}
