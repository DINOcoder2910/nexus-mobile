import XCTest
@testable import NexusCore

final class AskBackTests: XCTestCase {
    private func file(_ ids: [String], upto: Int = 1) -> String {
        "{\"kind\":\"mail\",\"key\":\"r1\",\"upto\":\(upto),\"suggestions\":[" + ids.map { "{\"id\":\"\($0)\",\"title\":\"T \($0)\"}" }.joined(separator: ",") + "]}"
    }
    private func ids(_ text: String?) throws -> [String] {
        try XCTUnwrap(JSONValue.parse(XCTUnwrap(text))["suggestions"]?.array).compactMap { $0["id"]?.string }
    }

    func testTheAskGoesBackWhereItStood() throws {
        let back = AskBack.file(before: file(["a", "b", "c"]), after: file(["a", "c"]), now: file(["a", "c"]))
        XCTAssertEqual(try ids(back), ["a", "b", "c"])
        XCTAssertEqual(try JSONValue.parse(XCTUnwrap(back)), try JSONValue.parse(file(["a", "b", "c"])), "anything else in the file changed")
    }

    /// one dismissed since stays away, one that came since stays, and the file's own facts are today's
    func testWhatHappenedSinceStays() throws {
        let back = AskBack.file(before: file(["a", "b", "c"]), after: file(["a", "c"]), now: file(["c", "d"], upto: 9))
        XCTAssertEqual(try ids(back), ["c", "b", "d"])
        XCTAssertEqual(try JSONValue.parse(XCTUnwrap(back))["upto"]?.number, 9)
    }

    func testNothingToPutBack() {
        XCTAssertNil(AskBack.file(before: file(["a"]), after: file(["a"]), now: file(["a"])))
        XCTAssertNil(AskBack.file(before: file(["a", "b"]), after: file(["a"]), now: file(["a", "b"])), "a backend that puts it back itself")
        XCTAssertNil(AskBack.file(before: file(["a", "b"]), after: file(["a"]), now: "{half a fi"), "a file that doesn't read is left alone")
    }

    func testAFileThatIsGoneIsMadeAgainWithOnlyThatAsk() throws {
        XCTAssertEqual(try ids(AskBack.file(before: file(["a", "b"]), after: file(["a"]), now: nil)), ["b"])
    }
}
