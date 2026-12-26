import XCTest
@testable import NexusCore

/// The new tab's "Carry on" (the laptop's carry.ts, held there by desktop/tests/web.mjs) and this device's browsing history.
final class WebCarryTests: XCTestCase {
    let today = "2026-12-23"
    func ms(_ day: String, _ h: Int, _ m: Int = 0) -> Int64 {
        var c = DateComponents()
        let p = day.split(separator: "-").compactMap { Int($0) }
        c.year = p[0]; c.month = p[1]; c.day = p[2]; c.hour = h; c.minute = m
        return Int64(Calendar.current.date(from: c)!.timeIntervalSince1970 * 1000)
    }
    func quote(_ url: String, _ subject: String, _ text: String = "x") -> WebLists.Highlight {
        WebLists.parseHighlights("---\nurl: \(url)\ntitle: Integration by parts\nsubject: \(subject)\n---\n- \(text) <!-- h-1 1765000000000 -->\n", file: "a.md")[0]
    }

    func testPagesSurestFirstWithWhy() {
        var read = WebLists.Bookmark(url: "https://maths.example/half", title: "Half read", subject: "maths", at: 1)
        read.read = 0.5; read.left = 6
        let marks = [read, .init(url: "https://maths.example/", title: "Maths site", subject: "maths"), .init(url: "https://bbc.example/mundo", title: "Mundo", subject: "spanish")]
        let seen: [WebHistory.Visit] = [.init(url: "https://maths.example/sub#two", title: "Substitution", at: ms(today, 9, 31)), .init(url: "https://bbc.example/x", title: "Noticias", at: ms(today, 9))]
        let q = [quote("https://maths.example/parts", "maths"), quote("https://maths.example/parts#a", "maths", "y"), quote("https://bbc.example/q", "spanish")]
        let tabs = [WebCarry.Tab(url: "https://open.example/", title: "Open", space: "maths"), .init(url: "https://other.example/", title: "Other", space: "")]
        let rows = WebCarry.pages(of: "maths", name: "Maths AA HL", tabs: tabs, quotes: q, marks: marks, seen: seen, today: today, max: 9)
        XCTAssertEqual(rows.map(\.why), ["Open in a tab", "2 highlights", "6 min left", "9:31am", "Pinned"])
        XCTAssertEqual(rows.map(\.title), ["Open", "Integration by parts", "Half read", "Substitution", "Maths site"])
        XCTAssertEqual(WebCarry.pages(of: "maths", name: "Maths AA HL", tabs: tabs, quotes: q, marks: marks, seen: seen, today: today).count, 4)
        XCTAssertFalse(WebCarry.pages(of: "maths", name: "Maths AA HL", tabs: [], quotes: [], marks: marks, seen: [], today: today, pins: false).contains { $0.why == "Pinned" })
    }

    func testASharedSiteSaysNothing() {
        // a site two subjects pin, and one every subject uses, belong to neither; the subject's own name in a title does
        let marks: [WebLists.Bookmark] = [.init(url: "https://both.example/a", title: "A", subject: "chem"), .init(url: "https://both.example/b", title: "B", subject: "phys"),
                                          .init(url: "https://en.wikipedia.org/wiki/Acid", title: "Acid", subject: "chem")]
        let seen: [WebHistory.Visit] = [.init(url: "https://both.example/c", title: "C", at: 5), .init(url: "https://en.wikipedia.org/wiki/Goya", title: "Goya", at: 4),
                                        .init(url: "https://khan.example/s", title: "CHEMISTRY | Khan", at: ms("2026-12-22", 20)), .init(url: "https://z.example/", title: "Biochemistry", at: 3)]
        let rows = WebCarry.pages(of: "chem", name: "Chemistry HL", tabs: [], quotes: [], marks: marks, seen: seen, today: today, pins: false)
        XCTAssertEqual(rows, [.init(url: "https://khan.example/s", title: "CHEMISTRY | Khan", why: "yesterday")])
        // a name too short to mean only the subject is never looked for
        XCTAssertTrue(WebCarry.pages(of: "art", name: "Art", tabs: [], quotes: [], marks: [], seen: [.init(url: "https://a.example/", title: "The art of war", at: 1)], today: today).isEmpty)
        XCTAssertTrue(WebCarry.isShared("docs.google.com") && WebCarry.isShared("youtube.com") && !WebCarry.isShared("mathcentre.ac.uk"))
    }

    func testWhatsOnInOrder() {
        let day: [WebCarry.Lesson] = [.init(subject: "chem", name: "Chemistry HL", start: "11:00", end: "11:50"), .init(subject: "eng", name: "English A", start: "09:30", end: "10:20")]
        let tasks: [WebCarry.Task] = [.init(id: "t1", title: "Redox problem set 6", subject: "chem", name: "Chemistry HL"), .init(id: "t2", title: "Vectors", subject: "maths", name: "Maths AA HL"),
                                      .init(id: "t3", title: "No subject", subject: "", name: "")]
        let next = (day: "2026-12-24", lessons: [WebCarry.Lesson(subject: "phys", name: "Physics HL", start: "08:00", end: "08:50")])
        let on = WebCarry.whatsOn(timer: nil, today: day, now: "10:15", tasks: tasks, today: today, nextDay: next)
        XCTAssertEqual(on.map(\.id), ["eng", "chem", "maths", "phys"])
        XCTAssertEqual(on.map(\.when), ["Class now, until 10:20am", "Class at 11am, in 45 min", "Vectors", "Class tomorrow at 8am"])
        XCTAssertEqual(on[2].task, "t2")
        let timed = WebCarry.whatsOn(timer: .init(id: "t2", title: "Vectors", subject: "maths", name: "Maths AA HL"), today: day, now: "09:00", tasks: [], today: today, nextDay: nil)
        XCTAssertEqual(timed.map(\.when), ["Timer on: Vectors", "Class at 9:30am, in 30 min"])
        XCTAssertEqual(WebCarry.inMin(65), "1h 5m")
        XCTAssertTrue(WebCarry.whatsOn(timer: nil, today: [], now: "10:00", tasks: [], today: today, nextDay: nil).isEmpty)
    }

    func testHistoryKeepsAPageOnceADay() {
        var l = WebHistory.saw([], url: "https://a.example/x", title: "X", at: ms("2026-12-22", 20))
        l = WebHistory.saw(l, url: "https://a.example/x", title: "X", at: ms(today, 9))
        l = WebHistory.saw(l, url: "https://b.example/", title: "B", at: ms(today, 10))
        l = WebHistory.saw(l, url: "https://a.example/x#part", title: "", at: ms(today, 11))
        l = WebHistory.saw(l, url: "about:blank", title: "", at: ms(today, 12))
        XCTAssertEqual(l.map(\.url), ["https://a.example/x#part", "https://b.example/", "https://a.example/x"])
        XCTAssertEqual(l[0].title, "X", "a page named again without a title keeps its name")
        XCTAssertEqual(WebHistory.saw(l, url: "https://c.example/", title: "C", at: ms(today, 13), most: 2).count, 2)
        let gone = [l[1]]
        XCTAssertEqual(WebHistory.restored(l.filter { $0.id != gone[0].id }, gone), l)
        XCTAssertEqual(WebHistory.restored(l, gone), l, "Undo twice adds nothing")
    }

    func testDaysGatherASite() {
        let l: [WebHistory.Visit] = [.init(url: "https://www.a.example/1", title: "1", at: ms(today, 12)), .init(url: "https://b.example/", title: "B", at: ms(today, 11)),
                                     .init(url: "https://a.example/2", title: "2", at: ms(today, 10)), .init(url: "https://a.example/3", title: "3", at: ms("2026-12-22", 10)), .init(url: "https://a.example/4", title: "4", at: 0)]
        let days = WebHistory.days(l, today: today, at: \.at, key: { WebLists.site($0.url) })
        XCTAssertEqual(days.map(\.label), ["Today", "Yesterday", "Earlier"])
        XCTAssertEqual(days[0].groups.map(\.key), ["a.example", "b.example"])
        XCTAssertEqual(days[0].groups[0].items.map(\.title), ["1", "2"])
        XCTAssertEqual(days[0].count, 3)
        XCTAssertTrue(WebHistory.matches("KHAN chem", ["Chemistry", "https://khan.example"]) && !WebHistory.matches("khan phys", ["Chemistry", "https://khan.example"]))
    }
}
