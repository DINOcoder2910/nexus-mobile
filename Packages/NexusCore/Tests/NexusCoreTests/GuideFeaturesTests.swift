import XCTest
@testable import NexusCore

final class GuideFeaturesTests: XCTestCase {
    private func f(_ id: String, _ area: String = "Study", added: String = "2026-11-01", star: Bool = false, devices: [String] = ["laptop", "ipad"],
                   guide: String = "", what: String = "") -> NexusFeature {
        NexusFeature(id: id, name: "Name \(id)", area: area, guide: guide, what: what, devices: devices, added: added, star: star)
    }
    private func ask(_ change: (inout GuideFeatures.Ask) -> Void = { _ in }) -> GuideFeatures.Ask {
        var a = GuideFeatures.Ask()
        a.today = "2026-12-28"
        change(&a)
        return a
    }
    private func page(_ all: [NexusFeature], _ a: GuideFeatures.Ask) -> GuideFeatures.Page { GuideFeatures.page(all, a, day: { $0 }) }

    func testFirstSentence() {
        XCTAssertEqual(GuideFeatures.firstSentence("Finds anything. And more."), "Finds anything")
        XCTAssertEqual(GuideFeatures.firstSentence("Three ways: one, two"), "Three ways")
        XCTAssertEqual(GuideFeatures.firstSentence("Opens nexus.yaml at 1.5 speed"), "Opens nexus.yaml at 1.5 speed")
        XCTAssertEqual(GuideFeatures.firstSentence("Ends here."), "Ends here")
        XCTAssertEqual(GuideFeatures.firstSentence(""), "")
    }

    func testOpensOnNewWithWhatHeHasNotSeenFirst() {
        let all = [f("old"), f("a", added: "2026-12-22"), f("b", "Claude", added: "2026-12-27"), f("edge", added: "2026-12-21")]
        let p = page(all, ask { $0.seen = "2026-12-25" })
        XCTAssertEqual(p.scope, .new)
        XCTAssertEqual(p.groups.map(\.name), ["Since you last looked", "Shipped 2026-12-22"])
        XCTAssertEqual(p.groups.map { $0.list.map(\.id) }, [["b"], ["a"]])
        // looked already today, or never: by the day alone
        XCTAssertEqual(page(all, ask { $0.seen = "2026-12-28" }).groups.map(\.name), ["Shipped 2026-12-27", "Shipped 2026-12-22"])
        XCTAssertEqual(page(all, ask()).groups.count, 2)
        // nothing new: everything, and no row for it
        let quiet = page([f("old")], ask())
        XCTAssertEqual(quiet.scope, .all)
        XCTAssertEqual(quiet.kinds.map(\.scope), [.all, .star, .untried])
    }

    func testCountsAndAreas() {
        let all = [f("a", star: true), f("b", "Claude", devices: ["laptop"]), f("c", added: "2026-12-27")]
        let p = page(all, ask { $0.asked = .area("Study"); $0.tried = ["a"] })
        XCTAssertEqual(p.kinds.map(\.count), [1, 3, 1, 2])
        XCTAssertEqual(p.areas, [.init(scope: .area("Study"), count: 2), .init(scope: .area("Claude"), count: 1)])
        XCTAssertEqual(p.groups.flatMap(\.list).map(\.id), ["a", "c"])
        XCTAssertEqual(page(all, ask { $0.asked = .all; $0.device = "ipad" }).areas.map(\.count), [2])
    }

    func testFindSearchesEverythingAndAWholeNameComesFirst() {
        let all = [f("one", what: "Speaks of name two."), f("two", "Claude"), f("three", added: "2026-12-27")]
        let p = page(all, ask { $0.find = " Name TWO " })
        XCTAssertEqual(p.scope, .all)
        XCTAssertEqual(p.groups.map(\.name), ["Claude", "Study"])
        XCTAssertTrue(page(all, ask { $0.find = "zzqq" }).groups.isEmpty)
    }

    func testSuggested() {
        let all = [f("a", added: "2026-11-01", star: true), f("b", added: "2026-12-01", star: true), f("c", star: true, devices: ["laptop"]), f("d"), f("e", star: true)]
        XCTAssertEqual(GuideFeatures.suggested(all, tried: ["e"], device: "ipad").map(\.id), ["b", "a"])
    }

    func testChapters() {
        let all = [f("lap", guide: "The tutor", what: "x"), f("pad", "The tutor", devices: ["laptop"], guide: "The tutor"), f("mail", "Mail", guide: "Mail"), f("odd", "Nowhere", guide: "New heading")]
        XCTAssertEqual(GuideFeatures.features(of: "study", in: all, device: "ipad").map(\.id), ["lap", "pad"])
        XCTAssertNil(GuideFeatures.chapter(of: all[3]))
        XCTAssertEqual(GuideFeatures.chapter(of: f("n", "Mail", guide: "New heading")), "share", "a new heading goes by its area")
        XCTAssertEqual(GuideFeatures.area(of: Array(all.prefix(2)), in: all), .init(scope: .area("Study"), count: 1))
        let twice = GuideFeatures.headings.flatMap(\.of)
        XCTAssertEqual(Set(twice).count, twice.count, "a heading in two chapters")
    }

    func testParseAndWhereItOpens() {
        let t = #"{"features":[{"id":"a","name":"A","area":"Study","guide":"Study","what":"W.","where":"H","try":"T","devices":["ipad"],"added":"2026-12-01","star":true,"open":{"kind":"place","place":"time"}},{"id":"b","name":"B","open":{"kind":"place","place":"settings","at":"sync"}},{"name":"no id"}]}"#
        let all = GuideFeatures.parse(t)
        XCTAssertEqual(all.map(\.id), ["a", "b"])
        XCTAssertEqual(all[0].opens, "time")
        XCTAssertTrue(all[0].star)
        XCTAssertNil(all[1].opens, "a section of Settings isn't Settings")
        XCTAssertEqual(GuideFeatures.place(kind: "web", place: nil, at: nil), "browser")
        XCTAssertNil(GuideFeatures.place(kind: "place", place: "whatsapp", at: nil))
        XCTAssertNil(GuideFeatures.place(kind: "storage", place: nil, at: nil))
    }

    func testChapterTextAndFind() {
        let c = GuideChapter(id: "x", title: "X", icon: "folder", text: "First **words**.\n\n### Smaller\n\nHold a picture.\n\nOr a PDF.")
        XCTAssertEqual(c.heads, ["Smaller"])
        XCTAssertEqual(c.text, "First **words**.\n\nHold a picture.\n\nOr a PDF.")
        XCTAssertEqual(c.narrowed("pdf")?.sections, [.init(title: "Smaller", paragraphs: ["Or a PDF."])])
        XCTAssertNil(c.narrowed("picture pdf"))
        XCTAssertEqual(c.narrowed("  "), c)
    }
}
