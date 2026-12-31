import XCTest
@testable import NexusCore

/// Page alerts (PageAlerts.swift) on answers in the shapes nexus pagealerts.rs gives.
final class PageAlertsTests: XCTestCase {
    private func json(_ t: String) throws -> JSONValue { try JSONValue.parse(t) }

    private let shop = #"{"url":"https://shop.example/arm","watch":true,"title":"Robot arm kit","price":{"amount":8499,"currency":"INR","words":"₹8,499"},"stock":false,"blocks":[{"path":"main > h1","words":"Robot arm kit","head":true},{"path":"main > p","words":"Sent within two days."}]}"#

    private func item(_ id: String, made: Double = 1, unseen: Int = 0, changes: String = "", more: String = "") -> String {
        #"{"id":"\#(id)","url":"https://shop.example/\#(id)","title":"\#(id)","look":{"kind":"price","path":"main > b"},"counts":{"kind":"below","price":7000},"every":"day","on":true,"made":\#(made),"countsWords":"the price is ₹7,000 or less","unseen":\#(unseen),"first":{"at":1,"now":"₹8,499"},"changes":[\#(changes)]\#(more)}"#
    }
    private func change(_ id: String, at: Double, told: Bool = true) -> String {
        #"{"id":"\#(id)","at":\#(at),"kind":"price","words":"\#(id) fell","detail":"At or below your ₹7,000","was":"₹8,499","now":"₹6,999","told":\#(told),"why":"for 2027"}"#
    }

    func testOnlyTheChoicesThatFitThePage() throws {
        let l = PageAlerts.Look(try json(shop))
        XCTAssertEqual(PageAlerts.choices(l), [.below, .drop, .stock, .any, .part, .appear, .gone])
        XCTAssertEqual(l.price, "₹8,499")
        XCTAssertEqual(PageAlerts.first(l), .stock, "sold out: it waits for stock first")
        let plain = PageAlerts.Look(try json(#"{"url":"https://uni.example","watch":true,"title":"Dates","price":null,"stock":null,"blocks":[]}"#))
        XCTAssertEqual(PageAlerts.choices(plain), [.any, .appear, .gone])
        XCTAssertEqual(PageAlerts.first(plain), .any)
        let no = PageAlerts.Look(try json(#"{"url":"https://uni.example","watch":false,"kind":"signin","why":"This page needs you to sign in."}"#))
        XCTAssertEqual(no.why, "This page needs you to sign in.")
        XCTAssertEqual(PageAlerts.choices(no), [])
    }

    func testWhatTheSheetSends() throws {
        var d = PageAlerts.Draft(.below)
        XCTAssertNotNil(d.missing)
        d.price = "7,000"; d.only = " only new ones "; d.every = "hour"
        XCTAssertNil(d.missing)
        XCTAssertEqual(JSONValue.object(d.fields()).text, try json(#"{"look":{"kind":"price"},"counts":{"kind":"below","price":7000},"only":"only new ones","every":"hour"}"#).text)
        d = PageAlerts.Draft(.part)
        XCTAssertNotNil(d.missing)
        d.part = PageAlerts.Block(path: "main > p", words: "Sent within two days.", head: false, price: nil)
        XCTAssertEqual(d.fields()[0].1.text, try json(#"{"kind":"part","path":"main > p","words":"Sent within two days."}"#).text)
        XCTAssertEqual(d.fields()[1].1["kind"]?.string, "any")
        d = PageAlerts.Draft(.appear)
        XCTAssertNotNil(d.missing)
        d.words = "Applications are open"
        XCTAssertEqual(d.fields()[1].1.text, try json(#"{"kind":"appear","words":"Applications are open"}"#).text)
    }

    /// a price picked beside the page's own stays the one that is watched when only the number, or below against falls, changes
    func testChangingKeepsWhatIsWatched() throws {
        let a = try XCTUnwrap(PageAlerts.Alert(try json(item("arm"))))
        var d = PageAlerts.Draft(a)
        XCTAssertEqual(d.price, "7000")
        XCTAssertEqual(d.every, "day")
        d.price = "6500"
        XCTAssertEqual(d.fields(was: a)[0].1["path"]?.string, "main > b")
        d.choice = .drop
        XCTAssertEqual(d.fields(was: a)[0].1["path"]?.string, "main > b")
        d.choice = .any
        XCTAssertEqual(d.fields(was: a)[0].1.text, try json(#"{"kind":"page"}"#).text)
    }

    func testAPriceAsHeTypesIt() {
        let cases: [(String, Double?)] = [("7000", 7000), ("7,000", 7000), ("₹ 7,000", 7000), ("1,00,000", 100_000), ("12.50", 12.5), ("12,50", 12.5), ("1.234,50", 1234.5),
                                          ("1,234.50", 1234.5), ("Rs. 499", 499), ("7000.", 7000), ("", nil), ("soon", nil)]
        for (t, n) in cases { XCTAssertEqual(PageAlerts.amount(t), n, t) }
    }

    func testChangedAndUnseenFirst() throws {
        let v = try json(#"{"here":false,"items":["# + [item("old", made: 1), item("new", made: 9), item("early", made: 2, unseen: 1, changes: change("e", at: 50)),
                                                       item("late", made: 3, unseen: 1, changes: change("q", at: 99, told: false) + "," + change("l", at: 60))].joined(separator: ",") + "]}")
        XCTAssertEqual(PageAlerts.list(v).map(\.id), ["late", "early", "new", "old"])
    }

    func testARowsWords() throws {
        let fresh = try XCTUnwrap(PageAlerts.Alert(try json(item("a"))))
        XCTAssertEqual(fresh.now, "₹8,499", "what it said when it was made, until the first look")
        XCTAssertEqual(fresh.looked(0), "Not looked at yet")
        XCTAssertNil(fresh.trouble)
        let hour: Double = 3_600_000
        let bad = try XCTUnwrap(PageAlerts.Alert(try json(item("b", more: #","state":{"at":\#(hour),"now":"₹6,999","checking":false,"error":{"kind":"gone","words":"The page isn't there any more (404)."}}"#))))
        XCTAssertEqual(bad.now, "₹6,999")
        XCTAssertEqual(bad.looked(hour * 3), "Looked 2 h ago")
        XCTAssertEqual(bad.trouble, "The page isn't there any more (404).")
        XCTAssertEqual(PageAlerts.ago(0, 59_000), "just now")
        XCTAssertEqual(PageAlerts.ago(0, 5 * 60_000), "5 min ago")
        XCTAssertEqual(PageAlerts.ago(0, 72 * hour), "3 days ago")
    }

    func testEachFindIsToldOnceAndManyAsOne() throws {
        let day: Double = 86_400_000, now: Double = 10 * day
        let two = try json(#"{"items":["# + item("a", changes: [change("x", at: now - day), change("y", at: now - 4 * day), change("z", at: now, told: false)].joined(separator: ",")) + "]}")
        let l = PageAlerts.notices(two, now: now, told: [])
        XCTAssertEqual(l, [PageAlerts.Notice(id: "pa:x", title: "x fell", body: "At or below your ₹7,000\nfor 2027", link: "https://shop.example/a", keys: ["pa:x"])],
                       "not the one of four days ago, nor what he didn't ask for")
        XCTAssertEqual(PageAlerts.notices(two, now: now, told: Set(l.flatMap(\.keys))), [])
        let five = try json(#"{"items":["# + item("a", changes: (1...5).map { change("c\($0)", at: now - Double($0)) }.joined(separator: ",")) + "]}")
        let m = PageAlerts.notices(five, now: now, told: [])
        XCTAssertEqual(m.count, 1)
        XCTAssertEqual(m[0].title, "5 of your pages changed")
        XCTAssertTrue(m[0].body.hasSuffix("c4 fell\nand 1 more"), m[0].body)
        XCTAssertEqual(m[0].link, "nexus://pagealerts")
        XCTAssertEqual(m[0].keys.count, 5)
    }

    func testATapOpensThePage() throws {
        let page = "https://shop.example/a?q=1+2&b=x%20y"
        let u = try XCTUnwrap(PageAlerts.tap(page))
        XCTAssertEqual(PageAlerts.page(u)?.absoluteString, page)
        XCTAssertNil(PageAlerts.tap("javascript:alert(1)"))
        XCTAssertNil(PageAlerts.page(URL(string: "nexus://browser")!))
        XCTAssertNil(PageAlerts.page(URL(string: "nexus://browser?url=file:///etc/hosts")!))
        XCTAssertEqual(PageAlerts.tap(PageAlerts.listLink)?.host, "pagealerts")
    }

    /// the core asks for the page, then for where it sends on; a refusal goes back as its number
    func testThePageIsReadHereAndHandedIn() async throws {
        var asks: [String] = []
        let v = try await SourceCard.handed([("url", .string("https://a.example"))], ask: { args in
            let pages = args.first { $0.0 == "pages" }!.1
            asks.append(pages.text)
            if pages["https://a.example"] == nil { return .object([("want", .array([.string("https://a.example")]))]) }
            return .object([("watch", .bool(false)), ("why", .string("The site refused to show Nexus the page (403)."))])
        }, fetch: { _ in ["https://a.example": .status(403)] })
        XCTAssertEqual(asks.count, 2)
        XCTAssertEqual(try json(asks[1])["https://a.example"]?["status"]?.number, 403)
        XCTAssertEqual(v.flatMap(PageAlerts.refusal), "The site refused to show Nexus the page (403).")
    }

    func testANoticeKeptBeforeItHadALinkStillReads() throws {
        let n = NoticeEntry(nid: "pa:x", at: 1000, kind: "page", title: "T", link: "https://a.example")
        let d = try JSONEncoder().encode(n)
        XCTAssertEqual(try JSONDecoder().decode(NoticeEntry.self, from: d), n)
        XCTAssertEqual(n.again(at: 2000).link, "https://a.example")
        var o = try XCTUnwrap(JSONSerialization.jsonObject(with: d) as? [String: Any])
        o["link"] = nil
        XCTAssertNil(try JSONDecoder().decode(NoticeEntry.self, from: JSONSerialization.data(withJSONObject: o)).link)
        XCTAssertTrue(try JSONDecoder().decode(ReminderSettings.self, from: Data("{}".utf8)).pages)
    }
}
