import XCTest
@testable import NexusCore

/// Claude's answers with Nexus parts (ClaudeParts) on the shared cases, nexus dev/shared/parts/cases.json (Fixtures/shared/parts):
/// the laptop's dev/unit-claude-parts.mjs runs the same file on its partslang.ts.
final class ClaudePartsTests: XCTestCase {
    var c: [String: Any] = [:]

    override func setUpWithError() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
            .appendingPathComponent("shared").appendingPathComponent("parts").appendingPathComponent("cases.json")
        c = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    }

    /// a JSON value from the cases as a part's value: {"part", "args"} a part, numbers as numbers, true/false, null
    func val(_ x: Any) -> ClaudeParts.Val {
        if x is NSNull { return .null }
        if let s = x as? String { return .str(s) }
        if let n = x as? NSNumber { return CFGetTypeID(n) == CFBooleanGetTypeID() ? .bool(n.boolValue) : .num(n.doubleValue) }
        if let a = x as? [Any] { return .list(a.map(val)) }
        if let o = x as? [String: Any], let name = o["part"] as? String { return .part(.init(name: name, args: (o["args"] as? [Any] ?? []).map(val))) }
        return .null
    }

    func testSplit() {
        for x in c["split"] as? [[String: Any]] ?? [] {
            let text = x["text"] as? String ?? ""
            let want: [ClaudeParts.Segment] = (x["expect"] as? [[String: Any]] ?? []).map { s in
                s["kind"] as? String == "ui" ? .ui(src: s["src"] as? String ?? "", done: s["done"] as? Bool ?? false) : .text(s["text"] as? String ?? "")
            }
            XCTAssertEqual(ClaudeParts.split(text), want, text)
        }
    }

    func testBlocks() {
        for x in c["block"] as? [[String: Any]] ?? [] {
            let src = x["src"] as? String ?? ""
            let got = ClaudeParts.parse(src).map { ClaudeParts.Val.part($0) } ?? .null
            XCTAssertEqual(got, val(x["expect"] ?? NSNull()), src)
        }
    }

    func testWords() {
        for x in c["words"] as? [[String: Any]] ?? [] {
            XCTAssertEqual(ClaudeParts.plainWords(x["text"] as? String ?? ""), x["expect"] as? String, x["text"] as? String ?? "")
        }
    }

    /// a reply cut anywhere while it streams still reads (no crash), and the prompt names each part with its arguments
    func testStreamingAndPrompt() {
        let full = (c["words"] as? [[String: Any]])?.first?["text"] as? String ?? ""
        for i in 0...full.count {
            for s in ClaudeParts.split(String(full.prefix(i))) { if case .ui(let src, _) = s { _ = ClaudeParts.parse(src) } }
        }
        for (name, args) in ClaudeParts.library {
            XCTAssertTrue(ClaudeParts.prompt.contains("\(name)(\(args.joined(separator: ", ")))"), name)
        }
        XCTAssertTrue(ClaudeChat.system(rules: nil, device: "iPad", parts: true).contains("```ui"))
        XCTAssertFalse(ClaudeChat.system(rules: nil, device: "iPad", parts: false).contains("```ui"))
    }
}
