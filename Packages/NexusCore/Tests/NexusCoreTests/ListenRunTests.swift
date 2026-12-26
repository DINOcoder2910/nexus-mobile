import XCTest
@testable import NexusCore

/// The Spanish listening paper's pure half (ListenPaper, ListenRun) and Speak live's Keep listening.
final class ListenRunTests: XCTestCase {
    func paper(answers: Bool = false) throws -> ListenPaper {
        let key = { (s: String) in answers ? s : "" }
        let v = try JSONValue.parse("""
        {"id": "2026-12-23 1810", "title": "Una fiesta", "kind": "full", "themeName": "Experiencias", "max": 7, "texts": [
          {"letter": "A", "title": "La llamada", "about": "Vas a escuchar…",
           "speakers": [{"name": "Ana", "voice": "f", "accent": "es"}, {"name": "Luis", "voice": "m", "accent": "latam"}],
           "lines": [{"who": "Ana", "text": "La fiesta es en la biblioteca."}, {"who": "Luis", "text": "Llego a las ocho."}],
           "words": [{"es": "la fiesta", "en": "party"}],
           "questions": [{"type": "gaps", "ask": "Completa.", "items": [{"n": 1, "text": "Lugar: ___", "marks": 1\(key(", \"answers\": [\"la biblioteca\"], \"why\": \"en la Biblioteca\""))}]}]},
          {"letter": "B", "title": "El viaje", "about": "", "speakers": [{"name": "Ana", "voice": "f", "accent": "es"}],
           "lines": [{"who": "Ana", "text": "Hola."}], "words": [],
           "questions": [
             {"type": "true", "ask": "Elige.", "pick": 5, "options": [{"k": "A", "t": "uno"}, {"k": "B", "t": "dos"}], "items": [{"n": 2, "text": "", "marks": 5}]},
             {"type": "choice", "ask": "Elige.", "items": [{"n": 3, "text": "¿Dónde?", "marks": 1, "options": [{"k": "A", "t": "aquí"}, {"k": "B", "t": "allí"}, {"k": "C", "t": "lejos"}]}]}]}]}
        """)
        return try XCTUnwrap(ListenPaper(v))
    }

    func testThePaperIsRead() throws {
        let p = try paper()
        XCTAssertEqual(p.texts.map(\.max), [1, 6])
        XCTAssertEqual(p.max, 7)
        XCTAssertEqual(p.texts[0].questions[0].items[0].answers, [], "a paper to sit holds no answers")
        XCTAssertEqual(p.texts[1].questions[0].most(p.texts[1].questions[0].items[0]), 5)
        let choice = p.texts[1].questions[1]
        XCTAssertEqual(ListenPaper.shown(["B"], choice, choice.items[0]), "B. allí")
        XCTAssertEqual(try paper(answers: true).texts[0].questions[0].items[0].answers, ["la biblioteca"])
        XCTAssertNil(ListenPaper(.object([("title", .string("x"))])))
    }

    func testTheExamGoesThroughItsPhases() {
        var r = ListenRun(paper: "p", exam: true, lines: [2, 1], now: 0)
        XCTAssertEqual(r.step, .reading(text: 0))
        XCTAssertNil(r.toSay)
        XCTAssertFalse(r.tick(now: 179))
        XCTAssertTrue(r.tick(now: 180))
        XCTAssertEqual(r.step, .play(text: 0, time: 1))
        XCTAssertFalse(r.canGoOn, "a text being played can't be skipped")
        XCTAssertEqual(r.toSay?.line, 0)
        r.said(now: 190)
        XCTAssertEqual(r.toSay?.line, 1)
        r.said(now: 200)
        XCTAssertEqual(r.step, .pause(text: 0, next: 2))
        XCTAssertEqual(r.ends, 320)
        XCTAssertEqual(r.label(["A", "B"]), "Pause before play 2 of 3 · Text A")
        // asked an hour late (the iPad was locked): one step on, not to the end
        XCTAssertTrue(r.tick(now: 4000))
        XCTAssertEqual(r.step, .play(text: 0, time: 2))
        XCTAssertFalse(r.tick(now: 9000))
        r.said(now: 4010); r.said(now: 4020)
        XCTAssertTrue(r.canGoOn)
        r.advance(now: 4030)
        r.said(now: 4040); r.said(now: 4050)
        XCTAssertEqual(r.step, .reading(text: 1), "after the third play the next text's reading")
        XCTAssertEqual(r.ends, 4050 + ListenRun.reading)
        XCTAssertEqual(r.open, 1)
        for i in 0..<3 { r.advance(now: 5000 + Double(i)); r.said(now: 5000) }
        XCTAssertEqual(r.step, .over)
        XCTAssertNil(r.ends)
        r.advance(now: 6000)
        XCTAssertEqual(r.step, .over)
    }

    func testPracticeHasNoClock() {
        var r = ListenRun(paper: "p", exam: false, lines: [2], now: 0)
        XCTAssertNil(r.ends)
        XCTAssertFalse(r.tick(now: 9999))
        XCTAssertNil(r.toSay)
        XCTAssertFalse(r.canGoOn)
        r.said(now: 1)
        XCTAssertEqual(r.line, 0)
    }

    func testTheAnswersAreKeptAndSent() throws {
        let p = try paper()
        var r = ListenRun(paper: p.id, exam: true, lines: [2, 1], now: 0)
        r.write(1, "la biblioteca")
        for l in ["C", "A", "B", "D", "E", "F"] { r.tick(2, l, most: 5) }
        XCTAssertEqual(r.answers[2], ["C", "A", "B", "D", "E"], "a sixth isn't taken")
        r.tick(2, "D", most: 5)
        r.tick(3, "A", most: 1); r.tick(3, "B", most: 1)
        XCTAssertEqual(r.answered(p.texts[1]), 5)
        XCTAssertEqual(r.sent(p).text, "{\"1\":\"la biblioteca\",\"2\":[\"A\",\"B\",\"C\",\"E\"],\"3\":\"B\"}")
        let back = try JSONDecoder().decode(ListenRun.self, from: JSONEncoder().encode(r))
        XCTAssertEqual(back, r, "a sitting comes back as it was left")
        r.tick(3, "B", most: 1); r.write(1, "")
        XCTAssertEqual(r.answers.keys.sorted(), [2])
        r.spent = 61
        XCTAssertEqual(r.minutes, 2)
        XCTAssertEqual(ListenRun.clock(125), "2:05")
        XCTAssertEqual(ListenRun.clock(-3), "0:00")
    }

    func testTheMarksOfASitting() throws {
        let p = try paper(answers: true)
        let a = try XCTUnwrap(ListenPaper.Attempt(JSONValue.parse("""
        {"stamp": "2026-12-23 1900", "at": "2026-12-23T19:00", "mode": "exam", "minutes": 44, "got": 4, "max": 7,
         "answers": {"1": "la libreria", "2": ["A", "B"]},
         "items": {"1": {"got": 0, "max": 1, "by": "claude", "note": "A bookshop, not a library."}, "2": {"got": 4, "max": 5, "by": "code", "note": ""}, "3": {"got": 0, "max": 1, "by": "code", "note": ""}}}
        """)))
        XCTAssertEqual(p.texts.map { a.got($0) }, [0, 4])
        XCTAssertEqual(a.answers[2], ["A", "B"])
        let gap = p.texts[0].questions[0], choice = p.texts[1].questions[1]
        XCTAssertTrue(a.canCount(gap, gap.items[0]))
        XCTAssertFalse(a.canCount(choice, choice.items[0]), "a letter is right or wrong")
    }

    func testTheWordsThatGaveIt() {
        let line = "La fiesta es en la biblioteca, a las ocho y media."
        let got = { (w: [String]) in ListenPaper.heard(w, in: line).map { String(line[$0]) } }
        XCTAssertEqual(got(["«en la Bibliotéca»"]), ["en la biblioteca"])
        XCTAssertEqual(got(["A: a las ocho · C: La fiesta"]), ["La fiesta", "a las ocho"])
        XCTAssertEqual(got(["La fiesta … ocho y media."]), ["La fiesta", "ocho y media"])
        XCTAssertEqual(got(["en el parque", ""]), [])
    }

    func testAVoiceForEachSpeaker() {
        let monica = ListenRun.Voice(id: "monica", language: "es-ES", gender: "f", quality: 1)
        let jorge = ListenRun.Voice(id: "jorge", language: "es-ES", gender: "m", quality: 2)
        let marisol = ListenRun.Voice(id: "marisol", language: "es-ES", gender: "f", quality: 3)
        let paulina = ListenRun.Voice(id: "paulina", language: "es-MX", gender: "f", quality: 1)
        let us = ListenRun.Voice(id: "us", language: "es-US", gender: "", quality: 1)
        let who = { (n: String, v: String, a: String) in ListenPaper.Speaker(name: n, voice: v, accent: a) }

        var c = ListenRun.cast([who("Ana", "f", "es"), who("Luis", "m", "es"), who("Eva", "f", "es"), who("Paz", "f", "latam")], [paulina, monica, jorge, marisol])
        XCTAssertEqual(c["Ana"], .init(voice: "marisol", pitch: 1), "the best quality first")
        XCTAssertEqual(c["Luis"]?.voice, "jorge")
        XCTAssertEqual(c["Eva"]?.voice, "monica", "one voice each")
        XCTAssertEqual(c["Paz"]?.voice, "paulina")

        // only a woman's voice: a man is pitched down, and two who share it can be told apart
        c = ListenRun.cast([who("Ana", "f", "es"), who("Luis", "m", "es"), who("Eva", "f", "es")], [monica, paulina])
        XCTAssertEqual(Set(c.values.map(\.voice)), ["monica"], "the accent is kept")
        XCTAssertEqual(c["Ana"]?.pitch, 1)
        XCTAssertLessThan(c["Luis"]?.pitch ?? 1, 0.85)
        XCTAssertEqual(Set(c.values.map(\.pitch)).count, 3)

        // Latin America: Mexico first, then the others; Spain's only when there is nothing else
        c = ListenRun.cast([who("Paz", "f", "latam"), who("Leo", "m", "latam")], [monica, us, paulina])
        XCTAssertEqual(c["Paz"]?.voice, "paulina")
        XCTAssertEqual(c["Leo"]?.voice, "us")
        XCTAssertEqual(ListenRun.cast([who("Paz", "f", "latam")], [monica])["Paz"]?.voice, "monica")
        XCTAssertNil(ListenRun.cast([who("Paz", "f", "latam")], [])["Paz"]?.voice)
    }

    func testKeepListeningCutsAtAPauseAndGivesUp() {
        var k = KeepListening(now: 0)
        XCTAssertEqual(k.ask(now: 100), .wait, "silence before he talks is not a piece")
        k.heard("Yo soy", now: 101)
        XCTAssertEqual(k.ask(now: 102), .wait)
        k.heard("Yo soy de", now: 102)
        k.heard("Yo soy de", now: 103)
        XCTAssertEqual(k.ask(now: 103.1), .wait)
        XCTAssertEqual(k.ask(now: 103.3), .cut, "the same words again are not talking")
        XCTAssertEqual(k.ask(now: 110), .wait, "a piece is sent once")
        XCTAssertEqual(k.ask(now: 281), .wait)
        XCTAssertEqual(k.ask(now: 282), .stop, "three minutes with nothing said")
    }
}
