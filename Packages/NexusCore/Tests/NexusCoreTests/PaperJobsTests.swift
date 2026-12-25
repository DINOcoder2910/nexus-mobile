import XCTest
@testable import NexusCore

/// Papers from photos: the job files the laptop's backend writes (nexus desktop/backend/src/paperphotos.rs) and the words every
/// device's Running now says for them (the laptop's RunningRow.tsx paperWords).
final class PaperJobsTests: XCTestCase {
    private func job(_ s: String) -> PaperJob { PaperJob.parse(Data(s.utf8))! }

    func testSaysHowFarClaudeIs() {
        let q = job(#"{"id":"2026-12-11-a","status":"queued","photos":["01.jpg","02.jpg","03.jpg"],"subject":"chemistry-hl","subjectName":"Chemistry HL","papers":[],"added":"2026-12-11T13:40:00.000Z"}"#)
        XCTAssertEqual(q.label, "3 photos waiting for Claude")
        XCTAssertEqual(q.detail, "For Chemistry HL's question bank")
        XCTAssertTrue(q.going)

        let r0 = job(#"{"id":"b","status":"reading","photos":["01.jpg"],"subjectName":"","papers":[]}"#)
        XCTAssertEqual(r0.label, "Claude is reading 1 photo")
        XCTAssertEqual(r0.detail, "For the question bank")

        let r = job(#"{"id":"c","status":"reading","photos":["1","2","3","4","5","6"],"subjectName":"Chemistry HL","papers":[{"done":true,"questions":5,"path":"classes/chemistry-hl/files/Chem Sheets/School practice papers/Mole/Mole.pdf"},{"done":false},{"done":false}]}"#)
        XCTAssertEqual(r.label, "1 of 3 papers sorted")
        XCTAssertEqual(r.detail, "Claude, into Chemistry HL's question bank")
        XCTAssertEqual(r.firstPath, "classes/chemistry-hl/files/Chem Sheets/School practice papers/Mole/Mole.pdf")

        let d = job(#"{"id":"d","status":"done","photos":["1"],"subjectName":"Chemistry HL","papers":[{"done":true,"questions":5},{"done":true,"questions":7}],"finished":"2026-12-11T14:00:00.000Z"}"#)
        XCTAssertEqual(d.label, "2 papers filed")
        XCTAssertEqual(d.detail, "Chemistry HL's question bank · 12 questions")
        XCTAssertFalse(d.going)

        let f = job(#"{"id":"e","status":"failed","error":"Claude is out of messages","photos":["1"],"papers":[]}"#)
        XCTAssertEqual(f.label, "Couldn't sort the photos")
        XCTAssertEqual(f.detail, "Claude is out of messages")
        XCTAssertNil(PaperJob.parse(Data("{}".utf8)), "a file with no id isn't a job")
    }

    func testASnippedQuestionIsCalledAQuestion() {
        func snip(_ rest: String) -> PaperJob { job(#"{"id":"s","kind":"snip","photos":["01.png"],"subject":"chemistry-hl","subjectName":"Chemistry HL","# + rest + "}") }
        let q = snip(#""status":"queued","papers":[]"#)
        XCTAssertEqual([q.label, q.detail], ["Snipped question waiting for Claude", "For Chemistry HL's question bank"])
        let r = snip(#""status":"reading","papers":[{"done":false}]"#)
        XCTAssertEqual([r.label, r.detail], ["Reading your snipped question", "For Chemistry HL's question bank"])
        let d = snip(#""status":"done","papers":[{"done":true,"questions":1}]"#)
        XCTAssertEqual([d.label, d.detail], ["1 question filed", "Chemistry HL's question bank"])
        let f = snip(#""status":"failed","error":"there is no question in that snip","papers":[]"#)
        XCTAssertEqual([f.label, f.detail], ["Couldn't file the snipped question", "there is no question in that snip"])
    }

    func testRunningNowShowsWhatIsGoingAndWhatEndedUntilSeen() {
        let now = DropFolder.date("2026-12-11T16:00:00.000Z")!
        let jobs = [
            PaperJob(id: "going", status: "reading", added: now.addingTimeInterval(-600)),
            PaperJob(id: "ended", status: "done", added: now.addingTimeInterval(-3600), finished: now.addingTimeInterval(-1800)),
            PaperJob(id: "seen", status: "done", added: now.addingTimeInterval(-3600), finished: now.addingTimeInterval(-1800)),
            PaperJob(id: "old", status: "done", added: now.addingTimeInterval(-86_400), finished: now.addingTimeInterval(-80_000)),
        ]
        XCTAssertEqual(PaperJob.shown(jobs, seen: ["seen"], now: now).map(\.id), ["going", "ended"])
    }

    func testReadsTheJobsInTheDataFolderNewestFirst() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("paperjobs-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        func put(_ id: String, _ added: String) throws {
            let dir = root.appendingPathComponent("Capture/papers/\(id)")
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try Data(#"{"id":"\#(id)","status":"queued","photos":["01.jpg"],"papers":[],"added":"\#(added)"}"#.utf8).write(to: dir.appendingPathComponent("job.json"))
        }
        try put("a", "2026-12-10T10:00:00.000Z")
        try put("b", "2026-12-11T10:00:00.000Z")
        try put("old", "2026-11-01T10:00:00.000Z")
        let now = DropFolder.date("2026-12-11T16:00:00.000Z")!
        XCTAssertEqual(PaperJob.list(root, now: now).map(\.id), ["b", "a"], "newest first; older than 14 days left out")
    }

    func testDropsQuestionBankTakesThePhotosSentTogether() {
        struct P { let path: String; let from: String; let at: Date; let image: Bool }
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        let all = [
            P(path: "Drop/b.jpg", from: "iPhone", at: t.addingTimeInterval(60), image: true),
            P(path: "Drop/a.jpg", from: "iPhone", at: t, image: true),
            P(path: "Drop/notes.pdf", from: "iPhone", at: t, image: false),
            P(path: "Drop/later.jpg", from: "iPhone", at: t.addingTimeInterval(3600), image: true),
            P(path: "Drop/duo.jpg", from: "Duo", at: t, image: true),
        ]
        let got = PaperJob.sentWith(all[1], all, path: \.path, from: \.from, at: \.at, isImage: \.image).map(\.path)
        XCTAssertEqual(got, ["Drop/a.jpg", "Drop/b.jpg"])
        XCTAssertEqual(PaperJob.sentWith(all[2], all, path: \.path, from: \.from, at: \.at, isImage: \.image).map(\.path), ["Drop/notes.pdf"])
    }
}
