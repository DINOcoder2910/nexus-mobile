import XCTest
@testable import NexusCore

/// All papers (round 6, D3), read as the laptop's backend answers `allPapers` (nexus desktop/backend/src/across.rs).
final class AllPapersTests: XCTestCase {
    func testReadsThePapersAndTheirLines() throws {
        let v = try JSONValue.parse(#"""
        {"papers":[
          {"ws":{"id":"chemistry-hl","name":"Chemistry HL","color":"green"},"path":"classes/chemistry-hl/files/Papers/2023 May P2.pdf","title":"2023 May P2",
           "kind":"past","origin":"ib","era":"new","markscheme":"classes/chemistry-hl/files/Papers/2023 May P2 MS.pdf","questions":12,"done":4,"written":2,
           "sorted":true,"working":true,"pinned":false,"lastWritten":"2026-12-06T19:10:00","lastMarked":null,"boards":[],"sitting":{"done":"2026-12-06","minutes":135}},
          {"ws":{"id":"chemistry-hl","name":"Chemistry HL","color":"green"},"path":"classes/chemistry-hl/files/Papers/2022 Nov P1.pdf","title":"2022 Nov P1",
           "kind":"past","origin":"ib","era":"new","markscheme":null,"questions":0,"done":0,"written":0,"sorted":false,"working":false,"pinned":true,
           "lastWritten":null,"lastMarked":null,"boards":[],"sitting":null},
          {"ws":{"id":"physics-hl","name":"Physics HL","color":"blue"},"path":"classes/physics-hl/files/p.pdf","title":"Physics mock",
           "markscheme":true,"questions":8,"done":8,"sorted":true,"working":false,"pinned":false,"lastWritten":null,"sitting":{"done":null,"minutes":40}},
          {"ws":{"id":"physics-hl"},"title":"no path"}],
         "subjects":[{"ws":{"id":"chemistry-hl","name":"Chemistry HL","color":"green"},"n":2},{"ws":{"id":"physics-hl","name":"Physics HL","color":"blue"},"n":1}]}
        """#)
        let l = AllPapers.read(v)
        XCTAssertEqual(l.papers.count, 3, "a paper with no path is left out")
        XCTAssertEqual(l.subjects.map { $0.id }, ["chemistry-hl", "physics-hl"])
        XCTAssertEqual(AllPapers.lede(l), "3 papers across 2 subjects")
        XCTAssertEqual(l.working.map { $0.title }, ["2023 May P2"])
        XCTAssertEqual(l.rest("chemistry-hl").map { $0.title }, ["2022 Nov P1"])
        XCTAssertEqual(l.rest("physics-hl").map { $0.title }, ["Physics mock"])
        let may = l.papers[0]
        XCTAssertEqual(may.path, "classes/chemistry-hl/files/Papers/2023 May P2.pdf", "the path BankView opens the paper at")
        XCTAssertEqual(AllPapers.line(may), "4 of 12 done · sat timed · markscheme")
        XCTAssertEqual(AllPapers.line(l.papers[1]), "questions not sorted yet")
        XCTAssertTrue(l.papers[1].pinned)
        XCTAssertEqual(AllPapers.line(l.papers[2]), "8 of 8 done · timed, going · markscheme")
    }

    func testNoPapersYet() throws {
        let l = AllPapers.read(try JSONValue.parse(#"{"papers":[],"subjects":[]}"#))
        XCTAssertTrue(l.papers.isEmpty)
        XCTAssertEqual(AllPapers.lede(l), "0 papers")
        let one = AllPapers.Listing(papers: [AllPapers.Paper(ws: "a", wsName: "A", path: "p.pdf", title: "P")], subjects: [AllPapers.Subject(id: "a", name: "A", count: 1)])
        XCTAssertEqual(AllPapers.lede(one), "1 paper")
    }
}
