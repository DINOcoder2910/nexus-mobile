import XCTest
@testable import NexusCore

/// The Habits page's reading of the laptop's `habits` answer (nexus desktop/backend/src/habits.rs) and its words, as the
/// laptop's Habits.tsx says them.
final class HabitBoardTests: XCTestCase {
    let answer = #"""
    {"today":"2026-12-07","habits":[
      {"id":"water","name":"Drink water","kind":"count","goal":8,"unit":"glasses","when":"anytime","per":"day","streak":4,"best":9,
       "today":{"value":3,"met":false,"due":true,"skipped":false},"thisWeek":{"done":0,"due":1,"per":0}},
      {"id":"run","name":"Run","kind":"check","goal":1,"when":"morning","per":"week","streak":0,"best":2,
       "today":{"value":0,"met":false,"due":true,"skipped":false},"thisWeek":{"done":1,"due":3,"per":3}},
      {"id":"phone","name":"Phone in bed","kind":"check","avoid":true,"goal":1,"when":"evening","per":"day","streak":0,"best":0,
       "today":{"value":0,"met":true,"due":true,"skipped":false},"thisWeek":{"done":0,"due":1,"per":0}},
      {"id":"read","name":"Read","kind":"minutes","goal":30,"when":"evening","per":"day","streak":1,"best":1,
       "today":{"value":20,"met":false,"due":true,"skipped":true},"thisWeek":{"done":0,"due":0,"per":0}},
      {"id":"study","name":"Study 3 hours","kind":"study","goal":180,"per":"day","streak":0,"best":0,
       "today":{"value":95,"met":false,"due":true,"skipped":false},"thisWeek":{"done":0,"due":1,"per":0}}],
     "nights":[{"date":"2026-12-06","sleepMin":null,"bed":null,"wake":null,"from":null,"studyMin":120},
               {"date":"2026-12-07","sleepMin":445,"bed":"23:40","wake":"07:05","from":"health","studyMin":95}],
     "week":{"from":"2026-12-07","to":"2026-12-13","studyMin":95,"lastStudyMin":130,"sleepAvg":445,"sleepNights":1,"kept":1,"due":7}}
    """#

    func testReadsTheLaptopsAnswer() throws {
        let b = HabitBoard.read(try JSONValue.parse(answer))
        XCTAssertEqual(b.today, "2026-12-07")
        XCTAssertEqual(b.habits.map(\.id), ["water", "run", "phone", "read", "study"])
        let water = b.habits[0]
        XCTAssertEqual(water.goal, 8)
        XCTAssertEqual(water.value, 3)
        XCTAssertEqual(water.streak, 4)
        XCTAssertTrue(b.habits[1].perWeek)
        XCTAssertTrue(b.habits[2].avoid)
        XCTAssertTrue(b.habits[3].skipped)
        XCTAssertEqual(b.nights.count, 2)
        XCTAssertNil(b.nights[0].sleepMin)
        XCTAssertEqual(b.nights[1].sleepMin, 445)
        XCTAssertTrue(b.nights[1].fromHealth)
        XCTAssertEqual(b.week.sleepAvg, 445)
        XCTAssertEqual(b.week.due, 7)
        // the parts of the day, in the laptop's order; a habit with no `when` is Any time
        XCTAssertEqual(HabitBoard.groups(b).map(\.label), ["Morning", "Any time", "Evening"])
        XCTAssertEqual(HabitBoard.groups(b)[1].habits.map(\.id), ["water", "study"])
    }

    func testWords() throws {
        let b = HabitBoard.read(try JSONValue.parse(answer))
        let h = b.habits
        XCTAssertEqual(HabitBoard.valueWords(h[0]), "3 of 8 glasses")
        XCTAssertEqual(HabitBoard.valueWords(h[1]), "")
        XCTAssertEqual(HabitBoard.valueWords(h[2]), "kept")
        XCTAssertEqual(HabitBoard.valueWords(h[3]), "20m of 30m")
        XCTAssertEqual(HabitBoard.valueWords(h[4]), "1h 35m of 3h")
        XCTAssertEqual(HabitBoard.meta(h[1]), "1 of 3 this week")
        XCTAssertEqual(HabitBoard.meta(h[3]), "rest day")
        XCTAssertEqual(HabitBoard.meta(h[4]), "1h 35m of 3h · from your timers")
        XCTAssertEqual(HabitBoard.streakWords(h[0]), "4 days")
        XCTAssertEqual(HabitBoard.streakWords(h[1]), "best 2 weeks")
        XCTAssertEqual(HabitBoard.streakWords(h[2]), "new")
        XCTAssertEqual(HabitBoard.fraction(h[0]), 3.0 / 8.0, accuracy: 0.0001)
        XCTAssertEqual(HabitBoard.fraction(h[2]), 1)
        // the stay-off habit counts as kept, the rest day isn't due
        XCTAssertEqual(HabitBoard.lede(b), "1 of 4 today · 1 of 7 kept this week · sleep 7h 25m a night")
        XCTAssertEqual(HabitBoard.sleepStudyLine(b.week), "sleep 7h 25m a night · studied 1h 35m this week (2h 10m by this day last week)")
        XCTAssertEqual(HabitBoard.dur(60), "1h")
        XCTAssertEqual(HabitBoard.dur(0), "")
        XCTAssertEqual(HabitBoard.lede(HabitBoard.Board(today: "2026-12-07", habits: [], nights: [], week: .init())),
                       "A few small things, every day or a few times a week. Nothing here nags you.")
    }

    /// one press, as the laptop's: a yes/no flips, a count goes up one, minutes ask, sleep and study come from elsewhere
    func testPress() {
        XCTAssertEqual(HabitBoard.press(.init(id: "a", name: "A", kind: "check")), .setTo(1))
        XCTAssertEqual(HabitBoard.press(.init(id: "a", name: "A", kind: "check", value: 1)), .setTo(0))
        XCTAssertEqual(HabitBoard.press(.init(id: "a", name: "A", kind: "count", goal: 8, avoid: true, value: 2)), .setTo(0))
        XCTAssertEqual(HabitBoard.press(.init(id: "a", name: "A", kind: "count", goal: 8)), .add(1))
        XCTAssertEqual(HabitBoard.press(.init(id: "a", name: "A", kind: "minutes", goal: 30)), .minutes)
        XCTAssertEqual(HabitBoard.press(.init(id: "a", name: "A", kind: "sleep")), .sleep)
        XCTAssertEqual(HabitBoard.press(.init(id: "a", name: "A", kind: "study")), .timers)
    }

    /// Today's strip: the habits due and not rested, "N of M today", and a press there (minutes done or not; sleep and study open Habits)
    func testTodayStrip() throws {
        let b = HabitBoard.read(try JSONValue.parse(answer))
        let due = HabitBoard.dueToday(b)
        XCTAssertEqual(due.map(\.id), ["water", "run", "phone", "study"])
        XCTAssertEqual(HabitBoard.todayWords(due), "1 of 4 today")
        XCTAssertEqual(HabitBoard.todayPress(due[0]), .add(1))
        XCTAssertEqual(HabitBoard.todayPress(due[1]), .setTo(1))
        XCTAssertEqual(HabitBoard.todayPress(due[3]), .timers)
        XCTAssertEqual(HabitBoard.todayPress(.init(id: "r", name: "Read", kind: "minutes", goal: 30, value: 20)), .setTo(30))
        XCTAssertEqual(HabitBoard.todayPress(.init(id: "r", name: "Read", kind: "minutes", goal: 30, value: 30, met: true)), .setTo(0))
        XCTAssertEqual(HabitBoard.todayPress(.init(id: "s", name: "Sleep", kind: "sleep")), .sleep)
        let none = HabitBoard.Board(today: "2026-12-07", habits: [], nights: [], week: .init())
        XCTAssertTrue(HabitBoard.dueToday(none).isEmpty)
    }

    func testSleepTypedIn() {
        XCTAssertEqual(HabitBoard.sleepArgs(bed: "23:40", wake: "7:05")?.map(\.1), [.string("23:40"), .string("07:05")])
        XCTAssertNil(HabitBoard.sleepArgs(bed: "23:40", wake: "late"))
        XCTAssertNil(HabitBoard.sleepArgs(bed: "07:00", wake: "07:00"))
        XCTAssertEqual(HabitBoard.slept(bed: "23:40", wake: "07:05"), 445)
        XCTAssertEqual(HabitBoard.slept(bed: "01:00", wake: "08:30"), 450)
    }

    /// a core too old for habits: the names straight from habits.yaml, a put-away one left out
    func testNamesFromTheFile() {
        let file = """
            # Your habits
            format: nexus-habits/1
            habits:
              - {"id":"water","name":"Drink water","kind":"count","goal":8}
              - {"id":"old","name":"Old one","kind":"check","off":"2026-12-01"}
              - not json
              - {"id":"read","name":"Read before bed"}

            """
        XCTAssertEqual(HabitBoard.names(habitsFile: file), ["Drink water", "Read before bed"])
    }

    /// the sample folder's habits read as the laptop writes them
    func testSampleHabits() {
        let files = SampleFolder.habits(today: "2026-12-07")
        XCTAssertEqual(HabitBoard.names(habitsFile: files["habits/habits.yaml"] ?? ""), ["Drink water", "Read before bed", "Study 3 hours"])
        XCTAssertEqual(files["habits/laptop/2026-12.yaml"]?.contains("2026-12-07: {\"water\":3}"), true)
    }
}
