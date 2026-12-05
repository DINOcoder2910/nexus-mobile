import XCTest
@testable import NexusCore

/// A tutor session's file read and written as the laptop does (nexus desktop/backend/src/spanishsession.rs,
/// three_phases_and_the_file_both_ways), including a file the laptop wrote.
final class SpanishSessionTests: XCTestCase {
    func testPhasesAndTheFileBothWays() {
        var s = SpanishSession.Session(stem: SpanishSession.stem(started: "2026-12-05T18:30:12.000", title: "Escribe un correo electrónico a tu amiga sobre"),
                                       prompt: "p1", started: "2026-12-05T18:30:12.000")
        XCTAssertEqual(s.stem, "2026-12-05 1830 Escribe un correo electrónico a tu")
        XCTAssertEqual(s.phase, 1)
        s.text = "Hola Ana:\n\nAyer fui a la playa."
        s.done = "t1"
        XCTAssertEqual(s.phase, 2)
        s.notes = [.init(at: "t2", text: "Ayer + pretérito, bien", on: "fui"), .init(at: "t3", text: "Add a sign-off: \"Un abrazo\"", spoken: true)]
        s.tutorDone = "t4"
        XCTAssertEqual(s.phase, 3)
        let back = SpanishSession.parse(SpanishSession.serialize(s), stem: s.stem)
        XCTAssertEqual(back, s)
        XCTAssertTrue(SpanishSession.notesForClaude(s).contains("- On \"fui\": Ayer + pretérito, bien"))
        XCTAssertTrue(SpanishSession.notesForPiece(s).contains("### Your tutor's notes"))
        s.piece = "classes/spanish/study/spanish/writing/w.md"
        s.total = 11
        XCTAssertEqual(SpanishSession.parse(SpanishSession.serialize(s), stem: s.stem)?.total, 11)
    }

    func testReadsTheLaptopsFile() {
        let laptop = """
        # Tutor session (Spanish writing): 1 the piece as you wrote it, 2 your tutor's corrections and tips, 3 Claude's marking
        # (piece: the marked file). Written by Nexus.
        prompt: c-20261205-4
        started: 2026-12-05T13:14:08.596
        text: |-
          Querida Ana:

          Yo es de españa.
        done: 2026-12-05T13:14:12.245
        notes:
          - at: 2026-12-05T13:14:11.911
            text: "Una vez, ya terminado: fui, no iba"
            on: iba a la playa
          - at: 2026-12-05T13:14:12.078
            text: Remember the capital in España.
            spoken: true

        """
        guard let s = SpanishSession.parse(laptop, stem: "x") else { return XCTFail("the laptop's file parses") }
        XCTAssertEqual(s.text, "Querida Ana:\n\nYo es de españa.")
        XCTAssertEqual(s.phase, 2)
        XCTAssertEqual(s.notes.count, 2)
        XCTAssertEqual(s.notes[0].on, "iba a la playa")
        XCTAssertTrue(s.notes[1].spoken)
        XCTAssertNil(s.total)
    }
}
