import XCTest
@testable import NexusCore

final class RecordingsTests: XCTestCase {
    let utc = TimeZone(identifier: "UTC")!

    func testFolderNamesAndPictures() {
        let d = Date(timeIntervalSince1970: 1_795_000_000) // 2026-11-18 11:06 UTC
        XCTAssertEqual(Recordings.folderName(started: d, kind: .meeting, zone: utc), "2026-11-18 1106 Meeting")
        let taken: Set<String> = ["2026-11-18 1106 Class", "2026-11-18 1106 Class 2"]
        XCTAssertEqual(Recordings.folderName(started: d, kind: .lesson, taken: { taken.contains($0) }, zone: utc), "2026-11-18 1106 Class 3")
        XCTAssertEqual(Recordings.pictureFile(at: 75.4, taken: []), "pictures/0075.jpg")
        XCTAssertEqual(Recordings.pictureFile(at: 75.9, taken: ["pictures/0075.jpg"]), "pictures/0075-2.jpg")
        XCTAssertEqual(Recordings.clock(75), "1:15")
        XCTAssertEqual(Recordings.clock(3725), "1:02:05")
        XCTAssertEqual(Recordings.length(36), "36 s")
        XCTAssertEqual(Recordings.length(2940), "49 min")
        XCTAssertEqual(Recordings.length(3900), "1 h 5 min")
        XCTAssertEqual(Recordings.Kind.lesson.rawValue, "class")
    }

    func testMetaRoundTripKeepsUnknownFields() throws {
        var m = Recordings.Meta(id: "abc12345", kind: .lesson, started: Date(timeIntervalSince1970: 0), device: "iPhone")
        m.duration = 61.26
        m.video = Recordings.videoFile
        m.pictures = [.init(file: "pictures/0012.jpg", at: 12.34)]
        let text = m.json.pretty
        XCTAssertTrue(text.contains("\"kind\": \"class\""))
        XCTAssertTrue(text.contains("\"duration\": 61.3"))
        var v = try JSONValue.parse(text)
        v = v.setting("theirs", .string("kept"))
        var back = try XCTUnwrap(Recordings.Meta(json: v))
        XCTAssertEqual(back.kind, .lesson)
        XCTAssertEqual(back.pictures, [.init(file: "pictures/0012.jpg", at: 12.3)])
        back.state = "done"
        XCTAssertEqual(back.json["theirs"]?.string, "kept")
        XCTAssertNil(back.json["problem"])
        XCTAssertNil(Recordings.Meta(json: .object([("format", .string("other"))])))
    }

    func testStatusComesFromTheFiles() {
        var m = Recordings.Meta(id: "a", kind: .meeting, started: Date(), device: "d")
        XCTAssertEqual(Recordings.status(m, transcript: false, proposal: false, filed: false), .recording)
        m.state = "done"
        XCTAssertEqual(Recordings.status(m, transcript: true, proposal: false, filed: false), .preparing)
        XCTAssertEqual(Recordings.status(m, transcript: true, proposal: true, filed: false), .review)
        XCTAssertEqual(Recordings.status(m, transcript: true, proposal: true, filed: true), .filed)
        m.state = "failed"
        XCTAssertEqual(Recordings.status(m, transcript: true, proposal: true, filed: false), .failed)
    }

    func testListReadsNewestFirst() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("rec-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        for (name, t, files) in [("2026-11-20 0900 Meeting", 100.0, ["transcript.json"]), ("2026-11-21 1000 Class", 200.0, ["transcript.json", "proposal.json"])] {
            let f = root.appendingPathComponent("recordings/\(name)")
            try FileManager.default.createDirectory(at: f, withIntermediateDirectories: true)
            var m = Recordings.Meta(id: name, kind: .meeting, started: Date(timeIntervalSince1970: t), device: "d")
            m.state = "done"
            try m.json.pretty.write(to: f.appendingPathComponent("recording.json"), atomically: true, encoding: .utf8)
            for x in files { try "{}".write(to: f.appendingPathComponent(x), atomically: true, encoding: .utf8) }
        }
        try "x".write(to: root.appendingPathComponent("recordings/.gitignore"), atomically: true, encoding: .utf8)
        let list = Recordings.list(root)
        XCTAssertEqual(list.map(\.path), ["recordings/2026-11-21 1000 Class", "recordings/2026-11-20 0900 Meeting"])
        XCTAssertEqual(list.map(\.status), [.review, .preparing])
    }

    func testTranscriptParagraphsAndText() throws {
        let t = Recordings.Transcript(language: "en-US", engine: "apple", segments: [
            .init(start: 0, end: 2, text: "Right, so today"),
            .init(start: 2.5, end: 4, text: "we do redox."),
            .init(start: 9, end: 11, text: "Any questions?"),
            .init(start: 11.2, end: 12, text: "Yes.", speaker: "S2"),
        ])
        XCTAssertEqual(t.paragraphs().map(\.text), ["Right, so today we do redox.", "Any questions?", "Yes."])
        XCTAssertEqual(t.forClaude, "[0:00] Right, so today we do redox.\n[0:09] Any questions?\n[0:11] S2: Yes.")
        XCTAssertTrue(t.markdown(title: "Redox", names: ["S2": "Ali"]).contains("**0:11** Ali: Yes."))
        XCTAssertEqual(t.words, 9)
        let back = try XCTUnwrap(Recordings.Transcript(json: try JSONValue.parse(t.json.text)))
        XCTAssertEqual(back, t)
    }

    func testParsesClaudesAnswer() throws {
        let reply = """
        Here it is:
        ```json
        {"title": "Meeting with Ms K about the EE", "subject": "chem", "people": ["Ms K"], "speakers": {"S1": "Ms K"},
         "summary": "We went over the **research question**.", "decisions": ["Use iron tablets"],
         "tasks": [{"title": "Email Ms K the draft", "due": "2026-11-27", "at": "12:04"}, {"title": "", "due": "x"},
                   {"title": "Read the method", "due": "Friday", "at": 30}],
         "dates": [{"what": "EE draft due", "date": "2026-12-01", "time": "9:00"}, {"what": "bad", "date": "soon"}],
         "class": null}
        ```
        """
        let p = try XCTUnwrap(Recordings.parseReply(reply, subjects: ["chem", "econ"]))
        XCTAssertEqual(p.title, "Meeting with Ms K about the EE")
        XCTAssertEqual(p.subject, "chem")
        XCTAssertEqual(p.speakers, ["S1": "Ms K"])
        XCTAssertEqual(p.tasks.map(\.title), ["Email Ms K the draft", "Read the method"])
        XCTAssertEqual(p.tasks[0].at, 724)
        XCTAssertEqual(p.tasks[0].due, "2026-11-27")
        XCTAssertNil(p.tasks[1].due)
        XCTAssertEqual(p.dates, [.init(what: "EE draft due", date: "2026-12-01", time: "9:00")])
        XCTAssertNil(p.classNotes)
        // an unknown subject goes to the Inbox; the proposal reads back the same
        let q = try XCTUnwrap(Recordings.parseReply(#"{"title":"T","subject":"physics","summary":"s"}"#, subjects: ["chem"]))
        XCTAssertNil(q.subject)
        let again = try XCTUnwrap(Recordings.Proposal(json: try JSONValue.parse(p.json.text)))
        XCTAssertEqual(again, p)
        XCTAssertNil(Recordings.parseReply("no json here", subjects: nil))
    }

    func testClassNotesSummaryAndTeaching() throws {
        let reply = #"{"title":"Redox: half-equations","subject":"chem","summary":"Half-equations.","tasks":[{"title":"Do Q1-5","at":"40:00"}],"class":{"unit":"R3.2","taught":"1. Oxidation states\n2. Half-equations","examples":["Fe2+ to Fe3+"],"teaching":"Balances O with water first, then H+."}}"#
        var p = try XCTUnwrap(Recordings.parseReply(reply, subjects: nil))
        XCTAssertEqual(p.classNotes?.unit, "R3.2")
        var m = Recordings.Meta(id: "x", kind: .lesson, started: Date(timeIntervalSince1970: 1_795_000_000), device: "d")
        m.duration = 3000
        m.pictures = [.init(file: "pictures/0100.jpg", at: 100)]
        p.tasks.append(.init(title: "Unticked", take: false))
        let md = Recordings.summaryMarkdown(meta: m, proposal: p, subjectName: "Chemistry")
        XCTAssertTrue(md.hasPrefix("# Redox: half-equations\n"))
        XCTAssertTrue(md.contains("- [ ] Do Q1-5 · 40:00"))
        XCTAssertFalse(md.contains("Unticked"))
        XCTAssertTrue(md.contains("## What was taught (R3.2)"))
        XCTAssertTrue(md.contains("- 1:40: ![](pictures/0100.jpg)"))
        let first = Recordings.addTeaching(nil, subjectName: "Chemistry", date: "2026-11-20", title: "Old class", path: "recordings/a", notes: .init(taught: "x", teaching: "Old way."))
        let both = Recordings.addTeaching(first, subjectName: "Chemistry", date: "2026-11-21", title: "Redox", path: "recordings/b", notes: p.classNotes!)
        XCTAssertTrue(both.hasPrefix("# How Chemistry is taught"))
        let newer = try XCTUnwrap(both.range(of: "## 2026-11-21: Redox (R3.2)")), older = try XCTUnwrap(both.range(of: "## 2026-11-20: Old class"))
        XCTAssertLessThan(newer.lowerBound, older.lowerBound)
        XCTAssertTrue(both.contains("[The class](recordings/b/summary.md)"))
        XCTAssertEqual(Recordings.taskNote(p.tasks[0], title: p.title, path: "recordings/b"), "From the recording “Redox: half-equations” at 40:00 (recordings/b).")
    }

    /// What others promised (the laptop core's `waiting`, its what_they_promised_is_kept_unticked_unless_he_ticks_it): who is needed
    /// and isn't the user, a day in words is left out, unticked unless ticked; it reads back the same, so a review edited here keeps
    /// it; summary.md lists every one under Waiting on others; one typed is ticked; the link back and Accept's words.
    func testWhatTheyPromised() throws {
        let reply = #"{"title": "Letter", "summary": "s", "waiting": [{"title": "Send the counselor letter to Northwestern", "who": " Ms  Rivera ", "due": "2026-12-11", "at": "1:05"}, {"title": "Check the transcript", "who": "Mr Hale", "due": "Friday", "take": true}, {"title": "No one said who"}, {"title": "Mine really", "who": "You"}, {"title": " ", "who": "Ms K"}]}"#
        let p = try XCTUnwrap(Recordings.parseReply(reply, subjects: nil))
        XCTAssertEqual(p.waiting, [
            .init(title: "Send the counselor letter to Northwestern", who: "Ms Rivera", due: "2026-12-11", at: 65, take: false),
            .init(title: "Check the transcript", who: "Mr Hale", due: nil, at: nil, take: true),
        ])
        let w = p.json["waiting"]
        XCTAssertEqual(w?.text, #"[{"title":"Send the counselor letter to Northwestern","who":"Ms Rivera","due":"2026-12-11","at":65},{"title":"Check the transcript","who":"Mr Hale","take":true}]"#)
        let again = try XCTUnwrap(Recordings.Proposal(json: try JSONValue.parse(p.json.text)))
        XCTAssertEqual(again, p, "an edited review written back keeps them")
        XCTAssertNil(try XCTUnwrap(Recordings.parseReply(#"{"title": "Nothing promised", "summary": "s", "waiting": []}"#, subjects: nil)).json["waiting"], "none leaves the key out")
        var m = Recordings.Meta(id: "x", kind: .meeting, started: Date(timeIntervalSince1970: 1_795_000_000), device: "d")
        m.duration = 120
        let md = Recordings.summaryMarkdown(meta: m, proposal: p, subjectName: nil)
        XCTAssertTrue(md.contains("## Waiting on others\n\n- Ms Rivera: Send the counselor letter to Northwestern (by 2026-12-11) · 1:05\n- Mr Hale: Check the transcript"), md)
        XCTAssertTrue(Recordings.system.contains("\"waiting\": what other people promised"), "Claude is asked for them")
        // one typed on the review: who before the colon, the day as the capture box reads it, ticked
        let typed = Recordings.typedWaiting("Ms K: send the outline fri") { rest in (title: "send the outline", due: rest.hasSuffix("fri") ? "2026-12-11" : nil) }
        XCTAssertEqual(typed, .init(title: "send the outline", who: "Ms K", due: "2026-12-11", at: nil, take: true))
        XCTAssertNil(Recordings.typedWaiting("send the outline fri") { (title: $0, due: nil) }, "who first")
        XCTAssertNil(Recordings.typedWaiting("Ms K:   ") { (title: $0, due: nil) }, "and words after it")
        // Accept's words and the task's From
        XCTAssertNil(Recordings.waitingWords(p.waiting.filter { !$0.take }))
        var both = p.waiting
        both[0].take = true
        both.append(.init(title: "Another", who: "Mr Hale", take: true))
        XCTAssertEqual(Recordings.waitingWords(both), "waiting on Ms Rivera, Mr Hale")
        XCTAssertEqual(Recordings.link(path: "recordings/2026-11-21 0910 Class", at: 120), "nexus://recording/recordings/2026-11-21%200910%20Class?at=120")
        XCTAssertEqual(Recordings.link(path: "recordings/a", at: 12.54), "nexus://recording/recordings/a?at=12.5")
        XCTAssertEqual(Recordings.link(path: "recordings/a", at: nil), "nexus://recording/recordings/a")
        XCTAssertEqual(Recordings.linkLabel(at: 120), "The recording at 2:00")
        XCTAssertEqual(Recordings.linkLabel(at: nil), "The recording")
        XCTAssertEqual(NexusLinkTarget.read(Recordings.link(path: "recordings/2026-11-21 0910 Class", at: 120)), .recording(path: "recordings/2026-11-21 0910 Class", at: 120))
    }

    func testPromptAndFiled() throws {
        var m = Recordings.Meta(id: "x", kind: .call, started: Date(timeIntervalSince1970: 1_795_000_000), device: "d")
        m.duration = 65
        let t = Recordings.Transcript(language: "en", engine: "e", segments: [.init(start: 3, end: 4, text: "Hello")])
        let s = Recordings.prompt(meta: m, transcript: t, subjects: [.init(id: "econ", name: "Economics", kind: "class")], event: "Econ IA check-in", today: "2026-11-21")
        XCTAssertTrue(s.contains("a video call"))
        XCTAssertTrue(s.contains("1:05 long"))
        XCTAssertTrue(s.contains("- econ: Economics (class)"))
        XCTAssertTrue(s.contains("The calendar had this at that time: Econ IA check-in."))
        XCTAssertTrue(s.hasSuffix("Transcript:\n[0:03] Hello"))
        let f = Recordings.Filed(accepted: "t", device: "iPhone", subject: "econ", tasks: [(id: "k1", file: "classes/econ/tasks.yaml")], teaching: "classes/econ/teaching.md", teachingBefore: "")
        XCTAssertEqual(Recordings.Filed(json: try JSONValue.parse(f.json.text)), f)
    }

    func testPinsRoundTripAndPrompt() throws {
        var m = Recordings.Meta(id: "x", kind: .lesson, started: Date(timeIntervalSince1970: 1_795_000_000), device: "d")
        m.pins = [.init(at: 75, kind: "lost"), .init(at: 310, kind: "exam", by: "auto", said: "This comes up every year.", picture: "pictures/0310.jpg")]
        let back = try XCTUnwrap(Recordings.Meta(json: try JSONValue.parse(m.json.text)))
        XCTAssertEqual(back.pins, m.pins)
        XCTAssertNil(Recordings.Meta(id: "y", kind: .meeting, started: Date(), device: "d").json["pins"], "no pins, no key")
        let s = Recordings.prompt(meta: m, transcript: .init(language: "en", engine: "e", segments: []), subjects: [], event: nil, today: "2026-11-21")
        XCTAssertTrue(s.contains("- [1:15] lost (pinned by the user)\n- [5:10] exam (found): \"This comes up every year.\""), s)
        XCTAssertEqual(Recordings.pinKind(of: "OK so this WILL come up — it comes up every year"), "exam")
        XCTAssertNil(Recordings.pinKind(of: "Let's start."))
    }

    /// A board written on during a recording of Recordings: its timing reaches the recording's sound, the recording lists the board,
    /// and the notes typed (and the words typed on the board) go to Claude.
    func testBoardsAndNotesOfARecording() throws {
        let r = BoardRecording.linked(id: "b7", board: "notebooks/Chem/Lesson 3.board", recording: "recordings/2026-12-05 0930 Class")
        XCTAssertEqual(r.file, "../../../recordings/2026-12-05 0930 Class/audio.m4a")
        var t = r
        t.markStroke("s1", at: 12.3)
        let back = try XCTUnwrap(BoardRecording.parse(t.text))
        XCTAssertEqual(back.recording, "recordings/2026-12-05 0930 Class")
        XCTAssertEqual(back.file, r.file)
        XCTAssertNil(BoardRecording.parse(BoardRecording(id: "old").text)?.recording, "a board's own recording has no folder")
        var m = Recordings.Meta(id: "x", kind: .lesson, started: Date(timeIntervalSince1970: 1_795_000_000), device: "d")
        m.boards = ["notebooks/Chem/Lesson 3.board"]
        XCTAssertEqual(try XCTUnwrap(Recordings.Meta(json: try JSONValue.parse(m.json.text))).boards, m.boards)
        XCTAssertNil(Recordings.Meta(id: "y", kind: .meeting, started: Date(), device: "d").json["boards"], "no boards, no key")
        let notes: [Recordings.Note] = [.init(at: 65, text: "Ask about Hess cycles"), .init(at: 130, text: "Redo Q4 of the worksheet", task: true)]
        let live: JSONValue = .object([("format", .string("nexus-live/1")), ("notes", .array(notes.map(\.json)))])
        XCTAssertEqual(Recordings.notes(live: try JSONValue.parse(live.text)), notes)
        XCTAssertEqual(Recordings.notesMarkdown(notes, kind: .lesson), "# Notes typed during the class\n\n- [1:05] Ask about Hess cycles\n- [2:10] [task] Redo Q4 of the worksheet\n")
        let c = try XCTUnwrap(Recordings.forClaude(live: live, boardWords: [(board: "Lesson 3", at: 70, text: "ΔH = Σ products − Σ reactants")]))
        XCTAssertTrue(c.contains("- [1:05] Ask about Hess cycles\n"), c)
        XCTAssertTrue(c.contains("Tasks the user wrote down or ticked as they were said (include each as a task, unless it is clearly someone else's):\n- Redo Q4 of the worksheet\n"), c)
        XCTAssertTrue(c.contains("- [1:10] Lesson 3: ΔH = Σ products − Σ reactants"), c)
        XCTAssertNil(Recordings.forClaude(live: nil))
        let s = Recordings.prompt(meta: m, transcript: .init(language: "en", engine: "e", segments: []), subjects: [], event: nil, today: "2026-12-05", extra: c)
        XCTAssertTrue(s.contains("Ask about Hess cycles") && s.hasSuffix("Transcript:\n(nothing was heard)"), s)
    }

    func testLivePinsFromHaiku() {
        let got = Recordings.parseLivePins("""
        Here: {"pins": [{"at": "12:04", "kind": "exam", "said": " They always ask this in Paper 2 "}, {"at": "1:00", "kind": "lost", "said": "x"},
        {"kind": "exam", "said": "no time"}, {"at": 30, "kind": "important", "said": ""}, {"at": 61.25, "kind": "homework", "said": "Sheet by Monday"}]}
        """)
        XCTAssertEqual(got, [.init(at: 724, kind: "exam", by: "auto", said: "They always ask this in Paper 2"), .init(at: 61.3, kind: "homework", by: "auto", said: "Sheet by Monday")])
        XCTAssertEqual(Recordings.parseLivePins("no idea"), [])
    }

    func testWavCutOffByAKillIsRepaired() {
        // what AVAudioRecorder leaves when the app is ended: sizes unwritten, a filler chunk before the sound, half a sample at the end
        func le32(_ v: UInt32) -> [UInt8] { [UInt8(v & 0xff), UInt8(v >> 8 & 0xff), UInt8(v >> 16 & 0xff), UInt8(v >> 24 & 0xff)] }
        func le16(_ v: UInt16) -> [UInt8] { [UInt8(v & 0xff), UInt8(v >> 8)] }
        var b: [UInt8] = Array("RIFF".utf8) + le32(0) + Array("WAVE".utf8)
        b += Array("fmt ".utf8)
        b += le32(16)
        b += le16(1)
        b += le16(1)
        b += le32(16_000)
        b += le32(32_000)
        b += le16(2)
        b += le16(16)
        b += Array("FLLR".utf8)
        b += le32(4)
        b += [0, 0, 0, 0]
        b += Array("data".utf8)
        b += le32(0)
        b += [UInt8](repeating: 7, count: 64_001)
        let fixed = WavRepair.repaired(Data(b))
        XCTAssertNotNil(fixed)
        let f = [UInt8](fixed ?? Data())
        XCTAssertEqual(f.count, b.count - 1, "the half sample goes")
        XCTAssertEqual(Array(f[4..<8]), le32(UInt32(f.count - 8)))
        XCTAssertEqual(Array(f[b.count - 64_001 - 4..<b.count - 64_001]), le32(64_000))
        XCTAssertEqual(WavRepair.seconds(fixed ?? Data()), 2)
        XCTAssertNil(WavRepair.repaired(Data(Array("RIFF".utf8) + le32(0) + Array("WAVE".utf8) + Array("data".utf8) + le32(0))), "no sound")
        XCTAssertNil(WavRepair.repaired(Data("not a wav".utf8)))
    }
}
