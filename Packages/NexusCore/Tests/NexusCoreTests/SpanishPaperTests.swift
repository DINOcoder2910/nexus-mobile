import XCTest
@testable import NexusCore

/// A practice paper drawn and Claude's prompts kept the way the laptop does it (nexus desktop/backend/src/spanishtutor.rs, its tests
/// a_practice_paper_is_drawn_… and claudes_prompts_are_kept_as_claudes_…).
final class SpanishPaperTests: XCTestCase {
    func guide(_ title: String, _ group: String, _ matches: [String]) -> SpanishTextTypes.Guide {
        var g = SpanishTextTypes.Guide()
        g.title = title; g.group = group; g.matches = matches
        return g
    }
    func prompt(_ id: String, _ unit: String, _ types: [String], _ by: String = "") -> SpanishGrade.Prompt {
        .init(id: id, text: "Escribe \(id)", unit: unit, types: types, by: by)
    }

    func testAPaperIsDrawnPersonalThenMediaUnwrittenAndTeachersFirst() {
        let guides = [guide("Correo informal", "personal", ["correo electrónico", "email"]), guide("Correo formal", "professional", ["correo electrónico", "email"]),
                      guide("Blog", "personal", ["blog"]), guide("Diario", "personal", ["diario"]), guide("Artículo", "mass media", ["artículo"]), guide("Folleto", "mass media", ["folleto"])]
        func k(_ p: SpanishGrade.Prompt) -> [Bool] { let x = SpanishPaper.kinds(p, guides: guides); return [x.personal, x.media] }
        XCTAssertEqual(k(prompt("x", "", ["blog"])), [true, false])
        XCTAssertEqual(k(prompt("x", "", ["artículo", "folleto"])), [false, true])
        XCTAssertEqual(k(prompt("x", "", ["correo electrónico"])), [true, true], "an email can be either")
        XCTAssertEqual(k(prompt("x", "", [])), [true, true], "no types named: either")
        let ps = [prompt("b1", "U1", ["blog"]), prompt("b2", "U1", ["diario"]), prompt("b3", "U2", ["blog"]), prompt("b4", "U3", ["diario"], "claude"),
                  prompt("m1", "U1", ["artículo"]), prompt("m2", "U2", ["folleto"]), prompt("m3", "U3", ["artículo"], "claude"), prompt("m4", "U4", ["folleto"])]
        let pieces = [SpanishGrade.PieceInfo(path: "w.md", prompt: "b3", written: "2026-12-01", words: 80, total: 10)]
        for seed in 0..<20 {
            let (a, b) = SpanishPaper.draw(ps, pieces: pieces, guides: guides, seed: UInt64(seed))
            let ai = a.map(\.id), bi = b.map(\.id)
            XCTAssertEqual(ai.count, 3, "seed \(seed)"); XCTAssertEqual(bi.count, 3, "seed \(seed)")
            XCTAssertTrue(ai.allSatisfy { $0.hasPrefix("b") } && bi.allSatisfy { $0.hasPrefix("m") }, "seed \(seed): personal in A, media in B: \(ai) \(bi)")
            XCTAssertTrue(ai.contains("b4"), "seed \(seed): Claude's unwritten one before a written teacher's")
            XCTAssertFalse(bi.contains("m3"), "seed \(seed): the teacher's three media prompts come before Claude's")
            XCTAssertFalse(ai.contains("b1") && ai.contains("b2"), "seed \(seed): never two from U1 while another unit has one")
        }
        let (a, b) = SpanishPaper.draw(Array(ps.prefix(2)), pieces: [], guides: guides, seed: 3)
        XCTAssertEqual([a.count, b.count], [2, 0], "too few: what there is, nothing twice")
        let few = [prompt("e1", "", ["correo electrónico"]), prompt("e2", "", ["correo electrónico"]), prompt("e3", "", []), prompt("e4", "", [])]
        let (fa, fb) = SpanishPaper.draw(few, pieces: [], guides: guides, seed: 9)
        XCTAssertEqual([fa.count, fb.count], [3, 1])
    }

    func testClaudesPromptsAreKeptAsClaudesAndAdviceStaysInTheCourse() {
        let list = [prompt("p-1", "U1", ["blog"])]
        let ans = SpanishCheck.jsonFrom(#"{"prompts": [{"text": "Has pasado un fin de semana con tu familia en la montaña. Escribe un texto para tu blog. Tipos de texto: blog, diario, correo electrónico", "unit": "U2"}, {"text": "corto"}, {"text": "Escribe p-1"}]}"#)
        let added = SpanishPaper.claudePrompts(ans, existing: list, day: "2026-12-02")
        XCTAssertEqual(added.map(\.id), ["c-20261202-1"])
        XCTAssertEqual(added[0].by, "claude"); XCTAssertEqual(added[0].types, ["correo electrónico", "blog", "diario"]); XCTAssertEqual(added[0].unit, "U2")
        let back = SpanishGrade.parsePrompts(SpanishGrade.serializePrompts(list + added)).prompts
        XCTAssertEqual(back.map(\.by), ["", "claude"], "by: claude is kept when the iPad writes prompts.yaml")
        var st = Spanish.courseStatus
        st["verb.imperativo"] = "taught"
        let c = SpanishPaper.courseLine(st)
        XCTAssertTrue(c.contains("Not taught yet") && c.contains("Subjunctive"), c)
        let gp = SpanishGrade.gradePrompt(prompt: list[0], text: "Hola", count: SpanishGrade.wordCount("Hola"), course: c)
        XCTAssertTrue(gp.contains("never suggest them"))
        let ask = SpanishPaper.promptsAsk(n: 4, prompts: list + added, units: Spanish.units, guides: [guide("Blog", "personal", ["blog"])], course: c)
        XCTAssertTrue(ask.contains("(Nexus Spanish prompts)") && ask.contains("G12.4 Mi mundo laboral") && !ask.contains("G12.5") && ask.contains("Escribe p-1"))
        let g = SpanishGrade.readGrade(SpanishCheck.jsonFrom(#"{"A": {"mark": 4}, "B": {"mark": 4}, "C": {"mark": 2}}"#), count: nil)!
        let f = SpanishGrade.pieceFile(prompt: list[0], text: "Hola", count: SpanishGrade.wordCount("Hola"), grade: g, day: "2026-12-02", paper: ("2026-12-02 0930", "B", 52))
        let info = SpanishGrade.pieceInfo(f, path: "x.md")!
        XCTAssertEqual(info.paper, "2026-12-02 0930"); XCTAssertEqual(info.task, "B"); XCTAssertEqual(info.minutes, 52)
    }
}
