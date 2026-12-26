import XCTest
@testable import NexusCore

/// Round 5 of joining up Nexus's places (Dec 4 2026): `nexus://` links as the laptop writes them, a task's `source:` read and
/// written, an event's subject, and the widget's glance, on the sample folder.
final class NexusLinksTests: XCTestCase {
    var dir: URL!
    let today = "2026-11-11"

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("nexus-links-\(UUID().uuidString)")
        try SampleFolder.make(at: dir, today: today)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    func testLinksAsTheLaptopWritesThem() {
        XCTAssertEqual(NexusLinkTarget.read("nexus://board/notebooks%2FChem%2FR3%2FLesson%201.board?at=120.5,-40"),
                       .board(path: "notebooks/Chem/R3/Lesson 1.board", x: 120.5, y: -40))
        XCTAssertEqual(NexusLinkTarget.read("nexus://board/notebooks%2FChem%2FWeek.board"), .board(path: "notebooks/Chem/Week.board", x: nil, y: nil))
        XCTAssertEqual(NexusLinkTarget.read("nexus://recording/recordings%2F2026-12%2Fclass.m4a?at=93.2"),
                       .recording(path: "recordings/2026-12/class.m4a", at: 93.2))
        XCTAssertEqual(NexusLinkTarget.read("nexus://idea/i8k2"), .idea("i8k2"))
        XCTAssertEqual(NexusLinkTarget.read("nexus://school/northwestern/essays?name=Northwestern"), .school(id: "northwestern", name: "Northwestern"))
        XCTAssertEqual(NexusLinkTarget.read("nexus://whatsapp/Mr%20Rao%20Physics"), .whatsapp(chat: "Mr Rao Physics"))
        XCTAssertEqual(NexusLinkTarget.read("nexus://task/smp3"), .task("smp3"))
        XCTAssertEqual(NexusLinkTarget.read("nexus://project/sorter"), .project("sorter"))
        XCTAssertNil(NexusLinkTarget.read("nexus://project/"))
        XCTAssertEqual(NexusLinkTarget.read(NexusLinkTarget.subjectLink("chemistry-hl")), .subject("chemistry-hl"))
        XCTAssertEqual(NexusLinkTarget.read("nexus://today"), .place("today"))
        XCTAssertNil(NexusLinkTarget.read("https://example.com/a"))
        XCTAssertNil(NexusLinkTarget.read("nexus://board/"))
        XCTAssertEqual(NexusLinkTarget.school(id: "northwestern", name: "Northwestern").words, "Open Northwestern's essays")
    }

    /// Round 6 (R13): a task made from school mail (`nexus://schoolmail/<Outlook's id>`, schoolmail.rs) is that mail, not a place
    /// called "schoolmail"; one id only, as the laptop's source.ts reads it.
    func testSchoolMailIsTheMailItCameFrom() {
        XCTAssertEqual(NexusLinkTarget.read("nexus://schoolmail/AAMkAGI2THVSAAA%3D"), .schoolMail(id: "AAMkAGI2THVSAAA="))
        XCTAssertNil(NexusLinkTarget.read("nexus://schoolmail/"))
        XCTAssertNil(NexusLinkTarget.read("nexus://schoolmail/a/b"))
        XCTAssertEqual(NexusLinkTarget.schoolMail(id: "x").words, "School mail")
    }

    /// Round 4 (Dec 7): Prepare for it's `nexus://calendar/<day>?event=<id>` and Drop's `nexus://file/<path>`, with the laptop's path
    /// checks (nexus desktop/src/nav/source.ts `inNexus`, `inDataFolder`); a Messages chat stays the place it was.
    func testCalendarDaysAndFilesAsTheLaptopReadsThem() {
        XCTAssertEqual(NexusLinkTarget.read("nexus://calendar/2026-12-10?event=ev42"), .calendar(day: "2026-12-10"))
        XCTAssertEqual(NexusLinkTarget.read("nexus://calendar/2026-12-10"), .calendar(day: "2026-12-10"))
        XCTAssertEqual(NexusLinkTarget.read("nexus://calendar"), .place("calendar"), "the Planner's switch still opens the Calendar")
        XCTAssertEqual(NexusLinkTarget.read("nexus://calendar/soon"), .place("calendar"))
        XCTAssertEqual(NexusLinkTarget.read(DropFolder.fileLink("classes/physics-hl/files/HW sheet.pdf")), .file(path: "classes/physics-hl/files/HW sheet.pdf"))
        XCTAssertEqual(NexusLinkTarget.read("nexus://file/notes/a.md"), .file(path: "notes/a.md"))
        XCTAssertNil(NexusLinkTarget.read("nexus://file/C%3A%2FUsers%2Fx.pdf"), "a drive letter")
        XCTAssertNil(NexusLinkTarget.read("nexus://file/%2Fetc%2Fhosts"), "a leading slash")
        XCTAssertNil(NexusLinkTarget.read("nexus://file//etc/hosts"), "a leading slash")
        XCTAssertNil(NexusLinkTarget.read("nexus://file/a%5Cb.pdf"), "a backslash")
        XCTAssertNil(NexusLinkTarget.read("nexus://file/notes%2F..%2F..%2Fx"), "a ..")
        XCTAssertNil(NexusLinkTarget.read("nexus://file/"))
        XCTAssertEqual(NexusLinkTarget.read("nexus://messages/c12#m3"), .place("messages"))
        XCTAssertTrue(NexusLinkTarget.inDataFolder("Drop/a..b.pdf"), "dots inside a name are fine")
        XCTAssertFalse(NexusLinkTarget.inDataFolder("x/../y"))
        XCTAssertEqual(NexusLinkTarget.calendar(day: "2026-12-10").words, "Open the Calendar on that day")
        XCTAssertEqual(NexusLinkTarget.file(path: "a.pdf").words, "Open the file it came from")
    }

    func testSourceReadAndWritten() throws {
        var s = DataFolder.load(dir)
        let t = try XCTUnwrap(s.tasks["smap3"])
        XCTAssertEqual(t.sourceURL, "nexus://school/northwestern/essays?name=Northwestern")
        XCTAssertEqual(t.sourceLabel, "Northwestern's essays")
        let e = TaskEditor(root: dir)
        let c = try e.setSource(try XCTUnwrap(s.tasks["smp1"]), url: "https://example.com/trip?form=1", label: "The trip: form", in: s)
        XCTAssertTrue(c.after.contains("source: {url: https://example.com/trip?form=1, label: \"The trip: form\"}"), c.after)
        s = DataFolder.load(dir)
        XCTAssertEqual(s.tasks["smp1"]?.sourceURL, "https://example.com/trip?form=1")
        XCTAssertEqual(s.tasks["smp1"]?.sourceLabel, "The trip: form")
        XCTAssertEqual(s.problems, [])
        _ = try e.setSource(try XCTUnwrap(s.tasks["smp1"]), url: nil, label: nil, in: s)
        s = DataFolder.load(dir)
        XCTAssertNil(s.tasks["smp1"]?.sourceURL)
    }

    func testSharedLinkLabel() {
        XCTAssertEqual(Shared.linkLabel("https://www.nytimes.com/2026/12/04/a.html"), "nytimes.com")
        XCTAssertEqual(Shared.linkLabel("https://ib.example.org/p?q=1"), "ib.example.org")
        XCTAssertEqual(Shared.linkLabel("not a link"), "not a link")
    }

    func testEventSubjectAndGlance() throws {
        let s = DataFolder.load(dir)
        XCTAssertEqual(CaptureParse.eventWorkstream("Chemistry", in: s)?.id, "chemistry-hl")
        XCTAssertEqual(CaptureParse.eventWorkstream("Physics lesson", in: s)?.id, "physics-hl")
        XCTAssertNil(CaptureParse.eventWorkstream("", in: s))
        let day = try XCTUnwrap(Days.date(today))
        func at(_ h: Double) -> Date { day.addingTimeInterval(h * 3600) }
        let events = [DayGlance.Event(title: "Assembly", start: at(8), end: at(9)),
                      DayGlance.Event(title: "Lunch", start: at(12), end: at(13)),
                      DayGlance.Event(title: "Chemistry", start: at(13), end: at(14))]
        let g = DayGlance.make(s, today: today, now: at(10), events: events)
        XCTAssertEqual(g.nextClass, "Chemistry", "the next class, not the next event")
        XCTAssertEqual(g.classAt, at(13))
        XCTAssertEqual(g.exam, "Unit test")
        XCTAssertEqual(g.examDay, Days.add(today, 5))
        let late = DayGlance.make(s, today: today, now: at(15), events: events)
        XCTAssertNil(late.nextClass, "nothing after the day's last event")
    }

    /// An email link fills a new email in, as the laptop's readMailto (Dec 22 2026)
    func testEmailLinkFillsANewEmail() {
        let link = "mailto:ada+plc@school.example,grace@school.example?subject=PLC%20course%20%26%20page&cc=theo@school.example&BCC=me2@example.com&body=Hi%20Ada%2C%0D%0A%0D%0AIt%20is%20up%3A%20100%25.&attach=C%3A%5Csecret.txt"
        let d = EmailLink.draft(link)
        XCTAssertEqual(d?.kind, .new)
        XCTAssertEqual(d?.to, "ada+plc@school.example,grace@school.example")
        XCTAssertEqual(d?.subject, "PLC course & page")
        XCTAssertEqual(d?.cc, "theo@school.example")
        XCTAssertEqual(d?.bcc, "me2@example.com")
        XCTAssertEqual(d?.body, "Hi Ada,\n\nIt is up: 100%.")
        XCTAssertEqual(d?.files.count, 0, "a link never brings a file")
        XCTAssertEqual(EmailLink.draft("MailTo:?to=a@b.example&amp;body=50%")?.to, "a@b.example")
        XCTAssertEqual(EmailLink.draft("MailTo:?to=a@b.example&amp;body=50%")?.body, "50%", "a stray % stays")
        XCTAssertEqual(EmailLink.draft("mailto:?body=up%20100%%20done%")?.body, "up 100% done%")
        XCTAssertEqual(EmailLink.draft("mailto:a@b.example")?.subject, "")
        XCTAssertNil(EmailLink.draft("https://example.com/?a=mailto:b"))
    }

    /// Every email opens in Mail (Dec 21 2026): a Gmail link in any of Gmail's forms names its conversation, nothing else does
    func testGmailLinksNameTheirConversation() {
        XCTAssertEqual(GmailLink.thread("https://mail.google.com/mail/u/0/#all/18c9a1b2c3d4e5f6"), "18c9a1b2c3d4e5f6")
        XCTAssertEqual(GmailLink.thread("https://mail.google.com/mail/?authuser=me%40example.com#all/t3"), "t3", "the laptop's own link")
        XCTAssertEqual(GmailLink.thread("https://mail.google.com/mail/u/0/#inbox/t3"), "t3", "Gmail's #inbox link")
        XCTAssertEqual(GmailLink.thread("https://mail.google.com/mail/u/0/#label/School/FMfcgzQZ"), "FMfcgzQZ", "a label's link")
        XCTAssertNil(GmailLink.thread("https://mail.google.com/mail/u/0/#inbox"), "the Inbox itself is no conversation")
        XCTAssertNil(GmailLink.thread("https://mail.google.com/"))
        XCTAssertNil(GmailLink.thread("https://example.com/mail/#all/t3"))
        XCTAssertTrue(GmailLink.isNotHere("Nexus Mail doesn\u{2019}t have this email (it isn't in this Gmail)."))
        XCTAssertFalse(GmailLink.isNotHere("Could not reach Gmail (offline)."))
        XCTAssertEqual(GmailLink.web("t3")?.absoluteString, "https://mail.google.com/mail/#all/t3")
        XCTAssertEqual(GmailLink.web("t3", from: "https://mail.google.com/mail/u/0/#inbox/t3")?.absoluteString, "https://mail.google.com/mail/u/0/#inbox/t3")
    }
}
