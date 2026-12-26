import XCTest
@testable import NexusCore

@MainActor final class PdfStepsTests: XCTestCase {
    /// PDFs as words: a step writes its name behind them
    private final class Work: PdfStepWork {
        var files: [PdfStepOpened]
        var written: [String: String] = [:]
        var fails: PdfStep.Kind?
        var onApply: (() -> Void)?
        init(_ files: [PdfStepOpened]) { self.files = files }

        func open(_ i: Int, changes: Bool) async throws -> PdfStepOpened { files[i] }
        func apply(_ s: PdfStep, to data: Data, name: String, bates: Int, note: @escaping @MainActor (String) -> Void) async throws -> PdfStepMade {
            onApply?()
            let text = String(decoding: data, as: UTF8.self)
            if s.kind == fails, text.hasPrefix("bad") { throw PdfStepFailure("no luck") }
            if s.kind == .export { return PdfStepMade(data, files: [name + ".docx"]) }
            return PdfStepMade(Data((text + "+" + s.kind.rawValue).utf8), numbered: s.kind == .bates ? 2 : 0)
        }
        func join(_ parts: [Data]) async throws -> Data { Data(parts.map { String(decoding: $0, as: UTF8.self) }.joined(separator: "|").utf8) }
        func write(_ data: Data, name: String) throws -> String {
            let n = PdfNames.free(name, taken: Set(written.keys))
            written[n] = String(decoding: data, as: UTF8.self)
            return n
        }
    }
    private func pdf(_ s: String) -> PdfStepOpened { .pdf(Data(s.utf8)) }
    private func list(_ kinds: [PdfStep.Kind], _ name: String = "") -> PdfStepList { PdfStepList(name: name, steps: kinds.map { PdfStep($0) }) }

    func testEachPdfStandsAlone() async {
        let w = Work([pdf("a"), pdf("bad"), .skip("It is signed"), pdf("c")])
        w.fails = .bates
        let rows = await PdfStepRun.run(list([.flatten, .bates]), files: ["A.pdf", "B.pdf", "S.pdf", "A.pdf"], work: w, stopped: { false }, tell: { _ in })
        XCTAssertEqual(rows.map(\.state), [.done, .failed, .skipped, .done])
        XCTAssertEqual(rows[0].note, "NX000001 to NX000002")
        XCTAssertEqual(rows[1].note, "Bates numbers: no luck")
        XCTAssertEqual(rows[3].note, "NX000003 to NX000004", "a PDF that failed leaves no gap")
        XCTAssertEqual(rows[3].out, ["A (2).pdf"])
        XCTAssertEqual(w.written["A.pdf"], "a+flatten+bates")
        XCTAssertEqual(PdfStepRun.sum(rows), "2 done, 1 didn’t work, 1 left out. Your own PDFs are as they were.")
    }

    func testCombineThenTheOnePdf() async {
        let w = Work([pdf("a"), .skip("x"), pdf("b")])
        let rows = await PdfStepRun.run(list([.flatten, .combine, .bates], "One numbered bundle"), files: ["A.pdf", "X.pdf", "B.pdf"], work: w, stopped: { false }, tell: { _ in })
        XCTAssertEqual(w.written, ["One numbered bundle.pdf": "a+flatten|b+flatten+bates"])
        XCTAssertEqual(rows.last?.note, "2 of 3 PDFs in one, NX000001 to NX000002")
        let none = await PdfStepRun.run(list([.combine]), files: ["X.pdf"], work: Work([.skip("x")]), stopped: { false }, tell: { _ in })
        XCTAssertEqual(none.last?.state, .failed)
    }

    func testStopAndExportOnly() async {
        let w = Work([pdf("a"), pdf("b")])
        var stop = false
        w.onApply = { stop = true }
        let rows = await PdfStepRun.run(list([.flatten, .compress]), files: ["A.pdf", "B.pdf"], work: w, stopped: { stop }, tell: { _ in })
        XCTAssertEqual(rows.map(\.note), ["Stopped before it was finished", "Stopped before it"])
        XCTAssertTrue(w.written.isEmpty)
        let e = Work([pdf("a")])
        let made = await PdfStepRun.run(list([.export]), files: ["A.pdf"], work: e, stopped: { false }, tell: { _ in })
        XCTAssertEqual(made[0].out, ["A.pdf.docx"])
        XCTAssertTrue(e.written.isEmpty, "Export alone writes no PDF")
    }

    func testTroubles() {
        var l = list([.protect, .combine, .combine, .header, .archive, .compress])
        let t = l.troubles()
        XCTAssertEqual(l.steps.map { t[$0.id] ?? "" }, ["Put this last: nothing after it can open the PDF", "", "They are one PDF already", "Write its words", "Put this last: a step after it would undo it", ""])
        l = list([.archive, .export])
        XCTAssertNil(l.why(files: 1))
        XCTAssertEqual(l.why(files: 0), "Add some PDFs")
        XCTAssertEqual(PdfStepList().why(files: 1), "Add a step")
        l = list([.protect])
        let id = l.steps[0].id
        XCTAssertEqual(l.why(files: 1), "Type a password")
        XCTAssertEqual(l.why(files: 1, [id: PdfStepSecret(open: "a", again: "b")]), "The two passwords aren’t the same")
        XCTAssertNil(l.why(files: 1, [id: PdfStepSecret(open: "a", again: "a")]))
        for r in PdfStepList.ready where !r.kinds.contains(.protect) { XCTAssertNil(list(r.kinds).why(files: 1), r.name) }
    }

    func testListsKept() throws {
        var a = list([.numbers, .turn], "Mine")
        a.steps[1].by = 270
        let data = try XCTUnwrap(PdfStepList.write(a.kept(in: [list([.ocr], "Mine"), list([.scrub], "Other")])))
        XCTAssertEqual(PdfStepList.read(data).map(\.name), ["Mine", "Other"])
        XCTAssertEqual(PdfStepList.read(data)[0], a)
        XCTAssertEqual(PdfStepList.read(Data(#"[{"name":"New","steps":[{"kind":"later"}]}]"#.utf8)), [], "a kind this Nexus doesn't know")
        XCTAssertNotEqual(a.fresh().steps[0].id, a.steps[0].id)
        XCTAssertEqual(a.steps[0].saying, "Page 1 of 9")
    }
}
