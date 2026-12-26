import XCTest
@testable import NexusCore

/// Go anywhere's small tools (SmallTools) on the shared cases, nexus dev/shared/launch-tools.json (Fixtures/shared): the laptop's
/// dev/unit-launchtools.mjs runs the same file on its tools.ts, so both apps give the same answers.
final class SmallToolsTests: XCTestCase {
    var c: [String: Any] = [:]
    var zone = TimeZone.current

    override func setUpWithError() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
            .appendingPathComponent("shared").appendingPathComponent("launch-tools.json")
        c = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        zone = try XCTUnwrap(TimeZone(identifier: c["zone"] as? String ?? ""))
    }

    private func cases(_ k: String) -> [[String: Any]] {
        let out = c[k] as? [[String: Any]] ?? []
        XCTAssertFalse(out.isEmpty, "no cases for \(k)")
        return out
    }
    private func int(_ x: Any?) -> Int? { (x as? NSNumber)?.intValue }
    /// by their UTF-16: Swift's == calls two ways of writing "é" one
    private func same(_ a: String?, _ b: Any?, _ m: String) { XCTAssertEqual(a.map { Array($0.utf16) }, (b as? String).map { Array($0.utf16) }, "\(m): \(a ?? "nil")") }

    func testTheWordInFront() {
        for x in cases("toolOf") {
            let q = x["q"] as? String ?? "", got = SmallTools.toolOf(q), want = x["is"] as? [String: Any]
            XCTAssertEqual(got?.tool.rawValue, want?["tool"] as? String, q)
            same(got?.rest, want?["rest"], q)
        }
        let clip = c["usesClip"] as? [String: Bool] ?? [:]
        XCTAssertEqual(clip.count, SmallTools.Tool.allCases.count)
        for t in SmallTools.Tool.allCases {
            XCTAssertEqual(t.usesClip, clip[t.rawValue], t.rawValue)
            XCTAssertEqual(SmallTools.toolOf(t.starts)?.tool, t, "what choosing \(t.name) types is its word")
            XCTAssertEqual(SmallTools.toolOf(t.starts)?.rest, "")
        }
    }

    func testTextOnText() {
        for x in cases("titleCase") { same(SmallTools.titleCase(x["text"] as! String), x["is"], "title") }
        for x in cases("sentenceCase") { same(SmallTools.sentenceCase(x["text"] as! String), x["is"], "sentence") }
        for x in cases("unbase64") { same(SmallTools.unbase64(x["text"] as! String), x["is"], "unbase64 \(x["text"]!)") }
        for x in cases("choices") { XCTAssertEqual(SmallTools.choices(x["text"] as! String), x["is"] as? [String]) }
        for x in cases("cleanLines") {
            let got = SmallTools.cleanLines(x["text"] as! String), want = x["is"] as! [String: Any]
            same(got.text, want["text"], "clean lines")
            XCTAssertEqual([got.from, got.to], [int(want["from"]), int(want["to"])])
        }
        for x in cases("countWords") {
            let got = SmallTools.countWords(x["text"] as! String), want = x["is"] as! [String: Any]
            XCTAssertEqual([got.words, got.chars, got.bare, got.lines, got.minutes], ["words", "chars", "bare", "lines", "minutes"].map { int(want[$0]) }, x["text"] as! String)
        }
    }

    func testUnixTime() {
        for x in cases("unixOf") {
            let t = x["text"] as! String, got = SmallTools.unixOf(t, zone: zone), want = x["is"] as? [String: Any]
            XCTAssertEqual(got?.ms, int(want?["ms"]), t)
            XCTAssertEqual(got?.from.rawValue, want?["from"] as? String, t)
        }
    }

    private func check(_ got: SmallTools.Out, _ want: [String: Any], _ m: String) {
        same(got.id, want["id"], m)
        same(got.title, want["title"], m)
        same(got.text, want["text"], m)
        XCTAssertEqual(got.bad, want["bad"] as? Bool ?? false, m)
        // (what is wrong with a text that isn't JSON is each app's own words)
        if got.id == "bad" { XCTAssertFalse(got.sub?.isEmpty ?? true, m) } else { same(got.sub, want["sub"], m) }
    }

    func testPicks() {
        for x in cases("draw") {
            let rnd = (x["rnd"] as! [NSNumber]).map(\.doubleValue)
            var k = 0
            let got = SmallTools.draw(SmallTools.Tool(rawValue: x["tool"] as! String)!, x["rest"] as! String, n: int(x["n"])!) { k += 1; return rnd[(k - 1) % rnd.count] }
            check(got, x["is"] as! [String: Any], "\(x["tool"]!) \(x["rest"]!)")
        }
    }

    func testAnswers() {
        for x in cases("textTool") {
            let m = "\(x["tool"]!) \((x["text"] as! String).prefix(60))"
            let got = SmallTools.textTool(SmallTools.Tool(rawValue: x["tool"] as! String)!, x["text"] as! String, now: int(x["now"])!, zone: zone)
            let want = x["is"] as! [[String: Any]]
            XCTAssertEqual(got.count, want.count, m)
            for (g, w) in zip(got, want) { check(g, w, m) }
        }
    }

    func testWhereJSONGoesWrong() {
        XCTAssertEqual(SmallTools.textTool(.json, "{\n  \"a\": oops}", now: 0).first?.sub, "Unexpected “o” at line 2, column 8")
        XCTAssertEqual(SmallTools.textTool(.json, "[1,", now: 0).first?.sub, "It ends too soon")
        XCTAssertTrue(SmallTools.textTool(.json, String(repeating: "[", count: 100_000), now: 0).first?.bad ?? false, "a very deep one is refused, not a crash")
    }

    func testTheSpeedTestsNumbers() {
        // the laptop's speedtest.rs says the same of these
        XCTAssertEqual(SmallTools.mbps(12_500_000, 1), 100)
        XCTAssertEqual(SmallTools.mbps(1_000_000, 3), 2.7)
        XCTAssertEqual(SmallTools.mbps(5, 0), 0)
        XCTAssertEqual(SmallTools.ping([30, 9, 8.04, 9.2, 100, 7]), 9.1)
        XCTAssertEqual(SmallTools.speedLine(down: 245, up: 18.4, ping: nil), "245 Mbps down · 18.4 Mbps up · – ms ping")
    }
}
