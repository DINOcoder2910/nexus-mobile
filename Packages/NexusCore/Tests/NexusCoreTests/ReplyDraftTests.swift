import XCTest
@testable import NexusCore

/// May the reply Claude drafted be sent from Claude › Today, and if not, why (ReplyDraft). Every person here is made up.
final class ReplyDraftTests: XCTestCase {
    private func msg(_ id: String, mine: Bool = false, draft: Bool = false, at: Double, files: [MailBox.Attachment] = []) -> MailBox.Message {
        MailBox.Message(id: id, from: mine ? "Me" : "Ms Rao", fromAddr: mine ? "me@example.com" : "rao@school.example", mine: mine, to: "", cc: "",
                        replyTo: "", subject: "Monday", messageId: "", references: "", at: at, text: "", draft: draft, attachments: files)
    }
    private func talk(_ m: [MailBox.Message]) -> MailBox.Conversation {
        MailBox.Conversation(id: "t1", subject: "Monday", labels: [], starred: false, messages: m, link: "")
    }
    private func draft(_ change: (inout MailBox.Draft) -> Void = { _ in }) -> MailBox.Draft {
        var d = MailBox.Draft(kind: .draft)
        d.draftId = "r1"; d.to = "rao@school.example"; d.subject = "Re: Monday"; d.body = "Monday works, thank you!"
        change(&d)
        return d
    }
    private var waiting: MailBox.Conversation { talk([msg("a", at: 10), msg("b", mine: true, draft: true, at: 20)]) }

    private func why(_ v: ReplyDraft.Verdict) -> String { if case .no(let w) = v { return w }; return "\(v)" }
    private func ask(_ c: MailBox.Conversation, onWay: Bool = false, files: Int = 0, _ d: MailBox.Draft?, shown: MailBox.Draft? = nil) -> ReplyDraft.Verdict {
        ReplyDraft.verdict(c, since: 15, onWay: onWay, files: files, draft: d, shown: shown)
    }

    func testADraftThatWaitsMaySend() {
        XCTAssertEqual(ReplyDraft.message(waiting), "b")
        XCTAssertEqual(ask(waiting, draft()), .ready)
        XCTAssertEqual(ask(waiting, draft(), shown: draft()), .ready)
    }

    func testAnyChangeSinceItWasShownStopsIt() {
        let changes: [(inout MailBox.Draft) -> Void] = [
            { $0.to = "someone@else.example" }, { $0.cc = "x@else.example" }, { $0.bcc = "x@else.example" },
            { $0.subject = "Other" }, { $0.body += " Really." }, { $0.draftId = "r2" },
        ]
        for c in changes { XCTAssertEqual(ask(waiting, draft(c), shown: draft()), .changed) }
    }

    func testWhatIsNeverSentFromHere() {
        XCTAssertTrue(why(ask(waiting, draft { $0.to = " , " })).hasPrefix("Nobody is in To"))
        XCTAssertTrue(why(ask(waiting, draft { $0.to = "Ms Rao" })).contains("isn’t an email address"))
        XCTAssertTrue(why(ask(waiting, draft { $0.body = "\n" })).contains("no words"))
        XCTAssertTrue(why(ask(waiting, files: 1, draft())).contains("file"))
        XCTAssertTrue(why(ask(waiting, draft { $0.files = [MailBox.File(name: "a.pdf", type: "", data: Data())] })).contains("file"))
        let pdf = MailBox.Attachment(id: "x", name: "a.pdf", size: 1, mime: "application/pdf")
        XCTAssertTrue(why(ask(talk([msg("b", mine: true, draft: true, at: 20, files: [pdf])]), draft())).contains("file"))
        XCTAssertTrue(why(ask(waiting, nil)).contains("can’t be read"))
        XCTAssertTrue(why(ask(waiting, draft { $0.draftId = "" })).contains("can’t be read"))
        XCTAssertTrue(why(ask(waiting, onWay: true, draft())).contains("on its way"))
    }

    func testWhatCameAfterIt() {
        let newer = talk([msg("b", mine: true, draft: true, at: 20), msg("c", at: 30)])
        XCTAssertNil(ReplyDraft.message(newer))
        XCTAssertTrue(why(ask(newer, draft())).hasPrefix("A newer mail"))
        // the draft listed last though a mail came after it
        XCTAssertTrue(why(ask(talk([msg("c", at: 30), msg("b", mine: true, draft: true, at: 20)]), draft())).hasPrefix("A newer mail"))
        XCTAssertEqual(ask(talk([msg("a", at: 10), msg("s", mine: true, at: 25)]), nil), .answered)
        // his own mail from before Claude drafted is no answer
        XCTAssertTrue(why(ask(talk([msg("s", mine: true, at: 5)]), nil)).contains("isn’t waiting"))
        XCTAssertTrue(why(ask(talk([]), nil)).contains("nothing in it"))
    }

    func testTheWordsAndWhoItGoesTo() {
        XCTAssertEqual(ReplyDraft.words("Yes, see you then.\n\nOn Mon, 7 Dec 2026, Ms Rao wrote:\n> Does Monday work?"), "Yes, see you then.")
        XCTAssertEqual(ReplyDraft.words("On Monday I can.\nThanks"), "On Monday I can.\nThanks")
        XCTAssertEqual(ReplyDraft.goesTo(draft(), in: waiting), "To Ms Rao (rao@school.example)")
        XCTAssertEqual(ReplyDraft.goesTo(draft { $0.to = "new@else.example"; $0.cc = "Ben <ben@example.com>" }, in: waiting), "To new@else.example, cc Ben (ben@example.com)")
    }

    func testTheHeadingAChatStandsUnder() {
        // 2026-12-30 is a Wednesday
        let today = "2026-12-30"
        XCTAssertEqual(ChatDays.group("2026-12-31", today: today), "Today")
        XCTAssertEqual(ChatDays.group("2026-12-30", today: today), "Today")
        XCTAssertEqual(ChatDays.group("2026-12-29", today: today), "Yesterday")
        XCTAssertEqual(ChatDays.group("2026-12-28", today: today), "Earlier this week")
        XCTAssertEqual(ChatDays.group("2026-12-27", today: today), "Last week")
        XCTAssertEqual(ChatDays.group("2026-12-21", today: today), "Last week")
        XCTAssertEqual(ChatDays.group("2026-12-20", today: today), "December")
        XCTAssertEqual(ChatDays.group("2025-11-02", today: today), "November 2025")
        XCTAssertEqual(ChatDays.questions(1), "1 question")
    }
}
