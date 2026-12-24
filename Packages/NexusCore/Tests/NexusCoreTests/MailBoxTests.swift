import XCTest
@testable import NexusCore

/// Mail through the hub (MailBox.swift): the laptop's answers read here, addresses, a reply to all, the words.
final class MailBoxTests: XCTestCase {
    func testAListAndAConversationAsTheLaptopAnswers() throws {
        let list = try JSONValue.parse("""
        {"items":[{"id":"t1","subject":"Third meeting","from":"Syanne (Viral Doshi's office)","people":[],"snippet":"Mr. Doshi can meet","at":1796155000000,"unread":false,"starred":true,"labels":["INBOX","Label_1"],"count":2,"history":"9","draft":null},
        {"id":"draft:r1","subject":"Re: x","from":"Me","snippet":"","at":0,"unread":false,"starred":false,"labels":["DRAFT"],"count":1,"draft":"r1"}],"next":null,"view":"inbox"}
        """)
        let rows = MailBox.rows(list)
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows[0].count, 2)
        XCTAssertTrue(rows[0].starred)
        XCTAssertNil(rows[0].draft)
        XCTAssertEqual(rows[1].draft, "r1")

        let t = try JSONValue.parse("""
        {"id":"t1","subject":"Third meeting","labels":["INBOX"],"starred":false,"link":"https://mail.google.com/x","messages":[
        {"id":"m1","from":"Syanne","fromAddr":"office@doshi.example","mine":false,"to":"Ali <ali@example.com>","cc":"Umaima <umaima@example.com>, Me <me@example.com>","replyTo":"","subject":"Third meeting","messageId":"<doshi-1@doshi.example>","references":"","at":1,"snippet":"","text":null,"html":"<p>Dear Ali,</p><p>Friday &amp; 5pm</p>","attachments":[{"id":"a1","name":"set.pdf","size":2048,"mime":"application/pdf","cid":""}],"unread":false,"draft":false}]}
        """)
        let c = try XCTUnwrap(MailBox.conversation(t))
        XCTAssertEqual(c.messages[0].text, "Dear Ali,\n\nFriday & 5pm")
        XCTAssertEqual(c.messages[0].attachments.first?.name, "set.pdf")
        XCTAssertEqual(MailBox.size(2048), "2 KB")
    }

    /// Dec 21 2026: the laptop's sorter tags each Inbox row (bucket, important); Important is the first tab, an older G14 shows none
    func testInboxTabsImportantFirst() throws {
        let list = try JSONValue.parse("""
        {"items":[{"id":"g","subject":"Run failed","from":"DINOcoder2910","addr":"notifications@github.com","snippet":"","at":3,"unread":true,"starred":false,"labels":["INBOX"],"count":1,"draft":null,"bucket":"github","important":false},
        {"id":"p","subject":"Lab partners?","from":"Ana","addr":"ana@example.com","snippet":"","at":2,"unread":true,"starred":false,"labels":["INBOX"],"count":1,"draft":null,"bucket":"people","important":true},
        {"id":"n","subject":"A=2, B=4","from":"Brilliant","addr":"news@brilliant.org","snippet":"","at":1,"unread":false,"starred":true,"labels":["INBOX"],"count":1,"draft":null,"bucket":"newsletters","important":true},
        {"id":"s","subject":"Your subscription is renewing","from":"Apple","addr":"no_reply@email.apple.com","snippet":"","at":0,"unread":false,"starred":false,"labels":["INBOX"],"count":1,"draft":null,"bucket":"subscriptions","important":false}],"next":"pg2","view":"inbox"}
        """)
        let rows = MailBox.rows(list)
        XCTAssertEqual(MailBox.tabs.first?.id, "important")
        XCTAssertTrue(MailBox.sorted(rows))
        XCTAssertEqual(rows.filter { MailBox.inTab($0, "important") }.map(\.id), ["p", "n"], "people's mail and what he starred")
        XCTAssertEqual(rows.filter { MailBox.inTab($0, "github") }.map(\.id), ["g"])
        XCTAssertEqual(rows.filter { MailBox.inTab($0, "all") }.count, 4)
        XCTAssertEqual(rows.filter { MailBox.inTab($0, "subscriptions") }.map(\.id), ["s"])
        XCTAssertEqual(MailBox.tabs.map(\.id), ["important", "all", "people", "school", "tutors", "github", "subscriptions", "receipts", "newsletters", "updates"], "the laptop's tabs, in its order")
        XCTAssertEqual(MailBox.next(list), "pg2")
        let old = MailBox.rows(try JSONValue.parse(#"{"items":[{"id":"x","subject":"s","from":"f","snippet":"","at":1,"unread":false,"starred":false,"labels":[],"count":1,"draft":null}],"next":null}"#))
        XCTAssertFalse(MailBox.sorted(old), "no buckets: no tabs")
    }

    func testReplyToAllLeavesMeOutAndQuotesANameWithBrackets() throws {
        let m = MailBox.Message(id: "m1", from: "Syanne (Viral Doshi's office)", fromAddr: "office@doshi.example", mine: false,
                                to: "Ali <ali@example.com>", cc: "Umaima <umaima@example.com>, Me <me@example.com>", replyTo: "",
                                subject: "Third meeting", messageId: "<doshi-1@doshi.example>", references: "", at: 0, text: "Hi\nthere", draft: false, attachments: [])
        let c = MailBox.Conversation(id: "t1", subject: "Third meeting", labels: [], starred: false, messages: [m], link: "")
        let d = MailBox.reply(to: c, message: m, kind: .replyAll, me: "me@example.com", when: "Tue 1 Dec")
        XCTAssertEqual(d.to, "\"Syanne (Viral Doshi's office)\" <office@doshi.example>")
        XCTAssertEqual(d.cc, "Ali <ali@example.com>, Umaima <umaima@example.com>")
        XCTAssertEqual(d.subject, "Re: Third meeting")
        XCTAssertEqual(d.inReplyTo, "<doshi-1@doshi.example>")
        XCTAssertEqual(d.threadId, "t1")
        XCTAssertTrue(d.body.hasSuffix("> Hi\n> there"))
        let f = MailBox.reply(to: c, message: m, kind: .forward, me: "me@example.com", when: "Tue 1 Dec")
        XCTAssertEqual(f.subject, "Fwd: Third meeting")
        XCTAssertEqual(f.to, "")
        XCTAssertEqual(MailBox.addresses("\"Doe, Jo\" <jo@x.com>; ana@y.com"), ["\"Doe, Jo\" <jo@x.com>", "ana@y.com"])
        XCTAssertEqual(MailBox.name("\"Doe, Jo\" <jo@x.com>"), "Doe, Jo")
        XCTAssertEqual(MailBox.name("Syanne (Viral Doshi's office)"), "Syanne (Viral Doshi's office)")
        XCTAssertEqual(MailBox.name("Ana@Y.com"), "ana@y.com")
    }

    func testWhenAndColours() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let now = Date(timeIntervalSince1970: 1_796_155_000) // Tue 1 Dec 2026, 19:56 UTC
        XCTAssertEqual(MailBox.when(1_796_155_000_000 - 3_600_000, now: now, calendar: cal), "6:56pm")
        XCTAssertEqual(MailBox.when(1_796_155_000_000 - 86_400_000, now: now, calendar: cal), "Yesterday")
        XCTAssertEqual(MailBox.when(1_796_155_000_000 - 3 * 86_400_000, now: now, calendar: cal), "Saturday")
        XCTAssertEqual(MailBox.when(1_796_155_000_000 - 30 * 86_400_000, now: now, calendar: cal), "1 Nov")
        XCTAssertEqual(MailBox.hue("Ana"), MailBox.hue("ana"))
        XCTAssertEqual(MailBox.initial("\"Syanne"), "S")
    }

    func testDuetListsSitUnderNeedsReply() throws {
        let st = MailBox.status(try JSONValue.parse("""
        {"connected":true,"flagLabel":"Needs reply","unread":2,"flagged":1,"labels":[{"id":"L1","name":"Duet/Needs reply"},{"id":"L2","name":"School stuff"},
        {"id":"L3","name":"Duet/Waiting on them"},{"id":"L4","name":"Duet"},{"id":"L5","name":"Duet/Trips"}],
        "duetLabels":[{"id":"L3","name":"Waiting on them","count":3},{"id":"L5","name":"Duet/Trips","count":0}]}
        """))
        XCTAssertEqual(st.flagId, "L1")
        XCTAssertEqual(st.duetLabels.map(\.name), ["Waiting on them", "Trips"])
        let v = MailBox.views(st)
        XCTAssertEqual(v.map(\.id), ["inbox", "flagged", "label:L3", "label:L5", "starred", "snoozed", "drafts", "sent", "label:L2"])
        XCTAssertEqual(v[2].icon, "clock")
        XCTAssertEqual(v[2].count, 3)
        XCTAssertTrue(v[2].duet && !v[8].duet)
        XCTAssertEqual(MailBox.duetName(" duet / Read later "), "Read later")
        XCTAssertEqual(MailBox.duetName("Duet/"), "Duet/")
        XCTAssertEqual(MailBox.duetName("School"), "School")
        let rows = MailBox.rows(try JSONValue.parse(#"{"items":[{"id":"t1","from":"Ms Rao","addr":"rao@school.org"}]}"#))
        XCTAssertEqual(rows.first?.addr, "rao@school.org")
    }

    func testWhatClaudeReadAndNeedsReply() throws {
        let v = try JSONValue.parse("""
        {"items":{"t3":{"kind":"mail","key":"t3","label":"Email · Ms Rao: Redox","link":"x","subject":"chem","subjectName":"Chemistry HL","title":"Redox",
        "from":"Ms Rao","at":1,"upto":1,"summary":"The redox set is due Thursday.","reading":false,"suggestions":[
        {"id":"s1","what":"task","title":"Do the redox set","due":"2026-12-03","time":null,"why":"Due Thursday"},
        {"id":"s2","what":"event","title":"Meet Mr Doshi","due":"2026-12-04","time":"17:00","why":""},{"what":"task","title":"no id"}]},
        "t2":{"kind":"mail","key":"t2","suggestions":[],"reading":true}}}
        """)
        let r = MailBox.reads(v)
        let t3 = try XCTUnwrap(r["t3"])
        XCTAssertEqual(t3.summary, "The redox set is due Thursday.")
        XCTAssertEqual(t3.subjectName, "Chemistry HL")
        XCTAssertEqual(t3.suggestions.map(\.id), ["s1", "s2"])
        XCTAssertNil(t3.suggestions[0].time)
        XCTAssertEqual(MailBox.suggestionWhen(t3.suggestions[1]), "Fri 4 Dec 17:00")
        XCTAssertEqual(MailBox.suggestionWhen(t3.suggestions[0]), "Thu 3 Dec")
        XCTAssertEqual(t3.suggestions[1].icon, "clock")
        XCTAssertTrue(r["t2"]?.reading ?? false)
        XCTAssertFalse(r["t2"]?.isEmpty ?? true)
        XCTAssertTrue(MailBox.Read(key: "x").isEmpty)
        XCTAssertEqual(MailBox.addWords(picked: 2, of: 2), "Add all 2")
        XCTAssertEqual(MailBox.addWords(picked: 1, of: 1), "Add it")
        XCTAssertEqual(MailBox.addWords(picked: 1, of: 3), "Add 1")

        let n = MailBox.needsReply(try JSONValue.parse("""
        {"items":[{"kind":"mail","id":"t1","from":"Syanne","line":"Third meeting","at":100,"open":{"place":"mail","at":"t1"}},
        {"kind":"whatsapp","id":"mr-rao","from":"Mr Rao","line":"Lab write-up?","at":200,"open":{"place":"whatsapp"}}]}
        """))
        XCTAssertEqual(n.map(\.id), ["whatsapp-mr-rao", "mail-t1"])
        XCTAssertNil(n[0].thread)
        XCTAssertEqual(n[1].thread, "t1")
        XCTAssertTrue(n[1].isMail)
    }

    func testMailRulesReadTheLaptopsFile() {
        // the laptop's file (nexus mailrules.rs rules_text) reads back the same; a rule that does nothing is left out
        let laptop = "# Mail › rules\n- from: \"notifications@github.com\"\n  label: \"GitHub\"\n  skip_inbox: true\n- from: \"@news.example\"\n  subject: \"weekly\"\n  mark_read: true\n- from: \"idle@x.com\"\n"
        let l = MailRules.parse(laptop)
        XCTAssertEqual(l, [.init(from: "notifications@github.com", label: "GitHub", skipInbox: true), .init(from: "@news.example", subject: "weekly", read: true)])
        XCTAssertEqual(MailRules.parse(MailRules.serialize(l)), l)
        XCTAssertTrue(MailRules.serialize([]).contains("[]"))
        // the same sender again changes the rule, never doubles it
        let again = MailRules.saving(l, .init(from: "Notifications@GitHub.com", label: "Code", skipInbox: true))
        XCTAssertEqual(again.count, 2)
        XCTAssertEqual(again[0].label, "Code")
        XCTAssertEqual(MailRules.removing(again, key: "notifications@github.com|").map(\.from), ["@news.example"])
    }

    func testSavedSearchesAndFilters() {
        // the laptop's file (nexus mail.rs searches_text) reads back the same
        let laptop = "# Mail › saved searches.\n# name: ...\n- name: \"Class files\"\n  q: \"has:attachment\"\n- name: \"Lopez\"\n  q: \"from:lopez@school.org \\\"lab\\\"\"\n"
        let l = MailSearches.parse(laptop)
        XCTAssertEqual(l, [.init(name: "Class files", q: "has:attachment"), .init(name: "Lopez", q: "from:lopez@school.org \"lab\"")])
        XCTAssertEqual(MailSearches.parse(MailSearches.serialize(l)), l)
        XCTAssertEqual(MailSearches.parse(MailSearches.serialize([])), [])
        XCTAssertTrue(MailSearches.serialize([]).contains("[]"))
        XCTAssertEqual(MailSearches.parse(nil), [])
        XCTAssertEqual(MailSearches.parse("- q: is:unread\n- name: x\n  q: ''\n"), [.init(name: "is:unread", q: "is:unread")])
        // saving the same words renames; removing takes it out
        let s = MailSearches.saving(l, name: "Files", q: "has:attachment")
        XCTAssertEqual(s.map(\.name), ["Files", "Lopez"])
        XCTAssertEqual(MailSearches.saving(s, name: "", q: "is:unread").last, .init(name: "is:unread", q: "is:unread"))
        XCTAssertEqual(MailSearches.saving(s, name: "x", q: "  "), s)
        XCTAssertEqual(MailSearches.removing(s, q: "has:attachment").map(\.q), ["from:lopez@school.org \"lab\""])
        // tap filters are words in the search, on and off
        XCTAssertEqual(MailSearches.toggle("redox", "is:unread"), "redox is:unread")
        XCTAssertEqual(MailSearches.toggle("redox Is:Unread", "is:unread"), "redox")
        XCTAssertTrue(MailSearches.has("a has:attachment", "has:attachment"))
    }

    /// the laptop's deadlineHint cases (desktop/src/dates.ts)
    func testDeadlineHint() {
        XCTAssertEqual(MailBox.deadlineHint("Please send it by Friday, thanks"), "friday")
        XCTAssertEqual(MailBox.deadlineHint("Lab report\nDue Thursday"), "thursday")
        XCTAssertEqual(MailBox.deadlineHint("due on the form before this Monday"), "monday")
        XCTAssertEqual(MailBox.deadlineHint("hand in by 12th of December"), "12 december")
        XCTAssertEqual(MailBox.deadlineHint("deadline: Dec 3rd"), "dec 3")
        XCTAssertEqual(MailBox.deadlineHint("finish it tonight, no later than tonight"), "today")
        XCTAssertNil(MailBox.deadlineHint("see you on Friday"))
    }
}
