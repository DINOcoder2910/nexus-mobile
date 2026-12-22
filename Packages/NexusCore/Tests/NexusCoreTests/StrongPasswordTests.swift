import XCTest
@testable import NexusCore

/// The password maker, by the laptop's rules (nexus desktop/backend/src/webpassfix.rs `make`).
final class StrongPasswordTests: XCTestCase {
    private func has(_ p: String, _ kind: [Character]) -> Bool { p.contains(where: { kind.contains($0) }) }

    func testFiveHundredAsTheyComeByThemselves() {
        var seen = Set<String>()
        let alike: Set<Character> = ["l", "I", "o", "O", "0", "1"]
        for _ in 0..<500 {
            let p = StrongPassword.make()
            XCTAssertEqual(p.count, 20, p)
            let parts = p.split(separator: "-", omittingEmptySubsequences: false)
            XCTAssertEqual(parts.map { $0.count }, [6, 6, 6], p)
            XCTAssertTrue(has(p, StrongPassword.lower), p)
            XCTAssertTrue(has(p, StrongPassword.upper), p)
            XCTAssertTrue(has(p, StrongPassword.digits), p)
            XCTAssertFalse(p.contains(where: { alike.contains($0) }), p)
            let letters: String = parts.joined(separator: "")
            XCTAssertTrue(letters.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }, p)
            seen.insert(p)
        }
        XCTAssertEqual(seen.count, 500, "the same password twice")
    }

    func testEveryCharacterTurnsUp() {
        var seen = Set<Character>()
        for _ in 0..<500 { seen.formUnion(StrongPassword.make(.init(length: 64, symbols: true))) }
        let all: Set<Character> = Set(StrongPassword.lower + StrongPassword.upper + StrongPassword.digits + StrongPassword.symbolSet)
        XCTAssertEqual(seen, all)
        XCTAssertEqual(all.count, 24 + 24 + 8 + 8)
    }

    func testSymbolsOnAndOff() {
        for _ in 0..<200 {
            let on = StrongPassword.make(.init(length: 12, symbols: true))
            XCTAssertEqual(on.count, 12)
            XCTAssertTrue(has(on, StrongPassword.symbolSet), on)
            XCTAssertTrue(has(on, StrongPassword.lower) && has(on, StrongPassword.upper) && has(on, StrongPassword.digits), on)
            let off = StrongPassword.make(.init(symbols: false))
            XCTAssertEqual(off.count, 20)
            XCTAssertTrue(off.allSatisfy { $0.isLetter || $0.isNumber }, off)
            // (another length has no groups, so no dashes)
            let longer = StrongPassword.make(.init(length: 30))
            XCTAssertEqual(longer.count, 30)
            XCTAssertTrue(longer.allSatisfy { $0.isLetter || $0.isNumber }, longer)
        }
    }

    func testLengthsAndThePagesLimits() {
        XCTAssertEqual(StrongPassword.make(.init(length: 3)).count, 8, "never shorter than 8 by his own pick")
        XCTAssertEqual(StrongPassword.make(.init(length: 500)).count, 64)
        for _ in 0..<100 {
            XCTAssertEqual(StrongPassword.make(.init(max: 12)).count, 12)
            XCTAssertEqual(StrongPassword.make(.init(min: 30)).count, 30)
            XCTAssertEqual(StrongPassword.make(.init(length: 40, max: 16)).count, 16, "the page's most wins")
            XCTAssertEqual(StrongPassword.make(.init(length: 10, min: 14)).count, 14, "and its fewest")
            XCTAssertEqual(StrongPassword.make(.init(max: 6)).count, 6)
        }
        // limits that say nothing, and ones that contradict each other
        XCTAssertEqual(StrongPassword.make(.init(min: 0, max: 0)).count, 20)
        XCTAssertEqual(StrongPassword.make(.init(min: 30, max: 10)).count, 10)
        XCTAssertEqual(StrongPassword.make(.init(max: 2)).count, 2)
        XCTAssertEqual(StrongPassword.lengths(min: nil, max: nil), 8...64)
        XCTAssertEqual(StrongPassword.lengths(min: 10, max: 16), 10...16)
        XCTAssertEqual(StrongPassword.lengths(min: nil, max: 6), 6...6)
    }

    func testRunsAGuesserTriesFirst() {
        XCTAssertTrue(StrongPassword.plain(Array("kQwErx29")))
        XCTAssertTrue(StrongPassword.plain(Array("Kx7m6543")))
        XCTAssertTrue(StrongPassword.plain(Array("aaaaKx7m")))
        XCTAssertFalse(StrongPassword.plain(Array("Kx7mPq-wT4vnR-b9HjZs")))
        for _ in 0..<500 { XCTAssertFalse(StrongPassword.plain(Array(StrongPassword.make(.init(length: 8))))) }
    }
}
