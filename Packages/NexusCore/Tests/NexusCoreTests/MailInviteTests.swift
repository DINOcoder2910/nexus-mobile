import XCTest
@testable import NexusCore

/// An invitation in a mail (MailInvite): how the mail's and the G14's answers read, which event it is, and what it clashes with, by the
/// laptop's rules (nexus desktop/backend/src/cal/invite.rs).
final class MailInviteTests: XCTestCase {
    private typealias Start = MailInvite.Start
    private typealias Mine = MailInvite.Mine
    private typealias Busy = MailInvite.Busy
    private let today = "2026-12-01"

    private func ask(_ uid: String = "u1", day: String = "2026-12-11", time: String = "11:30", rid: Start? = nil) -> MailInvite.Ask {
        MailInvite.Ask(title: "Shortlist", day: day, time: time, end: "12:30", uid: uid, rid: rid)
    }
    private func mine(_ uid: String, _ title: String, _ day: String, _ time: String, orig: Start? = nil, answers: Bool = true) -> Mine {
        Mine(uid: uid, title: title, start: Start(day: day, time: time), endDay: day, orig: orig, answers: answers)
    }

    func testTheMailsInvitation() throws {
        func convo(_ invite: String) throws -> MailBox.Message {
            let v = try JSONValue.parse(#"{"id":"t","messages":[{"id":"m","from":"Ada","invite":\#(invite)}]}"#)
            return try XCTUnwrap(MailBox.conversation(v)?.messages.first)
        }
        let full = try convo(#"{"title":"Shortlist","day":"2026-12-11","time":"11:30","end":"12:30","place":"Room 4","cancelled":false,"uid":"u1","rid":{"day":"2026-12-10","time":"11:00"},"stamp":"2026-12-01T10:00:00Z"}"#)
        XCTAssertEqual(full.invite?.place, "Room 4")
        XCTAssertEqual(full.invite?.rid, Start(day: "2026-12-10", time: "11:00"))
        // what goes to the G14 is what the mail said, with the conversation
        let sent = JSONValue.object(try XCTUnwrap(full.invite).args(thread: "t"))
        XCTAssertEqual(MailInvite.Ask(sent), full.invite)
        XCTAssertEqual(sent["thread"]?.string, "t")
        // an older G14: no uid, rid or stamp
        let old = try convo(#"{"title":"Shortlist","day":"2026-12-11","time":"","end":"","place":"","cancelled":true}"#)
        XCTAssertEqual(old.invite, MailInvite.Ask(title: "Shortlist", day: "2026-12-11", cancelled: true))
        XCTAssertNil(try convo("null").invite)
    }

    func testTheG14sAnswer() throws {
        let at = try XCTUnwrap(MailInvite.At(JSONValue.parse(#"{"event":{"id":"g|me|a","title":"Shortlist","day":"2026-12-12","myStatus":"tentative","recurring":true,"seriesId":"s"},"answer":true,"when":{"day":"2026-12-12","time":"09:00","end":"10:00"},"was":{"day":"2026-12-11","time":"11:30"},"clash":null,"clear":true,"lookup":false}"#)))
        XCTAssertEqual(at.event?.myStatus, "tentative")
        XCTAssertEqual(at.event?.repeats, true)
        XCTAssertTrue(at.answer)
        XCTAssertEqual(MailInvite.whenWords(at.when, end: at.end), "Sat 12 Dec · 9am–10am")
        XCTAssertEqual(MailInvite.wasWords(at.was, now: at.when), "Moved: was Fri 11 Dec, 11:30am")
        XCTAssertEqual(MailInvite.wasWords(Start(day: "2026-12-12", time: "08:00"), now: at.when), "Moved: was 8am")
        let none = try XCTUnwrap(MailInvite.At(JSONValue.parse(#"{"event":null,"answer":false,"when":{"day":"2026-12-12","time":"","end":""},"was":null,"lookup":true}"#)))
        XCTAssertNil(none.event)
        XCTAssertTrue(none.lookup)
        XCTAssertEqual(MailInvite.whenWords(none.when, end: none.end), "Sat 12 Dec")
        XCTAssertNil(MailInvite.At(.null))
    }

    func testTheUidFindsItThenTheOnlyOneWithThatStartAndTitle() {
        XCTAssertEqual(MailInvite.find(ask(), in: [mine("u2", "Shortlist", "2026-12-11", "11:30"), mine("u1", "Renamed", "2026-12-12", "09:00")], today: today), 1)
        XCTAssertEqual(MailInvite.find(ask(), in: [mine("x", " shortlist ", "2026-12-11", "11:30"), mine("y", "Shortlist", "2026-12-11", "12:30")], today: today), 0)
        XCTAssertNil(MailInvite.find(ask(), in: [mine("x", "Shortlist", "2026-12-11", "11:30"), mine("y", "Shortlist", "2026-12-11", "11:30")], today: today))
        // in two of his calendars: the one he can answer
        XCTAssertEqual(MailInvite.find(ask(), in: [mine("u1", "Shortlist", "2026-12-11", "11:30", answers: false), mine("u1", "Shortlist", "2026-12-11", "11:30")], today: today), 1)
        // no UID from an older G14 never matches an event without one
        XCTAssertNil(MailInvite.find(ask(""), in: [mine("", "Other", "2026-12-11", "11:30")], today: today))
    }

    func testADayOfASeries() {
        func day(_ d: String, _ orig: String, _ time: String = "10:00") -> Mine { mine("w", "Weekly", d, time, orig: Start(day: orig, time: "10:00")) }
        let all = [day("2026-11-24", "2026-11-24"), day("2026-12-02", "2026-12-01", "15:00"), day("2026-12-08", "2026-12-08")]
        XCTAssertEqual(MailInvite.find(ask("w", day: "2026-12-02", time: "15:00", rid: Start(day: "2026-12-01", time: "10:00")), in: all, today: today), 1)
        XCTAssertNil(MailInvite.find(ask("w", day: "2026-12-15", time: "10:00", rid: Start(day: "2026-12-15", time: "10:00")), in: all, today: today))
        XCTAssertEqual(MailInvite.find(ask("w", day: "2026-11-24", time: "10:00"), in: all, today: today), 1)
        XCTAssertEqual(MailInvite.find(ask("w", day: "2026-12-05", time: "10:00"), in: all, today: today), 2)
        XCTAssertEqual(MailInvite.find(ask("w", day: "2026-12-20", time: "10:00"), in: all, today: today), 2)
    }

    func testUidsAsTheyAreCompared() {
        XCTAssertEqual(MailInvite.uidKey(" abc@google.com "), "abc@google.com")
        XCTAssertEqual(MailInvite.uidKey("abc@google.com/RID=588168000"), "abc@google.com")
        let head = "040000008200E00074C5B7101A82E008"
        let tail = String(repeating: "0", count: 40) + "AB12"
        XCTAssertEqual(MailInvite.uidKey(head + "07EA0C0B" + tail), MailInvite.uidKey((head + "00000000" + tail).lowercased()))
        let inner = "abc@x.example".utf8.map { String(format: "%02X", $0) }.joined()
        XCTAssertEqual(MailInvite.uidKey(head + String(repeating: "0", count: 48) + "7643616C2D55696401000000" + inner + "00"), "abc@x.example")
    }

    func testWhatItClashesWith() {
        let a = ask()
        func line(_ busy: [Busy], calendars: Bool = true) -> String? { MailInvite.clashLine(a, time: "11:30", end: "12:30", busy: busy, calendars: calendars)?.words }
        // touching at either end isn't a clash
        XCTAssertEqual(line([Busy(title: "Before", start: 660, end: 690), Busy(title: "After", start: 750, end: 800)]), "Nothing else then")
        XCTAssertEqual(line([Busy(title: "Late", start: 740, end: 800), Busy(title: "Physics", start: 660, end: 720)]), "Clashes with Physics, 11am to 12pm and 1 more")
        XCTAssertEqual(line([Busy(title: "Physics", start: 700, end: 705)], calendars: false), "Clashes with Physics, 11:40am to 11:45am")
        // without the calendars it can't say there is nothing
        XCTAssertNil(line([], calendars: false))
        // a whole day, or a cancelled one
        XCTAssertNil(MailInvite.clashLine(a, time: "", end: "", busy: [Busy(title: "P", start: 0, end: 900)], calendars: true))
        var off = a
        off.cancelled = true
        XCTAssertNil(MailInvite.clashLine(off, time: "11:30", end: "12:30", busy: [Busy(title: "P", start: 0, end: 900)], calendars: true))
        // no end is a moment; an end before the start is the next day's
        XCTAssertEqual(MailInvite.until(600, nil), 601)
        XCTAssertEqual(MailInvite.until(600, 600), 601)
        XCTAssertEqual(MailInvite.until(1380, 30), 1440)
    }

    func testItNeverClashesWithItself() {
        let a = ask()
        XCTAssertTrue(MailInvite.isItself(" SHORTLIST", at: 690, ask: a, time: "11:30", found: nil))
        XCTAssertTrue(MailInvite.isItself("Renamed", at: 690, ask: a, time: "11:30", found: "Renamed"))
        XCTAssertFalse(MailInvite.isItself("Shortlist", at: 700, ask: a, time: "11:30", found: nil))
        XCTAssertFalse(MailInvite.isItself("Lunch", at: 690, ask: a, time: "11:30", found: "Renamed"))
    }

    func testOverAndWords() {
        let w = Start(day: "2026-12-11", time: "11:30")
        XCTAssertFalse(MailInvite.isOver(w, end: "12:30", day: "2026-12-11", minute: 749))
        XCTAssertTrue(MailInvite.isOver(w, end: "12:30", day: "2026-12-11", minute: 750))
        XCTAssertTrue(MailInvite.isOver(w, end: "12:30", day: "2026-12-12", minute: 0))
        XCTAssertFalse(MailInvite.isOver(Start(day: "2026-12-11", time: ""), end: "", day: "2026-12-11", minute: 1439))
        XCTAssertEqual(MailInvite.said("tentative", "Shortlist"), "Maybe for \"Shortlist\"")
    }
}
