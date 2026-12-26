import XCTest
@testable import NexusCore

/// Coursera on a course's page (NexusCore Coursera.swift): which pages Claude and Reader stay off, when leaving a lecture ticks it,
/// and the shared backend's answers read.
final class CourseraTests: XCTestCase {
    let base = "https://www.coursera.org/learn/modernrobotics-course1/"

    func testAddresses() {
        let a = CourseraAddress(base + "lecture/V4Cle/introduction?t=3#x")
        XCTAssertEqual(a?.course, "modernrobotics-course1")
        XCTAssertEqual(a?.word, "lecture")
        XCTAssertEqual(a?.item, "V4Cle")
        XCTAssertNil(CourseraAddress(base + "home/week/2")?.item)
        XCTAssertNil(CourseraAddress(base)?.word)
        XCTAssertNil(CourseraAddress("https://www.coursera.org/specializations/modernrobotics"))
        XCTAssertNil(CourseraAddress("https://www.coursera.org.evil.example/learn/a/lecture/b"))
        XCTAssertNil(CourseraAddress("https://example.com/learn/a/lecture/b"))
        XCTAssertNil(CourseraAddress(""))
    }

    func testClaudeStaysOffGradedPages() {
        for w in ["lecture/a", "supplement/a", "home", "home/week/1", ""] {
            XCTAssertTrue(CourseraAddress.mayReadSelection(base + w), w)
        }
        for w in ["assignment-submission/a", "quiz/a", "exam/a", "peer/a", "discussionPrompt/a", "programming/a/x", "ungradedLab/a", "item/a", "something-new/a", "Quiz/a", "grades", "%71uiz/a"] {
            XCTAssertFalse(CourseraAddress.mayReadSelection(base + w), w)
        }
        // a whole page is never taken, a lecture's neither; the rest of the web is as it was
        for w in ["lecture/a", "supplement/a", "quiz/a", "home", ""] { XCTAssertFalse(CourseraAddress.mayReadPage(base + w), w) }
        XCTAssertFalse(CourseraAddress.mayReadSelection("https://COURSERA.org/learn/x/quiz/a"))
        XCTAssertFalse(CourseraAddress.mayReadSelection("https://www.coursera.org/programs/school/learn/x/quiz/a"))
        XCTAssertTrue(CourseraAddress.mayReadPage("https://en.wikipedia.org/wiki/Robot"))
        XCTAssertTrue(CourseraAddress.mayReadSelection("https://en.wikipedia.org/wiki/Robot"))
    }

    private func here(_ id: String?, _ kind: CourseraItem.Kind = .video, min: Int? = 10, done: String? = nil, slug: String = "c1") -> CourseraHere {
        CourseraHere(ws: "robotics", slug: slug, item: id.map { CourseraItem(id: $0, kind: kind, minutes: min, title: $0, done: done) })
    }
    /// `first` in front for `secs`, then `next` opened: what is ticked
    private func leave(_ first: CourseraHere, _ secs: Double, to next: CourseraHere?) -> String? {
        var s = CourseraStay()
        s.front(true, at: 0)
        _ = s.move(to: first, at: 0)
        return s.move(to: next, at: secs)?.item?.id
    }

    func testLeavingALectureTicksItAfterSixtyPercent() {
        XCTAssertEqual(leave(here("a"), 360, to: here("b")), "a")
        XCTAssertNil(leave(here("a"), 359, to: here("b")))
        XCTAssertEqual(leave(here("a", .reading), 400, to: here("b", .quiz)), "a")
        for k in [CourseraItem.Kind.practice, .quiz, .discussion, .peer, .other] { XCTAssertNil(leave(here("a", k), 4000, to: here("b"))) }
        XCTAssertNil(leave(here("a", min: nil), 4000, to: here("b")), "no minutes, no guess")
        XCTAssertNil(leave(here("a", done: "2026-12-01"), 4000, to: here("b")), "ticked already")
        XCTAssertNil(leave(here("a"), 4000, to: here("b", slug: "c2")), "another course")
        XCTAssertNil(leave(here("a"), 4000, to: here(nil)), "the course's home is not another item")
        XCTAssertNil(leave(here("a"), 4000, to: nil))
        XCTAssertNil(leave(here("a"), 4000, to: here("a")), "the same page again")
    }

    func testOnlyTimeInFrontCounts() {
        var s = CourseraStay()
        s.front(true, at: 0)
        _ = s.move(to: here("a"), at: 0)
        s.front(false, at: 100)
        s.front(true, at: 5000)
        XCTAssertNil(s.move(to: nil, at: 5100))     // off to YouTube, 200 s so far
        s.front(false, at: 5200)
        s.front(true, at: 6000)
        XCTAssertNil(s.move(to: here("a"), at: 9000))
        XCTAssertEqual(s.seconds, 200)
        var early = s
        XCTAssertNil(early.move(to: here("b"), at: 9100))
        XCTAssertEqual(s.move(to: here("b"), at: 9160)?.item?.id, "a")
        XCTAssertEqual(s.seconds, 0, "b starts from nothing")
    }

    func testAnItemHeSetByHandIsLeftAlone() {
        var s = CourseraStay()
        s.front(true, at: 0)
        _ = s.move(to: here("a"), at: 0)
        s.setByHand("a")
        XCTAssertNil(s.move(to: here("b"), at: 4000))
        XCTAssertEqual(s.move(to: here("a"), at: 8000)?.item?.id, "b")
        XCTAssertNil(s.move(to: here("b"), at: 12000), "still his when he opens it again")
    }

    func testTheOutlineIsRead() throws {
        let v = try JSONValue.parse(#"""
        {"id":"robotics","set":"modern-robotics-1","name":"Modern Robotics","by":"Northwestern","url":"https://www.coursera.org/x","setup":true,"done":1,"count":3,"min":30,"left":65,
         "courses":[{"slug":"c1","name":"Course 1","done":1,"count":3,"min":30,"left":65,"modules":[{"code":"1","title":"Configuration space","done":1,"count":3,"min":30,"left":65,"items":[
           {"id":"V4Cle","kind":"video","min":5,"title":"Degrees of freedom","yt":"zI64DyaRUvQ","page":31,"done":"2026-12-20","url":"https://www.coursera.org/learn/c1/lecture/V4Cle"},
           {"id":"q1","kind":"quiz","title":"Quiz","done":null,"url":"u"},{"id":"n1","kind":"newkind","title":"New","done":null,"url":"u"}]}]}],
         "next":{"course":"c1","module":"1","item":{"id":"q1","kind":"quiz","title":"Quiz","done":null,"url":"u"}},
         "book":{"title":"Modern Robotics","url":"https://b","pages":642,"front":18,"path":"classes/plc-course/files/b.pdf"},"links":[{"title":"Videos","url":"https://v"}]}
        """#)
        let o = try XCTUnwrap(CourseraOutline(v))
        let m = o.modules[0]
        XCTAssertEqual(o.count.line, "1 of 3 done, 1 h 5 min left")
        XCTAssertEqual(m.count.words, "1 of 3 · 1 h 5 min left")
        XCTAssertEqual(o.next?.id, "q1")
        XCTAssertEqual(o.nextModule, "1")
        XCTAssertEqual(o.book?.printed(31), 13)
        XCTAssertEqual(m.items[0].youtubeURL, "https://www.youtube.com/watch?v=zI64DyaRUvQ")
        XCTAssertEqual(m.items[2].kind, .other)
        let words = try XCTUnwrap(Coursera.ask(o, m, m.items[0], practice: false))
        XCTAssertTrue(words.contains("around PDF page 31") && words.contains("Degrees of freedom"))
        XCTAssertNil(Coursera.ask(o, m, m.items[1], practice: true), "no help on a quiz")
        XCTAssertNil(Coursera.ask(o, m, m.items[2], practice: false))
        XCTAssertNil(CourseraOutline(.null), "not a Coursera course")
        XCTAssertEqual(Coursera.bench(o.set)?.at, "robot")
    }

    func testWhereHeIsIsRead() throws {
        let v = try JSONValue.parse(#"{"ws":"robotics","wsName":"R","set":"s","course":{"slug":"c1","name":"Course 1"},"module":null,"item":null,"kind":"home","done":null,"claude":true,"prev":null,"next":{"id":"a","kind":"reading","title":"A","url":"u"},"progress":{"done":0,"count":9,"min":1,"left":1},"book":null}"#)
        let h = try XCTUnwrap(CourseraHere(v))
        XCTAssertNil(h.item)
        XCTAssertEqual(h.next?.go, "Read")
        XCTAssertNil(CourseraHere(.null))
    }
}
