import XCTest
@testable import NexusCore

final class PdfSignsTests: XCTestCase {
    /// as JSON.stringify gives digital.ts's Sign
    private func sign(_ status: String, who: String = "Maya", expired: String = "null", certifies: String = "null", stamp: Bool = false) -> String {
        """
        {"status":"\(status)","why":"Because.","notes":[],"who":"\(who)","email":"","org":"","issuer":"\(who)","self":true,
        "from":"2026-12-23T00:00:00.000Z","to":"2031-12-23T00:00:00.000Z","when":"2026-12-23T10:00:00.000Z","stamped":false,"expired":\(expired),
        "reason":"Agreed","place":"","certifies":\(certifies),"whole":true,"how":"RSA","field":"Signature1","page":1,"boxes":["12R"],"stamp":\(stamp)}
        """
    }
    private func read(_ s: String...) throws -> [PdfSign] { try XCTUnwrap(PdfSign.read(Data("[\(s.joined(separator: ","))]".utf8))) }

    func testBar() throws {
        XCTAssertEqual(PdfSign.bar(try read(sign("good")), touched: false).words, "Signed by Maya, not changed since")
        XCTAssertEqual(PdfSign.bar(try read(sign("good"), sign("good", who: "Ben")), touched: false).words, "Signed by Maya and Ben, not changed since")
        XCTAssertTrue(PdfSign.bar(try read(sign("good")), touched: true).words.contains("you have changed it since"))
        let mixed = PdfSign.bar(try read(sign("good"), sign("changed")), touched: false)
        XCTAssertEqual(mixed.words, "Changed after it was signed by Maya")
        XCTAssertEqual(mixed.tone, .bad)
        XCTAssertEqual(PdfSign.bar(try read(sign("unknown")), touched: false).tone, .warn)
        XCTAssertEqual(PdfSign.bar(try read(sign("good", expired: "\"then\"")), touched: false).tone, .warn)
    }

    func testWhatAChangeWouldBreak() throws {
        XCTAssertTrue(PdfSign.standing(try read(sign("changed"), sign("unknown"))))
        XCTAssertFalse(PdfSign.standing(try read(sign("changed"), sign("invalid"))))
        XCTAssertTrue(PdfSign.closed(try read(sign("good", certifies: "1"))))
        XCTAssertFalse(PdfSign.closed(try read(sign("good", certifies: "2"))))
    }

    func testRowsAndQuickLook() throws {
        let rows = try read(sign("good", certifies: "2"))[0].rows()
        XCTAssertEqual(rows.map(\.0), ["Signed", "Reason", "Certificate", "Certifies", "Made with"])
        XCTAssertTrue(rows[2].1.hasPrefix("Made by the signer"))
        XCTAssertTrue(PdfSign.hasOne(Data("x /ByteRange [0 1 2 3]".utf8)))
        XCTAssertFalse(PdfSign.hasOne(Data("%PDF-1.7".utf8)))
    }
}
