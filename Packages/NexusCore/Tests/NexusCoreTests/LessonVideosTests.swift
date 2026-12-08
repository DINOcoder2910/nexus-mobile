import XCTest
@testable import NexusCore

/// Learn's explainer videos (round 6, D2): a lesson's front matter as the laptop writes it (nexus desktop/backend/learn/…) and
/// its clip in study/learn/clips/, found per unit for Watch.
final class LessonVideosTests: XCTestCase {
    let seed = """
    ---
    id: chem-R1.1-enthalpy-calorimetry
    unit: R1.1
    title: Enthalpy changes and calorimetry
    order: 1
    minutes: 18
    hl: false
    papers: [1, 2]
    seed: 3f2a9c0d11ab
    ---

    Every reaction moves energy between the chemicals and their surroundings.
    """

    func testReadsTheFrontMatter() {
        let f = LessonVideos.front(seed)
        XCTAssertEqual(f["id"], "chem-R1.1-enthalpy-calorimetry")
        XCTAssertEqual(f["unit"], "R1.1")
        XCTAssertEqual(f["papers"], "[1, 2]")
        XCTAssertNil(f["Every reaction moves energy between the chemicals and their surroundings."], "the body is not front matter")
        let l = LessonVideos.lesson(seed, classFolder: "classes/chemistry-hl", folderUnit: "R1.1")
        XCTAssertEqual(l?.title, "Enthalpy changes and calorimetry")
        XCTAssertEqual(l?.order, 1)
        XCTAssertEqual(l?.clip, "classes/chemistry-hl/study/learn/clips/chem-R1.1-enthalpy-calorimetry.mp4", "<id>.mp4 when it names no video")
    }

    func testNamedVideoQuotesAndAUnitFromItsFolder() {
        let text = "---\r\nid: 'econ-3.10-trade'\ntitle: \"Trade: why countries gain\"\nvideo: trade-explainer.mp4\norder: 2\n---\nbody\n"
        let l = LessonVideos.lesson(text, classFolder: "classes/economics", folderUnit: "3.10")
        XCTAssertEqual(l?.id, "econ-3.10-trade")
        XCTAssertEqual(l?.unit, "3.10", "the unit folder, as written (not the number 3.1)")
        XCTAssertEqual(l?.title, "Trade: why countries gain")
        XCTAssertEqual(l?.clip, "classes/economics/study/learn/clips/trade-explainer.mp4")
        XCTAssertNil(LessonVideos.lesson("no front matter\n", classFolder: "c", folderUnit: "R1.1"))
        XCTAssertNil(LessonVideos.lesson("---\ntitle: No id\n---\n", classFolder: "c", folderUnit: "R1.1"))
    }

    func testScanKeepsOnlyLessonsWithAClipHere() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("lessonvideos-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let learn = root.appendingPathComponent("classes/chemistry-hl/study/learn")
        func put(_ rel: String, _ text: String) throws {
            let url = learn.appendingPathComponent(rel)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: url, atomically: true, encoding: .utf8)
        }
        XCTAssertEqual(LessonVideos.scan(root: root, classFolder: "classes/chemistry-hl"), [], "no learn folder at all")
        try put("R3.2/02-cells.md", "---\nid: chem-R3.2-cells\nunit: R3.2\ntitle: Cells\norder: 2\n---\n")
        try put("R3.2/01-redox.md", "---\nid: chem-R3.2-redox\nunit: R3.2\ntitle: Redox\norder: 1\n---\n")
        try put("R3.2/03-potentials.md", "---\nid: chem-R3.2-potentials\nunit: R3.2\ntitle: Potentials\norder: 3\n---\n")
        try put("R1.1/01-enthalpy.md", "---\nid: chem-R1.1-enthalpy\nunit: R1.1\ntitle: Enthalpy\norder: 1\n---\n")
        XCTAssertEqual(LessonVideos.scan(root: root, classFolder: "classes/chemistry-hl"), [], "no clips yet")
        try put("clips/chem-R3.2-cells.mp4", "x")
        try put("clips/chem-R3.2-redox.mp4", "x")
        try put("clips/chem-R1.1-enthalpy.mp4", "x")
        let all = LessonVideos.scan(root: root, classFolder: "classes/chemistry-hl")
        XCTAssertEqual(all.map { $0.id }, ["chem-R1.1-enthalpy", "chem-R3.2-redox", "chem-R3.2-cells"], "by unit, then order; Potentials has no clip")
        XCTAssertEqual(LessonVideos.of(all, unit: "r3.2").map { $0.title }, ["Redox", "Cells"])
        XCTAssertEqual(LessonVideos.units(all), ["R1.1", "R3.2"])
        XCTAssertTrue(LessonVideos.of(all, unit: "S1.1").isEmpty)
    }
}
