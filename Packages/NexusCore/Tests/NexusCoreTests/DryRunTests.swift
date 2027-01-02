import XCTest
@testable import NexusCore

/// Dry run: what the page says (Fixtures/dryrun-page.jsonl, as Resources/Tools/dryrun.html said it with the engine's own made-up bench), what the
/// backend answers, and the words.
final class DryRunTests: XCTestCase {
    private func lines() throws -> [String] {
        let u = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil)).appendingPathComponent("dryrun-page.jsonl")
        return try String(contentsOf: u, encoding: .utf8).split(separator: "\n").map(String.init)
    }
    private func results() throws -> [DryRun.Result] {
        try lines().compactMap(DryRun.said).compactMap { if case .result(let r) = $0 { return r }; return nil }
    }

    func testEveryLineIsUnderstood() throws {
        let all = try lines()
        XCTAssertEqual(all.compactMap(DryRun.said).count, all.count)
        XCTAssertNil(DryRun.said("{\"say\":\"later\"}"))
        XCTAssertNil(DryRun.said("not json"))
    }

    func testTheFindingAndItsFix() throws {
        let (r, fixed) = (try results()[0], try results()[1])
        XCTAssertEqual(r.verdict, "bad")
        let f = try XCTUnwrap(r.first)
        XCTAssertEqual(f.key, "restart")
        XCTAssertEqual(r.title, f.title)
        XCTAssertTrue(f.words.hasSuffix(" Give the motor its own supply."))
        XCTAssertNotNil(f.line)
        XCTAssertTrue(f.assumed.contains { $0.label == "ESP32: Restarts below" && $0.value.number == 2.43 && $0.unit == "V" })
        XCTAssertFalse(r.chips.isEmpty)
        let t = try XCTUnwrap(r.track)
        XCTAssertEqual(t.limit, 2.43)
        XCTAssertFalse(t.dips.isEmpty)
        XCTAssertTrue(t.dips.allSatisfy { $0.v < 2.43 })
        XCTAssertLessThan(t.range.low, 2.43)

        XCTAssertNil(r.tried(was: nil))
        let did = try XCTUnwrap(fixed.tried(was: r))
        XCTAssertTrue(did.helped)
        XCTAssertEqual(did.title, "That mends it")
        XCTAssertEqual(did.words, "Give the motor its own supply. “\(f.title)” no longer happens, and everything does what it should.")
        XCTAssertEqual(DryRun.kept(fixed).count, f.fix?.ops.array?.count)
        XCTAssertTrue(DryRun.kept(r).isEmpty, "nothing tried, nothing kept")
        XCTAssertEqual(r.note(hash: "ab")["findings"]?.array?.first?["key"]?.string, "restart")
    }

    func testAPartAWireAndABreak() throws {
        var part: DryRun.Part?, wire: DryRun.Wire?, broken: DryRun.Broken?
        for case let m? in try lines().map(DryRun.said) {
            switch m {
            case .picked(.part(let p)?): part = p
            case .picked(.wire(let w)?): wire = w
            case .broken(let b, _, let of): broken = b; XCTAssertEqual(of, 14)
            default: break
            }
        }
        XCTAssertEqual(part?.name, "Battery")
        XCTAssertTrue(part?.settings.contains { $0.key == "ohm" && $0.held != nil } ?? false)
        XCTAssertFalse(part?.pins.isEmpty ?? true)
        XCTAssertEqual(wire?.ends.map(\.name), ["Battery", "ESP32"])
        XCTAssertEqual(broken?.does, .fails)
        XCTAssertEqual(broken?.then, "The ESP32 has no power")
        XCTAssertEqual(broken?.trial.json["ops"]?.array?.first?["op"]?.string, "dropWire")
    }

    func testAnExamplesSketchIsNamed() throws {
        for case let .example(_, _, ops)? in try lines().map(DryRun.said) {
            let out = DryRun.example(ops, path: "projects/bed/code/motor/motor.ino")
            XCTAssertEqual(out.count, ops.array?.count)
            XCTAssertEqual(out.first?["about"]?["code"]?.string, "projects/bed/code/motor/motor.ino")
            XCTAssertEqual(out.first?["about"]?["length"]?.number, 15)
        }
    }

    private let answer = """
    {"id":"bed","name":"Bed alarm","folder":"projects/bed","exists":true,"bench":{"about":{"code":"~code/bed/alarm/alarm.ino","start":"2027-01-10T06:29:55"},"parts":[{"id":"uno","kind":"uno","name":"Uno","x":0,"y":0,"part":"board","later":1}],"wires":[],"events":[],"expect":[]},
    "runs":[{"at":"2027-01-02T10:14:09","verdict":"bad","title":"The lamp never lights"}],"code":{"path":"~code/bed/alarm/alarm.ino","exists":false,"files":[],"problem":"Not here"},"sketches":["~code/bed/alarm/alarm.ino"]}
    """

    func testASketchInARepoTakesTheCopyBesideTheBench() throws {
        let b = try XCTUnwrap(DryRun.bench(try JSONValue.parse(answer)))
        XCTAssertTrue(b.elsewhere)
        XCTAssertEqual(b.sketch, "alarm.ino")
        XCTAssertEqual(b.parts.first?.row, "board")
        XCTAssertEqual(DryRun.last(b.runs.first), "The lamp never lights")
        XCTAssertEqual(DryRun.load(b, dark: true)["bench"]?["parts"]?.array?.first?["later"]?.number, 1, "what the app doesn't know stays")

        let root = FileManager.default.temporaryDirectory.appendingPathComponent("dry-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        XCTAssertEqual(DryRun.withCopy(b, root: root), b, "no copy, nothing to run")
        let dir = root.appendingPathComponent("projects/bed/build/bench-code")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try "int a;".write(to: dir.appendingPathComponent("a.h"), atomically: true, encoding: .utf8)
        try "notes".write(to: dir.appendingPathComponent("notes.md"), atomically: true, encoding: .utf8)
        XCTAssertEqual(DryRun.withCopy(b, root: root), b, "another sketch's copy is not this one's")
        try "void setup() {}".write(to: dir.appendingPathComponent("alarm.ino"), atomically: true, encoding: .utf8)
        let c = DryRun.withCopy(b, root: root)
        XCTAssertEqual(c.files.map(\.name), ["alarm.ino", "a.h"])
        XCTAssertTrue(c.copied)
        XCTAssertNil(c.problem)
    }

    func testWords() {
        XCTAssertEqual(DryRun.time(5, start: "2027-01-10T06:29:55"), "6:30:00")
        XCTAssertEqual(DryRun.time(2.64, places: 1), "2.6 s")
        XCTAssertEqual(DryRun.time(75), "1:15")
        XCTAssertEqual(DryRun.time(3725), "1:02:05")
        XCTAssertEqual(DryRun.figure(2.43), "2.43")
        XCTAssertEqual(DryRun.figure(12), "12")
        XCTAssertEqual(DryRun.number("1,5", min: 0, max: 10), 1.5)
        XCTAssertEqual(DryRun.number("99", min: 0, max: 10), 10)
        XCTAssertNil(DryRun.number("a", min: nil, max: nil))
        XCTAssertEqual(DryRun.build(DryRun.place("bed")), "bed")
        XCTAssertNil(DryRun.build("bed"))
    }
}
