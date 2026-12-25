import XCTest
@testable import NexusCore

/// Token use (nexus docs/data-format.md "Token use"): the layer files in Fixtures/tokens are what nexus renderer/src/sync/tokens.js's
/// rollup writes (the laptop's screen-case fixture); the iPad reads them, and adds its own API calls in the laptop's row shape.
final class TokenUseTests: XCTestCase {
    private func fixture(_ name: String) throws -> String {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil)).appendingPathComponent("tokens").appendingPathComponent(name)
        return try String(contentsOf: url, encoding: .utf8)
    }

    func testOverviewReadsTotalsSourcesAndEveryView() throws {
        let o = try XCTUnwrap(TokenUse.overview(try fixture("index.json")))
        XCTAssertEqual(o.asOf, "2026-12-11")
        XCTAssertEqual(o.totals.map { $0.label }, ["Today", "7 days", "This month", "30 days"])
        XCTAssertGreaterThan(o.totals[3].figure.usd, 4)
        XCTAssertEqual(o.days.count, 30)
        XCTAssertEqual(o.sources.count, 5)
        XCTAssertEqual(o.sources.first { $0.src == "claude-ai" }?.can, "only the plan %")
        XCTAssertEqual(Set(o.views["areas"]!.map(\.key)), ["Cloud threads", "Building Nexus", "Shipping", "Nexus's own Claude"])
        XCTAssertEqual(o.views["jobs"]!.first { $0.key == "building-nexus/fix-safari-export" }?.ask, "Fix Safari export")
        XCTAssertTrue(o.views["kinds"]!.contains { $0.label == "Searching code" })
        XCTAssertEqual(o.views["devices"]!.first { $0.key == "lostconnection" }?.label, "G14")
        XCTAssertEqual(o.planWeek, 64)
        // the models add up to the total (each run split by its own models)
        XCTAssertEqual(o.views["models"]!.reduce(0) { $0 + $1.usd }, o.totals[3].figure.usd, accuracy: 0.02)
        XCTAssertNil(TokenUse.overview("{}"))
    }

    func testAJobItsRunsAndEachKindOfRun() throws {
        let j = try XCTUnwrap(TokenUse.job(try fixture("jobs-2026-12.json"), key: "building-nexus/fix-safari-export"))
        XCTAssertEqual(j.asks, ["Fix Safari export"])
        XCTAssertEqual(j.branches, ["claude/project-thread-abc123"])
        XCTAssertEqual(j.runs.count, 2)
        XCTAssertEqual(j.kinds.first?.label, "Coding")
        let cc = try XCTUnwrap(TokenUse.run(try fixture("runs/duo-cc-2026-12.json"), id: "cc:duo:s1"))
        XCTAssertEqual(cc.turns, 212)
        XCTAssertEqual(cc.tools.first?.name, "Read")
        XCTAssertTrue(cc.where_.hasSuffix("s1.jsonl"))
        let cloud = try XCTUnwrap(TokenUse.run(try fixture("runs/cloud-2026-12.json"), id: "cloud:session_r"))
        XCTAssertEqual(cloud.title, "Research the Admin API")
        XCTAssertEqual(cloud.usd, 2.5, accuracy: 0.001)
        let nx = try XCTUnwrap(TokenUse.run(try fixture("runs/ipad-nexus-2026-12.json"), id: "nexus:ipad:2026-12-11:day-brief"))
        XCTAssertEqual(nx.title, "Day brief")
        XCTAssertEqual(nx.turns, 1)
        XCTAssertEqual(nx.tokens, 40900)
        let audit = try XCTUnwrap(TokenUse.audit(try fixture("audit.json")))
        XCTAssertEqual(audit.findings.first?.title, "Where most of it went")
    }

    func testAddCallWritesTheLaptopsRowShape() throws {
        let u = ClaudeUsage(inputTokens: 1000, outputTokens: 200, cacheCreationInputTokens: 0, cacheReadInputTokens: 5000)
        let t1 = try XCTUnwrap(TokenUse.addCall(nil, device: "iPad", day: "2026-12-11", job: "Day brief", model: "claude-haiku-5-5-20261101", usage: u, usd: 0))
        let t2 = try XCTUnwrap(TokenUse.addCall(t1, device: "iPad", day: "2026-12-11", job: "Day brief", model: "claude-haiku-5-5", usage: u, usd: 0.5))
        let v = try JSONValue.parse(t2)
        XCTAssertEqual(v["src"]?.string, "nexus")
        XCTAssertEqual(v["device"]?.string, "ipad")
        let row = try XCTUnwrap(v["rows"]?["2026-12-11|Day brief|claude-haiku-5-5"])
        XCTAssertEqual(row["calls"]?.number, 2)
        XCTAssertEqual(row["cr"]?.number, 10000)
        XCTAssertEqual(row["usd"]?.number ?? 0, 0.5 + ClaudePrices.cost(model: "claude-haiku-5-5", usage: u), accuracy: 0.0002)
        XCTAssertNil(TokenUse.addCall(t2, device: "iPad", day: "2026-12-11", job: "x", model: "m", usage: ClaudeUsage(), usd: 0))
        // and the run reads back as the laptop would show it
        XCTAssertEqual(TokenUse.run(t2, id: "nexus:ipad:2026-12-11:day-brief")?.turns, 2)
        XCTAssertEqual(TokenUse.runsFile(device: "iPad", month: "2026-12"), "usage/tokens/runs/ipad-nexus-2026-12.json")
    }

    func testJobNamesComeFromTheFileThatAsked() {
        XCTAssertEqual(TokenUse.jobName(fileID: "Nexus/DayBriefCard.swift"), "Day brief")
        XCTAssertEqual(TokenUse.jobName(fileID: "Nexus/SomeNewSheet.swift"), "Some new sheet")
        XCTAssertEqual(TokenUse.slug("Nexus's own Claude"), "nexus-s-own-claude")
        XCTAssertEqual(TokenUse.usd(0.004), "<$0.01")
        XCTAssertEqual(TokenUse.tokens(5_810_000), "5.8M")
    }

    /// live.json as the laptop's tokenlive.js writes it (Fixtures/tokens/live.json was made by it)
    func testTheLiveView() throws {
        let l = try XCTUnwrap(TokenUse.live(try fixture("live.json")))
        XCTAssertEqual(l.pct, 30)
        XCTAssertEqual(l.from, "G14")
        XCTAssertEqual(l.lastHour, 2)
        XCTAssertEqual(l.last6h, 1.33)
        XCTAssertNotNil(l.runOut)
        XCTAssertEqual(l.weekStart, TokenUse.date("2026-12-20T16:00:00.000Z"))
        XCTAssertEqual(l.hours.count, 24)
        XCTAssertEqual(l.fiveHour, 41)
        XCTAssertEqual(l.models, ["Fable 1.8%"])
        XCTAssertEqual(l.whereWent, "Claude Code 91%, Cowork 6%")
        XCTAssertEqual(l.countedToday?.usd, 3.2)
        XCTAssertNil(l.problem)
        XCTAssertEqual(TokenUse.rate(1.33), "1.3%/h")
        XCTAssertEqual(TokenUse.live(#"{"v":1,"plan":null,"problem":{"from":"G14","reason":"not signed in"}}"#)?.problem, "The G14 couldn't read the meter: not signed in")
        XCTAssertNil(TokenUse.live("{}"))
    }
}
