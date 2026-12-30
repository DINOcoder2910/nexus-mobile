import XCTest
@testable import NexusCore

/// The question bank's papers: the rules and the table of the laptop's paperfilter.ts and PapersTable.tsx.
final class BankPapersTests: XCTestCase {
    typealias B = BankPapers

    private func paper(_ path: String, _ more: String = "") throws -> B.Row {
        B.Row(try JSONValue.parse(#"{"path":"\#(path)","title":"\#(path)","name":"\#(path).pdf""# + (more.isEmpty ? "" : "," + more) + "}"))
    }
    private let syllabus = B.Syllabus(units: [("S1.1", "Atoms"), ("S1.2", "Moles"), ("R3.1", "Acids"), ("R3.2", "Redox")],
                                      themes: [("S1", "Structure 1 · Models of matter"), ("R3", "Reactivity 3: Mechanisms")])

    func testWhereHeIsWithIt() throws {
        XCTAssertEqual(B.whereOf(try paper("a", #""questions":8,"done":8"#)), "all")
        XCTAssertEqual(B.whereOf(try paper("a", #""questions":8,"done":3"#)), "part")
        XCTAssertEqual(B.whereOf(try paper("a", #""questions":8,"written":1"#)), "part")
        XCTAssertEqual(B.whereOf(try paper("a", #""questions":0"#)), "new")
        XCTAssertTrue(B.isWorking(try paper("a", #""pinned":"2026-12-01""#)), "pinned, from a core that doesn't say working")
        XCTAssertFalse(B.isWorking(try paper("a", #""pinned":"2026-12-01","working":false"#)))
        XCTAssertFalse(B.isWorking(try paper("a", #""pinned":null"#)))
    }

    func testWhenHePractisedIt() throws {
        XCTAssertEqual(B.practisedOn(try paper("a", #""lastWritten":"2026-12-06T19:10:00","lastMarked":"2026-12-08T09:00:00""#)), "2026-12-08")
        XCTAssertEqual(B.practisedOn(try paper("a", #""lastWritten":"2026-12-06T19:10:00""#)), "2026-12-06", "a core without lastMarked")
        XCTAssertNil(B.practisedOn(try paper("a", #""lastWritten":null"#)))
        XCTAssertEqual(B.lastWord("2026-12-27", today: "2026-12-28"), "Yesterday")
        XCTAssertEqual(B.lastWord("2026-12-29", today: "2026-12-28"), "Today", "after midnight, before his day starts")
        XCTAssertEqual(B.lastWord("2026-12-24", today: "2026-12-28"), "Thu 24 Dec")
    }

    func testWhatItIsAbout() throws {
        XCTAssertEqual(B.shortTheme("Structure 1 · Models of matter"), "Models of matter")
        XCTAssertEqual(B.shortTheme("Mechanisms"), "Mechanisms")
        func words(_ more: String) throws -> String { B.unitOf(try paper("a", more), syllabus).words }
        XCTAssertEqual(try words(#""covers":["R3.2.1"]"#), "R3.2 Redox")
        XCTAssertEqual(try words(#""covers":["R3.1","R3.2"]"#), "R3 Mechanisms")
        XCTAssertEqual(try words(#""covers":["S1.1","R3.2"]"#), "Several units")
        XCTAssertEqual(try words(#""covers":["R3"]"#), "R3 Mechanisms")
        XCTAssertEqual(try words(#""unit":{"code":"S1.2","label":"Moles sheet"}"#), "S1.2 Moles")
        XCTAssertEqual(try words(#""unit":{"label":"Lab skills"}"#), "Lab skills")
        XCTAssertEqual(try words(""), "")
    }

    func testTheFirstPaper() throws {
        let l = [try paper("old", #""lastWritten":"2026-12-01""#), try paper("new", #""lastWritten":"2026-12-20""#), try paper("pinned", #""working":true"#)]
        XCTAssertEqual(B.firstOf(l)?.path, "pinned")
        XCTAssertEqual(B.firstOf(Array(l.prefix(2)))?.path, "new")
        XCTAssertNil(B.firstOf([]))
    }

    func testTheTableIsTheLaptops() throws {
        let rows = [try paper("a", #""sorted":true,"questions":8,"done":6,"lastWritten":"2026-12-20","covers":["R3.1"]"#),
                    try paper("b", #""sorted":true,"questions":4,"done":4,"lastMarked":"2026-12-27","covers":["S1.1"]"#),
                    try paper("c", #""working":true"#)]
        let cols = B.columns(rows, syllabus, origins: [], kinds: [])
        XCTAssertEqual(cols.map(\.id), ["title", "unit", "done", "practised", "questions", "ms", "origin", "kind", "state", "added", "level", "era", "folder", "file", "share", "place"])
        XCTAssertEqual(cols.filter { !$0.hide }.map(\.id), ["title", "unit", "done", "practised"])
        XCTAssertEqual(cols[1].options?.map(\.id), ["S1.1 Atoms", "R3.1 Acids"], "the units in the syllabus' order")
        XCTAssertEqual(rows.map(B.doneWords), ["6/8", "4/4", "Not sorted"])
        XCTAssertEqual(B.views.map(\.id), ["papers", "unit", "source", "folder", "added"])
        let ctx = TableRules.ready(cols, rows, today: "2026-12-28") { $0 }
        let shown = TableRules.look(rows, B.views[0].look, ctx)
        XCTAssertEqual(shown.groups?.map(\.name), ["Working on", "Other papers"])
        XCTAssertEqual(shown.groups?.map { $0.rows.map(\.path) }, [["c"], ["b", "a"]])
    }

    func testTheFilterOnWhereYouAre() throws {
        let working = try paper("w", #""working":true,"questions":8,"done":2"#), done = try paper("d", #""questions":8,"done":8"#), new = try paper("n")
        func kept(_ set: (inout PaperFilter) -> Void) -> [String] {
            var f = PaperFilter()
            set(&f)
            return [working, done, new].filter { f.keeps($0) }.map(\.path)
        }
        XCTAssertEqual(kept { $0.state = "part" }, ["w"])
        XCTAssertEqual(kept { $0.state = "working|all" }, ["w", "d"])
        XCTAssertEqual(kept { $0.state = "working|part"; $0.all = "state" }, ["w"])
        XCTAssertEqual(kept { $0.state = "working|all"; $0.all = "state" }, [])
        XCTAssertEqual(kept { $0.state = "all"; $0.not = "state" }, ["w", "n"])
        XCTAssertEqual(kept { $0.state = "new"; $0.ms = "with" }, [])
        XCTAssertEqual(kept { $0.state = "new"; $0.ms = "with"; $0.or = "state|ms" }, ["n"])
        var f = PaperFilter()
        f.state = "new"
        XCTAssertEqual(f.setKeys, ["state"])
        XCTAssertTrue(f.any)
    }

    func testHowItsQuestionsStand() {
        typealias Q = B.Question
        let s = B.Standing([Q(q: "1", mark: "done", got: 2, of: 2), Q(q: "2", mark: "hard", got: 0.5, of: 3), Q(q: "3", mark: nil), Q(q: "4", mark: nil, worked: true)])
        XCTAssertEqual([s.all, s.done, s.left], [4, 1, 2])
        XCTAssertEqual(s.practise, "Practise the 2 left")
        XCTAssertEqual(s.scored, "2.5 of 5 marks on the 2 you scored")
        XCTAssertEqual(s.marks, ["done", "hard", nil])
        XCTAssertEqual(B.Standing([Q(q: "1", mark: "done")]).practise, "Practise it again")
        XCTAssertEqual(B.Standing([Q(q: "1", mark: nil)]).practise, "Practise its question")
        XCTAssertNil(B.Standing([]).practise)
        XCTAssertEqual(B.Standing((1...61).map { Q(q: "\($0)", mark: nil) }).practise, "Practise the next 60")
        XCTAssertEqual(B.Standing((1...61).map { Q(q: "1a(\($0))", mark: nil) }).practise, "Practise its 61 questions", "parts of one question")
        XCTAssertEqual(["10b", "c3", "P2 3a", "3a(ii)"].map { Q(q: $0, mark: nil).short }, ["10b", "3", "3a", "3a (ii)"])
    }
}
