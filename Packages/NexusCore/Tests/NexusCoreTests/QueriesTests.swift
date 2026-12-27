import XCTest
@testable import NexusCore

/// The people who write to a project's mailbox (Queries): the G14's answer read, who comes first, the words, the links that open
/// Messages and WhatsApp, and an email that never has a recipient. Everyone here is invented.
final class QueriesTests: XCTestCase {
    private let answer = """
    {"project":"sorter","name":"Sorter","mailbox":{"address":"hello@project.example","connected":true,"reconnect":false,"syncedAt":1000,"readBy":"G14","readAt":900,"left":0,"reading":false,"unreadable":1,"error":null,"sign":"","country":""},
     "people":[
      {"id":"q1","at":10,"name":"Lee Example","email":"lee@example.com","phone":"","contacts":[],"prefers":"","ask":"","status":"closed","followed":null,"heard":90,"messages":[],"drafts":{},"compose":null,"wa":null,"drafting":false},
      {"id":"q2","at":20,"name":"","email":"","phone":"202 555 0117","contacts":[{"what":"Town","value":"Sampleton"},{"what":"x","value":""}],"prefers":"phone","ask":"Price?","status":"followed","followed":{"at":70,"channel":"sms"},"heard":50,
       "messages":[{"id":"a","at":50,"dir":"in","channel":"email","subject":"Price","words":""}],"marks":[{"id":"m1","at":70,"dir":"out","channel":"sms","by":"you"},{"id":"m0","at":40,"dir":"in","channel":"whatsapp","by":"you"}],"drafts":{"sms":{"body":"Hi","at":1}},"compose":null,"wa":null,"drafting":false},
      {"id":"q3","at":5,"name":"Asha Sample","email":"asha@example.com","phone":"+1 202 555 0142","contacts":[],"prefers":"whatsapp","ask":"To try them","status":"new","followed":null,"heard":30,"messages":[],
       "drafts":{"email":{"subject":"Hello","body":"Hi Asha","at":1},"whatsapp":{"body":"Hi","at":1}},
       "compose":{"to":"asha@example.com","cc":"x@example.com","bcc":"","subject":"Re: Glasses","body":"To: Asha Sample <asha@example.com>. Move this to the To field and delete this line.\\n\\nHi Asha","threadId":"t1","inReplyTo":"<1@example.com>","references":"<0@example.com> <1@example.com>"},"wa":"12025550142","drafting":true},
      {"id":"q4","at":5,"name":"Sam","email":"sam@example.com","phone":"","status":"replied","heard":60}
     ]}
    """
    private func page() throws -> Queries.Page { Queries.page(try JSONValue.parse(answer)) }

    /// in the one table, with the laptop's columns and views
    func testInTheTable() throws {
        let people = try page().people
        let columns = QueryTable.columns(now: Date(timeIntervalSince1970: 3 * 86_400))
        XCTAssertEqual(columns.map(\.id), ["name", "ask", "status", "heard", "followed", "by", "wait", "prefers", "email", "phone", "at", "calls"])
        let ctx = TableRules.ready(columns, people, today: "1970-01-04") { $0 }
        func shown(_ id: String) throws -> [String] { TableRules.look(people, try XCTUnwrap(QueryTable.views.first { $0.id == id }).look, ctx).rows.map(\.id) }
        XCTAssertEqual(try shown("open"), ["q4", "q3", "q2"])
        XCTAssertEqual(try shown("needs"), ["q4", "q3"])
        XCTAssertEqual(try shown("quiet"), ["q2"])
        XCTAssertEqual(try shown("closed"), ["q1"])
        func of(_ id: String, _ who: String) throws -> TableValue { try XCTUnwrap(columns.first { $0.id == id }).get(try XCTUnwrap(people.first { $0.id == who })) }
        XCTAssertEqual(try of("name", "q2"), .text("202 555 0117"), "nobody without a name is blank")
        XCTAssertEqual(try of("wait", "q3"), .none, "only someone he wrote to is waited for")
        XCTAssertEqual(try of("by", "q3"), .none)
    }

    func testReadsTheAnswerThoseWhoNeedHimFirst() throws {
        let p = try page()
        XCTAssertEqual(p.people.map(\.id), ["q4", "q3", "q2", "q1"])
        XCTAssertEqual(p.waiting, 2)
        XCTAssertEqual(p.open.count, 3)
        XCTAssertEqual(p.closed.map(\.id), ["q1"])
        XCTAssertTrue(p.shows)
        XCTAssertTrue(p.busy, "Claude is writing one's drafts")
        XCTAssertEqual(p.trouble, "")
        XCTAssertEqual(p.mailbox?.unreadable, 1)
        let q2 = p.people[2]
        XCTAssertEqual(q2.who, "202 555 0117")
        XCTAssertEqual(q2.contacts, [Queries.Contact(what: "Town", value: "Sampleton")])
        XCTAssertEqual(q2.lines.map(\.id), ["m0", "a", "m1"], "mails and marks in time order")
        XCTAssertEqual(q2.lines[1].words, "Price", "a mail with no words shows its subject")
        XCTAssertEqual(q2.channels, [.sms, .whatsapp])
        XCTAssertEqual(q2.prefersWords, "Prefers a call")
        XCTAssertEqual(p.people[1].firstChannel, .whatsapp)
        XCTAssertEqual(p.people[0].firstChannel, .email)
    }

    func testAProjectWithNoMailboxShowsNothing() throws {
        let p = Queries.page(try JSONValue.parse(#"{"project":"a","name":"A","mailbox":null,"people":[]}"#))
        XCTAssertFalse(p.shows)
        XCTAssertFalse(p.busy)
        XCTAssertFalse(Queries.page(.null).shows)
    }

    func testAnEmailIsToThePersonAndNobodyElse() throws {
        let p = try page()
        let d = try XCTUnwrap(Queries.mail(p.people[1], on: p))
        XCTAssertEqual(d.to, "Asha Sample <asha@example.com>")
        XCTAssertEqual(d.cc, "", "even if an answer held one")
        XCTAssertEqual(d.body, "Hi Asha", "an older G14's first line is taken off")
        XCTAssertEqual(d.box, "sorter")
        XCTAssertEqual(d.from, "hello@project.example")
        XCTAssertEqual(d.args["box"]?.string, "sorter")
        XCTAssertEqual(d.args["to"]?.string, "Asha Sample <asha@example.com>")
        XCTAssertEqual(d.args["threadId"]?.string, "t1")
        XCTAssertNil(d.args["from"], "shown only")
        XCTAssertNil(MailBox.Draft(kind: .new).args["box"], "his own mail says no box")
        var sly = p.people[1]
        sly.name = "Eve, x@evil.example;\n"
        XCTAssertEqual(Queries.toLine(sly), "Eve x@evil.example <asha@example.com>", "a name typed on a website puts nobody else in To")
        sly.name = " "
        XCTAssertEqual(Queries.toLine(sly), "asha@example.com")
        XCTAssertEqual(Queries.gap("They cost [the price] each"), "[the price]")
        XCTAssertNil(Queries.gap("See [our page](https://example.com)"), "a link isn't a gap")
        XCTAssertTrue(Queries.stillAddressed("To: Asha <asha@example.com>. Move this to the To field and delete this line.\n\nHi"))
        XCTAssertFalse(Queries.stillAddressed("Hi Asha\nTo: you, delete this line"))
        XCTAssertNil(Queries.mail(p.people[2], on: p), "no address")
        var away = p
        away.mailbox?.connected = false
        XCTAssertNil(Queries.mail(p.people[1], on: away))
    }

    func testNumbersAsWhatsAppTakesThem() {
        XCTAssertEqual(Queries.waNumber("+1 (202) 555-0142", country: ""), "12025550142")
        XCTAssertEqual(Queries.waNumber("+44 7700 900123", country: "91"), "447700900123")
        XCTAssertEqual(Queries.waNumber("0044 7700 900123", country: ""), "447700900123")
        XCTAssertEqual(Queries.waNumber("07700 900123", country: "+44"), "447700900123")
        XCTAssertEqual(Queries.waNumber("447700900123", country: "44"), "447700900123")
        XCTAssertNil(Queries.waNumber("202 555 0117", country: ""))
        XCTAssertNil(Queries.waNumber("00000 12345", country: "91"), "as the laptop says")
        XCTAssertNil(Queries.waNumber("12", country: "1"))
        XCTAssertEqual(Queries.countryCode(" +91 "), "91")
        for bad in ["", "+", "12345", "UK", "9 1"] { XCTAssertNil(Queries.countryCode(bad), bad) }
    }

    func testLinksCarryTheWords() {
        var p = Queries.Person(id: "q")
        p.phone = "+1 202 555 0142"
        p.wa = "12025550142"
        let words = "Hi Ana & José,\nis 5+5 = 10%? #1"
        let enc = "Hi%20Ana%20%26%20Jos%C3%A9%2C%0Ais%205%2B5%20%3D%2010%25%3F%20%231"
        XCTAssertEqual(Queries.smsLink(p, text: words)?.absoluteString, "sms:+12025550142&body=" + enc)
        XCTAssertEqual(Queries.waLink("12025550142", text: words)?.absoluteString, "https://wa.me/12025550142?text=" + enc)
        p.wa = nil
        p.phone = "(202) 555 0117"
        XCTAssertEqual(Queries.smsLink(p, text: "Hi")?.absoluteString, "sms:2025550117&body=Hi")
        p.phone = ""
        XCTAssertNil(Queries.smsLink(p, text: "Hi"))
        XCTAssertNil(Queries.waLink("", text: "Hi"))
        XCTAssertNil(Queries.waLink("+1202", text: "Hi"))
    }

    func testCallsAreInTheLog() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let day = 86_400_000.0
        let ms = 1_800_000_000_000.0
        func person(_ calls: [JSONValue], followed: Double) -> Queries.Person? {
            Queries.person(.object([("id", .string("q")), ("status", .string("followed")), ("heard", .number(ms - 9 * day)),
                                    ("followed", .object([("at", .number(followed)), ("channel", .string("call"))])), ("calls", .array(calls))]))
        }
        let spoke = JSONValue.object([("id", .string("c1")), ("at", .number(ms - 3 * day)), ("ended", .number(ms - 3 * day + 720_000)),
                                      ("recording", .string("recordings/a")), ("note", .string("Wants a pair"))])
        let missed = JSONValue.object([("id", .string("c2")), ("at", .number(ms - 2 * day)), ("missed", .bool(true))])
        let p = try XCTUnwrap(person([spoke], followed: ms - 3 * day))
        XCTAssertEqual(p.lines.first?.words, "Wants a pair")
        XCTAssertEqual(Queries.callWords(p.lines[0], now: now, calendar: cal), "Call, 12 min, " + Queries.day(ms - 3 * day, now: now, calendar: cal) + ", recorded")
        XCTAssertEqual(Queries.statusWords(p, now: now, calendar: cal), "Called 3 days ago")
        XCTAssertEqual(Queries.lastWords(p, now: now, calendar: cal), "You last spoke 3 days ago, on a call, 12 min.")
        let q = try XCTUnwrap(person([missed, spoke], followed: ms - 2 * day))
        XCTAssertEqual(q.lines.map(\.id), ["c1", "c2"])
        XCTAssertEqual(Queries.statusWords(q, now: now, calendar: cal), "No reply, 2 days")
        XCTAssertEqual(Queries.lastWords(q, now: now, calendar: cal), "You called 2 days ago, no answer. No reply for 2 days.")
    }

    func testWords() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let now = Date(timeIntervalSince1970: 1_800_000_000) // 2027-01-15 08:00 UTC
        let ms = 1_800_000_000_000.0
        var p = Queries.Person(id: "q")
        XCTAssertEqual(Queries.statusWords(p, now: now, calendar: cal), "New")
        p.status = .followed
        p.followedAt = ms - 86_400_000
        XCTAssertEqual(Queries.statusWords(p, now: now, calendar: cal), "No reply, 1 day")
        p.followedBy = .whatsapp
        XCTAssertEqual(Queries.lastWords(p, now: now, calendar: cal), "You followed up on WhatsApp yesterday. No reply for 1 day.")
        p.followedAt = ms - 60_000
        XCTAssertEqual(Queries.statusWords(p, now: now, calendar: cal), "Followed up today")
        p.heard = ms - 30_000
        XCTAssertEqual(Queries.lastWords(p, now: now, calendar: cal), "They replied today. You haven't answered yet.")
        p.followedAt = 0
        XCTAssertEqual(Queries.lastWords(p, now: now, calendar: cal), "They wrote today. You haven't answered yet.")
        let mark = Queries.Line(id: "m", at: ms - 86_400_000, mine: true, channel: .whatsapp, words: "", mark: true)
        XCTAssertEqual(Queries.markWords(mark, now: now, calendar: cal), "You followed up on WhatsApp, yesterday")
        var b = Queries.Mailbox()
        XCTAssertEqual(Queries.readWords(b, now: now, calendar: cal), "Not read yet")
        b.syncedAt = ms - 5 * 60_000
        XCTAssertEqual(Queries.readWords(b, now: now, calendar: cal), "Read 5 min ago")
        b.syncedAt = ms - 2 * 3_600_000
        XCTAssertEqual(Queries.readWords(b, now: now, calendar: cal), "Read at 6:00am")
        b.syncedAt = ms - 86_400_000
        XCTAssertEqual(Queries.readWords(b, now: now, calendar: cal), "Read yesterday")
        b.reading = true
        XCTAssertEqual(Queries.readWords(b, now: now, calendar: cal), "Reading…")
        XCTAssertEqual(Queries.waitingWords(1), "1 needs you")
        XCTAssertEqual(Queries.waitingWords(3), "3 need you")
        var page = try self.page()
        page.people = []
        XCTAssertTrue(page.emptyWords.hasPrefix("Nobody has written yet"))
        page.mailbox?.readAt = 0
        XCTAssertTrue(page.emptyWords.hasPrefix("Reading the mailbox"))
        page.mailbox?.reconnect = true
        XCTAssertTrue(page.trouble.contains("on the laptop"))
    }

    /// Claude in the app can't read them, should a copy be here from before
    func testClaudeCantReadThem() {
        XCTAssertNotNil(ClaudeChat.refused("projects/sample/queries/q1.json", write: false))
        XCTAssertNil(ClaudeChat.refused("projects/sample/notes.md", write: false))
    }
}
