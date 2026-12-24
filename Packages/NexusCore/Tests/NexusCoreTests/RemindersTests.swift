import XCTest
@testable import NexusCore

/// The notices scheduled ahead: the laptop's calm rules (one deadline digest a day, key dates early, a notice before a planned time).
final class RemindersTests: XCTestCase {
    var dir: URL!
    let today = "2030-01-07"

    override func setUpWithError() throws {
        let src = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil)).appendingPathComponent("data-vault")
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("nexus-remind-\(UUID().uuidString)")
        try FileManager.default.copyItem(at: src, to: dir)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    @discardableResult
    private func add(_ title: String, due: String? = nil, plan: [PlanEntry] = [], key: Bool = false) throws -> String {
        let s = DataFolder.load(dir)
        return try TaskEditor(root: dir).add(title: title, to: "inbox.yaml", due: due, plan: plan, key: key, in: s, today: today).1
    }

    func testOneDigestADayWithTodayTomorrowAndKeyDates() throws {
        try add("Physics lab report", due: today)
        try add("Spanish oral", due: Days.add(today, 1), key: true)
        try add("EE draft", due: Days.add(today, 3), key: true)
        let r = Reminders.plan(DataFolder.load(dir), today: today, nowMinute: 7 * 60, settings: ReminderSettings())
        let first = try XCTUnwrap(r.first)
        XCTAssertEqual(first.id, "dl:\(today)")
        XCTAssertEqual(first.minute, 8 * 60 + 30)
        XCTAssertEqual(first.title, "3 deadlines: 1 today, 1 tomorrow, 1 key date ahead")
        XCTAssertEqual(first.body, "Today: Physics lab report\nTomorrow: ★ Spanish oral\nKey dates: EE draft in 3 days")
        // each deadline once on this device: the oral was in today's (as tomorrow), the EE draft's key date too, then once more
        // the day before it is due (the laptop's dk: then dl:), so no digest on the 2nd day and none on the 4th
        XCTAssertEqual(r.filter { $0.kind == .deadline }.map(\.day), [today, Days.add(today, 2)])
        XCTAssertEqual(r[0].keys.count, 3)
        // a digest already shown here is not told again when the notices are worked out after it
        let later = Reminders.plan(DataFolder.load(dir), today: Days.add(today, 1), nowMinute: 7 * 60, settings: ReminderSettings(), told: Set(r[0].keys))
        XCTAssertEqual(later.filter { $0.kind == .deadline }.map(\.day), [Days.add(today, 2)])
    }

    func testAPlanAfterMidnightIsTheNightAfter() throws {
        try add("Night revision", plan: [PlanEntry(day: today, time: "00:30")])
        let r = Reminders.plan(DataFolder.load(dir), today: today, nowMinute: 20 * 60, settings: ReminderSettings(), dayStartHour: 4)
        XCTAssertEqual(r.map(\.id), ["pl:\(Days.add(today, 1)) 00:30"])
        XCTAssertEqual(r[0].day, Days.add(today, 1))
        XCTAssertEqual(r[0].minute, 20)
        // just after midnight, on the clock's next day, it is still coming
        let late = Reminders.plan(DataFolder.load(dir), today: Days.add(today, 1), nowMinute: 5, settings: ReminderSettings(), dayStartHour: 4)
        XCTAssertEqual(late.map(\.id), ["pl:\(Days.add(today, 1)) 00:30"])
    }

    func testATasksOwnReminderComesAtItsTime() throws {
        let id = try add("Email Ms Settle", due: Days.add(today, 1))
        let file = dir.appendingPathComponent("inbox.yaml")
        var text = try String(contentsOf: file, encoding: .utf8)
        text = text.replacingOccurrences(of: "title: Email Ms Settle", with: "title: Email Ms Settle\n    remind: ['\(today) 18:00', 'not a time']")
        try text.write(to: file, atomically: true, encoding: .utf8)
        let s = DataFolder.load(dir)
        XCTAssertEqual(s.tasks[id]?.remind, ["\(today) 18:00"])
        var settings = ReminderSettings()
        settings.deadlines = false
        let r = Reminders.plan(s, today: today, nowMinute: 9 * 60, settings: settings)
        XCTAssertEqual(r.map(\.id), ["rm:\(id):\(today) 18:00"])
        XCTAssertEqual(r[0].kind, .remind)
        XCTAssertEqual(r[0].minute, 18 * 60)
        XCTAssertEqual(r[0].body, "Reminder · due tomorrow")
        XCTAssertTrue(Reminders.plan(s, today: today, nowMinute: 18 * 60 + 1, settings: settings).isEmpty, "past: not scheduled again")
    }

    func testTodaysDigestIsLeftOutOnceItsTimeHasPassed() throws {
        try add("Physics lab report", due: today)
        let r = Reminders.plan(DataFolder.load(dir), today: today, nowMinute: 9 * 60, settings: ReminderSettings())
        XCTAssertTrue(r.isEmpty)
    }

    func testPlannedTimesAreGroupedAndComeBeforeTheStart() throws {
        try add("Read chapter 4", plan: [PlanEntry(day: today, time: "14:00")])
        try add("Past papers", plan: [PlanEntry(day: today, time: "14:00")])
        try add("Gym", plan: [PlanEntry(day: Days.add(today, 1), time: "07:00")])
        try add("No time", plan: [PlanEntry(day: today)])
        let r = Reminders.plan(DataFolder.load(dir), today: today, nowMinute: 10 * 60, settings: ReminderSettings())
        XCTAssertEqual(r.map(\.id), ["pl:\(today) 14:00", "pl:\(Days.add(today, 1)) 07:00"])
        XCTAssertEqual(r[0].minute, 13 * 60 + 50)
        XCTAssertEqual(r[0].title, "2 things start at 14:00")
        XCTAssertEqual(r[0].taskIds.count, 2)
        XCTAssertEqual(r[1].title, "Gym")
        XCTAssertEqual(r[1].body, "Starts at 07:00 (in 10 min)")
    }

    /// A linked event that begins: Start timer for its task, once, for this day's event only (the laptop's notify.rs test).
    func testALinkedEventsStartOffersItsTasksTimer() throws {
        let lab = try add("Lab report"), other = try add("Slides"), script = try add("Script"), prep = try add("Prepare for Club")
        let link = { (id: String, l: String) in
            let file = self.dir.appendingPathComponent(DataFolder.load(self.dir).tasks[id]!.file)
            var text = try String(contentsOf: file, encoding: .utf8)
            let at = try XCTUnwrap(text.range(of: "id: \(id)"))
            text.insert(contentsOf: "\n    event: \(l)", at: at.upperBound)
            try text.write(to: file, atomically: true, encoding: .utf8)
        }
        try link(lab, "{id: abc, title: Lab session, day: \(today)}")
        try link(other, "{title: Talk, day: \(today)}")
        try link(script, "{title: Talk, day: \(today)}")
        try link(prep, "{title: Club, day: \(today)}")
        let s = DataFolder.load(dir)
        XCTAssertEqual(s.tasks[lab]?.event?.id, "abc")
        let next = Days.add(today, 1)
        let events = [ReminderEvent(id: "a", title: "Lab, moved", day: today, minute: 10 * 60, hasAlarm: true, uid: "abc@google.com"),
                      ReminderEvent(id: "b", title: "Lab session", day: next, minute: 10 * 60, hasAlarm: true, uid: "abc@google.com"),
                      ReminderEvent(id: "c", title: "Talk", day: today, minute: 12 * 60, hasAlarm: true, uid: "t"),
                      ReminderEvent(id: "d", title: "Club", day: today, minute: 14 * 60, hasAlarm: true, uid: "c")]
        var settings = ReminderSettings()
        let r = Reminders.plan(s, today: today, nowMinute: 8 * 60, events: events, settings: settings)
        XCTAssertEqual(r.map(\.id), ["ev:start:a:\(today)", "ev:start:c:\(today)"], "the series' next day and an event with only its Prepare for offer none")
        XCTAssertEqual(r[0].body, "Started at 10:00\nTask: Lab report")
        XCTAssertEqual(r[0].taskIds, [lab])
        XCTAssertEqual(r[1].body, "Started at 12:00\nTask: Slides\nAlso linked: Script")
        // timed already, begun already, or turned off: none
        XCTAssertEqual(Reminders.plan(s, today: today, nowMinute: 8 * 60, events: events, settings: settings, timing: [lab, script]).count, 0)
        XCTAssertEqual(Reminders.plan(s, today: today, nowMinute: 11 * 60, events: events, settings: settings).count, 1)
        settings.timers = false
        XCTAssertTrue(Reminders.plan(s, today: today, nowMinute: 8 * 60, events: events, settings: settings).isEmpty)
        // settings saved before this choice keep theirs, with the new one on
        let old = try JSONDecoder().decode(ReminderSettings.self, from: Data(#"{"on":true,"deadlines":false,"deadlineAt":"07:15","keyLead":5,"plans":true,"lead":20,"events":false}"#.utf8))
        XCTAssertEqual(old.deadlineAt, "07:15")
        XCTAssertTrue(!old.deadlines && !old.events && old.lead == 20 && old.timers)
    }

    func testDoneTasksEventsWithAlarmsAndSwitchedOffKindsAreLeftOut() throws {
        let id = try add("Hand in form", due: Days.add(today, 1))
        var s = DataFolder.load(dir)
        _ = try TaskEditor(root: dir).tick(try XCTUnwrap(s.tasks[id]), in: s, today: today)
        s = DataFolder.load(dir)
        let events = [ReminderEvent(id: "a", title: "Chem class", day: today, minute: 11 * 60, hasAlarm: false),
                      ReminderEvent(id: "b", title: "Dentist", day: today, minute: 15 * 60, hasAlarm: true)]
        var settings = ReminderSettings()
        let r = Reminders.plan(s, today: today, nowMinute: 8 * 60, events: events, settings: settings)
        XCTAssertEqual(r.map(\.id), ["ev:a:\(today)"])
        settings.events = false
        XCTAssertTrue(Reminders.plan(s, today: today, nowMinute: 8 * 60, events: events, settings: settings).isEmpty)
        settings.on = false
        XCTAssertTrue(Reminders.plan(s, today: today, nowMinute: 8 * 60, events: events, settings: settings).isEmpty)
    }

    /// The laptop's study blocks (a planned task copied to the calendar, its notes as calblocks.rs writes them) are known by their
    /// notes and never get a notice of their own: the planned task's notice already tells it.
    func testStudyBlocksAreKnownAndNotToldTwice() {
        let withSubject = "Chemistry · planned in Nexus. Move or change it in Nexus: this event follows your plan."
        let without = "Planned in Nexus. Move or change it in Nexus: this event follows your plan."
        XCTAssertTrue(DayLayout.isStudyBlock(notes: withSubject))
        XCTAssertTrue(DayLayout.isStudyBlock(notes: without))
        XCTAssertTrue(DayLayout.isStudyBlock(notes: "Notes kept by Google\n\n" + without.uppercased()))
        XCTAssertFalse(DayLayout.isStudyBlock(notes: nil))
        XCTAssertFalse(DayLayout.isStudyBlock(notes: ""))
        XCTAssertFalse(DayLayout.isStudyBlock(notes: "Chemistry revision with Sam"))
        let blockEvents = [ReminderEvent(id: "c", title: "Revise kinetics", day: today, minute: 16 * 60, hasAlarm: false,
                                         block: DayLayout.isStudyBlock(notes: withSubject)),
                           ReminderEvent(id: "d", title: "Chem class", day: today, minute: 11 * 60, hasAlarm: false)]
        let told = Reminders.plan(DataFolder.load(dir), today: today, nowMinute: 8 * 60, events: blockEvents, settings: ReminderSettings())
        XCTAssertEqual(told.filter { $0.kind == .event }.map(\.id), ["ev:d:\(today)"])
    }

    /// Tasks written by hand into a snapshot, as the laptop writes them (no TaskEditor: `remind:` is the laptop's to write).
    private func snapshot(_ yaml: String, parked: Bool = false) throws -> Snapshot {
        var snap = Snapshot(root: dir)
        snap.isDataFolder = true
        let parsed = try TaskFile.parse(yaml, file: "inbox.yaml", workstream: nil)
        for t in parsed.tasks { snap.tasks[t.id] = t; snap.order.append(t.id) }
        if parked {
            let ws = Workstream(id: "eng", name: "English", kind: nil, color: nil, status: "parked", aliases: [], folder: "classes/eng", group: "classes")
            snap.workstreams["eng"] = ws
            let parsedWs = try TaskFile.parse("tasks:\n  - id: p1\n    title: Parked essay\n    remind: [2030-01-07 19:00]\n",
                                              file: "classes/eng/tasks.yaml", workstream: "eng")
            for t in parsedWs.tasks { snap.tasks[t.id] = t; snap.order.append(t.id) }
        }
        return snap
    }

    func testEveryRemindFormTheLaptopWritesIsRead() throws {
        let yaml = """
        tasks:
          - id: a1
            title: Flow list
            remind: [2030-01-07 18:00]
          - id: a2
            title: Quoted list
            remind: ['2030-01-08 09:30', "2030-01-09 07:05"]
          - id: a3
            title: One quoted string
            remind: '2030-01-07 20:00'
          - id: a4
            title: Plain scalar
            remind: 2030-01-10 12:00
          - id: a5
            title: Block list
            remind:
              - 2030-01-11 08:00
              - '2030-01-12 21:45'
          - id: a6
            title: Empty list
            remind: []
          - id: a7
            title: No reminder
        """
        let tasks = try TaskFile.parse(yaml, file: "inbox.yaml", workstream: nil).tasks
        XCTAssertEqual(tasks.map(\.remind), [["2030-01-07 18:00"], ["2030-01-08 09:30", "2030-01-09 07:05"], ["2030-01-07 20:00"],
                                             ["2030-01-10 12:00"], ["2030-01-11 08:00", "2030-01-12 21:45"], [], []])
    }

    func testARemindEntryIsADayAndATime() throws {
        let plain = try XCTUnwrap(Reminders.remindAt("2030-01-07 18:00"))
        XCTAssertEqual(plain.day, "2030-01-07")
        XCTAssertEqual(plain.minute, 18 * 60)
        let spaced = try XCTUnwrap(Reminders.remindAt("  2030-01-08 07:05 "))
        XCTAssertEqual(spaced.day, "2030-01-08")
        XCTAssertEqual(spaced.minute, 7 * 60 + 5)
        let isoT = try XCTUnwrap(Reminders.remindAt("2030-01-09T00:00"))
        XCTAssertEqual(isoT.day, "2030-01-09")
        XCTAssertEqual(isoT.minute, 0)
        for bad in ["", "2030-01-07", "2030-01-07 8:00", "2030-01-07 25:00", "2030-01-07 18:60", "2030-01-07 1800 ",
                    "tomorrow 18:00", "2030-1-07 18:00x", "2030-01-07_18:00", "2030-01-07 18:00:00"] {
            XCTAssertNil(Reminders.remindAt(bad), bad)
        }
    }

    func testATasksOwnRemindersComeAtTheirTimeWithItsTitle() throws {
        let yaml = """
        tasks:
          - id: r1
            title: Email Mr Patel about the EE
            due: 2030-01-08
            plan: ['2030-01-07 14:00']
            remind: ['2030-01-07 18:00', '2030-01-07 09:00', '2030-01-07 18:00']
          - id: r2
            title: Book the SAT
            someday: true
            remind: [2030-02-20 09:00]
          - id: r3
            title: Already done
            done: 2030-01-06
            remind: [2030-01-07 18:00]
          - id: r4
            title: Late essay
            due: 2030-01-05
            remind: [2030-01-08 07:30]
          - id: r5
            title: Broken time
            remind: [tomorrow evening]
        """
        let s = try snapshot(yaml, parked: true)
        let r = Reminders.plan(s, today: today, nowMinute: 10 * 60, settings: ReminderSettings()).filter { $0.kind == .remind }
        // 09:00 today has passed, the repeat of 18:00 is one notice, the done task's and the parked workstream's never come,
        // and one weeks off still does
        XCTAssertEqual(r.map(\.id), ["rm:r1:2030-01-07 18:00", "rm:r4:2030-01-08 07:30", "rm:r2:2030-02-20 09:00"])
        XCTAssertEqual(r[0].day, today)
        XCTAssertEqual(r[0].minute, 18 * 60)
        XCTAssertEqual(r[0].title, "Email Mr Patel about the EE")
        XCTAssertEqual(r[0].body, "Reminder · due tomorrow · planned 14:00")
        XCTAssertEqual(r[0].taskIds, ["r1"])
        XCTAssertEqual(r[1].body, "Reminder · 3 days late")
        XCTAssertEqual(r[2].title, "Book the SAT")
        XCTAssertEqual(r[2].body, "Reminder")
    }

    func testOwnRemindersFollowOnlyTheMainSwitch() throws {
        let s = try snapshot("tasks:\n  - id: r1\n    title: Call the dentist\n    remind: [2030-01-07 18:00]\n")
        var settings = ReminderSettings()
        settings.deadlines = false
        settings.plans = false
        settings.events = false
        XCTAssertEqual(Reminders.plan(s, today: today, nowMinute: 8 * 60, settings: settings).map(\.id), ["rm:r1:2030-01-07 18:00"])
        settings.on = false
        XCTAssertTrue(Reminders.plan(s, today: today, nowMinute: 8 * 60, settings: settings).isEmpty)
    }

    func testShortTitles() {
        XCTAssertEqual(Reminders.short("a  b\nc"), "a b c")
        XCTAssertEqual(Reminders.short("one two three four", 12), "one two…")
        XCTAssertEqual(Reminders.list(["a", "b", "c", "d", "e", "f"]), "a, b, c, d and 2 more")
    }
}
