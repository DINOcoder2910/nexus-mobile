import XCTest
@testable import NexusCore

/// What the Habits page draws (HabitPicture.swift): the rings' rows, twelve weeks on one calendar and the nights on a clock.
final class HabitPictureTests: XCTestCase {
    // MARK: today's rings

    func testPartsStandSideBySideWhereTheyFit() {
        // two in the morning, three any time, one in the evening, as on the laptop at 1100
        let wide = HabitStage.rows([2, 3, 1], width: 844, cell: 124, gap: 20)
        XCTAssertEqual(wide.count, 1)
        XCTAssertEqual(wide[0].map(\.part), [0, 1, 2])
        XCTAssertEqual(wide[0].map(\.columns), [2, 3, 1])
        XCTAssertEqual(wide[0].map(\.width).reduce(0, +), 804, accuracy: 0.01)
    }

    func testOnAnIPhoneThreeAcrossAndTheRestWrap() {
        let rows = HabitStage.rows([2, 7, 1], width: 334, cell: 104, gap: 20)
        XCTAssertEqual(rows.map { $0.map(\.part) }, [[0], [1], [2]])
        XCTAssertEqual(rows.map { $0[0].columns }, [2, 3, 1])
        XCTAssertEqual(HabitStage.lines(7, columns: 3), [0..<3, 3..<6, 6..<7])
        // exactly three columns' width is three columns
        XCTAssertEqual(HabitStage.columns(3, width: 312, cell: 104), 3)
    }

    func testEmptyPartsAndNoRoom() {
        XCTAssertEqual(HabitStage.rows([0, 2, 0], width: 400, cell: 104, gap: 20).map { $0.map(\.part) }, [[1]])
        XCTAssertTrue(HabitStage.rows([2], width: 0, cell: 104, gap: 20).isEmpty)
        XCTAssertEqual(HabitStage.rows([4], width: 90, cell: 104, gap: 20)[0][0].columns, 1)
        XCTAssertTrue(HabitStage.lines(0, columns: 3).isEmpty)
    }

    // MARK: twelve weeks

    func testWeeksBeginOnMondayAndMonthsStandOverThem() {
        // a Wednesday
        let w = HabitWeeks.mondays(today: "2026-12-23")
        XCTAssertEqual(w.count, 12)
        XCTAssertEqual(w.first, "2026-10-05")
        XCTAssertEqual(w.last, "2026-12-21")
        XCTAssertEqual(HabitWeeks.months(w), ["Oct", "", "", "", "Nov", "", "", "", "", "Dec", "", ""])
        // a Sunday still belongs to the week before it
        XCTAssertEqual(HabitWeeks.mondays(today: "2026-12-27").last, "2026-12-21")
        // a new month in the second week takes the first one's room
        XCTAssertEqual(Array(HabitWeeks.months(["2026-10-26", "2026-11-02", "2026-11-09"])), ["", "Nov", ""])
        // over the new year
        XCTAssertEqual(HabitWeeks.mondays(today: "2027-01-06", 6).first, "2026-11-30")
        XCTAssertEqual(HabitWeeks.months(HabitWeeks.mondays(today: "2027-01-06", 6)), ["", "Dec", "", "", "", "Jan"])
    }

    private func day(_ d: String, _ v: Double = 0, done: Bool = false, due: Bool = true, skipped: Bool = false) -> HabitBoard.Day {
        .init(date: d, value: v, done: done, due: due, skipped: skipped)
    }

    func testADaysMark() {
        let h = HabitBoard.Habit(id: "w", name: "Water", kind: "count", goal: 8, unit: "glasses", since: "2026-12-15", grid: [
            day("2026-12-14"), day("2026-12-15", 8, done: true), day("2026-12-16", 3), day("2026-12-17", skipped: true),
            day("2026-12-18", due: false), day("2026-12-19"), day("2026-12-20", 9, done: true), day("2026-12-21", 2), day("2026-12-22"), day("2026-12-23", 5),
        ])
        let c = HabitWeeks.cells(h, weeks: ["2026-12-14", "2026-12-21"], today: "2026-12-23")
        XCTAssertEqual(c.map(\.mark), [.before, .kept, .missed, .rest, .nothing, .missed, .kept, .missed, .missed, .open, .ahead, .ahead, .ahead, .ahead])
        XCTAssertEqual(c[2].words, "Wed 16 Dec: 3 of 8 glasses")
        XCTAssertEqual(c[3].words, "Thu 17 Dec: rest day")
        XCTAssertEqual(c[4].words, "Fri 18 Dec: nothing due")
        XCTAssertEqual(c[9].words, "Wed 23 Dec: 5 of 8 glasses")
        XCTAssertEqual(HabitWeeks.said(c), "kept 2, missed 4, 1 rest day")
    }

    func testAFewAWeekAndOneToAvoid() {
        // a few times a week: a day without it is no miss
        let run = HabitBoard.Habit(id: "r", name: "Run", perWeek: true, grid: [day("2026-12-21", 1, done: true), day("2026-12-22"), day("2026-12-23")])
        XCTAssertEqual(HabitWeeks.cells(run, weeks: ["2026-12-21"], today: "2026-12-23").prefix(3).map(\.mark), [.kept, .nothing, .nothing])
        // one to avoid: kept so far today, missed once it slipped
        var phone = HabitBoard.Habit(id: "p", name: "Phone", avoid: true, grid: [day("2026-12-21", 0, done: true), day("2026-12-22", 1), day("2026-12-23")])
        XCTAssertEqual(HabitWeeks.cells(phone, weeks: ["2026-12-21"], today: "2026-12-23").prefix(3).map(\.mark), [.kept, .missed, .kept])
        phone.grid[2].value = 1
        XCTAssertEqual(HabitWeeks.cells(phone, weeks: ["2026-12-21"], today: "2026-12-23")[2].mark, .missed)
    }

    func testTheStripsShape() {
        XCTAssertEqual(HabitWeeks.shape(width: 358), .init(table: false, perPage: 6))
        XCTAssertEqual(HabitWeeks.shape(width: 358).pages, 2)
        // the largest iPhone still turns pages; beside Sleep and study on the least iPad that has them side by side, all twelve stand
        XCTAssertEqual(HabitWeeks.shape(width: 408).pages, 2)
        XCTAssertEqual(HabitWeeks.shape(width: 442), .init(table: false, perPage: 12))
        XCTAssertEqual(HabitWeeks.shape(width: 560), .init(table: false, perPage: 12))
        XCTAssertEqual(HabitWeeks.shape(width: 900), .init(table: true, perPage: 12))
        XCTAssertEqual(HabitWeeks.shape(width: 900, bigText: true).table, false)
        // six weeks on an iPhone leave a day wide enough to see an outline in
        XCTAssertGreaterThan(HabitWeeks.place(0, width: 358, weeks: 6).width, 5)
    }

    func testAFingerFindsTheDayUnderIt() {
        for weeks in [6, 12] {
            for i in 0..<(weeks * 7) {
                let p = HabitWeeks.place(i, width: 358, weeks: weeks)
                XCTAssertEqual(HabitWeeks.hit(p.x + p.width / 2, width: 358, weeks: weeks), i)
            }
            let last = HabitWeeks.place(weeks * 7 - 1, width: 358, weeks: weeks)
            XCTAssertEqual(last.x + last.width, 358, accuracy: 0.01)
        }
        XCTAssertNil(HabitWeeks.hit(-1, width: 358, weeks: 6))
        XCTAssertNil(HabitWeeks.hit(358, width: 358, weeks: 6))
    }

    // MARK: the clock

    func testANightCrossesMidnight() {
        XCTAssertEqual(HabitClock.span(bed: "23:20", wake: "07:05"), 680...1145)
        // to bed after midnight
        XCTAssertEqual(HabitClock.span(bed: "01:10", wake: "06:40"), 790...1120)
        // an afternoon's sleep stands before the evening
        XCTAssertEqual(HabitClock.span(bed: "14:00", wake: "15:30"), 120...210)
        XCTAssertNil(HabitClock.span(bed: "23:20", wake: nil))
        XCTAssertNil(HabitClock.span(bed: "late", wake: "07:00"))
        XCTAssertEqual(HabitClock.words(680), "11:20pm")
        XCTAssertEqual(HabitClock.words(720), "12am")
        XCTAssertEqual(HabitClock.words(1145), "7:05am")
    }

    private func night(_ d: String, _ bed: String?, _ wake: String?, _ min: Double?, study: Double = 0, health: Bool = false) -> HabitBoard.Night {
        .init(date: d, sleepMin: min, bed: bed, wake: wake, fromHealth: health, studyMin: study)
    }

    func testTheClocksPicture() {
        let p = HabitClock.picture([night("2026-12-20", "22:00", "08:00", 600, study: 120), night("2026-12-21", nil, nil, nil, study: 30),
                                    night("2026-12-22", nil, nil, 450, health: true), night("2026-12-23", "23:00", "07:00", 480, health: true)])
        // ten to eight, every other hour
        XCTAssertEqual(p.hours.map(\.words), ["10pm", "12am", "2am", "4am", "6am", "8am"])
        XCTAssertEqual(p.hours.first?.at, 0)
        XCTAssertEqual(p.hours.last?.at, 1)
        XCTAssertEqual(p.columns[0].top, 0)
        XCTAssertEqual(p.columns[0].foot, 1)
        XCTAssertEqual(p.columns[3].top ?? 0, 0.1, accuracy: 0.0001)
        // a night with no times: nothing on the clock, its hours in words
        XCTAssertNil(p.columns[1].top)
        XCTAssertEqual(p.columns[1].only, "")
        XCTAssertEqual(p.columns[2].only, "7h 30m")
        XCTAssertEqual(p.columns.map(\.study), [1, 0.25, 0, 0])
        XCTAssertEqual(p.columns[1].words, "Mon 21 Dec: no sleep logged, studied 30m")
        XCTAssertEqual(p.columns[3].words, "Wed 23 Dec: slept 11pm to 7am, 8h (Apple Health), studied 0m")
        // two nights are no habit yet
        XCTAssertTrue(p.usual.isEmpty)
        XCTAssertTrue(p.any)
    }

    func testTheClockWidensForALateNight() {
        let p = HabitClock.picture([night("2026-12-22", "20:30", "05:00", 510), night("2026-12-23", "03:30", "11:15", 465)])
        XCTAssertEqual(p.hours.first?.words, "8pm")
        XCTAssertEqual(p.hours.last?.words, "12pm")
        for c in p.columns {
            XCTAssertGreaterThanOrEqual(c.top ?? -1, 0)
            XCTAssertLessThanOrEqual(c.foot ?? 2, 1)
        }
        let none = HabitClock.picture([night("2026-12-23", nil, nil, nil)])
        XCTAssertFalse(none.any)
        XCTAssertEqual(none.hours.count, 6)
    }

    func testTheSentence() {
        let nights = [night("2026-12-21", "23:00", "07:00", 480), night("2026-12-22", "00:00", "07:00", 420), night("2026-12-23", "23:34", "07:02", 448, study: 90)]
        var b = HabitBoard.Board(today: "2026-12-23", habits: [], nights: nights, week: .init(studyMin: 335, lastStudyMin: 425, sleepAvg: 438))
        func said(_ b: HabitBoard.Board) -> String { HabitClock.sentence(b).map(\.text).joined() }
        XCTAssertEqual(said(b), "Usually in bed at 11:30pm and up at 7am. This week 7h 18m of sleep a night and 5h 35m studied (7h 5m by this day last week).")
        XCTAssertEqual(HabitClock.sentence(b).filter(\.strong).map(\.text), ["11:30pm", "7am", "7h 18m", "5h 35m"])
        b.nights = [night("2026-12-23", nil, nil, nil, study: 20)]
        b.week = .init(studyMin: 20)
        XCTAssertEqual(said(b), "This week no sleep logged and 20m studied.")
        b.nights = []
        XCTAssertEqual(said(b), "Each night shows here on a clock, with the hours you studied that day under it.")
        XCTAssertEqual(HabitClock.logWords(nights), "Change last night")
        XCTAssertEqual(HabitClock.logWords([]), "Log last night")
    }

    // MARK: a press

    func testAPressAnswersAtOnce() {
        let water = HabitBoard.Habit(id: "w", name: "Water", kind: "count", goal: 2, value: 1, grid: [day("2026-12-23", 1)])
        let phone = HabitBoard.Habit(id: "p", name: "Phone", avoid: true, met: true, grid: [day("2026-12-23")])
        let b = HabitBoard.Board(today: "2026-12-23", habits: [water, phone], nights: [], week: .init())
        XCTAssertEqual(HabitBoard.full(b), 0.5)
        let up = HabitBoard.pressed(b, id: "w", add: 1)
        XCTAssertEqual(up.habits[0].value, 2)
        XCTAssertTrue(up.habits[0].met)
        XCTAssertTrue(up.habits[0].grid[0].done)
        XCTAssertEqual(HabitBoard.full(up), 1)
        XCTAssertFalse(HabitBoard.pressed(b, id: "p", set: 1).habits[1].kept)
        XCTAssertEqual(HabitBoard.pressed(b, id: "w", add: -4).habits[0].value, 0)
        XCTAssertEqual(HabitBoard.pressed(b, id: "none", add: 1), b)
        XCTAssertEqual(HabitBoard.logged(water, add: -1), "Water: one less")
        XCTAssertEqual(HabitBoard.logged(phone, set: 1), "Phone: slipped today")
        XCTAssertEqual(HabitBoard.logged(phone, set: 0), "Phone: kept")
    }

    func testMinutesToAdd() {
        let read = HabitBoard.Habit(id: "r", name: "Read", kind: "minutes", goal: 40)
        XCTAssertEqual(HabitBoard.minuteChoices(read).all, 40)
        XCTAssertNil(HabitBoard.minuteChoices(.init(id: "r", name: "Read", kind: "minutes", goal: 30)).all)
        XCTAssertNil(HabitBoard.minuteChoices(.init(id: "r", name: "Read", kind: "minutes", goal: 40, value: 50)).all)
    }
}
