import XCTest
@testable import NexusCore

/// How Notifications sorts what came: the laptop's cases (nexus dev/unit-noticegroups.mjs), at the same fixed local time, then this
/// device's own log of what it told him.
final class NoticeGroupsTests: XCTestCase {
    private var count = 0

    private func at(_ h: Int, _ m: Int = 0, _ day: Int = 23) -> Double {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        return c.date(from: DateComponents(year: 2026, month: 12, day: day, hour: h, minute: m))!.timeIntervalSince1970 * 1000
    }
    private var now: Double { at(17, 50) }

    private func note(_ t: Double, _ kind: String, title: String? = nil, body: String = "", tasks: [String] = [], held: String? = nil,
                      actions: [String] = ["open"], acted: String? = nil) -> NoticeEntry {
        count += 1
        return NoticeEntry(nid: "n\(count)", at: t, kind: kind, title: title ?? kind, body: body, tasks: tasks, held: held, actions: actions, acted: acted)
    }

    private func groups(_ l: [NoticeEntry], _ modeOn: String? = nil) -> [NoticeGroups.Group] {
        NoticeGroups.catchUp(l, now: now, modeOn: modeOn).groups
    }

    func testWhatNeedsHim() {
        let asks: [NoticeEntry] = [
            note(at(9), "remind", tasks: ["T1"], actions: ["done"]), note(at(17, 45), "event", body: "in 10 min"),
            note(at(8), "event", body: "in 10 min"), note(at(10), "mail"), note(at(11), "deadline", tasks: ["T1"], actions: ["done"]),
            note(at(12), "deadline"), note(at(17, 0, 21), "call"), note(at(16), "message", acted: "Dismissed"),
        ]
        XCTAssertEqual(NoticeGroups.catchUp(asks, now: now).needs.map(\.kind), ["event", "deadline", "remind"],
                       "on top: a class not begun, a deadline with its task, a reminder; not one begun, answered or two days old")
        XCTAssertEqual(NoticeGroups.catchUp(asks, now: now) { $0.task == "T1" }.needs.map(\.kind), ["event"], "a task ticked elsewhere asks for nothing")
        let sends: [NoticeEntry] = [note(at(17, 49), "whatsapp", actions: ["waCancel"]), note(at(17, 20), "whatsapp", actions: ["waCancel"])]
        XCTAssertEqual(NoticeGroups.catchUp(sends, now: now).needs.count, 1, "a reply about to be sent can be stopped, an old one not")
        XCTAssertEqual(NoticeGroups.startsAt(note(at(9), "event", body: "in 1 h")), at(10), "an hour before")
        XCTAssertEqual(NoticeGroups.startsAt(note(at(9), "event", body: "Starts at 09:10 (in 10 min)")), at(9, 10), "this device's own words")
    }

    private func day() -> [NoticeEntry] {
        [note(at(9), "mail"), note(at(13), "mail", held: "Study"), note(at(13, 30), "call", held: "Study"),
         note(at(14), "focus", title: "Study is off: 2 things waited"), note(at(14, 5), "mail"), note(at(16), "mail", held: "Study"),
         note(at(17, 20), "mail"), note(at(20, 0, 22), "mail"), note(at(20, 0, 20), "mail")]
    }

    func testGroups() {
        let day = day()
        let (needs, g) = NoticeGroups.catchUp(day, now: now, modeOn: "Study")
        XCTAssertEqual(g.map(\.title), ["This evening", "While Study is on", "This afternoon", "While Study was on", "This morning", "Evening", "Sunday 20 December"],
                       "newest first, yesterday by its parts")
        XCTAssertEqual(g.map { NoticeGroups.tabOf($0.on, now: now) }, [.today, .today, .today, .today, .today, .yesterday, .earlier], "the tab each is read under")
        guard g.count == 7 else { return }
        XCTAssertEqual([g[3].came, g[3].needs], [2, 1], "a focus: how many, how many are on top")
        XCTAssertEqual([g[3].ended, g[3].from, g[3].to], [at(14), at(13), at(13, 30)], "and when it ended")
        XCTAssertEqual(day.count, needs.count + g.reduce(0) { $0 + $1.rows.count + $1.over.count }, "every notice is in one place, once")
        XCTAssertEqual(groups([note(at(1), "mail", held: "Sleep"), note(at(12), "mail", held: "Sleep")]).count, 2, "held far apart: two times")
        let over: [NoticeEntry] = [note(at(9), "mail", acted: "Made a task"), note(at(9), "remind", acted: "Snoozed 10 min"), note(at(9), "event"),
                                   note(at(9), "focus", title: "Study is off"), note(at(9), "event")]
        XCTAssertEqual(NoticeGroups.overWords(over), "1 made a task, 1 snoozed, 2 started, focus ended", "what became of them")
    }

    func testDayLine() throws {
        XCTAssertNil(NoticeGroups.dayLine([note(at(20, 0, 22), "mail")], now: now, columns: 30), "nothing today, no line")
        let day = day()
        let line = try XCTUnwrap(NoticeGroups.dayLine(day, now: now, columns: 30, groups: groups(day, "Study")))
        XCTAssertEqual([line.start, line.end], [at(9), now], "from the first notice to now")
        XCTAssertEqual(line.cols.reduce(0) { $0 + $1.list.count }, 6, "today only")
        XCTAssertEqual(line.spans.map(\.name), ["Study", "Study"], "with its focus times")
        XCTAssertTrue(line.cols.allSatisfy { $0.x > 0 && $0.x < 1 } && line.spans.allSatisfy { $0.x >= 0 && $0.x + $0.w <= 1.0001 }, "all of it on the line")
        let night: Double = at(0, 20)
        let early = try XCTUnwrap(NoticeGroups.dayLine([note(at(0, 10), "mail")], now: night, columns: 30))
        XCTAssertEqual([early.start, early.end], [at(0), at(4)], "just after midnight it is four hours long")
        XCTAssertEqual(try XCTUnwrap(early.nowAt), 1.0 / 12, accuracy: 0.001, "and now is not at its end")
        XCTAssertTrue(early.hours.allSatisfy { $0.x < 1.0 / 12 }, "no hour still to come over the word now")
        XCTAssertEqual(line.nowAt, 1)
        XCTAssertEqual(line.said, "6 came in since 9am")
        let past = try XCTUnwrap(NoticeGroups.dayLine([note(at(18, 20, 22), "mail"), note(at(19, 5, 22), "mail"), note(at(9), "mail")], now: now, columns: 30, day: "2026-12-22"))
        XCTAssertEqual([past.start, past.end], [at(16, 0, 22), at(20, 0, 22)], "another day ends on the hour after its last notice")
        XCTAssertEqual(past.cols.count, 2)
        XCTAssertNil(past.nowAt)
        XCTAssertEqual(past.hours.map(\.label), ["4pm", "5pm", "6pm", "7pm"])
        let late = try XCTUnwrap(NoticeGroups.dayLine([note(at(23, 30, 22), "mail")], now: now, columns: 30, day: "2026-12-22"))
        XCTAssertEqual([late.start, late.end], [at(20, 0, 22), at(0)], "never past midnight")
        XCTAssertEqual(late.said, "1 came in at 11:30pm")
        // an iPhone's 311 points: seven places of 44, the hours far enough apart to read
        let phone = try XCTUnwrap(NoticeGroups.dayLine(day, now: now, columns: 7, hours: 5, clear: 0.2))
        XCTAssertLessThanOrEqual(phone.cols.count, 7)
        XCTAssertLessThanOrEqual(phone.hours.count, 5)
        XCTAssertTrue(zip(phone.hours, phone.hours.dropFirst()).allSatisfy { $1.x - $0.x > 0.17 } && phone.hours.allSatisfy { $0.x < 0.8 })
    }

    func testTabs() {
        XCTAssertEqual(NoticeGroups.Tab.allCases.map(\.name), ["Today", "Yesterday", "Earlier"])
        XCTAssertEqual(NoticeGroups.Tab.allCases.map { NoticeGroups.came(day(), in: $0, now: now).count }, [6, 1, 1], "a focus's end card isn't counted")
        // a focus over midnight is read on the day it ended
        let g = groups([note(at(23, 0, 22), "mail", held: "Sleep"), note(at(1), "mail", held: "Sleep")])
        XCTAssertEqual(g.map(\.on), ["2026-12-23"])
    }

    func testWhatClaudeDid() {
        XCTAssertEqual(NoticeGroups.didWords(["task", "reply", "task"]), "Today Claude added two tasks and drafted one reply.")
        XCTAssertEqual(NoticeGroups.didWords(["date"]), "Today Claude did one thing.")
        XCTAssertEqual(NoticeGroups.didWords(["task", "reply", "date", "date"]), "Today Claude added one task, drafted one reply and did two other things.")
        XCTAssertEqual(NoticeGroups.didWords([]), "")
    }

    // MARK: this device's log

    private func planned(_ nid: String, _ t: Double) -> NoticeEntry { NoticeEntry(nid: nid, at: t, kind: "remind", title: nid, tasks: ["T1"], source: "plan") }

    func testPlanningAgainReplacesOnlyWhatHasNotCome() {
        var log = NoticeLog()
        log.plan([planned("a", at(9)), planned("b", at(12))], source: "plan", now: at(8))
        log.add(NoticeEntry(nid: "a:snooze", at: at(11), kind: "remind", title: "a", source: "snooze"))
        XCTAssertEqual(log.came(at(8)), [], "nothing has come yet")
        XCTAssertEqual(log.came(at(10)).map(\.nid), ["a"], "a came when its time passed")
        // b moved to 15:00; a second plan says nothing of a, which came
        log.plan([planned("b", at(15))], source: "plan", now: at(10))
        XCTAssertEqual(log.came(at(16)).map(\.nid), ["b", "a:snooze", "a"], "one b, at its new time, and the snoozed one is left alone")
        // the same notice told again later is a second one
        log.plan([planned("a", at(17))], source: "plan", now: at(16))
        XCTAssertEqual(log.came(at(18)).filter { $0.nid == "a" }.count, 2)
        XCTAssertEqual(log.latest(nid: "a", now: at(16))?.at, at(9), "a press is about the one that came")
    }

    func testPressClearAndCap() {
        var log = NoticeLog(entries: [planned("a", at(9)), planned("b", at(12))])
        let a = log.entries[0]
        log.act(a.id, "Done")
        XCTAssertEqual(log.entries[0].acted, "Done")
        let later = a.again(at: at(9, 10)).again(at: at(9, 20))
        XCTAssertEqual(later.nid, "a:snooze", "snoozed twice is still one id")
        XCTAssertNil(later.acted)
        let gone = log.clear(at(10))
        XCTAssertEqual(gone.map(\.nid), ["a"])
        XCTAssertEqual(log.entries.map(\.nid), ["b"], "what is still to come stays")
        for n in gone { log.add(n) }
        XCTAssertEqual(log.came(at(13)).map(\.nid), ["b", "a"], "Undo")

        var many = NoticeLog(entries: (0..<400).map { planned("m\($0)", at(9) + Double($0) * 1000) } + [planned("old", at(9, 0, 5)), planned("next", at(20))])
        many.trim(now)
        XCTAssertEqual(many.came(now).count, NoticeLog.most)
        XCTAssertEqual(many.came(now).first?.nid, "m399", "the newest are kept")
        XCTAssertTrue(many.entries.contains { $0.nid == "next" } && !many.entries.contains { $0.nid == "old" })
    }

    func testButtonsAreTheLaptops() {
        XCTAssertEqual(NoticeEntry.actions(kind: "deadline", tasks: 1), ["done", "snooze", "open"])
        XCTAssertEqual(NoticeEntry.actions(kind: "deadline", tasks: 3), ["open", "snooze"])
        XCTAssertEqual(NoticeEntry.actions(kind: "event", tasks: 0), ["open", "snooze"])
        XCTAssertEqual(NoticeEntry.actions(kind: "claude", tasks: 0), ["open"])
    }

    func testWhatAModeLetsThrough() {
        XCTAssertEqual(FocusWords.through(kinds: ["Calendar", "Calls", "My reminders"], people: [], chats: false),
                       "Calendar, calls and your reminders come through, the rest comes quietly.")
        XCTAssertEqual(FocusWords.through(kinds: ["Calls"], people: ["Mailin"], chats: true), "Calls, Mailin and the chats you follow come through, the rest comes quietly.")
        XCTAssertEqual(FocusWords.through(kinds: ["Mail"], people: [], chats: false), "Mail comes through, the rest comes quietly.")
        XCTAssertEqual(FocusWords.through(kinds: [], people: [], chats: false), "Everything comes quietly.")
    }
}
