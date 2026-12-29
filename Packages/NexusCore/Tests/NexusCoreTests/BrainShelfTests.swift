import XCTest
@testable import NexusCore

/// The Brain read on the iPad and iPhone: items as the laptop's brain.rs writes them, newest first; topic pages with their notes
/// and Log; the people and topics by name and alias, as brain.rs `topics` and `topic` list them.
final class BrainShelfTests: XCTestCase {
    let one = "---\nid: a1b2c3d4e5\ntitle: \"Ms Rao: mock on the 12th\"\nadded: \"2026-12-05T09:10\"\nfrom: laptop\nkind: note\ntopics: [Ms Rao, Chemistry]\nsorted: true\n---\n\nShe said the mock covers **redox** and organic.\n"
    let two = "---\nid: f00\ntitle: A video on entropy\nadded: \"2026-12-06T18:00\"\nfrom: iPhone\nkind: video\nurl: \"https://youtu.be/x\"\ntopics: [chem]\n---\n\nWatch before Thursday.\n"
    let three = "Just words, no front matter.\n"
    let page = "---\nkind: topic\naliases: [chem, Chem HL]\n---\n\n# Chemistry\n\nFinals on Dec 9.\n\n## Log\n- 2026-12-06: Filed the redox class\n- 2026-12-04: Made a deck\n"

    func testItemsRead() {
        let a = Brain.parseItem(path: "brain/2026-12-05 Ms Rao mock.md", text: one)
        XCTAssertEqual(a.id, "a1b2c3d4e5")
        XCTAssertEqual(a.title, "Ms Rao: mock on the 12th")
        XCTAssertEqual(a.topics, ["Ms Rao", "Chemistry"])
        XCTAssertEqual(a.day, "2026-12-05")
        XCTAssertEqual(a.body, "She said the mock covers **redox** and organic.")
        let c = Brain.parseItem(path: "brain/2026-12-01 Loose thought.md", text: three)
        XCTAssertEqual(c.title, "Loose thought", "no front matter: the file's name")
        XCTAssertEqual(c.kind, "note")
        let all = Brain.sorted([a, Brain.parseItem(path: "brain/2026-12-06 A video on entropy.md", text: two), c])
        XCTAssertEqual(all.map(\.id), ["f00", "a1b2c3d4e5", "brain/2026-12-01 Loose thought.md"], "newest first; an id-less one by its path")
        XCTAssertEqual(Brain.found(all, "REDOX").map(\.id), ["a1b2c3d4e5"])
        XCTAssertEqual(Brain.found(all, "youtu").map(\.id), ["f00"], "the link counts")
        // best first: "chem" is in a's topics (4) and f00's topics (4); "entropy" is in f00's title (6)
        XCTAssertEqual(Brain.best(all, "chem").map(\.id), ["f00", "a1b2c3d4e5"], "equal scores: newest first")
        XCTAssertEqual(Brain.best(all, "mock redox").map(\.id), ["a1b2c3d4e5"], "words in any order")
        let w = Brain.parseItem(path: "brain/2026-12-07 Words.md", text: "---\nid: w1\ntitle: Notes\nadded: \"2026-12-07T10:00\"\n---\n\nentropy again\n")
        XCTAssertEqual(Brain.best(all + [w], "entropy").map(\.id), ["f00", "w1"], "a title match beats a newer words-only match")
    }

    func testPagesFound() {
        let items = [Brain.parseItem(path: "brain/a.md", text: one), Brain.parseItem(path: "brain/b.md", text: two)]
        let p = Brain.parsePage(name: "Chemistry", text: page)
        XCTAssertEqual(Brain.pagesFound(items: items, pages: [p], "chem hl").map(\.name), ["Chemistry"], "by an alias")
        XCTAssertEqual(Brain.pagesFound(items: items, pages: [p], "rao").map(\.name), ["Ms Rao"])
        XCTAssertTrue(Brain.pagesFound(items: items, pages: [p], "").isEmpty)
    }

    func testTopicsAndPages() {
        let items = [Brain.parseItem(path: "brain/a.md", text: one), Brain.parseItem(path: "brain/b.md", text: two)]
        let p = Brain.parsePage(name: "Chemistry", text: page)
        XCTAssertEqual(p.notes, "Finals on Dec 9.", "the page's heading is left out")
        XCTAssertEqual(p.log, [Brain.LogLine(day: "2026-12-06", text: "Filed the redox class"), Brain.LogLine(day: "2026-12-04", text: "Made a deck")])
        XCTAssertEqual(p.aliases, ["chem", "Chem HL"])
        let rows = Brain.topicRows(items: items, pages: [p])
        XCTAssertEqual(rows.map(\.name), ["Chemistry", "Ms Rao"], "an alias counts for its page; most recent first")
        XCTAssertEqual(rows[0].items, 2)
        XCTAssertEqual(rows[0].last, "2026-12-06")
        XCTAssertFalse(rows[1].hasPage, "a name with no page yet")
        let (pg, linked) = Brain.page("chem", items: items, pages: [p])
        XCTAssertEqual(pg.name, "Chemistry")
        XCTAssertEqual(linked.map(\.id), ["f00", "a1b2c3d4e5"])
        let (none, l2) = Brain.page("Ms Rao", items: items, pages: [p])
        XCTAssertFalse(none.hasPage)
        XCTAssertEqual(l2.count, 1)
    }

    func testTagsAndHowOldThePageIs() {
        let research = "---\nkind: topic\ntags: [Claude research]\nupdated: 2026-11-20\n---\n\n# Browser research\n\nWebView2 (checked 2026-11-20).\n"
        let money = "---\nkind: topic\ntags: [Claude research, money]\nupdated: 2026-12-10\n---\n\n# Money ideas\n\nApify first.\n"
        let a = Brain.parsePage(name: "Browser research", text: research)
        let b = Brain.parsePage(name: "Money ideas", text: money)
        XCTAssertEqual(a.tags, ["Claude research"])
        XCTAssertEqual(a.updated, "2026-11-20")
        XCTAssertEqual(Brain.tagCounts([a, b, Brain.parsePage(name: "Chemistry", text: page)]), [Brain.TagCount(name: "Claude research", pages: 2), Brain.TagCount(name: "money", pages: 1)])
        let rows = Brain.topicRows(items: [], pages: [a, b])
        XCTAssertEqual(rows.map(\.name), ["Money ideas", "Browser research"], "the notes' day counts as the page's last")
        XCTAssertTrue(Brain.isStale(a.updated, today: "2026-12-11"), "three weeks old")
        XCTAssertFalse(Brain.isStale(b.updated, today: "2026-12-11"))
        XCTAssertTrue(Brain.asOf(a.updated, today: "2026-12-11").hasSuffix("check what's new"))
        XCTAssertEqual(Brain.asOf(b.updated, today: "2026-12-10"), "as of today")
        XCTAssertEqual(Brain.asOf("", today: "2026-12-10"), "")
    }

    /// The Research library's sources in the Brain (Dec 22 2026, the laptop's brain/Sources.tsx): found by every word, newest first,
    /// under the days they were added among what was kept.
    func testTheLibrarysSourcesStandInTheBrain() throws {
        let v = try JSONValue.parse(#"""
        [{"id":"a","title":"Physical Chemistry","authors":["Atkins, Peter"],"year":"2018","tags":["textbook"],"read":"reading","added":"2026-12-08"},
         {"id":"s","title":"Rates of reaction in water","authors":["Smith, John"],"journal":"Journal of Chemistry","tags":["IA"],"for":"Chemistry IA","added":"2026-12-09T10:00"},
         {"id":"n","title":"No day"}]
        """#)
        let papers = (v.array ?? []).map(LibraryPaper.init)
        XCTAssertEqual(Brain.sourcesFound(papers, "").map(\.id), ["s", "a", "n"])
        XCTAssertEqual(Brain.sourcesFound(papers, "chemistry smith").map(\.id), ["s"])
        XCTAssertEqual(Brain.sourcesFound(papers, "zebra"), [])
        let kept = Brain.parseItem(path: "brain/2026-12-10 A.md", text: "---\nid: k\nadded: \"2026-12-10T09:00\"\n---\n\nx\n")
        XCTAssertEqual(Brain.days([kept], papers), ["2026-12-10", "2026-12-09", "2026-12-08", ""])
        XCTAssertEqual(Brain.sourceLine(papers[1]), "Research · to read · Chemistry IA · #IA")
        XCTAssertEqual(Brain.sourceLine(papers[2]), "Research · to read")
    }

    /// The Brain's list by when, as the laptop's byWhen: today, yesterday, the last week, then a month, with its year when it is another.
    func testByWhen() {
        let days = ["2026-12-28", "2026-12-27", "2026-12-26", "2026-12-22", "2026-12-21", "2026-12-02", "2026-11-30", "2025-11-30", ""]
        XCTAssertEqual(Brain.byWhen(days, today: "2026-12-28"), [
            .init(head: "Today", days: ["2026-12-28"]), .init(head: "Yesterday", days: ["2026-12-27"]),
            .init(head: "This week", days: ["2026-12-26", "2026-12-22"]), .init(head: "December", days: ["2026-12-21", "2026-12-02"]),
            .init(head: "November", days: ["2026-11-30"]), .init(head: "November 2025", days: ["2025-11-30"]), .init(head: "Earlier", days: [""]),
        ])
        XCTAssertEqual(Brain.byWhen([], today: "2026-12-28"), [])
    }

    func testSortedAndTheKeptLine() {
        let a = Brain.parseItem(path: "brain/2026-12-28 A.md", text: "---\nid: a\nadded: \"2026-12-28T09:10\"\nsorted: true\n---\n\nWords\n")
        let b = Brain.parseItem(path: "brain/2026-12-20 B.md", text: "---\nid: b\nadded: \"2026-12-20T09:10\"\n---\n\nWords\n")
        XCTAssertTrue(a.isSorted)
        XCTAssertFalse(b.isSorted)
        XCTAssertEqual(Brain.keptLine([b, a], today: "2026-12-28"), "2 things kept, last one today")
        XCTAssertEqual(Brain.keptLine([b], today: "2026-12-28"), "1 thing kept, last one Sun 20 Dec")
        XCTAssertEqual(Brain.keptLine([], today: "2026-12-28"), "Nothing kept yet")
    }
}
