import XCTest
@testable import NexusCore

/// A class's Home: its teachers' mail and chats (subjectfeed.rs) and its Drive files (drive.rs) read from the hub's answers.
final class SubjectFeedTests: XCTestCase {
    func testFeedRowsAndAge() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let ms = now.timeIntervalSince1970 * 1000
        let v = try JSONValue.parse("""
        {"items": [
          {"kind": "gmail", "id": "t1", "from": "Ms Rao", "title": "Redox worksheet", "text": "Due Friday", "at": \(ms - 3 * 3_600_000), "unread": true},
          {"kind": "school", "id": "s1", "from": "Mr Iyer", "title": "Lab", "text": "", "at": null, "when": "Sat 12/6/2026 10:32 AM", "unread": false}
        ], "people": []}
        """)
        let items = SubjectFeed.items(v)
        XCTAssertEqual(items.map(\.id), ["gmail:t1", "school:s1"])
        XCTAssertTrue(items[0].unread)
        XCTAssertEqual(SubjectFeed.ago(items[0].at, when: items[0].when, now: now), "3 h")
        XCTAssertEqual(SubjectFeed.ago(items[1].at, when: items[1].when, now: now), "Sat 12/6/2026 10:32 AM")
        XCTAssertEqual(SubjectFeed.ago(ms - 20_000, when: "", now: now), "1 min")
        XCTAssertEqual(SubjectFeed.ago(ms - 2 * 86_400_000, when: "", now: now), "2 d")
    }

    func testDriveFilesAndNotConnected() throws {
        let v = try JSONValue.parse("""
        {"connected": true, "total": 3, "folders": [{"id": "f1", "name": "Chemistry", "link": "https://drive.google.com/f1", "files": 1}],
         "files": [{"id": "a", "name": "R3.2.14 Electrode potential", "kind": "slides", "modified": "2026-12-01T10:00:00Z",
                    "link": "https://docs.google.com/a", "folder": "f1", "owner": "Ms Rao", "why": "unit R3.2"}]}
        """)
        let d = SubjectFeed.drive(v)
        XCTAssertTrue(d.connected)
        XCTAssertEqual(d.total, 3)
        XCTAssertEqual(d.folders.first?.name, "Chemistry")
        XCTAssertEqual(d.files.first?.why, "unit R3.2")
        XCTAssertEqual(SubjectFeed.kindWord[d.files[0].kind], "Slides")
        XCTAssertFalse(SubjectFeed.drive(try JSONValue.parse("{\"connected\": false, \"files\": [], \"folders\": [], \"total\": 0}")).connected)
    }
}
