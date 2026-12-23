import XCTest
@testable import NexusCore

/// An opened recording as one line: the numbers are what the laptop's RecTrack.tsx gives for the same words.
final class RecordingTrackTests: XCTestCase {
    typealias T = RecordingTrack
    let ps: [T.Para] = [
        .init(start: 2, text: "Thanks for coming in. So you wanted to talk about the counsellor letter?", who: "Ms Rivera"),
        .init(start: 10, text: "Yes, I need it for the Common App, ideally before the end of the month.", who: "You"),
        .init(start: 17, text: "That's fine. Send me your activities list and a short paragraph on your essay by Friday, and I'll have it done for the twenty-eighth.", who: "Ms Rivera"),
        .init(start: 31, text: "Great, I'll send both on Friday.", who: "You"),
    ]

    func testVoices() {
        XCTAssertEqual(T.voices(ps, subject: "amber"), [.init(who: "Ms Rivera", percent: 64, tint: nil), .init(who: "You", percent: 36, tint: "violet")])
        XCTAssertEqual(T.voices([.init(start: 0, text: "a line with no voice")], subject: nil), [])
    }

    func testBars() {
        let bars = T.bars(ps, total: 36)
        XCTAssertEqual(bars.count, 150)
        let got = bars.prefix(44).map { ($0.who.map { String($0.prefix(1)) } ?? "-") + String(format: "%.3f", $0.height) }.joined(separator: " ")
        XCTAssertEqual(got, "-0.000 -0.000 -0.000 -0.000 -0.000 -0.000 -0.000 -0.000 M0.942 M0.220 M0.731 M0.220 M0.220 M0.942 M0.220 M0.220 M0.731 M0.220 M0.637 M0.220 M0.220 M0.731 M0.220 M0.942 M0.220 M0.220 M0.637 M0.220 M0.810 M0.220 M0.220 M0.879 M0.220 M0.731 M0.220 M0.220 M1.000 M0.220 M0.220 M1.000 M0.220 M0.810 Y0.220 Y0.515")
        XCTAssertTrue(T.bars([], total: 600).allSatisfy { $0.who == nil && $0.height == 0 })
    }

    func testHeardWhereMostOfItsWordsAre() {
        let ix = T.Index(ps)
        XCTAssertEqual(ix.heardAt("Send the activities list and a paragraph by Friday"), 17)
        XCTAssertNil(ix.heardAt("The letter is done by the 28th"), "never guessed")
        XCTAssertNil(ix.heardAt("Friday essay"), "two words are too few")
    }

    func testLengthAndWhatIsSaid() {
        XCTAssertEqual(T.length(36.8, ps), 36)
        XCTAssertEqual(T.length(20, ps, marks: [50]), 50)
        XCTAssertEqual(T.length(0, []), 1)
        let starts = ps.map(\.start)
        XCTAssertNil(T.said(at: 0, starts: starts))
        XCTAssertEqual(T.said(at: 16, starts: starts), 2, "a second's grace, as the laptop's")
        XCTAssertEqual(T.said(at: 900, starts: starts), 3)
    }

    /// Two pins never share a finger's width, and one at the very end stays whole inside the line.
    func testPinsJoinUnderAFinger() {
        let marks = [2810.0, 310, 1505, 2860, 3].enumerated().map { T.Mark(id: "\($0)", kind: .task, at: $1, label: "", text: "") }
        let phone = T.pins(marks, total: 2940, width: 330)
        XCTAssertEqual(phone.map { $0.marks.map(\.id) }, [["4", "1"], ["2"], ["0", "3"]])
        XCTAssertEqual(phone.first?.x, 22); XCTAssertEqual(phone.last?.x, 308)
        XCTAssertEqual(T.pins(marks, total: 2940, width: 900).map { $0.marks.count }, [1, 1, 1, 2])
        for w in stride(from: 60.0, to: 1200, by: 37) {
            let x = T.pins(marks, total: 2940, width: w).map(\.x)
            for (a, b) in zip(x, x.dropFirst()) { XCTAssertGreaterThanOrEqual(b - a, 44) }
        }
    }

    func testMarksAndAccept() {
        var p = Recordings.Proposal(title: "Letter", subject: nil, people: [], speakers: [:], summary: "", decisions: ["Said", "Not found"],
                                    tasks: [.init(title: "Send the list", due: nil, at: 17), .init(title: "No time", due: nil)],
                                    dates: [.init(what: "Ready", date: "2026-12-28")], model: "m", made: "", waiting: [.init(title: "Write it", who: "Ms Rivera", due: nil, at: 17)])
        let pic = Recordings.Picture(file: "pictures/0010.jpg", at: 10)
        let rows = [T.MomentRow(at: 10, kind: "lost", text: "x", picture: "pictures/0010.jpg")]
        func ids() -> [String] { T.marks(p, moments: rows, pictures: [pic], heard: ["Said": 31]).map(\.id) }
        XCTAssertEqual(ids(), ["task:0", "wait:0", "decision:0", "moment:0"], "no time, no pin; a moment's picture is not pinned twice")
        XCTAssertEqual(T.untimed(p), ["Said", "Not found", "Ready"])
        XCTAssertEqual(T.acceptWords(p, subject: false), "Accept and add 2 tasks")
        p.waiting[0].take = true
        p.tasks[0].take = false
        XCTAssertEqual(ids().first, "wait:0", "a task left out has no pin")
        XCTAssertEqual(T.acceptWords(p, subject: false), "Accept and add 1 task and 1 waiting on Ms Rivera")
        p.waiting[0].take = false; p.tasks[1].take = false
        XCTAssertEqual(T.acceptWords(p, subject: true), "Accept")
    }
}
