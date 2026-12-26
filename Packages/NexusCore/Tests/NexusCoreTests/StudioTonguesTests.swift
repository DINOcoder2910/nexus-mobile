import XCTest
@testable import NexusCore

/// A film's languages (NexusCore StudioTongues.swift; nexus docs/studio.md "Languages of a film").
final class StudioTonguesTests: XCTestCase {
    private let sent = "2026-12-26T10:00:00.000Z"

    private func film(at: String? = nil, speaks: String? = nil, more: String = "") throws -> StudioFilm {
        let speak: String = speaks.map { "\"speaks\":\"\($0)\"," } ?? ""
        let text: String = #"{"v":1,"id":"f1","name":"Trip","device":"Duo","rev":"r1","at":"\#(at ?? sent)","w":1280,"h":720,"fps":30,"frames":300,"clips":[],"markers":[],\#(speak)\#(more)"tongues":[{"lang":"first","cut":10,"under":11},{"lang":"es","cut":20,"under":21,"lines":[{"id":"l2","start":100,"dur":40,"text":"Adiós","voice":"F1","who":"b"},{"id":"l1","start":0,"dur":50,"text":"Hola","voice":"M1"},{"id":"l3","start":200,"dur":40,"text":"Vale","voice":"M1"}]},{"lang":"fr","cut":30},{"lang":"../x","cut":1}]}"#
        return try XCTUnwrap(StudioFilm.parse(text))
    }

    private func day(_ s: Int) -> Date { DropFolder.date(sent)!.addingTimeInterval(Double(s)) }
    private func took(_ ids: [String], _ s: Int, _ more: String = "") -> String {
        let list: String = ids.map { "\"\($0)\"" }.joined(separator: ",")
        return #"{"id":"t\#(s)","t":"took","at":"\#(DropFolder.stamp(day(s)))","device":"Duo","of":[\#(list)]\#(more)}"# + "\n"
    }

    func testReadsTheLanguages() throws {
        let f = try film(more: #""faint":true,"voice":true,"#)
        XCTAssertEqual(f.speaks, "first")
        XCTAssertEqual(f.languages, ["first", "es", "fr"], "a language that isn't plain is part of a path")
        XCTAssertTrue(f.faint && f.voice)
        XCTAssertEqual(f.tongue("es")?.lines.map(\.id), ["l1", "l2", "l3"], "in the order they are said")
        XCTAssertEqual(f.cutPath("es"), "Studio/f1/film-r1-es.m4a")
        XCTAssertEqual(f.underPath("es"), "Studio/f1/under-r1-es.m4a")
        XCTAssertEqual(f.sameVoice("l1", "es").map(\.id), ["l1", "l3"])
        XCTAssertEqual(StudioTongues.name("es"), "Spanish")
        XCTAssertEqual(StudioTongues.name("first"), "Original")
        XCTAssertEqual(StudioTongues.all.count, 31)
        XCTAssertEqual(StudioTongues.voice("F3"), "Woman 3")
    }

    func testAFilmWithoutThemIsAsBefore() throws {
        let f = try XCTUnwrap(StudioFilm.parse(#"{"id":"f1","rev":"r1","w":10,"h":10,"fps":30,"frames":30}"#))
        XCTAssertEqual(f, StudioFilm(id: "f1", name: "Film", rev: "r1", width: 10, height: 10, fps: 30, frames: 30, clips: []))
        XCTAssertTrue(f.languages.isEmpty)
        let e = StudioEntry(film: f, picture: URL(fileURLWithPath: "/p.mp4"), under: nil, notes: StudioNotes())
        XCTAssertEqual(e.plays(), StudioHeard(lang: "first", own: true, cut: e.picture, under: nil))
    }

    func testTheTwoKindsOfTookKeepApart() throws {
        let f = try film()
        let mine: String = StudioLine.dub("de", voice: true, device: "iPad", now: day(1), id: "d1") + StudioLine.dub("it", voice: false, device: "iPad", now: day(2), id: "d2")
        let cut: String = #"{"id":"k","t":"took","at":"2026-12-26T11:00:00.000Z","device":"Duo","rev":"r1","ranges":[[10,20]]}"# + "\n"
        let n = StudioNotes(files: [mine, cut + took(["d1"], 60, #","wrong":true,"said":"No words are known.""#)])
        XCTAssertEqual(n.took["r1"], [StudioRange(10, 20)])
        XCTAssertEqual(n.took.count, 1)
        XCTAssertEqual(n.dubs(f).map(\.lang), ["de", "it"])
        XCTAssertEqual(n.dubs(f).map { $0.ask.state(f) }, [.refused, .waiting])
        XCTAssertEqual(n.dubs(f)[0].ask.said, "No words are known.")
        XCTAssertTrue(n.told)
    }

    func testTakenBackAndDone() throws {
        let f = try film()
        let mine: String = StudioLine.dub("de", voice: true, device: "iPad", now: day(1), id: "d1")
        let back: String = StudioLine.gone("d1", device: "iPad", now: day(5))
        let n = StudioNotes(files: [mine + back])
        XCTAssertTrue(n.dubs(f).isEmpty)
        XCTAssertTrue(n.told, "he was told, so he isn't asked again")
        // the laptop had taken it already: it is done, not gone
        let late = StudioNotes(files: [mine + back, took(["d1"], 3)])
        XCTAssertEqual(late.dubs(f).map { $0.ask.state(f) }, [.done])
        // and in the film made after that it is no more to be said
        let next = try film(at: DropFolder.stamp(day(9)))
        XCTAssertTrue(late.dubs(next).isEmpty)
        // asked again after a refusal: only the new one
        let again = StudioNotes(files: [mine + StudioLine.dub("de", voice: false, device: "Phone", now: day(20), id: "d9"), took(["d1"], 3, #","wrong":true,"said":"x""#)])
        XCTAssertEqual(again.dubs(f).map(\.ask.id), ["d9"])
    }

    func testWhatIsHeard() throws {
        let f = try film()
        XCTAssertEqual(StudioNotes().heard(f), "first")
        let a: String = StudioLine.speaks("es", faint: true, device: "iPad", now: day(1), id: "s1")
        let b: String = StudioLine.speaks("fr", device: "Phone", now: day(2), id: "s2")
        let n = StudioNotes(files: [a, b])
        XCTAssertEqual(n.heard(f), "fr", "the newest counts, from whichever device")
        XCTAssertTrue(n.faint(f))
        XCTAssertEqual(n.pick(f)?.id, "s2")
        XCTAssertEqual(n.waiting(like: try XCTUnwrap(n.pick(f)), f).map(\.id), ["s1", "s2"])
        // taken, and the film with it not here yet: it stays; then the film says
        let done = StudioNotes(files: [a, b, took(["s1", "s2"], 10)])
        XCTAssertEqual(done.heard(f), "fr")
        XCTAssertEqual(done.heard(try film(at: DropFolder.stamp(day(20)), speaks: "es")), "es")
        XCTAssertNil(done.pick(try film(at: DropFolder.stamp(day(20)))))
        // the newer one taken alone doesn't bring the older back
        XCTAssertEqual(StudioNotes(files: [a, b, took(["s2"], 10)]).heard(try film(at: DropFolder.stamp(day(20)))), "first")
        // refused, or a language the film hasn't: the film's own
        XCTAssertEqual(StudioNotes(files: [b, took(["s2"], 10, #","wrong":true"#)]).heard(f), "first")
        XCTAssertEqual(StudioNotes(files: [StudioLine.speaks("ko", device: "iPad", now: day(3), id: "s3")]).heard(f), "first")
        // back to what the film is anyway: nothing to wait for
        XCTAssertNil(StudioNotes(files: [a, StudioLine.speaks("first", device: "iPad", now: day(4), id: "s4")]).pick(f))
    }

    func testLinesWithHisWordsAndVoice() throws {
        let f = try film()
        let mine: String = StudioLine.words("Buenas \"tardes\"", line: "l1", lang: "es", film: f, device: "iPad", now: day(1), id: "w1")
            + StudioLine.voice("M4", line: "l3", lang: "es", film: f, device: "iPad", now: day(2), id: "v1")
            + StudioLine.voice("M5", line: "l1", lang: "es", film: f, device: "iPad", now: day(3), id: "v2")
        XCTAssertTrue(mine.contains(#""rev":"r1""#) || mine.contains(#""rev": "r1""#))
        let n = StudioNotes(files: [mine])
        let lines = n.lines("es", f)
        XCTAssertEqual(lines.map(\.text), ["Buenas \"tardes\"", "Adiós", "Vale"])
        XCTAssertEqual(lines.map(\.voice), ["M5", "F1", "M5"], "a voice is a person's, and the newest counts")
        XCTAssertEqual(n.asked("l1", "es", f).map(\.id), ["w1", "v2"])
        XCTAssertTrue(n.asked("l3", "es", f).isEmpty)
        XCTAssertTrue(n.lines("fr", f).isEmpty)
        // refused: the film's words again, and why
        let no = StudioNotes(files: [mine, took(["w1"], 9, #","wrong":true,"said":"That line is gone.""#)])
        XCTAssertEqual(no.lines("es", f)[0].text, "Hola")
        XCTAssertEqual(no.asked("l1", "es", f).first?.said, "That line is gone.")
        // none of it is a comment
        XCTAssertTrue(n.notes.isEmpty)
    }

    func testWhichFilesPlay() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("tongues-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let dir = root.appendingPathComponent("Studio/f1/notes")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        func put(_ rel: String, _ text: String) throws { try text.write(to: root.appendingPathComponent("Studio/f1/" + rel), atomically: true, encoding: .utf8) }
        try put("film.json", #"{"id":"f1","rev":"r1","device":"Duo","at":"\#(sent)","w":10,"h":10,"fps":30,"frames":300,"tongues":[{"lang":"first"},{"lang":"es","cut":4,"under":4},{"lang":"fr","cut":4}]}"#)
        try put("film-r1.mp4", "x")
        try put("film-r1-es.m4a", "x")
        try put("notes/ipad.jsonl", StudioLine.speaks("es", device: "iPad", now: day(1)))
        var e = try XCTUnwrap(StudioShelf.film("f1", root))
        XCTAssertEqual(e.wish, "es")
        XCTAssertNil(e.sound("es"), "half of it is still on its way")
        XCTAssertEqual(e.plays().lang, "first")
        try put("film-r1-fr.m4a", "x")
        e = try XCTUnwrap(StudioShelf.film("f1", root))
        XCTAssertEqual(e.plays(before: "fr").lang, "fr", "the present sound stays until then")
        try put("under-r1-es.m4a", "x")
        e = try XCTUnwrap(StudioShelf.film("f1", root))
        let s = e.plays(before: "fr")
        XCTAssertEqual([s.lang, s.cut?.lastPathComponent, s.under?.lastPathComponent], ["es", "film-r1-es.m4a", "under-r1-es.m4a"])
        XCTAssertFalse(s.own)
        XCTAssertFalse(StudioShelf.voiceAgreed(e.film, root))
        try put("notes/ipad.jsonl", StudioLine.dub("de", voice: true, device: "iPad"))
        XCTAssertTrue(StudioShelf.voiceAgreed(e.film, root))
    }
}
