import XCTest
@testable import NexusCore

/// From Canvas read from the backend's answer (nexus canvasfeed.rs `canvas_page`), as a device without the link gets it.
final class CanvasPageTests: XCTestCase {
    private func page(_ s: String) throws -> CanvasPage { CanvasPage(try JSONValue.parse(s)) }

    func testAPageWithEverythingWaiting() throws {
        let p = try page("""
        {"on":true,"by":"zephyrus-duo","here":false,"problem":null,"link":null,"subjects":[{"id":"calc","name":"Calculus III"}],
        "courses":[{"id":"u/course_7","code":"MATH-221","subject":"calc","subjectName":"Calculus III","leave":false,"waiting":false,"proposed":null,"tasks":2,"items":[]},
        {"id":"u/course_8","code":"MATH-222","subject":null,"subjectName":null,"leave":false,"waiting":true,"proposed":"calc","tasks":0,"items":[]},
        {"id":"u/course_9","code":"","subject":null,"subjectName":null,"leave":true,"waiting":false,"proposed":null,"tasks":0,"items":[]}],
        "toDecide":3,
        "changed":[{"id":"u/1","task":"cv01","title":"Problem set 4","subject":"Calculus III","due":"2027-01-06","now":{"due":"2027-01-08","time":"17:00"},"state":""},
        {"id":"u/2","task":"cv02","title":"Quiz","subject":"Calculus III","due":null,"now":{"due":"2027-01-09","time":""},"state":"done"}],
        "gone":[{"id":"u/3","task":"cv03","title":"Review","subject":"Calculus III","due":"2027-01-09"}],
        "deleted":[{"id":"u/4","title":"Problem set 6","subject":null,"due":"2027-01-21","time":"17:00"}],"did":{"id":"d1","words":"Moved"}}
        """)
        XCTAssertEqual(p.waiting.map(\.pick), ["calc"])
        XCTAssertEqual(p.settled.map(\.pick), ["calc", ""])
        XCTAssertEqual(p.settled.last?.name, "No course named")
        XCTAssertEqual(p.total, "2 tasks from Canvas.")
        XCTAssertEqual(p.line, "3 things for you to pick.")
        XCTAssertEqual(p.open.map(\.id), ["u/1"])
        XCTAssertEqual(p.aside.map(\.id), ["u/2"])
        XCTAssertEqual(CanvasPage.said(p.open[0]).mine, "Yours is Wed 6 Jan.")
        XCTAssertEqual(CanvasPage.said(p.open[0]).canvas, "Canvas now says Fri 8 Jan 17:00")
        XCTAssertEqual(CanvasPage.said(p.aside[0]).mine, "Done.")
        XCTAssertEqual(CanvasPage.when(p.deleted[0].due ?? "", p.deleted[0].time), "Thu 21 Jan 17:00")
        XCTAssertEqual(p.didId, "d1")
    }

    func testNotSetUp() throws {
        let p = try page(#"{"on":false,"by":"","here":false,"problem":null,"link":null,"subjects":[],"courses":[],"toDecide":0,"changed":[],"gone":[],"deleted":[]}"#)
        XCTAssertFalse(p.on)
        XCTAssertNil(p.picks)
        XCTAssertTrue(p.line.hasSuffix("The Canvas link is added on your laptop"))
    }
}
