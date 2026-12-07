import XCTest
import PDFKit
@testable import NexusCore

/// The laptop's backend on the iPad (SharedBackend over nexus core/ffi): the question bank of the sample folder as the laptop's own
/// bank.rs reads and writes it, the PDFs read with PDFKit for it, and a file sync wrote seen once it is told. The bank's rules
/// themselves (finding questions, the filters, the files' format) are tested once, in nexus (desktop/backend bank.rs, questions.rs).
final class SharedBackendTests: XCTestCase {
    private var root: URL!
    private var backend: SharedBackend!
    private let chem = "classes/chemistry-hl"
    private var acids: String { SampleFolder.sheetsDir + "/08 Reactivity 3 — Acids and bases/Acids — Paper 2 structured, 40 mk [2025]/Acids paper 2.pdf" }
    private var energetics: String { SampleFolder.sheetsDir + "/05 Reactivity 1 — Energetics/Energetics — HL test, 30 mk, no MS [2025]/Energetics test.pdf" }

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("shared-backend-\(UUID().uuidString)", isDirectory: true)
        try SampleFolder.make(at: root, today: "2026-11-30")
        func j(_ s: String) -> String { JSONValue.string(s).text }
        let one = #"{"page":0,"y":0.1057}"#, two = #"{"page":0,"y":0.1366}"#, end = #"{"page":0,"y":1.0}"#
        try """
        papers:
          \(j(acids)):
            facts: {"year":2025,"session":"May","paper":"2","level":"HL","sorted":"2026-11-22","by":"decider"}
            questions:
              "1": {"topics":["R3.1"],"type":"short","difficulty":3.0,"marks":1,"command":"calculate","sure":0.93,"by":"decider","from":\(one),"to":\(two)}
              "2": {"topics":["R3.1"],"type":"structured","difficulty":5.5,"marks":2,"command":"explain","by":"claude","from":\(two),"to":\(end)}
          \(j(energetics)):
            facts: {"level":"HL","sorted":"2026-11-22","by":"decider"}
            questions:
              "1": {"topics":["R1.1"],"type":"short","difficulty":3.5,"marks":2,"command":"define","sure":0.9,"by":"decider","from":\(one),"to":\(two)}
              "2": {"topics":["R1.2"],"type":"data","difficulty":7.0,"marks":4,"command":"draw","sure":0.86,"by":"decider","from":\(two),"to":\(end)}
            mine:
              "2": {"type":"structured"}

        """.write(to: root.appendingPathComponent(chem + "/study/questions.yaml"), atomically: true, encoding: .utf8)
        try """
        marks:
          \(j(energetics + "#2")): {"mark":"review","at":"2026-11-30"}
        pins:
          \(j(acids)): "2026-11-30"
        bookmarks:
          \(j(acids)): "2"

        """.write(to: root.appendingPathComponent(chem + "/study/question-marks.yaml"), atomically: true, encoding: .utf8)
        backend = SharedBackend()
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: root) }

    private func call(_ cmd: String, _ args: [(String, JSONValue)]) throws -> JSONValue { try backend.call(cmd, [("id", .string("chemistry-hl"))] + args, folder: root) }

    func testTheBankIsTheLaptops() throws {
        let home = try call("bankHome", [])
        let papers = home["papers"]?.array ?? []
        let a = try XCTUnwrap(papers.first { $0["path"]?.string == acids })
        XCTAssertEqual(a["questions"]?.number, 2)
        XCTAssertEqual(a["bookmark"]?.string, "2")
        XCTAssertNotEqual(a["pinned"], .null)
        XCTAssertTrue(home["units"]?.array?.contains { $0["code"]?.string == "R3.1" } ?? false, "the subject's units come with it")
        XCTAssertEqual(home["types"]?.array?.compactMap(\.string), ["mcq", "short", "structured", "data"])

        // the filters are the laptop's (a hand change under `mine` wins over the sort)
        let review = try call("bankQuestions", [("filter", .object([("mark", .string("review"))]))])["questions"]?.array ?? []
        XCTAssertEqual(review.count, 1)
        XCTAssertEqual(review.first?["paper"]?.string, energetics)
        XCTAssertEqual(review.first?["type"]?.string, "structured")
        // pinned papers first
        let all = try call("bankQuestions", [])["questions"]?.array ?? []
        XCTAssertEqual(all.first?["paper"]?.string, acids)
        // each with where it is in its PDF, for showing it in full in the list
        XCTAssertEqual(all.first?["from"]?["y"]?.number, 0.1057)
        XCTAssertEqual(all.first?["to"]?["y"]?.number, 0.1366)
    }

    func testMarksAndFixesAreWrittenAsTheLaptopWritesThem() throws {
        try call("bankMark", [("paper", .string(acids)), ("q", .string("1")), ("mark", .string("done"))])
        let marks = try String(contentsOf: root.appendingPathComponent(chem + "/study/question-marks.yaml"), encoding: .utf8)
        XCTAssertTrue(marks.contains(#""mark":"done""#), marks)
        XCTAssertTrue(marks.contains(#""mark":"review""#), "the other marks stay")
        let done = try call("bankQuestions", [("filter", .object([("mark", .string("done"))]))])["questions"]?.array ?? []
        XCTAssertEqual(done.map { $0["q"]?.string }, ["1"])

        let fixed = try call("bankFix", [("paper", .string(acids)), ("q", .string("2")), ("set", .object([("topics", .array([.string("R3.2")]))]))])
        XCTAssertEqual(fixed["topics"]?.array?.compactMap(\.string), ["R3.2"])
        XCTAssertThrowsError(try call("bankMark", [("paper", .string(acids)), ("q", .string("1")), ("mark", .string("great"))]))
    }

    func testAQuestionsPageFindsItsMarkschemeWithPDFKit() throws {
        let q = try call("bankQuestion", [("paper", .string(acids)), ("q", .string("1"))])
        XCTAssertEqual(q["order"]?.array?.compactMap(\.string), ["1", "2"])
        XCTAssertEqual(q["sort"]?["command"]?.string, "calculate")
        // the markscheme beside the paper (… MS.pdf), at question 1, read by PDFKit for the backend
        XCTAssertEqual(q["markscheme"]?["path"]?.string, acids.replacingOccurrences(of: ".pdf", with: " MS.pdf"))
        XCTAssertEqual(q["markscheme"]?["q"]?.string, "1")
        // and where its answer ends (the next one's start), for a picture of just this answer
        XCTAssertNotNil(q["markscheme"]?["to"]?["y"]?.number)
    }

    func testPDFKitReadsAPaperForTheBackend() throws {
        let r = KitReader()
        let info = try JSONValue.parse(r.info(path: root.appendingPathComponent(acids).path))
        let size = try XCTUnwrap(info["sizes"]?.array?.first?.array?.compactMap(\.number))
        XCTAssertEqual(size.count, 2)
        XCTAssertGreaterThan(size[1], size[0], "a portrait page")
        let pages = try JSONValue.parse(r.pieces(path: root.appendingPathComponent(acids).path)).array ?? []
        let first = pages.first?.array ?? []
        XCTAssertTrue(first.contains { $0["text"]?.string?.hasPrefix("1.") ?? false }, "\(first)")
        XCTAssertTrue(first.allSatisfy { ($0["y"]?.number ?? -1) >= 0 && ($0["y"]?.number ?? 2) <= 1 })
        XCTAssertFalse(r.pagePng(path: root.appendingPathComponent(acids).path, page: 0, width: 200).isEmpty)
        XCTAssertTrue(r.info(path: "/no/such.pdf").contains("error"))
    }

    func testAFileSyncWroteIsSeenOnceItIsTold() throws {
        XCTAssertEqual(try call("bankHome", [])["papers"]?.array?.first { $0["path"]?.string == acids }?["done"]?.number, 0)
        try """
        marks:
          \(JSONValue.string(acids + "#1").text): {"mark":"done","at":"2026-11-30"}

        """.write(to: root.appendingPathComponent(chem + "/study/question-marks.yaml"), atomically: true, encoding: .utf8)
        backend.changed([chem + "/study/question-marks.yaml"])
        XCTAssertEqual(try call("bankHome", [])["papers"]?.array?.first { $0["path"]?.string == acids }?["done"]?.number, 1)
        // not a Nexus folder: the backend's words
        XCTAssertThrowsError(try SharedBackend().call("bankHome", [], folder: root.appendingPathComponent("files")))
    }

    /// The school page asks what its core can record without writing anything, and saves the portal through appsSet as the
    /// laptop's Applications do (Dec 7).
    func testTheSchoolPageAsksItsCoreAndSavesThePortal() throws {
        let ws = root.appendingPathComponent("applications/northwestern/workstream.yaml")
        let before = try String(contentsOf: ws, encoding: .utf8)
        XCTAssertTrue(backend.knows("appsSet", folder: root))
        XCTAssertFalse(backend.knows("noSuchCommand", folder: root))
        _ = backend.knows("appDecisionSet", folder: root)
        _ = backend.knows("appsOffer", folder: root)
        _ = backend.knows("brainCapture", folder: root)
        XCTAssertEqual(try String(contentsOf: ws, encoding: .utf8), before, "asking writes nothing")
        let item: JSONValue = .object([("id", .string("northwestern")), ("values", .object([("portal", .string("https://apply.northwestern.edu"))]))])
        _ = try backend.call("appsSet", [("items", .array([item]))], folder: root)
        let after = try YamlValue.document(String(contentsOf: ws, encoding: .utf8))
        XCTAssertEqual(AppsResults.portal(after), "https://apply.northwestern.edu")
        XCTAssertEqual(after["applying"]?.bool, true, "the rest of the file is as it was")
    }

    /// Drop's Make a task: capture, then the file's link on it with taskEdit, as the laptop's Drop (Dec 7).
    func testDropsMakeATaskLinksTheFile() throws {
        let made = try backend.call("capture", [("text", .string("Read the redox scan"))], folder: root)
        let id = try XCTUnwrap(made["id"]?.string)
        let list = try XCTUnwrap(made["path"]?.string)
        let link = DropFolder.fileLink("files/Redox scan.pdf")
        XCTAssertEqual(link, "nexus://file/files%2FRedox%20scan.pdf", "as encodeURIComponent spells it")
        let src: JSONValue = .object([("url", .string(link)), ("label", .string("Redox scan.pdf"))])
        _ = try backend.call("taskEdit", [("id", .string(id)), ("set", .object([("source", src)]))], folder: root)
        let text = try String(contentsOf: root.appendingPathComponent(list), encoding: .utf8)
        XCTAssertTrue(text.contains(link), "the task links the file: \(text)")
    }
}
