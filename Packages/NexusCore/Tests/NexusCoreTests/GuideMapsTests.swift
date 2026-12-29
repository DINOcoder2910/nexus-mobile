import XCTest
@testable import NexusCore

/// How Nexus works' Flow map and View map: what is read, what a filter and a find keep, and where a suggestion stands.
final class GuideMapsTests: XCTestCase {
    private let flow = FlowMap("""
    {"groups":["Boxes","Claude","Empty"],
     "ways":[
      {"id":"box","group":"Boxes","devices":["laptop"],"name":"Capture box","reach":"N","makes":"a task","lands":"its class, else the Inbox","ai":"","undo":true,"inbox":"fallback"},
      {"id":"plus","group":"Boxes","devices":["ipad","iphone"],"name":"The +","reach":"tap it","makes":"a photo","lands":"the Brain","ai":"","undo":false,"inbox":"never"},
      {"id":"sort","group":"Claude","devices":["laptop","ipad"],"name":"Sort it","reach":"write","makes":"anything","lands":"where it fits","ai":"the class","undo":true,"inbox":"always"}],
     "inbox":{"verdict":"No","always":"nothing","fallback":"some"},
     "proposals":[{"id":"p","n":1,"kind":"merge","size":"bigger","title":"One router","ways":["box","sort"],"roadmap":"r1"},{"id":"q","n":2,"kind":"odd","size":"small","title":"Less","ways":["box"]}]}
    """)

    func testFlowMapKeepsWhatHeAskedFor() {
        let ids = { (g: [FlowMap.Group]) in g.map { $0.ways.map(\.id) } }
        XCTAssertEqual(flow.shown().map(\.name), ["Boxes", "Claude"], "a kind with none is left out")
        XCTAssertEqual(ids(flow.shown(device: "ipad")), [["plus"], ["sort"]])
        XCTAssertEqual(ids(flow.shown(show: .inbox)), [["box"], ["sort"]])
        XCTAssertEqual(ids(flow.shown(show: .ai)), [["sort"]])
        XCTAssertEqual(ids(flow.shown(show: .noUndo)), [["plus"]])
        XCTAssertEqual(ids(flow.shown(find: "  INBOX class ")), [["box"]], "every word, in any order")
        XCTAssertEqual(ids(flow.shown(device: "laptop", find: "photo")), [])
        XCTAssertEqual(flow.count(device: "laptop", show: .inbox), 2)
    }

    func testFlowMapSaysIt() {
        XCTAssertEqual(flow.ways.map(\.inboxWords), ["Inbox if unplaced", "Never", "Always to the Inbox"])
        XCTAssertEqual(flow.ideas.map(\.sizeWords), ["a bigger change, 2 ways", "small, 1 way"])
        XCTAssertEqual(flow.ideas.map(\.kindWords), ["Merge", "odd"])
        XCTAssertEqual(flow.ideas[0].status, "proposed")
        XCTAssertEqual(flow.verdict, "No")
        XCTAssertTrue(FlowMap("not json").ways.isEmpty)
    }

    private let map = ViewMap(mobile: """
    {"ipad":{"screens":[
      {"id":"page/x","label":"A page","group":"Opened from a page","how":["Sidebar","Today","A page","It"],"presses":3},
      {"id":"screen/today","label":"Today","group":"Sidebar","how":["Sidebar","Today"],"presses":1,"goAnywhere":true,"links":[{"to":"page/x","label":"(today-x)"},{"to":"page/x","label":"More"},{"to":"page/y","label":"(y)"}]},
      {"id":"page/y","label":"Hidden","group":"Somewhere new","how":null,"presses":null}]},
     "iphone":{"screens":[{"id":"screen/today","label":"Today","group":"Tab bar","how":["Tab bar","Today"],"presses":1}]}}
    """, laptop: """
    {"laptop":{"screens":[{"id":"shell","label":"The sidebar","group":"Everywhere","how":["Sidebar"],"presses":0},{"id":"place/home","label":"Home","group":"Sidebar, bottom","how":["Sidebar","Home"],"presses":1}]},
     "proposals":[
      {"id":"both","title":"Both","devices":["laptop","ipad"],"screens":["place/home"],"on":{"laptop":true},"landed":{"ipad":{"screen":"screen/history"}}},
      {"id":"in","title":"In","devices":["ipad","iphone"],"screens":["screen/today"],"size":"small","landed":{"ipad":{"screen":"screen/today"},"iphone":{"how":"Tab bar › Today"}}},
      {"id":"plain","title":"Plain","devices":["laptop"],"screens":["gone"]}]}
    """)

    func testViewMapKeepsWhatHeAskedFor() {
        XCTAssertEqual(map.shown("ipad").map(\.name), ["Sidebar", "Opened from a page", "Somewhere new"], "a group it doesn't know comes last")
        XCTAssertEqual(map.shown("laptop").map(\.name), ["Everywhere", "Sidebar, at the bottom"])
        XCTAssertEqual(map.shown("ipad", show: .deep).flatMap(\.screens).map(\.id), ["page/x"])
        XCTAssertEqual(map.shown("ipad", show: .noButton).flatMap(\.screens).map(\.id), ["page/y"])
        XCTAssertEqual(map.shown("ipad", find: "sidebar more").flatMap(\.screens).map(\.id), ["screen/today"], "a find reads the way in and the buttons")
        XCTAssertEqual(map.count("ipad", .deep), 1)
        XCTAssertEqual(map.summary("ipad"), "1 one press · 1 three or more · 1 with no button")
        XCTAssertEqual(map.summary("laptop"), "1 always there · 1 one press")
        XCTAssertEqual(map.devices(of: "screen/today"), ["ipad", "iphone"])
    }

    func testLinksSayOnlyWordsHeWouldSee() {
        XCTAssertEqual(map.screen("screen/today", "ipad")?.links, [.init(to: "page/x", label: "More"), .init(to: "page/y", label: "")])
    }

    func testWhereASuggestionStands() {
        let words = { (i: Int, s: String) in ViewMap.statusWords(self.map.ideas[i], status: s) }
        XCTAssertEqual(words(0, "doing"), "On the Laptop · iPad in the next update")
        XCTAssertEqual(words(0, "declined"), "Not doing", "Roadmap's word wins once it isn't on the way")
        XCTAssertEqual(words(1, "approved"), "Done", "in on every device it names")
        XCTAssertEqual(words(2, "doing"), "Being built")
        XCTAssertEqual(words(2, "proposed"), "Waiting on your OK")
    }

    func testASuggestionsPlace() {
        XCTAssertEqual(map.place(of: map.ideas[0], from: "ipad")?.device, "laptop")
        XCTAssertEqual(map.place(of: map.ideas[1], from: "iphone")?.device, "iphone")
        XCTAssertNil(map.place(of: map.ideas[2], from: "ipad"))
    }
}
