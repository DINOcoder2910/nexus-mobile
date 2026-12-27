import XCTest
@testable import NexusCore

/// PDFs sent for signatures (PdfRequest). Fixtures/signing/before.yaml and after.yaml are what the laptop's own pdfrequest.rs
/// functions wrote: a request, and the same one after its next change.
final class PdfRequestTests: XCTestCase {
    private var root = URL(fileURLWithPath: "/")

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("signing-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root.appendingPathComponent("signing"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("school"), withIntermediateDirectories: true)
        try Data("%PDF-1.7 x".utf8).write(to: root.appendingPathComponent("school/Lease to sign.pdf"))
    }
    override func tearDown() { try? FileManager.default.removeItem(at: root) }

    private func fixture(_ name: String) throws -> String {
        let dir = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
        return try String(contentsOf: dir.appendingPathComponent("signing/\(name).yaml"), encoding: .utf8)
    }
    private func put(_ url: URL, _ text: String) throws { try text.write(to: url, atomically: true, encoding: .utf8) }
    private func file(_ id: String) -> URL { root.appendingPathComponent("signing/\(id).yaml") }

    func testReadsWhatTheLaptopWrote() throws {
        try put(file("r1"), fixture("before"))
        let r = try XCTUnwrap(PdfRequest.all(root: root).first)
        XCTAssertEqual(r.name, "Lease.pdf")
        XCTAssertTrue(r.allAtOnce)
        XCTAssertTrue(r.message.hasPrefix("line one\nline: two"))
        XCTAssertEqual(r.latest, root.appendingPathComponent("school/Lease to sign.pdf").path)
        XCTAssertFalse(r.missing)
        XCTAssertEqual(r.people.map(\.name), ["Zoë \"Z\" Ångström", "Daniel Kim"])
        XCTAssertEqual(r.people[0].boxes.map(\.kind), [.sign, .date])
        XCTAssertEqual(r.people[0].boxes[0].rect, [56, 300.5, 236, 340])
        XCTAssertEqual(r.people[0].reply?.at, 1_766_484_300_000)
        XCTAssertFalse(r.people[1].signs)
        XCTAssertEqual(r.holders.map(\.id), ["p1"])
    }

    func testWritesWhatTheLaptopWouldWrite() throws {
        let person = try JSONValue.parse(#"{"id":"p1","state":"sent","sentAt":"2026-12-23T10:05:00.000Z","reply":null}"#)
        let out = try PdfRequest.saved(fixture("before"), set: [("message", .null), ("final", .string("school/Lease signed.pdf"))], person: person, now: "2026-12-23T11:00:00Z")
        XCTAssertEqual(out, try fixture("after"))
        // the people written back as they were read change nothing but the time
        let same = try PdfRequest.saved(fixture("before"), people: PdfRequest.row("r1", fixture("before"), root: URL(fileURLWithPath: "/")).people.map { p in
            var j = p.json
            if let s = j["sent"]?.string { j = j.setting("sent", .string(PdfRequest.kept(s, root: URL(fileURLWithPath: "/")))) }
            return PdfRequest.Person(json: j.setting("sent", j["sent"]?.string.map { .string($0.hasPrefix("/") ? String($0.dropFirst()) : $0) }))
        }, now: "2026-12-23T10:04:00Z")
        XCTAssertEqual(same, try fixture("before"))
    }

    func testUnknownLinesAndDetailsStay() throws {
        let text = try fixture("before").replacingOccurrences(of: "people:", with: "colour: \"red\"\n# a note\npeople:")
            .replacingOccurrences(of: #""name":"Daniel Kim""#, with: #""name":"Daniel Kim","nick":"Dan""#).replacingOccurrences(of: #"{"kind":"sign","#, with: #"{"kind":"sign","tilt":2,"#)
        try put(file("r1"), text)
        let r = try PdfRequest.save(root: root, id: "r1", person: .object([("id", .string("p2")), ("email", .string("dan@example.com"))]), write: put).row
        var after = try String(contentsOf: file("r1"), encoding: .utf8)
        let moved = after.components(separatedBy: "\n").filter { !text.components(separatedBy: "\n").contains($0) }
        XCTAssertTrue(moved.allSatisfy { $0.contains("\"p2\"") || $0.hasPrefix("updated: ") }, "\(moved)")
        // the whole list, from this device's own rows
        var people = r.people
        people[0].boxes[0].rect = [60, 300, 240, 340]
        _ = try PdfRequest.save(root: root, id: "r1", people: people, write: put)
        after = try String(contentsOf: file("r1"), encoding: .utf8)
        for w in ["colour: \"red\"\n# a note\npeople:", #""nick":"Dan""#, #""tilt":2"#, #""rect":[60,300,240,340]"#, #""sent":"school/Lease to sign.pdf""#] { XCTAssertTrue(after.contains(w), w) }
    }

    func testNewPathsDeletedAndBadIds() throws {
        let pdf = root.appendingPathComponent("school/Lease to sign.pdf").path
        let r = try PdfRequest.save(root: root, set: [("name", .string("Lease")), ("latest", .string(pdf)), ("pdf", .string("/elsewhere/Lease.pdf"))],
                                    people: [PdfRequest.Person(id: "p1", name: "Asha")], write: put)
        let text = try String(contentsOf: file(r.row.id), encoding: .utf8)
        XCTAssertTrue(text.hasPrefix(PdfRequest.head + "made: \""))
        XCTAssertTrue(text.contains("latest: \"school/Lease to sign.pdf\"\n") && text.contains("pdf: \"/elsewhere/Lease.pdf\"\n"), text)
        XCTAssertEqual(r.row.latest, pdf)
        XCTAssertEqual(r.file, "signing/\(r.row.id).yaml")
        _ = try PdfRequest.save(root: root, id: r.row.id, set: [("gone", .string("2026-12-23"))], write: put)
        XCTAssertTrue(PdfRequest.all(root: root).isEmpty)
        _ = try PdfRequest.save(root: root, id: r.row.id, set: [("gone", .null)], write: put)
        XCTAssertEqual(PdfRequest.all(root: root).count, 1)
        XCTAssertThrowsError(try PdfRequest.save(root: root, id: "../x", write: put))
        XCTAssertThrowsError(try PdfRequest.save(root: root, id: "rnone", write: put))
        XCTAssertThrowsError(try PdfRequest.save(root: root, people: [PdfRequest.Person(id: "p1"), PdfRequest.Person(id: "p1")], write: put))
        // a path from the folder never climbs out of it; a laptop's own path stays as it is
        XCTAssertEqual(PdfRequest.whole("../../secret.pdf", root: root), root.appendingPathComponent("secret.pdf").path)
        XCTAssertEqual(PdfRequest.whole("C:\\Users\\a\\Lease.pdf", root: root), "C:\\Users\\a\\Lease.pdf")
    }

    func testTurnsAndWords() throws {
        var a = PdfRequest.Person(id: "p1", name: " Asha  Rao "), b = PdfRequest.newPerson([a], name: "Dan")
        a.email = "Asha@Example.com"
        XCTAssertEqual(PdfRequest.checked([a, b]).problem, "Dan needs an email address")
        b.email = "asha@example.com"
        XCTAssertEqual(PdfRequest.checked([a, b]).problem, "asha@example.com is there twice")
        b.email = "dan@example.com"
        let me = PdfRequest.newPerson([a, b], name: "Me", me: true)
        let l = PdfRequest.checked(PdfRequest.meFirst([a, b, me])).people
        XCTAssertEqual(l.map(\.id), ["p3", "p1", "p2"])
        XCTAssertEqual(l[1].name, "Asha Rao")
        XCTAssertEqual(l[1].email, "asha@example.com")
        XCTAssertEqual(PdfRequest.holders(l, allAtOnce: true).map(\.id), ["p3"], "he signs first")
        let r = PdfRequest(json: .object([("id", .string("r1")), ("state", .string("open")), ("order", .string("order")), ("people", .array(l.map(\.json)))]))
        XCTAssertEqual(r.after(l[0]).map(\.id), ["p1"])
        XCTAssertEqual(l.map(r.says), ["signs first", "after the one before", "after the one before"])
        XCTAssertEqual(PdfRequest.day("2026-12-25"), "Friday 25 December")
        XCTAssertNotNil(PdfRequest.date("2026-12-23T10:05:00.000Z"))
        XCTAssertNotNil(PdfRequest.date("2026-12-23T10:05:00Z"))
    }

    func testNothingIsWrittenOver() {
        let dir = root.appendingPathComponent("school")
        XCTAssertEqual(PdfRequest.beside(dir, name: "Lease.pdf", words: "to sign").lastPathComponent, "Lease to sign (2).pdf")
        XCTAssertEqual(PdfRequest.beside(dir, name: "Lease.pdf", words: "signed by A/B.").lastPathComponent, "Lease signed by A B.pdf")
    }

    /// He sends every email himself: no file of this feature has a word of Mail's sending in it, and of Mail's commands they call
    /// only ones that read.
    func testNothingInTheFeatureSends() throws {
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let pdf = repo.appendingPathComponent("Sources/Pdf")
        let names = try FileManager.default.contentsOfDirectory(atPath: pdf.path).filter { $0.hasPrefix("PdfRequest") }
        XCTAssertGreaterThanOrEqual(names.count, 3)
        let all = names.map { pdf.appendingPathComponent($0) } + [repo.appendingPathComponent("Packages/NexusCore/Sources/NexusCore/PdfRequest.swift"),
                                                                   repo.appendingPathComponent("tools/pdfedit/engine-request.js")]
        for u in all {
            let text = try String(contentsOf: u, encoding: .utf8)
            for bad in ["mailSend", "mailDraft", "mailSaveDraft", "MFMail", "mailto:"] { XCTAssertNil(text.range(of: bad, options: .caseInsensitive), "\(u.lastPathComponent) has \(bad)") }
            for part in text.components(separatedBy: "mail.call(").dropFirst() {
                XCTAssertTrue(["\"mailPerson\"", "\"mailThread\"", "\"mailAttachment\"", "\"mailContacts\""].contains { part.hasPrefix($0) }, "\(u.lastPathComponent): \(part.prefix(40))")
            }
        }
    }
}
