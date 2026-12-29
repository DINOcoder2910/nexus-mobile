import XCTest
@testable import NexusCore

/// Money's page and an idea's (MoneyIdeas, MoneyTried): what goes where, the words, and one kind of row for every message and bid.
final class MoneyIdeasTests: XCTestCase {
    private let today = "2026-12-27"
    private let view = #"""
    {"streams":[
        {"id":"rooms","title":"Garden room screens","tier":"go","next":"Open an account","due":"2026-12-28","unlocks":"Two bids can't go in without it","what":"A screen","buyer":"Makers","quiet":0,"open":true},
        {"id":"toys","title":"Toy instructions","tier":"go","who":"claude","next":"Write one more","quiet":1,"open":true},
        {"id":"lamps","title":"Lamps","tier":"bet","next":"Try glass","quiet":3,"open":true},
        {"id":"maps","title":"Touch maps","tier":"watch","quiet":999,"open":true},
        {"id":"book","title":"Book lists","tier":"bet","state":"paused","quiet":5,"open":false},
        {"id":"old","title":"Old","state":"cut","quiet":50,"open":false}],
     "now":[{"id":"rooms"}],
     "selling":[
        {"id":"rooms","picture":"m/a.png","samples":2,"emails":1,"bids":2,"sent":0,"back":0,"good":0,"closes":"2026-12-28T18:00","planned":null,"ready":true},
        {"id":"toys","picture":null,"samples":0,"emails":1,"bids":0,"sent":1,"back":0,"good":0,"closes":null,"planned":"2026-12-30","ready":true},
        {"id":"lamps","picture":null,"samples":1,"emails":0,"bids":0,"sent":0,"back":0,"good":0,"ready":false}],
     "totals":{"emails":2,"bids":2,"sent":1,"back":0,"good":0},
     "stages":{"making":["lamps"],"ready":["rooms"],"sent":["toys"],"talking":[],"paid":[],"rest":["maps"]}
    """#

    private func page(_ more: String = "") throws -> MoneyIdeas.Page { MoneyIdeas.page(try JSONValue.parse(view + more + "}")) }

    func testEveryIdeaHasOnePlace() throws {
        let p = try page(#","fresh":["maps"],"look":["maps","lamps"],"aside":[{"id":"book","why":"Needs a printer","kind":"him"}]"#)
        XCTAssertEqual(p.cards.map(\.id), ["rooms", "toys"])
        XCTAssertEqual(p.making.map(\.id), ["lamps"])
        XCTAssertEqual(p.others.map(\.id), ["maps"])
        XCTAssertEqual(p.aside.map(\.why), ["Needs a printer"])
        XCTAssertEqual(p.gone.map(\.id), ["old"])
        XCTAssertEqual(p.fresh.map(\.id), ["maps"])
        XCTAssertEqual(p.look.map(\.id), ["maps", "lamps"])
        XCTAssertEqual(Set((p.cards + p.making + p.others + p.gone).map(\.id) + p.aside.map(\.stream.id)), Set(p.streams.map(\.id)))
        XCTAssertEqual([p.written, p.sent, p.back], [5, 1, 0])
        // his steps: the backend's first ones, then the ones it says are left; an older core says nothing, and the open ones with his step stand in
        XCTAssertEqual(p.needs.map(\.id), ["rooms", "lamps"])
        XCTAssertEqual(try page(#","nowRest":[]"#).needs.map(\.id), ["rooms"])
        XCTAssertEqual(try page(#","nowRest":["lamps"]"#).needs.map(\.id), ["rooms", "lamps"])
    }

    /// a core built before `selling`, `stages`, `fresh`, `look` and `aside`: nothing is lost, only plainer
    func testAnOlderCoreStillListsEveryIdea() throws {
        let p = MoneyIdeas.page(try JSONValue.parse(#"{"streams":[{"id":"a","title":"A","tier":"go","next":"x","open":true},{"id":"b","title":"B","open":true},{"id":"c","title":"C","state":"paused","open":false}]}"#))
        XCTAssertEqual(p.cards, [])
        XCTAssertEqual(Set(p.others.map(\.id)), ["a", "b"])
        XCTAssertEqual(p.aside.map(\.stream.id), ["c"])
        XCTAssertEqual(p.stages[.rest]?.count, 2)
        XCTAssertEqual(p.look.count, 2)
        XCTAssertTrue(MoneyIdeas.page(nil).streams.isEmpty)
    }

    func testWords() throws {
        let p = try page()
        XCTAssertEqual(MoneyIdeas.readyWords(p.selling["rooms"]), "1 email and 2 bids ready")
        XCTAssertEqual(MoneyIdeas.readyWords(p.selling["toys"]), "1 sent, no answer yet")
        XCTAssertEqual(MoneyIdeas.readyWords(p.selling["lamps"]), "1 sample made")
        func note(_ id: String) -> String? { p.stream(id).flatMap { MoneyIdeas.noteWords($0, p.selling[id], today: today)?.text } }
        XCTAssertEqual(note("rooms"), "First closes tomorrow 6pm")
        XCTAssertEqual(note("toys"), "1 more ready to go")
        XCTAssertEqual(note("lamps"), "Try glass")
        XCTAssertNil(note("maps"))
        XCTAssertEqual(MoneyIdeas.when("2026-12-27", today: today).text, "Today")
        XCTAssertEqual(MoneyIdeas.when("2026-12-31T13:08", today: today).text, "Thursday 1:08pm")
        XCTAssertEqual(MoneyIdeas.when("2027-01-02", today: today).text, "By 2 January")
        XCTAssertEqual(MoneyIdeas.when("2026-12-20", today: today).text, "Was 20 December")
        XCTAssertEqual(MoneyIdeas.facts(p.streams[0]).map(\.name), ["What it is", "Who buys it"])
        XCTAssertTrue(MoneyIdeas.finds(p.streams[0], "makers GARDEN"))
        XCTAssertFalse(MoneyIdeas.finds(p.streams[0], "makers lamp"))
    }

    func testMessagesAndBidsAreOneList() throws {
        let v = try JSONValue.parse(#"""
        {"emails":{"emails":[
            {"id":"e1","company":"Tinder & Peg","stream":"toys","price":12000,"subject":"Your spin top","sent":"2026-12-25","said":"No answer yet","tone":"out"},
            {"id":"e2","company":"Oak Rattle","stream":"toys","planned":"2026-12-30","text":"Hello"},
            {"id":"e3","company":"Pine Loft","stream":"rooms","sent":"2026-12-20","tone":"good","said":"Asked the price","talk":[{"from":"us","at":"2026-12-20","words":"Hi"},{"from":"them","at":"2026-12-26","words":"How  much?"}]}]},
         "tried":[{"id":"t1","stream":"rooms","day":"2026-12-26","kind":"made","title":"Designer","link":"https://example.com/d","picture":"m/a.png","text":"A designer"},{"id":"t2","stream":"rooms","day":"2026-12-26","kind":"made","text":"No picture"}],
         "bids":[{"id":"b1","stream":"rooms","title":"Kiosk","site":"Joblist","bids":60,"closes":"2026-12-28T18:00","price":"₹45,000","text":"Hello there"},{"id":"b2","stream":"rooms","title":"Gone","closes":"2026-12-26"}],
         "folder":"m","files":[{"name":"a.md","path":"m/a.md","day":"2026-12-27","size":900},{"name":"d","path":"m/d","day":"2026-12-27","count":2}]}
        """#)
        let t = MoneyTried(v, streams: try page().streams, now: "2026-12-27T10:00")
        XCTAssertEqual(t.rows.map(\.id), ["e3", "e1", "bid-b2", "bid-b1", "e2"])
        XCTAssertEqual(t.rows(.back).map(\.words), ["How much?"])
        XCTAssertEqual(t.rows(.waiting).map(\.price), ["₹12,000"])
        XCTAssertEqual(t.rows(.unsent).map(\.said), ["Bid ready", "Not sent"])
        XCTAssertEqual(t.rows(.ended).map(\.said), ["Closed before it went"])
        XCTAssertEqual(t.rows(nil, "joblist").map(\.subject), ["Job on Joblist, 60 bids so far"])
        XCTAssertEqual(t.samples.map(\.id), ["t1"])
        XCTAssertEqual(t.files.map(\.words), ["1 KB", "2 files"])
        XCTAssertEqual(t.rows[0].idea, "Garden room screens")
    }

    /// Messages' table: the laptop's page and column ids, grouped by what came of each, and a bid's price read from its words.
    func testMessagesTable() {
        var sent = MoneyTried.Row(id: "e1", who: "Oak Rattle", stream: "kits", idea: "Kits")
        sent.back = .waiting; sent.at = "2026-12-25T06:00"; sent.said = "No answer yet"; sent.find = "Oak Rattle hello there"; sent.words = "hello"
        var bid = MoneyTried.Row(id: "bid-b1", who: "A shed planner", stream: "screens", idea: "Screens")
        bid.price = "about ₹45,000.50 once"; bid.bid = MoneyTried.Bid()
        let rows = [sent, bid], columns = MoneyTalkTable.columns(rows)
        func value(_ col: String, _ r: MoneyTried.Row) -> TableValue? { columns.first { $0.id == col }?.get(r) }
        XCTAssertEqual(columns.prefix(7).map(\.id), ["company", "subject", "idea", "price", "at", "said", "words"])
        XCTAssertEqual(value("price", bid), .number(45000.5))
        XCTAssertEqual(value("price", sent), TableValue.none)
        XCTAssertEqual(value("at", sent), .text("2026-12-25"))
        XCTAssertEqual(value("words", sent), .text("Oak Rattle hello there"), "found by everything said")
        XCTAssertEqual(value("by", bid), .text("bid"))
        XCTAssertEqual(MoneyTalkTable.views.map(\.id), ["all", "back", "waiting", "unsent"])
        XCTAssertEqual(MoneyTalkTable.views[0].look.group, [TableGroup("back")])
        XCTAssertEqual(Set(MoneyTalkTable.backs.map(\.id)), Set(MoneyTried.Back.allCases.map(\.rawValue)), "a group for every answer")
    }
}
