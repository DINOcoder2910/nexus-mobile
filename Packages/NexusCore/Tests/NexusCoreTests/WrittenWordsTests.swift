import XCTest
@testable import NexusCore

/// A one-line note's markdown as the app draws it (the laptop's parts/Words).
final class WrittenWordsTests: XCTestCase {
    func testACardsChipOpensTheCard() {
        let s = WrittenWords.spans("Read [Redox](nexus-card:ab12) and [A path](nexus-card:brain/2026-12-01%20Le%20Ch.md)")
        XCTAssertEqual(s.filter { $0.chip == "card" }.map(\.text), ["Redox", "A path"])
        XCTAssertEqual(WrittenWords.url("nexus-card:ab12")?.absoluteString, "nexus://card/ab12")
        for ref in ["ab12", "brain/2026-12-01 Le Ch.md"] {
            let href = String(CardLink.make("T", id: ref).dropFirst("[T](".count).dropLast())
            XCTAssertEqual(NexusLinkTarget.read(WrittenWords.url(href)?.absoluteString ?? ""), .card(ref))
        }
        XCTAssertNil(WrittenWords.url("nexus-card:"))
        XCTAssertEqual(NexusLinkTarget.read("nexus://day/2026-12-26"), .dayPage("2026-12-26"))
        XCTAssertNil(NexusLinkTarget.read("nexus://day/soon"))
    }

    func testPlainWordsStayAsTheyAre() {
        for s in ["", "past papers 1 and 2", "- not a list", "3 * 4 = 12", "snake_case_name", "Ms K: 4pm"] { XCTAssertEqual(WrittenWords.plain(s), s) }
        XCTAssertEqual(WrittenWords.spans("just words").count, 1)
    }

    func testMarks() {
        let s = WrittenWords.spans("do **R1.1 _twice_** and ~~not~~ `x=1`")
        XCTAssertEqual(s.map(\.text), ["do ", "R1.1 ", "twice", " and ", "not", " ", "x=1"])
        XCTAssertTrue(s[1].bold && !s[1].italic)
        XCTAssertTrue(s[2].bold && s[2].italic)
        XCTAssertTrue(s[4].strike)
        XCTAssertTrue(s[6].code)
        XCTAssertTrue(WrittenWords.spans("<u>a</u>")[0].underline)
        XCTAssertTrue(WrittenWords.spans("==a==")[0].lit)
    }

    func testEscapesAreOneRun() {
        XCTAssertEqual(WrittenWords.spans(#"about \$5 \*each\*"#), [WrittenWords.Span("about $5 *each*")])
    }

    func testChipsAndLinks() {
        let s = WrittenWords.spans(#"Ask by [Fri 26 Dec](nexus-date:2026-12-26) at [Joe's \[2\]](<nexus-place:Joe's (Fort), Mumbai>), [IA](nexus-task:t-1), see https://a.org/b."#)
        XCTAssertEqual(s.compactMap(\.chip), ["date", "place", "task"])
        XCTAssertEqual(s.filter { $0.href != nil }.map(\.text), ["Fri 26 Dec", "Joe's [2]", "IA", "https://a.org/b"])
        XCTAssertEqual(WrittenWords.plain("**Ask** by [Fri 26 Dec](nexus-date:2026-12-26)"), "Ask by Fri 26 Dec")
    }

    /// A chip kept as "Tomorrow" is wrong the day after: it says its day, as the laptop's richday.js.
    func testAnOldTomorrowChipSaysItsDay() {
        XCTAssertEqual(WrittenWords.chipWords("nexus-date:2026-12-25", "Tomorrow", year: "2026"), "Fri 25 Dec")
        XCTAssertEqual(WrittenWords.chipWords("nexus-date:2026-12-25", "today", year: "2027"), "Fri 25 Dec 2026")
        XCTAssertEqual(WrittenWords.chipWords("nexus-date:2026-12-25", "Exam day", year: "2026"), "Exam day")
        XCTAssertEqual(WrittenWords.chipWords("nexus-date:soon", "Tomorrow", year: "2026"), "soon")
        XCTAssertEqual(WrittenWords.chipWords("nexus-place:Today", "Today", year: "2026"), "Today")
        XCTAssertFalse(WrittenWords.plain("Ask by [Tomorrow](nexus-date:2020-03-02)").contains("Tomorrow"))
        XCTAssertEqual(WrittenWords.plain("Ask by [Tomorrow](nexus-date:2020-03-02)"), "Ask by Mon 2 Mar 2020")
    }

    /// A card's back written in the text editor is marked by its words; a sum with stars is still a sum.
    func testATypedAnswerIsComparedWithTheWords() {
        XCTAssertEqual(StudyDeck.check("electron pair donor", "**electron** pair [donor](https://a.org)"), .right)
        XCTAssertEqual(StudyDeck.check("2*3*4", "2*3*4"), .right)
        XCTAssertEqual(StudyDeck.check("proton donor", "**electron** pair donor"), .wrong)
    }

    func testWhatAPressOpens() {
        XCTAssertEqual(WrittenWords.url("nexus-date:2026-12-26")?.absoluteString, "nexus://calendar/2026-12-26")
        XCTAssertEqual(WrittenWords.url("nexus-task:t-1")?.absoluteString, "nexus://task/t-1")
        XCTAssertEqual(WrittenWords.url("nexus-place:Joe's, Fort")?.absoluteString, "https://www.google.com/maps/search/?api=1&query=Joe%27s%2C%20Fort")
        XCTAssertEqual(WrittenWords.url("https://a.org")?.absoluteString, "https://a.org")
        XCTAssertNil(WrittenWords.url("javascript:alert(1)"))
        XCTAssertNil(WrittenWords.url("nexus-date:soon"))
    }

    func testAProjectLogLineKeepsItsChips() {
        let line = "## Done\n**Mounted** by [Fri 26 Dec](nexus-date:2026-12-26) ![x](a.png)"
        XCTAssertEqual(Projects.written(line), "Done\n**Mounted** by [Fri 26 Dec](nexus-date:2026-12-26)")
        XCTAssertEqual(Projects.gist(line), "Done\nMounted by Fri 26 Dec")
    }
}
