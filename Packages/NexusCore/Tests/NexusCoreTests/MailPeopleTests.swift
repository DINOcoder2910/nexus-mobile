import XCTest
@testable import NexusCore

/// The people in your mail: a line as chips, someone's card, Mail's People (nexus desktop/src/mail/addr.tsx and mailpeople.rs).
final class MailPeopleTests: XCTestCase {
    func testALineAsChips() {
        let a = MailBox.splitLine("Ms Rao <ms.rao@school.example>, \"Fenwick, Theo\" <office@fenwick.example>, fen", typing: true)
        XCTAssertEqual(a.chips, ["Ms Rao <ms.rao@school.example>", "\"Fenwick, Theo\" <office@fenwick.example>"])
        XCTAssertEqual(a.tail, "fen")
        XCTAssertEqual(MailBox.joinLine(a.chips, a.tail), "Ms Rao <ms.rao@school.example>, \"Fenwick, Theo\" <office@fenwick.example>, fen")
        // a bare address is a chip once it isn't being typed; one in <…> always is
        XCTAssertEqual(MailBox.splitLine("ana@example.com", typing: true).tail, "ana@example.com")
        XCTAssertEqual(MailBox.splitLine("ana@example.com", typing: false).chips, ["ana@example.com"])
        XCTAssertEqual(MailBox.splitLine("Ana <ana@example.com>", typing: true).chips, ["Ana <ana@example.com>"])
        XCTAssertEqual(MailBox.splitLine("", typing: false).chips, [])
        XCTAssertEqual(MailBox.splitLine("Ana, ", typing: false).chips, ["Ana"], "not an address, still a chip (marked)")
        XCTAssertFalse(MailBox.isAddress("Ana"))
        XCTAssertFalse(MailBox.isAddress("ana@school"))
        XCTAssertTrue(MailBox.isAddress("Ana <ana@school.org>"))
        XCTAssertEqual(MailBox.without("a@x.com, b@x.com, ", chip: 0, typing: false), "b@x.com, ")
        XCTAssertEqual(MailBox.without("a@x.com", chip: 0, typing: false), "")
        XCTAssertEqual(MailBox.without("a@x.com, cha", chip: 0, typing: true), "cha")
    }

    func testBccStaysWithADraft() {
        var d = MailBox.Draft(kind: .new)
        XCTAssertNil(d.args["bcc"])
        d.bcc = "ben@example.com, "
        XCTAssertEqual(MailBox.draft(d.args).bcc, "ben@example.com, ")
    }

    func testTheirCardAndPeople() throws {
        let v = try JSONValue.parse("""
        {"person": {"name": "Sonia", "addr": "office@fenwick.example", "role": "counsellor", "page": "Theo Fenwick", "at": 5, "subject": "Third meeting", "addrs": ["office@fenwick.example", "theo@fenwick.example"]},
         "recent": [{"id": "t1", "subject": "Third meeting", "from": "Sonia", "at": 5}], "q": "{from:office@fenwick.example}", "offline": false}
        """)
        let c = try XCTUnwrap(MailBox.personInfo(v))
        XCTAssertEqual(c.person.page, "Theo Fenwick")
        XCTAssertEqual(MailBox.roleWords(c.person.role), "Counsellor")
        XCTAssertEqual(c.recent.map(\.id), ["t1"])
        XCTAssertEqual(c.person.addrs.count, 2)
        XCTAssertNil(MailBox.personInfo(.null))
        let list = MailBox.people(try JSONValue.parse("""
        {"items": [{"name": "Sonia", "addr": "office@fenwick.example", "role": "counsellor", "page": "Theo Fenwick"}, {"name": "Ben", "addr": "ben@example.com", "role": null, "page": null}]}
        """))
        XCTAssertEqual(MailBox.matching(list, "theo couns").map(\.name), ["Sonia"])
        XCTAssertEqual(MailBox.matching(list, " ").count, 2)
        XCTAssertEqual(list[1].role, "")
        let pages = MailBox.personPages(try JSONValue.parse(#"{"pages": [{"name": "Theo Fenwick", "ws": "theo"}, {"name": "Ben", "ws": null}]}"#))
        XCTAssertEqual(pages.map(\.ws), ["theo", nil])
    }
}
