import XCTest
@testable import NexusCore

/// The practice oral's pure half, against the laptop's rules (renderer/src/spanishoral.js and spanishoralgrade.js).
final class SpanishOralRunTests: XCTestCase {
    func testTwoPicturesFromTheCoveredThemesLeastUsedFirst() {
        let pics = [
            OralRun.Pic(file: "a.jpg", theme: "experiencias", uses: 2, tagged: true),
            OralRun.Pic(file: "b.jpg", theme: "experiencias", uses: 0, tagged: true),
            OralRun.Pic(file: "c.jpg", theme: "identidades", uses: 1, tagged: true),
            OralRun.Pic(file: "d.jpg", theme: "planeta", uses: 0, tagged: true),
            OralRun.Pic(file: "e.jpg", uses: 0, tagged: false),
        ]
        let two = OralRun.pickTwo(pics, covered: [("experiencias", false), ("identidades", true)], rand: { 0 })
        XCTAssertEqual(two.map(\.file), ["b.jpg", "c.jpg"], "least used first, the second from another theme, uncovered and untagged left out")
        XCTAssertEqual(OralRun.pickTwo([], covered: [], rand: { 0 }), [])
        XCTAssertEqual(OralRun.otherTheme(covered: ["experiencias", "identidades"], not: "experiencias", rand: { 0 }), "identidades")
        XCTAssertNotEqual(OralRun.otherTheme(covered: [], not: "experiencias"), "experiencias")
    }

    func testTheExaminersQuestionAndItsFallbacks() {
        let qs = [OralRun.BankQ(id: "q1", text: "¿Qué haces en verano?", theme: "experiencias", part: "3"), OralRun.BankQ(id: "q2", text: "¿Te gusta?", part: "any", source: "claude")]
        let p = OralRun.questionPrompt(part: 2, picture: OralRun.Pic(file: "b.jpg", theme: "experiencias", topic: "Vacaciones", about: "a beach"), theme: "experiencias", otherTheme: "identidades",
                                       presentation: "En la foto hay una playa.", turns: [.init(q: "¿Por qué?", a: "")], questions: qs, source: "pick", taught: ["presente"], followUp: true)
        XCTAssertTrue(p.hasPrefix("(Nexus Spanish oral question)"))
        XCTAssertTrue(p.contains("The picture: Experiencias: Vacaciones (what is in it: a beach)."))
        XCTAssertTrue(p.contains("Student: (no answer)"))
        XCTAssertTrue(p.contains("q1: ¿Qué haces en verano?"), "the teacher's questions by id")
        XCTAssertTrue(p.contains("follow-up"))
        XCTAssertTrue(p.contains("\"required\":[\"question\",\"gloss\",\"aim\",\"from\"]"))

        let a = OralRun.jsonIn("Here: {\"question\": \"Qué haces en verano\", \"gloss\": \"What do you do in summer?\", \"aim\": \"simple\", \"from\": \"q1\"} ok")
        XCTAssertEqual(OralRun.readQuestion(a, questions: qs), OralRun.Q(q: "¿Qué haces en verano?", gloss: "What do you do in summer?", aim: "simple", from: "q1", by: "teacher"))
        XCTAssertEqual(OralRun.readQuestion(OralRun.jsonIn("{\"question\": \"Te gusta?\", \"from\": \"zz\"}"), questions: qs)?.q, "¿Te gusta?")
        XCTAssertEqual(OralRun.readQuestion(OralRun.jsonIn("{\"question\": \"Te gusta?\", \"from\": \"zz\"}"), questions: qs)?.by, "claude")
        XCTAssertNil(OralRun.readQuestion(OralRun.jsonIn("no json"), questions: qs))

        XCTAssertEqual(OralRun.teacherQuestion(qs, theme: "experiencias", part: 3, asked: [])?.from, "q1")
        XCTAssertNil(OralRun.teacherQuestion(qs, theme: "experiencias", part: 3, asked: ["q1"]))
        XCTAssertEqual(OralRun.fallbackQuestion(part: 2, theme: "", asked: ["¿Por qué elegiste esta foto?"]).q, "¿Qué crees que pasa justo antes de la foto?")
        XCTAssertEqual(OralRun.fallbackQuestion(part: 3, theme: "nada", asked: []).q, "¿Qué haces normalmente los fines de semana?")
        XCTAssertEqual(OralRun.sourceFor("style", teacherCount: 0), "claude")
        XCTAssertEqual(OralRun.sourceFor("style", teacherCount: 2), "style")
        XCTAssertEqual(OralRun.questionsFor(qs, theme: "identidades", part: 3).map(\.id), ["q2"])
    }

    func testTheOralFileReadsBackAsAPracticeOral() throws {
        let y = OralRun.oralYAML(id: "2026-12-03 1015", kind: "full", preset: "missk", mode: "exam", started: "2026-12-03T10:15:00", image: "b.jpg", theme: "experiencias",
                                 otherTheme: "identidades", offered: ["b.jpg", "c.jpg"], notes: "- playa\n- verano", source: "claude",
                                 segments: [.init(part: 1, file: "part1.m4a", ms: 72000, heard: "En la foto hay una playa."), .init(part: 2, file: "part2-1.m4a", ms: 9000, q: "¿Por qué?", by: "claude", heard: "Porque me gusta.")], device: "iPad")
        let o = try XCTUnwrap(SpanishOral.parseOral(y))
        XCTAssertEqual(o.id, "2026-12-03 1015")
        XCTAssertEqual(o.kind, "full")
        XCTAssertEqual(o.image, "b.jpg")
        XCTAssertEqual(o.segments.map(\.file), ["part1.m4a", "part2-1.m4a"])
        XCTAssertEqual(o.segments[1].q, "¿Por qué?")
        XCTAssertEqual(o.segments[0].heard, "En la foto hay una playa.")
        XCTAssertEqual(OralRun.file(part: 3, n: 2), "part3-2.m4a")
        XCTAssertEqual(OralRun.preset("ib").prep, 900)
        XCTAssertEqual(OralRun.preset("nope").id, "missk")
    }
}
