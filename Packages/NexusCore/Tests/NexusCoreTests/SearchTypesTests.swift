import XCTest
@testable import NexusCore

/// ⌘K's on/off types, as the laptop's Show strip (nexus desktop/src/files/kinds.tsx).
final class SearchTypesTests: XCTestCase {
    func testSwitchingAndKeeping() {
        XCTAssertEqual(SearchTypes.off(""), [])
        XCTAssertEqual(SearchTypes.buttonTitle(""), "Show")
        var raw = SearchTypes.toggled("", "mail")
        XCTAssertEqual(raw, "mail")
        raw = SearchTypes.toggled(raw, "task")
        XCTAssertEqual(raw, "mail,task")
        XCTAssertEqual(SearchTypes.buttonTitle(raw), "2 off")
        raw = SearchTypes.toggled(raw, "mail")
        XCTAssertEqual(SearchTypes.off(raw), ["task"])
        // a type the box doesn't know (the laptop's repo docs, an old one) is left out
        XCTAssertEqual(SearchTypes.off("repo, task,nonsense"), ["task"])
    }

    func testARowsType() {
        XCTAssertEqual(SearchTypes.of(goId: "p:today"), "places")
        XCTAssertEqual(SearchTypes.of(goId: "t:chem:bank"), "places")
        XCTAssertEqual(SearchTypes.of(goId: "x:abc"), "task")
        XCTAssertEqual(SearchTypes.of(goId: "in:task:abc"), "task")
        XCTAssertEqual(SearchTypes.of(goId: "in:note:Chem/redox.md"), "note")
        XCTAssertEqual(SearchTypes.of(goId: "in:board:Chem/b.board"), "board")
        XCTAssertEqual(SearchTypes.of(goId: "b:Chem/b.board"), "board")
        XCTAssertEqual(SearchTypes.of(goId: "do:search"), "board")
        XCTAssertEqual(SearchTypes.of(goId: "do:capture"), "do")
        XCTAssertEqual(SearchTypes.of(goId: "do:mail"), "mail")
        XCTAssertEqual(SearchTypes.of(goId: "m:123"), "mail")
        XCTAssertEqual(SearchTypes.of(goId: "cc:1"), "claude")
        XCTAssertEqual(SearchTypes.of(goId: "d:2026-12-12"), "day")
        XCTAssertEqual(SearchTypes.of(goId: "l:chem:r3-1"), "lesson")
        XCTAssertEqual(SearchTypes.of(goId: "g:0"), "guide")
        for k in SearchTypes.all { XCTAssertFalse(k.label.isEmpty) }
    }

    func testIdsAreTheLaptops() {
        let ids = SearchTypes.all.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count, "each type once")
        for id in ["places", "task", "board", "note", "file", "recording", "idea", "mail", "claude", "day", "guide", "do"] {
            XCTAssertTrue(ids.contains(id), id)
        }
    }
}
