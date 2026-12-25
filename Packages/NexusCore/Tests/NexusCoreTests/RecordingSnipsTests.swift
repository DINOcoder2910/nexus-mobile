import XCTest
@testable import NexusCore

/// The snips in a recording's folder, answering as nexus core recordings.rs `snips_join_the_pictures_by_the_time_in_their_names`
/// and calls.rs `pictures_for_claude`.
final class RecordingSnipsTests: XCTestCase {
    private typealias Pic = Recordings.Picture

    func testSnipsJoinThePicturesByTheTimeInTheirNames() {
        let named = [Pic(file: "pictures/0310.jpg", at: 310.4), Pic(file: "snips/0009.jpg", at: 9)]
        let v = Recordings.withSnips(named, ["snips/0754.jpg", "snips/0020-2.jpg"])
        XCTAssertEqual(v, [Pic(file: "snips/0020-2.jpg", at: 20), Pic(file: "pictures/0310.jpg", at: 310.4), Pic(file: "snips/0754.jpg", at: 754)],
                       "one whose file is gone is left out")
        XCTAssertEqual(Recordings.withSnips(v, ["snips/0754.jpg", "snips/0020-2.jpg"]), v, "written into recording.json, they aren't doubled")
        let unsorted = [Pic(file: "pictures/0310.jpg", at: 310), Pic(file: "pictures/0012.jpg", at: 12)]
        XCTAssertEqual(Recordings.withSnips(unsorted, []), unsorted, "no snips: as written")
        XCTAssertTrue(Recordings.isSnip("part 2/snips/0020.jpg") && !Recordings.isSnip("pictures/0020.jpg") && !Recordings.isSnip("snips"))
        XCTAssertEqual(Recordings.withSnips([Pic(file: "part 2/snips/0020.jpg", at: 20)], ["snips/0003.jpg"]).map(\.at), [3, 20], "a joined recording's part keeps its own")
        XCTAssertEqual(Recordings.snipAt("0754.jpg"), 754)
        XCTAssertNil(Recordings.snipAt(".0754.jpg.part"))
        XCTAssertNil(Recordings.snipAt("x.jpg"))
        XCTAssertNil(Recordings.snipAt("-2.jpg"))
    }

    func testReadsTheFolderEachTimeAndLeavesItAlone() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("recordings/2026-12-24 0910 Class")
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("snips"), withIntermediateDirectories: true)
        var m = Recordings.Meta(id: "abc", kind: .lesson, started: Date(timeIntervalSince1970: 1_800_000_000), device: "iPad")
        XCTAssertEqual(m.withSnips(in: folder).pictures, [])
        m.pictures = [.init(file: "pictures/0030.jpg", at: 30)]
        try Data((m.json.pretty + "\n").utf8).write(to: folder.appendingPathComponent(Recordings.metaFile))
        // the laptop's, come through sync after the recorder's last write
        for n in ["0020.jpg", "0020-2.jpg", ".0031.jpg.part"] { try Data([1]).write(to: folder.appendingPathComponent("snips/" + n)) }
        XCTAssertEqual(m.withSnips(in: folder).pictures.map(\.file), ["snips/0020-2.jpg", "snips/0020.jpg", "pictures/0030.jpg"])
        XCTAssertEqual(Recordings.list(root).first?.meta.pictures.count, 3)
    }

    func testClaudeSeesTheSnipsFirst() {
        let own = (0..<20).map { Pic(file: String(format: "pictures/%04d.jpg", $0 * 100), at: Double($0 * 100)) }
        let snips = [Pic(file: "snips/0760.jpg", at: 760), Pic(file: "snips/1820.jpg", at: 1820)]
        let got = Recordings.picturesForClaude(Recordings.withSnips(own, snips.map(\.file)))
        XCTAssertEqual(got.count, 8)
        XCTAssertEqual(got.filter { Recordings.isSnip($0.file) }.map(\.at), [760, 1820])
        XCTAssertEqual(got.map(\.at), got.map(\.at).sorted(), "in time order")
        let many = (0..<12).map { Pic(file: String(format: "snips/%04d.jpg", $0), at: Double($0)) }
        XCTAssertTrue(Recordings.picturesForClaude(own + many).allSatisfy { Recordings.isSnip($0.file) })
        XCTAssertTrue(Recordings.snipped(got)?.contains("12:40, 30:20") == true, Recordings.snipped(got) ?? "nil")
        XCTAssertNil(Recordings.snipped(own))
    }

    func testASnipStandsInTheTranscriptAtItsMoment() {
        let pics = [Pic(file: "snips/0002.jpg", at: 2), Pic(file: "pictures/0020.jpg", at: 20), Pic(file: "snips/0020.jpg", at: 20), Pic(file: "snips/0090.jpg", at: 90)]
        let starts = [5.0, 15, 40]
        XCTAssertEqual((0...3).map { Recordings.snips(pics, before: $0, starts: starts).map(\.at) }, [[2], [], [20], [90]])
        XCTAssertEqual(Recordings.snips(pics, before: 0, starts: []).count, 3, "no words: all of them")
    }
}
