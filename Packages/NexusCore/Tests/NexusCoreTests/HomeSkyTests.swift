import XCTest
@testable import NexusCore

/// Home's sky (HomeSky.swift), by the laptop's rules (nexus `desktop/src/screens/HomeSky.tsx`).
final class HomeSkyTests: XCTestCase {
    let day = "2026-12-22"

    func task(_ id: String, time: String? = nil, est: String? = nil, planned: Bool = true) -> NexusTask {
        var t = NexusTask(id: id, title: id, file: "inbox.yaml", workstream: nil)
        if planned { t.plan = [PlanEntry(day: day, time: time)] }
        t.est = est
        return t
    }

    func testTheHourOfTheSky() {
        XCTAssertEqual([329, 330, 450, 660, 930, 1080, 1199, 1200].map { HomeSky.hour($0) },
                       [.night, .dawn, .morning, .noon, .late, .dusk, .dusk, .night])
        XCTAssertEqual(HomeSky.Hour.allCases.filter(\.dark), [.night, .dawn, .dusk])
        XCTAssertEqual([299, 300, 720, 1080].map { HomeSky.greeting($0) }, ["Still up", "Good morning", "Good afternoon", "Good evening"])
    }

    func testWhatStandsOnTheGround() {
        let items = HomeSky.items(events: [.init(id: "e", title: "Maths AA HL", start: 660, end: 720)],
                                  list: [task("redox", time: "10:30", est: "1h30m"), task("call", time: "17:00"), task("loose")],
                                  done: [task("early", time: "09:00", est: "5m")], day: day)
        XCTAssertEqual(items.map(\.title), ["early", "redox", "Maths AA HL", "call"])
        XCTAssertEqual(items.map(\.from), [540, 630, 660, 1020])
        // as long as it takes: never under a quarter hour, half an hour without a length
        XCTAssertEqual(items.map(\.to), [555, 720, 720, 1050])
        // what starts while the one before still stands goes on the second row
        XCTAssertEqual(items.map(\.row), [0, 0, 1, 0])
        XCTAssertEqual(items.map { $0.past(700) }, [true, false, false, false])
        XCTAssertEqual(items.map { $0.on(700) }, [false, true, true, false])
        let span = HomeSky.span(items)
        XCTAssertEqual(HomeSky.room(1, items, in: span), 390)
        XCTAssertEqual(HomeSky.room(2, items, in: span), 1380 - 660)
    }

    func testTheHoursItRunsOver() {
        XCTAssertEqual(HomeSky.span([]), 420...1380)
        let wide = [HomeSky.Item(id: "a", task: nil, title: "a", from: 375, to: 400, done: false), HomeSky.Item(id: "b", task: nil, title: "b", from: 1370, to: 1500, done: false)]
        XCTAssertEqual(HomeSky.span(wide), 360...1440)
        XCTAssertEqual(HomeSky.marks(420...1380), [540, 720, 900, 1080, 1260])
        XCTAssertEqual(HomeSky.marks(420...1380, narrow: true), [480, 720, 960, 1200])
        XCTAssertEqual(HomeSky.place(900, in: 420...1380), 0.5)
        XCTAssertEqual(HomeSky.place(60, in: 420...1380), 0)
        XCTAssertEqual(HomeSky.place(1439, in: 420...1380), 1)
    }

    func testAnItemSaysWhatFits() {
        XCTAssertEqual(HomeSky.words(room: 200, name: 120, time: 40), .nameAndTime)
        XCTAssertEqual(HomeSky.words(room: 80, name: 120, time: 40), .name)
        XCTAssertEqual(HomeSky.words(room: 40, name: 120, time: 40), .none)
        // a short name needs only its own width
        XCTAssertEqual(HomeSky.words(room: 40, name: 30, time: 40), .name)
    }

    func testANameIsCutAtTheEndOfAWord() {
        let wide: (String) -> Double = { Double($0.count) * 7 }
        XCTAssertEqual(HomeSky.short("Chemistry HL", room: 90, wide: wide), "Chemistry HL")
        XCTAssertEqual(HomeSky.short("Chemistry HL", room: 66, wide: wide), "Chemistry")
        XCTAssertEqual(HomeSky.short("Robotics club kit list", room: 110, wide: wide), "Robotics club")
        // a joining word isn't left hanging
        XCTAssertEqual(HomeSky.short("Flashcards on organic reactions", room: 100, wide: wide), "Flashcards")
        // too little would be left, or there is no space to cut at: the whole name, which the line ends with its dots
        XCTAssertEqual(HomeSky.short("Do electrochemistry", room: 70, wide: wide), "Do electrochemistry")
        XCTAssertEqual(HomeSky.short("Electrochemistry", room: 70, wide: wide), "Electrochemistry")
    }

    func testADropIsAQuarterHour() {
        let span = 420...1380
        XCTAssertEqual(HomeSky.minute(x: 0, width: 960, in: span), 420)
        XCTAssertEqual(HomeSky.minute(x: 577, width: 960, in: span), 990)
        XCTAssertEqual(HomeSky.minute(x: 2000, width: 960, in: span), 1365)
        XCTAssertEqual(HomeSky.minute(x: -50, width: 960, in: span), 420)
        XCTAssertEqual(HomeSky.minute(x: 5, width: 0, in: span), 420)
    }

    func testAnyTimeKeepsHisOrderAndGuessesNothing() {
        let list = [task("timed", time: "10:00"), task("b"), task("a"), task("due", planned: false)]
        XCTAssertEqual(HomeSky.anyTime(list, day: day).map(\.id), ["b", "a", "due"])
        XCTAssertEqual(HomeSky.anyWords(count: 7, minutes: 325, free: 550), "7 to do, about 5h 30m. 9h 15m free")
        XCTAssertEqual(HomeSky.anyWords(count: 1, minutes: 0, free: 0), "1 to do")
    }

    func testTheLineSaysNowNextOrFirst() {
        let items = HomeSky.items(events: [], list: [task("Redox", time: "10:30", est: "1h"), task("Club", time: "17:30")], done: [], day: day)
        XCTAssertEqual(HomeSky.line(items, first: "x", now: 615), .init("", "Redox", " is next, in 15 minutes."))
        XCTAssertEqual(HomeSky.line(items, first: "x", now: 640), .init("", "Redox", " is on now, until 11:30am."))
        XCTAssertEqual(HomeSky.line(items, first: "x", now: 700), .init("", "Club", " is next, in 5h 50m."))
        XCTAssertEqual(HomeSky.line(items, first: "x", now: 1100), .init("", "x", " is first on your list."))
        XCTAssertNil(HomeSky.line([], first: nil, now: 600))
    }

    func testTheSentence() {
        func said(_ b: [HomeSky.Bit]) -> String { b.map(\.text).joined() }
        XCTAssertEqual(said(HomeSky.sentence(planned: 8, minutes: 415, due: 1)), "8 things planned, about 7h, and one is due today.")
        XCTAssertEqual(said(HomeSky.sentence(planned: 1, minutes: 0, due: 2)), "1 thing planned, and 2 are due today.")
        XCTAssertEqual(said(HomeSky.sentence(planned: 0, minutes: 0, due: 0)), "Nothing planned today.")
        XCTAssertEqual(HomeSky.sentence(planned: 2, minutes: 5, due: 0), [.init("2 things planned", bold: true), .init(", about 5m.")])
        // from the shutdown's time on: what is left, then how tomorrow starts
        XCTAssertEqual(said(HomeSky.evening(left: ["Call Grandma", "Read 4.2"], minutes: 60, done: 3)), "3 of 5 done. Call Grandma and 1 more are left, about 1h.")
        XCTAssertEqual(said(HomeSky.evening(left: ["Call Grandma"], minutes: 0, done: 0)), "0 of 1 done. Call Grandma is left.")
        XCTAssertEqual(said(HomeSky.evening(left: [], minutes: 0, done: 4)), "All 4 done.")
        XCTAssertEqual(said(HomeSky.evening(left: [], minutes: 0, done: 0)), "Nothing was planned today.")
        XCTAssertEqual(HomeSky.tomorrow(first: .init(id: "e", title: "English A", start: 540, end: 600), due: "Essay"), .init("Tomorrow starts at 9am with ", "English A", "."))
        XCTAssertEqual(HomeSky.tomorrow(first: nil, due: "Essay"), .init("", "Essay", " is due tomorrow."))
        XCTAssertEqual([0, 540, 750, 1050, 1440].map { HomeSky.clock($0) }, ["12am", "9am", "12:30pm", "5:30pm", "12am"])
    }
}
