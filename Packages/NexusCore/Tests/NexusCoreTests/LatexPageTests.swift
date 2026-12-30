import XCTest
@testable import NexusCore

/// The LaTeX editor's half in the app (LatexPage): what goes to the G14 and for how long, its answers, and what was written.
final class LatexPageTests: XCTestCase {
    private func json(_ s: String) throws -> JSONValue { try JSONValue.parse(s) }

    func testFilesItOpens() {
        XCTAssertTrue(LatexPage.opens("projects/maths-ia/latex/main.tex"))
        XCTAssertTrue(LatexPage.opens("a/Refs.BIB"))
        XCTAssertFalse(LatexPage.opens("a/tex"))
        XCTAssertFalse(LatexPage.opens("a/main.pdf"))
    }

    func testAskOfTheHub() throws {
        let ask = LatexPage.hubAsk(try json(#"{"cmd":"latexPdf","args":{"folder":"a/latex","at":3}}"#))
        XCTAssertEqual(ask?.cmd, "latexPdf")
        XCTAssertEqual(ask?.body["cmd"]?.string, "latexPdf")
        XCTAssertEqual(ask?.body["args"]?["folder"]?.string, "a/latex")
        XCTAssertNotNil(LatexPage.hubAsk(try json(#"{"cmd":"latexTool"}"#))?.body["args"]?.object)
        XCTAssertNil(LatexPage.hubAsk(try json(#"{"args":{}}"#)))
    }

    func testTimeouts() {
        XCTAssertEqual(LatexPage.timeout("latexCompile"), 300)
        XCTAssertEqual(LatexPage.timeout("latexPut"), 60)
        XCTAssertEqual(LatexPage.timeout("latexPdf"), 60)
        XCTAssertEqual(LatexPage.timeout("latexTool"), 20)
        XCTAssertEqual(LatexPage.timeout("latexClaude"), 60)
        XCTAssertEqual(LatexPage.timeout("latexClaudeAt"), 20)
    }

    func testAnswers() throws {
        XCTAssertEqual(LatexPage.answer(try json(#"{"ok":{"state":"ready"}}"#)), .ok(try json(#"{"state":"ready"}"#)))
        // latexToSource says null for a place no line made
        XCTAssertEqual(LatexPage.answer(try json(#"{"ok":null}"#)), .ok(.null))
        XCTAssertEqual(LatexPage.answer(try json(#"{"error":"TeX isn't there"}"#)), .failed("TeX isn't there"))
        guard case .failed = LatexPage.answer(.object([])) else { return XCTFail("an empty answer isn't an answer") }
    }

    func testWordsWhenItCantBeAsked() {
        XCTAssertEqual(LatexPage.words(kind: "nohub", "Set up sync."), "offline: Set up sync.")
        XCTAssertEqual(LatexPage.words(kind: "unreachable", "No."), "offline: No.")
        for kind in ["old", "auth", "hub"] { XCTAssertEqual(LatexPage.words(kind: kind, "No."), "No.") }
    }

    func testWhatACommandWrote() throws {
        let file = try json(#"{"path":"a/latex/main.tex","text":"x","base":1}"#), at = try json(#"{"folder":"a/latex"}"#)
        XCTAssertEqual(LatexPage.wrote("writeText", file, try json(#"{"path":"a/latex/main.tex","mtime":2}"#)), .paths(["a/latex/main.tex"]))
        XCTAssertEqual(LatexPage.wrote("writeText", file, try json(#"{"conflict":true,"mtime":2}"#)), .nothing)
        XCTAssertEqual(LatexPage.wrote("claudeChatSave", try json(#"{"chat":{"id":"c1"}}"#), .null), .paths(["claude/chats"]))
        XCTAssertEqual(LatexPage.wrote("claudeChats", .null, .null), .nothing)
        XCTAssertEqual(LatexPage.wrote("latexSet", at, .null), .paths(["a/latex.yaml"]))
        XCTAssertEqual(LatexPage.wrote("latexKeepPdf", at, try json(#"{"ok":true,"kept":true}"#)), .paths(["a/latex.pdf"]))
        XCTAssertEqual(LatexPage.wrote("latexKeepPdf", at, try json(#"{"ok":true,"kept":false}"#)), .nothing)
        XCTAssertEqual(LatexPage.wrote("rename", try json(#"{"path":"a/latex/x.tex","to":"y.tex"}"#), .null), .something)
        for read in ["latexOpen", "latexPack", "latexBytes", "readText", "paths", "boardFor"] {
            XCTAssertEqual(LatexPage.wrote(read, at, .null), .nothing, read)
        }
    }

    func testChangesOfTheProject() {
        XCTAssertEqual(LatexPage.project("a/latex/parts/one.tex"), "a/latex/parts")
        XCTAssertEqual(LatexPage.project("a/latex/"), "a/latex")
        XCTAssertNil(LatexPage.changed(nil, project: "a/latex"))
        XCTAssertEqual(LatexPage.changed(["a/latex/main.tex", "a/latex.yaml", "a/latex2/b.tex", "a/", "tasks.yaml"], project: "a/latex"),
                       ["a/latex/main.tex", "a/latex.yaml", "a/"])
        XCTAssertEqual(LatexPage.changed(["tasks.yaml"], project: "a/latex"), [])
        // its links, and what a linked figure can come from anywhere in the folder
        let links = ["a/latex-links.json", "notebooks/Lab.board", "notebooks/Lab.board/tiles/0_0.json", "Grapher/y = x^2.json", "Grapher"]
        XCTAssertEqual(LatexPage.changed(links + ["b/latex-links.json", "notebooks", "notebooks/board.md", "Grapher/notes.md", "Graphers/a.json"], project: "a/latex"), links)
        XCTAssertEqual(LatexPage.changedArgument(nil), "null")
        XCTAssertEqual(try? JSONValue.parse(LatexPage.changedArgument(["a/\"b\".tex"])).array?.first?.string, "a/\"b\".tex")
    }

    func testNamesOfAddedFiles() {
        XCTAssertEqual(LatexPage.freeName("photo.jpg", taken: []), "photo.jpg")
        XCTAssertEqual(LatexPage.freeName("photo.jpg", taken: ["Photo.JPG", "photo-2.jpg"]), "photo-3.jpg")
        XCTAssertEqual(LatexPage.freeName("50% #1.png", taken: []), "50- -1.png")
        XCTAssertEqual(LatexPage.freeName("refs", taken: ["refs"]), "refs-2")
    }

    func testWhatTheEditorsToolsWrote() {
        func args(_ more: [(String, JSONValue)] = []) -> JSONValue { .object([("folder", .string("projects/ia/latex"))] + more) }
        XCTAssertEqual(LatexPage.wrote("latexAddFile", args(), .object([("file", .string("images/vase.png"))])), .paths(["projects/ia/latex/images/vase.png"]))
        XCTAssertEqual(LatexPage.wrote("latexCite", args(), .object([("file", .string("projects/ia/latex/refs.bib"))])), .paths(["projects/ia/latex/refs.bib"]))
        XCTAssertEqual(LatexPage.wrote("latexUncite", args([("file", .string("refs.bib"))]), .null), .paths(["projects/ia/latex/refs.bib"]))
        XCTAssertEqual(LatexPage.wrote("latexComment", args([("add", .object([]))]), .object([])), .paths(["projects/ia/latex-comments.json"]))
        XCTAssertEqual(LatexPage.wrote("latexLink", args([("remove", .string("l1"))]), .object([("links", .array([]))])), .paths(["projects/ia/latex-links.json"]))
        XCTAssertEqual(LatexPage.wrote("latexLinks", args(), .object([("links", .array([]))])), .nothing)
        XCTAssertEqual(LatexPage.wrote("latexSources", .object([]), .object([])), .nothing)
        XCTAssertEqual(LatexPage.wrote("latexSwap", args([("file", .string("images/graph.png")), ("data", .string("AA=="))]), .object([("was", .null)])),
                       .paths(["projects/ia/latex/images/graph.png"]))
        XCTAssertEqual(LatexPage.wrote("latexSwap", args(), .object([("was", .null)])), .something)
        XCTAssertEqual(LatexPage.wrote("latexRestore", args(), .object([])), .paths(["projects/ia/latex"]))
        XCTAssertEqual(LatexPage.wrote("latexKeepVersion", args(), .object([])), .nothing)
    }
}
