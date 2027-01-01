import XCTest
@testable import NexusCore

/// Money › Invoices without its screens (Bills.swift, BillDraft.swift), by nexus docs/data-format.md "Invoices and quotes".
final class BillsTests: XCTestCase {
    let today = "2026-12-27"

    func bill(_ id: String, _ status: String, kind: String = "invoice", due: String = "", more: String = "") throws -> Bills.Bill {
        let state = ["part", "paid", "overdue", "lapsed"].contains(status) ? "sent" : status == "invoiced" ? "accepted" : status
        let text = #"{"id":"\#(id)","kind":"\#(kind)","number":"INV-001","state":"\#(state)","status":"\#(status)","who":"Bean & Co","currency":"INR","total":6000,"left":6000,"due":"\#(due)"\#(more)}"#
        return try XCTUnwrap(Bills.Bill(try JSONValue.parse(text)))
    }

    func testOrder() throws {
        let all = [
            try bill("void", "void"), try bill("draft", "draft"), try bill("quote", "sent", kind: "quote", due: "2027-01-01"),
            try bill("no-day", "sent"), try bill("later", "sent", due: "2027-01-10"), try bill("paid", "paid"),
            try bill("yes", "accepted", kind: "quote"), try bill("soon", "part", due: "2027-01-04"),
            try bill("bit-late", "overdue", due: "2026-12-24"), try bill("very-late", "overdue", due: "2026-12-01"),
            try bill("no", "declined", kind: "quote"), try bill("old-quote", "lapsed", kind: "quote"), try bill("done-quote", "invoiced", kind: "quote"),
        ]
        let rows = Bills.rows(all)
        XCTAssertEqual(rows.open.map(\.id), ["very-late", "bit-late", "soon", "later", "no-day", "yes", "quote", "draft"])
        XCTAssertEqual(rows.settled.map(\.id), ["void", "paid", "no", "old-quote", "done-quote"], "settled ones keep the newest first")
    }

    func testStatusWords() throws {
        func w(_ b: Bills.Bill) -> String { Bills.status(b, today: today) }
        XCTAssertEqual(w(try bill("a", "draft")), "Draft")
        XCTAssertEqual(w(try bill("a", "sent")), "Sent")
        XCTAssertEqual(w(try bill("a", "sent", due: "2027-01-04")), "Due 4 Jan")
        XCTAssertEqual(w(try bill("a", "sent", due: today)), "Due today")
        XCTAssertEqual(w(try bill("a", "sent", kind: "quote", due: "2027-01-04")), "Sent")
        XCTAssertEqual(w(try bill("a", "overdue", due: "2026-12-21", more: #","late":6"#)), "6 days late")
        XCTAssertEqual(w(try bill("a", "overdue", due: "2026-12-26", more: #","late":1"#)), "1 day late")
        XCTAssertEqual(w(try bill("a", "part", more: #","paid":2000"#)), "₹2,000 of ₹6,000 paid")
        XCTAssertEqual(w(try bill("a", "paid", more: #","payments":[{"id":"p1","day":"2026-12-03","amount":5},{"id":"p2","day":"2026-12-09","amount":5}]"#)), "Paid 9 Dec")
        XCTAssertEqual(w(try bill("a", "paid", more: #","payments":[{"id":"p1","day":"2025-03-03","amount":5}]"#)), "Paid 3 Mar 2025")
        XCTAssertEqual(w(try bill("a", "accepted", kind: "quote")), "Accepted")
        XCTAssertEqual(w(try bill("a", "declined", kind: "quote")), "Said no")
        XCTAssertEqual(w(try bill("a", "void")), "Void")
    }

    func testFacts() throws {
        func f(_ t: String) throws -> String? { Bills.facts(Bills.Page(try JSONValue.parse(t))) }
        XCTAssertEqual(try f(#"{"owed":{"INR":12000},"overdue":{"INR":4000}}"#), "₹12,000 to come in, ₹4,000 of it late")
        XCTAssertEqual(try f(#"{"owed":{"INR":12000,"USD":50.5},"overdue":{}}"#), "₹12,000 + $50.50 to come in")
        XCTAssertEqual(try f(#"{"owed":{"INR":150000},"overdue":{"INR":150000}}"#), "₹1,50,000 to come in, all of it late")
        XCTAssertEqual(try f(#"{"owed":{},"overdue":{},"paidYear":{"GBP":90}}"#), "Nothing to come in. £90 paid this year")
        XCTAssertNil(try f("{}"))
        func h(_ t: String) throws -> [String]? { Bills.headline(Bills.Page(try JSONValue.parse(t))).map { [$0.sum, $0.says] } }
        XCTAssertEqual(try h(#"{"owed":{"INR":12000},"overdue":{"INR":4000}}"#), ["₹12,000", "to come in, ₹4,000 of it late"])
        XCTAssertEqual(try h(#"{"owed":{},"overdue":{},"paidYear":{"GBP":90}}"#), ["£90", "paid this year, nothing to come in"])
        XCTAssertNil(try h("{}"))
    }

    func testNextStep() throws {
        XCTAssertEqual(Bills.step(try bill("a", "draft")), .makePdf)
        XCTAssertEqual(Bills.step(try bill("a", "draft", more: #","pdf":"income/bills/x.pdf""#)), .markSent)
        XCTAssertEqual(Bills.step(try bill("a", "draft", more: #","pdf":"income/bills/x.pdf","pdfOld":true"#)), .makePdf)
        XCTAssertEqual(Bills.step(try bill("a", "sent", kind: "quote")), .answer)
        XCTAssertEqual(Bills.step(try bill("a", "accepted", kind: "quote")), .invoice)
        for s in ["sent", "part", "overdue"] { XCTAssertEqual(Bills.step(try bill("a", s)), .paid, s) }
        for s in ["paid", "void"] { XCTAssertNil(Bills.step(try bill("a", s)), s) }
        XCTAssertEqual(["sent", "overdue", "paid"].map { try? Bills.wordsFor(bill("a", $0)) }, ["send", "remind", "thanks"])
        XCTAssertFalse(Bills.canReopen(try bill("a", "invoiced", kind: "quote")))
        XCTAssertFalse(Bills.canVoid(try bill("a", "part", more: #","payments":[{"id":"p1","day":"2026-12-03","amount":5}]"#)))
    }

    func testTyped() {
        func n(_ t: String, _ p: String = ".") -> String? { Bills.typed(t, point: p).map { Bills.plain($0) } }
        XCTAssertEqual(["4.50", "$1,200", "4,5", "1,200.75", "₹ 500", "0", "0,125"].map { n($0) }, ["4.5", "1200", "4.5", "1200.75", "500", "0", "0.125"])
        XCTAssertEqual(["4,50", "1.200", "4.5", "1.200,75", "1.200.000"].map { n($0, ",") }, ["4.5", "1200", "4.5", "1200.75", "1200000"])
        for bad in ["", "abc", "1.2.3", ".", "-5"] { XCTAssertNil(n(bad), bad) }
        XCTAssertEqual(Bills.field(Decimal(string: "12.5")!, point: ","), "12,5")
    }

    func testSums() {
        func d(_ s: String) -> Decimal { Decimal(string: s)! }
        // 1.5 × 0.33 is 0.495: half up to 0.50, where a Double would say 0.49
        let s = Bills.sums([.init(what: "a", qty: d("1.5"), price: d("0.33")), .init(what: "b", qty: 3, price: d("33.335"))], discount: 10, percent: 18, "USD")
        XCTAssertEqual(s.lines, [d("0.5"), d("100.01")])
        XCTAssertEqual(s.sub, d("100.51"))
        XCTAssertEqual(s.taxed, d("16.29"))
        XCTAssertEqual(s.total, d("106.8"))
        XCTAssertEqual(Bills.sums([.init(what: "a", qty: 1, price: d("100.5"))], discount: 0, percent: 10, "JPY").total, 111, "yen has no smaller unit")
        XCTAssertEqual(Bills.sums([.init(what: "a", qty: 1, price: 5)], discount: 9, percent: 18, "INR").total, 0, "a discount never goes below nothing")
        XCTAssertEqual(Bills.money(d("1200.5"), "AUD"), "1,200.50 AUD")
        XCTAssertEqual(Bills.money(d("0.05"), "USD"), "$0.05")
    }

    func testNewDraft() throws {
        let page = Bills.Page(try JSONValue.parse(#"{"usual":{"currency":"USD","days":7}}"#))
        var d = BillDraft(new: .invoice, page, today: today, point: ",")
        XCTAssertEqual(d.due, "2027-01-03")
        XCTAssertEqual(d.problem, "Say who it is for.")
        d.to.company = " Bean & Co "
        d.lines[0].what = "Website"
        XCTAssertEqual(d.problem, "Type a price for “Website”.")
        d.lines[0].price = "199,99"
        d.lines[0].qty = "2"
        d.addLine()
        XCTAssertNil(d.problem, "an empty line is left out")
        d.discount = "400"
        XCTAssertEqual(d.problem, "The discount is more than it all comes to.")
        d.discount = ""
        d.currency = "JPY"
        XCTAssertEqual(d.problem, "The price of “Website” has decimals, and JPY has none.")
        d.currency = "USD"
        XCTAssertEqual(d.sums.total, Decimal(string: "399.98"))
        d.due = ""
        XCTAssertEqual(JSONValue.object(d.args(was: nil)).text,
                       #"{"kind":"invoice","to":{"name":null,"company":"Bean & Co","email":null,"address":null},"currency":"USD","items":[{"what":"Website","qty":2,"price":199.99}],"date":"2026-12-27","due":null,"note":null}"#)
    }

    func testChangedOnly() throws {
        let b = try bill("b1", "draft", due: "2027-01-04", more: #","title":"Website","note":"Thanks","items":[{"what":"Pages","qty":2,"price":3000}]"#)
        let was = BillDraft(b, point: ".")
        var d = was
        XCTAssertEqual(JSONValue.object(d.args(was: was)).text, #"{"id":"b1"}"#)
        d.note = ""
        d.lines[0].price = "3500"
        XCTAssertEqual(JSONValue.object(d.args(was: was)).text, #"{"id":"b1","items":[{"what":"Pages","qty":2,"price":3500}],"note":null}"#)
    }

    func testDetails() throws {
        let was = Bills.From(try JSONValue.parse(#"{"name":"A Person","phone":98765}"#))
        XCTAssertEqual(was.phone, "98765")
        var now = was
        now.phone = ""
        now.trading = "Studio"
        XCTAssertEqual(JSONValue.object(now.changes(from: was)).text, #"{"trading":"Studio","phone":null}"#)
        var pay = Bills.Pay(id: Bills.Pay.newId("upi", beside: [.init(id: "upi", kind: "upi")]), kind: "upi")
        XCTAssertNotNil(pay.missing)
        pay.upi = "name@bank"
        XCTAssertNil(pay.missing)
        XCTAssertEqual(pay.json.text, #"{"id":"upi-2","kind":"upi","upi":"name@bank"}"#)
        XCTAssertEqual(Bills.missing(.array([.string("字"), .string("आ")])), "The PDF can't print 字 आ. Write them another way.")
        XCTAssertNil(Bills.missing(.array([])))
    }
}
