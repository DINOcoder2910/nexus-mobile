import XCTest
#if canImport(PDFKit)
import PDFKit
import CoreText
#endif
@testable import NexusCore

/// The question bank's Practise and practice sets: what the screens work out from the backend's answers (the laptop's Practise.tsx and
/// PracticeSet.tsx have the same), and a set made, marked and ended by the laptop's own backend. How a set is chosen is tested in
/// nexus (desktop/backend banksets.rs).
final class PracticeSetsTests: XCTestCase {
    private func home() throws -> PracticeSets.Home {
        PracticeSets.Home(try JSONValue.parse("""
        {"today":"2026-12-22","due":2,
         "units":[{"code":"S1.2","title":"The nuclear atom"},{"code":"S1.4","title":"The mole"},{"code":"R1.1","title":"Enthalpy"}],
         "themes":[{"code":"S1","title":"Models of matter"},{"code":"R1","title":"What drives reactions"}],
         "kinds":[{"kind":"1A","label":"Multiple choice (Paper 1A)"},{"kind":"1B","label":"Data-based (Paper 1B)"}],
         "pool":[{"u":[0],"k":0,"s":"right","m":1,"d":2},{"u":[0,1],"k":0,"s":"wrong","m":1,"d":3},{"u":[1],"k":0,"s":"new","m":1,"d":5},
                 {"u":[1],"k":1,"s":"new","m":5,"d":7},{"u":[2],"k":1,"s":"later","m":4,"d":7},{"u":[],"k":null,"s":"new","m":2,"d":4}],
         "days":[{"day":"2026-12-22","n":2,"got":1,"of":2}],
         "sets":[{"id":"a","title":"S1.2","made":"2026-12-22","ended":null,"n":5,"marked":2,"got":1,"of":2},
                 {"id":"b","title":"Mixed","made":"2026-12-20","ended":"2026-12-20","n":5,"marked":5,"got":4,"of":5},
                 {"id":"c","title":"Untouched","made":"2026-12-19","ended":"2026-12-19","n":5,"marked":0,"got":0,"of":0}]}
        """))
    }

    func testWhatFitsIsCountedAsHePicks() throws {
        let h = try home()
        XCTAssertEqual(PracticeSets.fit(h, .init()).count, 3, "new to him")
        XCTAssertEqual(PracticeSets.fit(h, .init(pick: .mistakes)).count, 2, "lost marks and to review")
        XCTAssertEqual(PracticeSets.fit(h, .init(pick: .any, units: ["S1.4"])).count, 3, "a question's second unit counts too")
        XCTAssertEqual(PracticeSets.fit(h, .init(pick: .any, level: .hard, kinds: ["1B"])).count, 2)
        // exam pace: 1.2 minutes a mark, whole minutes a question
        XCTAssertEqual(PracticeSets.pace(1), 2)
        XCTAssertEqual(PracticeSets.pace(5), 6)
        XCTAssertEqual(PracticeSets.minutes(PracticeSets.fit(h, .init()), 3), 11)
        XCTAssertEqual(PracticeSets.minutes([], 3), 0)
    }

    func testTheUnitsStandUnderTheirThemes() throws {
        let t = PracticeSets.themes(try home())
        XCTAssertEqual(t.map(\.name), ["S1 Models of matter", "R1 What drives reactions"])
        XCTAssertEqual(t[0].units.map(\.code), ["S1.2", "S1.4"])
        XCTAssertEqual(t[0].units[0].tried, 2)
        XCTAssertEqual(t[0].units[0].words, "1 right, 1 lost marks")
        XCTAssertEqual(PracticeSets.weakest(PracticeSets.unitRows(try home())).map(\.code), ["S1.2"])
    }

    func testOnePressStarts() throws {
        let h = try home()
        XCTAssertEqual(PracticeSets.quick(h).map(\.id), ["due", "weak", "data", "mix"], "too few new letters for a multiple choice set")
        XCTAssertEqual(h.going.map(\.id), ["a"])
        XCTAssertEqual(h.past.map(\.id), ["b"], "one with no marks isn't listed")
    }

    func testHowASetWent() throws {
        let s = PracticeSet(try JSONValue.parse("""
        {"title":"S1.2","ended":null,"at":1,"used":100,"got":3,"of":5,"from":{"pick":"new","units":["S1.2"]},"units":[{"code":"S1.2","title":"The nuclear atom"}],
         "items":[{"n":0,"paper":"p.pdf","key":"1","parts":["1"],"marks":[1],"topics":["S1.2"],"title":"P","type":"mcq","place":null,"from":{"page":0,"y":0.1},"to":{"page":0,"y":0.2},"strokes":0,"now":[{"q":"1","got":1}],"res":{"got":1,"of":1,"secs":60},"gone":false},
                  {"n":1,"paper":"p.pdf","key":"2","parts":["2a","2b"],"marks":[1,3],"topics":["R1.1"],"title":"P","type":"structured","place":{"board":"b.board","rects":[[0,0,10,10]]},"from":null,"to":null,"strokes":4,"now":[{"q":"2a","got":0,"why":"careless"},{"q":"2b","got":2}],"res":{"got":2,"of":4,"secs":400},"gone":false},
                  {"n":2,"paper":"p.pdf","key":"3","parts":["3"],"marks":[null],"topics":[],"title":"P","type":"short","place":null,"from":null,"to":null,"strokes":0,"now":[],"res":null,"gone":false}]}
        """))
        XCTAssertEqual(s.items.map(\.state), [.right, .some, .open])
        XCTAssertTrue(s.items[0].mcq)
        XCTAssertEqual(s.items[1].marks, 4)
        XCTAssertEqual(s.items[1].lost.map(\.q), ["2a", "2b"])
        XCTAssertEqual(s.items[1].number, "2")
        XCTAssertEqual(s.items[1].board, "b.board")
        XCTAssertEqual(s.left, 1)
        XCTAssertEqual(s.byUnit.map(\.code), ["R1.1", "S1.2"], "the weakest first")
        XCTAssertEqual(s.weakest, ["R1.1"])
        XCTAssertEqual(s.summary, "60% of the marks over 2 questions, in 7:40. Exam pace is 7:00, so you were 0:40 over.")
    }

    func testAnAnswerRunsFromTheFirstPartToTheLast() throws {
        let a = try JSONValue.parse(#"{"answer":"C","markscheme":{"path":"m.pdf","page":0,"y":0.2,"to":{"page":0,"y":0.3}}}"#)
        let b = try JSONValue.parse(#"{"markscheme":{"path":"m.pdf","page":1,"y":0.1,"to":{"page":1,"y":0.4}}}"#)
        let one = try XCTUnwrap(PracticeSet.Answer(first: a, last: nil))
        XCTAssertEqual(one.letter, "C")
        XCTAssertEqual(one.to, .init(page: 0, y: 0.3))
        XCTAssertEqual(PracticeSet.Answer(first: a, last: b)?.to, .init(page: 1, y: 0.4))
        XCTAssertNil(PracticeSet.Answer(first: try JSONValue.parse(#"{"markscheme":null}"#), last: nil))
    }

    /// Made, marked and ended by the laptop's backend: the marks are the bank's own.
    func testASetThroughTheLaptopsBackend() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("practice-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try SampleFolder.make(at: root, today: "2026-11-30")
        let chem = "classes/chemistry-hl"
        let paper = SampleFolder.sheetsDir + "/08 Reactivity 3 — Acids and bases/Acids — Paper 2 structured, 40 mk [2025]/Acids paper 2.pdf"
        try """
        papers:
          \(JSONValue.string(paper).text):
            facts: {"paper":"2","level":"HL","sorted":"2026-11-22","by":"decider"}
            questions:
              "1": {"topics":["R3.1"],"type":"short","difficulty":3.0,"marks":1,"command":"calculate","sure":0.93,"by":"decider","from":{"page":0,"y":0.1057},"to":{"page":0,"y":0.1366}}
              "2": {"topics":["R3.1"],"type":"structured","difficulty":5.5,"marks":2,"command":"explain","by":"claude","from":{"page":0,"y":0.1366},"to":{"page":0,"y":1.0}}

        """.write(to: root.appendingPathComponent(chem + "/study/questions.yaml"), atomically: true, encoding: .utf8)
        let backend = SharedBackend()
        func call(_ cmd: String, _ args: [(String, JSONValue)] = []) throws -> JSONValue { try backend.call(cmd, [("id", .string("chemistry-hl"))] + args, folder: root) }

        XCTAssertEqual(PracticeSets.Home(try call("bankPractise")).pool.count, 2)
        let id = try XCTUnwrap(try call("bankSetMake", PracticeSets.Ask(n: 5, units: ["R3.1"]).args)["set"]?.string)
        var s = PracticeSet(try call("bankSet", [("set", .string(id))]))
        XCTAssertEqual(s.items.count, 2)
        let it = try XCTUnwrap(s.items.first { $0.key == "2" })
        XCTAssertEqual(it.marks, 2)
        XCTAssertNotNil(it.from)
        let scores = JSONValue.array([.object([("q", .string("2")), ("got", .number(1)), ("of", .number(2))])])
        _ = try call("bankSetScore", [("set", .string(id)), ("n", .number(Double(it.n))), ("secs", .number(90)), ("scores", scores)])
        _ = try call("bankSetEnd", [("set", .string(id))])
        s = PracticeSet(try call("bankSet", [("set", .string(id))]))
        XCTAssertTrue(s.ended)
        XCTAssertEqual(s.items[it.n].state, .some)
        XCTAssertEqual(s.items[it.n].secs, 90)
        let h = PracticeSets.Home(try call("bankPractise"))
        XCTAssertEqual(h.past.map(\.id), [id])
        XCTAssertEqual(PracticeSets.unitRows(h).first?.count(.wrong), 1, "lost marks in the bank too")
        let marks = try String(contentsOf: root.appendingPathComponent(chem + "/study/question-marks.yaml"), encoding: .utf8)
        XCTAssertTrue(marks.contains(#""mark":"hard""#), marks)
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent(chem + "/" + PracticeSets.file).path))
    }

    #if canImport(PDFKit) // (tools/swift-check/core-tests.py runs the rest on Linux)
    /// Arial sets the two 1s of "11" closer than its other figures, and the laptop's reader gave them as two pieces, so question 11 read
    /// "1 1." and every question after 10 was lost (Dec 22 2026). PDFKit reads whole lines: this keeps it so.
    func testElevenIsElevenInArial() throws {
        let data = NSMutableData()
        var page = CGRect(x: 0, y: 0, width: 595, height: 842)
        let ctx = try XCTUnwrap(CGDataConsumer(data: data).flatMap { CGContext(consumer: $0, mediaBox: &page, nil) })
        ctx.beginPDFPage(nil)
        let font = CTFontCreateWithName("Arial" as CFString, 11, nil)
        for (i, line) in ["10.  Which oxide is acidic?", "11.  Which gas is diatomic?", "12.  Which is a base?"].enumerated() {
            ctx.textPosition = CGPoint(x: 60, y: 760 - CGFloat(i) * 60)
            let words = NSAttributedString(string: line, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font])
            CTLineDraw(CTLineCreateWithAttributedString(words), ctx)
        }
        ctx.endPDFPage()
        ctx.closePDF()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("eleven-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        try (data as Data).write(to: url)
        let lines = try JSONValue.parse(KitReader().pieces(path: url.path)).array?.first?.array?.compactMap { $0["text"]?.string } ?? []
        for n in ["10.", "11.", "12."] { XCTAssertTrue(lines.contains { $0.hasPrefix(n) }, "\(n) isn't at the start of a line: \(lines)") }
    }
    #endif
}
