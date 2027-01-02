import XCTest
@testable import NexusCore

/// The coursebook's chapters for Economics' units (nexus econChapters.ts has the same rules).
final class EconChaptersTests: XCTestCase {
    private func ch(_ unit: String, _ words: String = "") -> [Int] { EconChapters.chapters(unit: unit, words: words) }

    func testAUnitSharedByTwoChaptersGoesByItsWords() {
        XCTAssertEqual(ch("2.7"), [5, 6])
        XCTAssertEqual(ch("2.7", "Overfishing of a common pool resource"), [5])
        XCTAssertEqual(ch("2.7", "Explain why a Positive externality of consumption arises"), [6])
        XCTAssertEqual(ch("2.7", "merit goods"), [6])
        XCTAssertEqual(ch("2.7", "demerit goods"), [5])
        XCTAssertEqual(ch("2.7", "positive and negative externalities"), [5])
        XCTAssertEqual(ch("3.3"), [10, 11])
        XCTAssertEqual(ch("3.3", "Explain two causes of inflation"), [10])
        XCTAssertEqual(ch("3.3", "The costs of a high national DEBT"), [11])
        XCTAssertEqual(ch("4.5", "Why a currency appreciates"), [16])
        XCTAssertEqual(ch("4.5", "fixed exchange rates compared with floating"), [17])
        XCTAssertEqual(ch("4.6", "The Marshall-Lerner condition"), [17])
        XCTAssertEqual(ch("4.6", "The parts of the balance of payments"), [16])
    }

    func testEveryChapterHasANameAndUnitsAndIsInOnePart() {
        for c in 1...20 {
            XCTAssertNotNil(EconBooks.names[c])
            XCTAssertFalse((EconChapters.units[c] ?? []).isEmpty)
            XCTAssertEqual(EconChapters.parts.filter { $0.chapters.contains(c) }.count, 1)
        }
        XCTAssertEqual(ch("2.10"), [7])
        XCTAssertEqual(ch("2.11"), [12])
        XCTAssertEqual(ch("9.9"), [])
    }

    func testPicks() {
        XCTAssertTrue(EconChapters.has(pick: 0, unit: "9.9"))
        XCTAssertFalse(EconChapters.has(pick: -1, unit: "9.9"))
        XCTAssertTrue(EconChapters.has(pick: -2, unit: "2.11"), "inequality is Ch 12, in macro")
        XCTAssertFalse(EconChapters.has(pick: -1, unit: "2.11"))
        XCTAssertTrue(EconChapters.has(pick: 11, unit: "3.3", words: "economic growth"))
        XCTAssertFalse(EconChapters.has(pick: 10, unit: "3.3", words: "economic growth"))
        XCTAssertEqual(EconChapters.name(pick: 7), "Ch 7")
        XCTAssertEqual(EconChapters.name(pick: -3), "Global economy")
        XCTAssertEqual(EconChapters.name(pick: 0), "")
    }

    func testLabels() {
        XCTAssertEqual(EconChapters.label(unit: "2.10", title: "Market failure: market power"), "Ch 7 · Market power")
        XCTAssertEqual(EconChapters.label(unit: "3.5", title: "Monetary policy"), "Ch 13 · Monetary policy")
        XCTAssertEqual(EconChapters.label(unit: "3.3", title: "Macroeconomic objectives"), "Ch 10-11 · Macroeconomic objectives")
        XCTAssertEqual(EconChapters.label(unit: "3.3", title: "Macroeconomic objectives", words: "debt"), "Ch 11 · Economic growth and debt")
        XCTAssertEqual(EconChapters.label(unit: "9.9", title: "Other"), "9.9 Other")
    }

    func testGroupsGoByChapterThenUnitNumber() {
        XCTAssertEqual(["2.10", "4.1", "2.2", "2.11", "1.2"].sorted(by: EconChapters.before), ["1.2", "2.2", "2.10", "2.11", "4.1"])
        let items = [("2.10", "a"), ("3.3", "debt"), ("2.2", "b"), ("3.3", "inflation"), ("9.9", "c"), ("2.11", "d"), ("2.2", "e"), ("3.4", "f")]
        let all = EconChapters.groups(items, unit: { $0.0 }, words: { $0.1 })
        XCTAssertEqual(all.map(\.id), ["2 2.2", "7 2.10", "10 3.3", "11 3.3", "12 2.11", "12 3.4", "\(Int.max) 9.9"])
        XCTAssertEqual(all.first?.items.map { $0.1 }, ["b", "e"])
        XCTAssertEqual(EconChapters.groups(items, pick: 11, unit: { $0.0 }, words: { $0.1 }).map(\.id), ["11 3.3"])
        XCTAssertEqual(EconChapters.groups(items, pick: -1, unit: { $0.0 }, words: { $0.1 }).map(\.unit), ["2.2", "2.10"])
    }
}
