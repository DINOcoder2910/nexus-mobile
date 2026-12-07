import XCTest
@testable import NexusCore

/// Nexus Messages' encryption against the laptop's (nexus core/src/msgcrypto.rs `golden::fixed_vectors_open` pins the same vectors),
/// and the chat's fold.
final class MsgCryptoTests: XCTestCase {
    let a = Data(repeating: 7, count: 32)
    let b = Data(repeating: 9, count: 32)

    func testOpensWhatTheLaptopSealed() throws {
        XCTAssertEqual(try MsgCrypto.publicOf(a), "E75P6uryBMf9M1j8nAByGIHRdCeBKCJ+xnTzf3/pe20=")
        XCTAssertEqual(try MsgCrypto.publicOf(b), "V9tLNZ8jrl4Ubk4lEgVnBHIlBjSMFQwUdT0Mkz0E1CE=")
        let body = "6bfpIRtFcnBwbQY2QCYKJcJkPG0lWjbgmcob7Da3Pb62dG9AuFOeI0x++zkYpRy+8plWlsG8"
        let key = "9+Fw//j1Gt3T+W7JoO9YLGU3jP6NxBRBDAkqP/24xUWaLUpP/oWUAzvjW6V99lI0G2hXCdJd9UMd3Q49"
        let plain = try MsgCrypto.open(secret: b, myDev: "b1", fromDev: "a1", fromPub: MsgCrypto.publicOf(a), conv: "conv1", msgId: "m1", body: body, wrapped: key)
        XCTAssertEqual(String(decoding: plain, as: UTF8.self), #"{"t":"text","text":"hola"}"#)
        // moved to another conversation: refused
        XCTAssertThrowsError(try MsgCrypto.open(secret: b, myDev: "b1", fromDev: "a1", fromPub: MsgCrypto.publicOf(a), conv: "conv2", msgId: "m1", body: body, wrapped: key))
        let blob = Data(base64Encoded: "wOVcZVWg1VVMeLTxbxJFNHjyR6L30yeivipa+Uj4OBkLAqM=")!
        XCTAssertEqual(try MsgCrypto.openBlob(keyB64: Data(repeating: 5, count: 32).base64EncodedString(), sealed: blob), Data("OIL RIG".utf8))
        XCTAssertEqual(MsgCrypto.safetyNumber([try MsgCrypto.publicOf(a)], [try MsgCrypto.publicOf(b)]),
                       "64262 05640 67923 66178 61271 69150 03239 42157 86169 42824 20990 63087")
        XCTAssertEqual(MsgCrypto.safetyNumber([try MsgCrypto.publicOf(b)], [try MsgCrypto.publicOf(a)]),
                       "64262 05640 67923 66178 61271 69150 03239 42157 86169 42824 20990 63087")
    }

    func testSealsForEachReader() throws {
        let c = MsgCrypto.newSecret()
        let readers = [("b1", try MsgCrypto.publicOf(b))]
        let s = try MsgCrypto.seal(secret: a, fromDev: "a1", conv: "k", msgId: "m9", readers: readers, plain: Data("hi".utf8))
        XCTAssertEqual(s.keys.count, 1)
        let wrapped = s.keys[0].1
        XCTAssertEqual(try MsgCrypto.open(secret: b, myDev: "b1", fromDev: "a1", fromPub: MsgCrypto.publicOf(a), conv: "k", msgId: "m9", body: s.body, wrapped: wrapped), Data("hi".utf8))
        XCTAssertThrowsError(try MsgCrypto.open(secret: c, myDev: "b1", fromDev: "a1", fromPub: MsgCrypto.publicOf(a), conv: "k", msgId: "m9", body: s.body, wrapped: wrapped))
        let key = MsgCrypto.randomB64(32)
        XCTAssertEqual(try MsgCrypto.openBlob(keyB64: key, sealed: MsgCrypto.sealBlob(keyB64: key, plain: Data("x".utf8))), Data("x".utf8))
    }

    func testFold() throws {
        let lines = try [
            #"{"at":1,"id":"m1","from":"me","m":{"t":"text","text":"hola"}}"#,
            #"{"at":2,"id":"m2","from":"k","m":{"t":"text","text":"unit 8?","reply":"m1"}}"#,
            #"{"at":3,"id":"m3","from":"k","m":{"t":"react","to":"m1","emoji":"👍"}}"#,
            #"{"at":4,"id":"m4","from":"me","m":{"t":"edit","to":"m1","text":"hola!"}}"#,
            #"{"at":5,"id":"m5","from":"k","m":{"t":"edit","to":"m1","text":"not hers"}}"#,
            #"{"at":6,"id":"m6","from":"me","m":{"t":"file","name":"Voice note.m4a","mime":"audio/mp4","size":10,"kind":"audio","voice":true,"dur":7.2}}"#,
            #"{"at":7,"id":"m7","from":"me","m":{"t":"calllog","video":true,"secs":75,"missed":false}}"#,
        ].map { try JSONValue.parse($0) }
        let f = MsgModel.fold(lines: lines, me: "me", members: ["me", "k"], nameOf: { $0 == "k" ? "Kyra" : "Murtaza" })
        XCTAssertEqual(f.count, 4)
        XCTAssertEqual(f[0].text, "hola!")
        XCTAssertTrue(f[0].edited)
        XCTAssertTrue(f[0].read)
        XCTAssertFalse(f[2].read)
        XCTAssertEqual(f[0].reactions, [MsgReaction(emoji: "👍", who: ["k"])])
        XCTAssertEqual(f[1].replyText, "hola")
        XCTAssertEqual(f[2].gist, "🎤 Voice note (0:07)")
        XCTAssertEqual(f[3].text, "You called: Video call · 1:15")
        XCTAssertEqual(MsgModel.splitInvite(" https://g14.example.ts.net:8443/#nx-abc ").server, "https://g14.example.ts.net:8443")
        XCTAssertEqual(MsgModel.splitInvite("nx-abc").code, "nx-abc")
    }

    /// disappearing messages, as msg.rs: a message keeps the timer it was sent under; when its time is up it and what points at it go
    func testDisappearing() throws {
        let lines = try [
            #"{"at":1000,"id":"a","from":"k","m":{"t":"text","text":"before"}}"#,
            #"{"at":2000,"id":"t1","from":"me","m":{"t":"timer","secs":60}}"#,
            #"{"at":3000,"id":"b","from":"k","m":{"t":"text","text":"secret"}}"#,
            #"{"at":3500,"id":"r","from":"me","m":{"t":"react","to":"b","emoji":"👍"}}"#,
            #"{"at":4000,"id":"t2","from":"k","m":{"t":"timer","secs":0}}"#,
            #"{"at":5000,"id":"c","from":"k","m":{"t":"text","text":"after"}}"#,
        ].map { try JSONValue.parse($0) }
        let early = MsgModel.fold(lines: lines, me: "me", members: ["me", "k"], nameOf: { $0 == "me" ? "Murtaza" : "Kyra" }, now: 10_000)
        XCTAssertEqual(early.map(\.text), ["before", "You turned on disappearing messages: 1 minute", "secret", "Kyra turned off disappearing messages", "after"])
        XCTAssertEqual(early[2].expires, 63_000)
        XCTAssertNil(early[0].expires)
        let late = MsgModel.fold(lines: lines, me: "me", members: ["me", "k"], nameOf: { _ in "Kyra" }, now: 70_000)
        XCTAssertFalse(late.contains { $0.text == "secret" })
        XCTAssertEqual(MsgModel.expired(lines, now: 70_000), ["b", "r"])
        XCTAssertEqual(MsgModel.timer(lines), 0)
        XCTAssertEqual(MsgModel.timerWord(7_776_000), "90 days")
    }

    /// a quiz, as msg.rs: the answer and why come with it, and each person's first answer stands
    func testQuiz() throws {
        let lines = try [
            #"{"at":1,"id":"q","from":"me","m":{"t":"poll","q":"pH of 0.01 M HCl?","opts":["1","2","12"],"multi":false,"answer":1,"why":"-log(0.01) = 2"}}"#,
            #"{"at":2,"id":"v1","from":"k","m":{"t":"vote","to":"q","picks":[0]}}"#,
            #"{"at":3,"id":"v2","from":"k","m":{"t":"vote","to":"q","picks":[1]}}"#,
        ].map { try JSONValue.parse($0) }
        let p = try XCTUnwrap(MsgModel.fold(lines: lines, me: "me", members: ["me", "k"], nameOf: { $0 }).first?.poll)
        XCTAssertEqual(p.answer, 1)
        XCTAssertEqual(p.why, "-log(0.01) = 2")
        XCTAssertEqual(p.opts.map(\.who), [["k"], [], []])
    }

    func testEndedPoll() throws {
        let lines = try [
            #"{"at":1,"id":"p","from":"me","m":{"t":"poll","q":"When?","opts":["4 pm","6 pm"],"multi":false}}"#,
            #"{"at":2,"id":"e1","from":"k","m":{"t":"pollend","to":"p"}}"#,
            #"{"at":3,"id":"v1","from":"k","m":{"t":"vote","to":"p","picks":[0]}}"#,
            #"{"at":4,"id":"e2","from":"me","m":{"t":"pollend","to":"p"}}"#,
            #"{"at":5,"id":"v2","from":"k","m":{"t":"vote","to":"p","picks":[1]}}"#,
        ].map { try JSONValue.parse($0) }
        let p = try XCTUnwrap(MsgModel.fold(lines: lines, me: "me", members: ["me", "k"], nameOf: { $0 }).first?.poll)
        XCTAssertTrue(p.closed)
        XCTAssertEqual(p.opts.map(\.who), [["k"], []], "only the asker ends it; no votes after")
    }

    func testSharedList() throws {
        let lines = try [
            #"{"at":1,"id":"l","from":"me","m":{"t":"list","title":"Lab prep","items":["Goggles","Burette"]}}"#,
            #"{"at":2,"id":"t1","from":"k","m":{"t":"tick","to":"l","i":1,"done":true}}"#,
            #"{"at":3,"id":"t2","from":"k","m":{"t":"tick","to":"l","add":"Indicator"}}"#,
            #"{"at":4,"id":"t3","from":"me","m":{"t":"tick","to":"l","i":0,"done":true}}"#,
        ].map { try JSONValue.parse($0) }
        let f = MsgModel.fold(lines: lines, me: "me", members: ["me", "k"], nameOf: { $0 == "k" ? "Kyra" : "Murtaza" })
        let l = try XCTUnwrap(f.first?.list)
        XCTAssertEqual(f.count, 1)
        XCTAssertEqual(l.items.map(\.text), ["Goggles", "Burette", "Indicator"])
        XCTAssertEqual(l.items.map(\.done), ["You", "Kyra", nil])
        XCTAssertEqual(f.first?.gist, "☑ Lab prep")
    }

    /// a study group's session, as msg.rs: a card with its countdown, `rsvp` joins and leaves it
    func testStudySession() throws {
        let lines = try [
            #"{"at":1,"id":"s","from":"k","m":{"t":"session","title":"Chemistry unit 8","mins":50,"until":3000000}}"#,
            #"{"at":2,"id":"r1","from":"me","m":{"t":"rsvp","to":"s","on":true}}"#,
            #"{"at":3,"id":"r2","from":"k","m":{"t":"rsvp","to":"s","on":false}}"#,
        ].map { try JSONValue.parse($0) }
        XCTAssertTrue(MsgModel.shown(lines[0]["m"]))
        XCTAssertFalse(MsgModel.shown(lines[1]["m"]))
        XCTAssertEqual(MsgModel.gist(lines[0]["m"]), "⏱ Chemistry unit 8 · 50 min")
        let f = MsgModel.fold(lines: lines, me: "me", members: ["me", "k"], nameOf: { $0 == "k" ? "Kyra" : "Murtaza" })
        XCTAssertEqual(f.count, 1)
        let ses = try XCTUnwrap(f.first?.session)
        XCTAssertEqual(ses.title, "Chemistry unit 8")
        XCTAssertEqual(ses.mins, 50)
        XCTAssertEqual(ses.going, ["me"], "I joined, she left")
        // 42 min 10 s left at 470 s in; Join runs a focus to its end (5 min at the least)
        XCTAssertEqual(ses.line(now: 470_000), "42:10 left · 1 in")
        XCTAssertEqual(ses.joinMinutes(now: 470_000), 42)
        XCTAssertEqual(ses.joinMinutes(now: 2_900_000), 5)
        XCTAssertEqual(ses.line(now: 3_100_000), "50 min · over")
        XCTAssertEqual(MsgModel.clock(3_725), "1:02:05")
    }

    /// links and marks, as the laptop's messages/format.tsx: a link's own _ is not a mark
    func testRichText() {
        let s = MsgRich.spans("*Bold* plan: _redo_ ~unit 7~ then `pH = -log[H+]` at https://example.com/a_b_c")
        XCTAssertEqual(s.first, MsgRich.Span("Bold", bold: true))
        XCTAssertTrue(s.contains(MsgRich.Span("redo", italic: true)))
        XCTAssertTrue(s.contains(MsgRich.Span("unit 7", strike: true)))
        XCTAssertTrue(s.contains(MsgRich.Span("pH = -log[H+]", code: true)))
        XCTAssertEqual(s.last, MsgRich.Span("https://example.com/a_b_c", link: "https://example.com/a_b_c"))
        XCTAssertEqual(MsgRich.plain("*Bold* plan: _redo_ ~unit 7~ then `x`"), "Bold plan: redo unit 7 then x")
        XCTAssertEqual(MsgRich.spans("2*3*4 and snake_case_name"), [MsgRich.Span("2*3*4 and snake_case_name")])
        XCTAssertEqual(MsgRich.spans("```\nlet x = 1\n```"), [MsgRich.Span("let x = 1", code: true)])
        XCTAssertEqual(MsgRich.links("see https://a.org and http://b.net/x."), ["https://a.org", "http://b.net/x"])
        // ||spoilers|| hide in previews and until tapped; $maths$ shows as its TeX; money stays words
        XCTAssertEqual(MsgRich.plain("Q3: ||42|| ok"), "Q3: ▒▒▒ ok")
        XCTAssertTrue(MsgRich.spans("x ||$a^2$|| y").contains(MsgRich.Span("a^2", code: true, spoiler: true)))
        XCTAssertEqual(MsgRich.spans("the book was $5 and $10"), [MsgRich.Span("the book was $5 and $10")])
        XCTAssertFalse(String(MsgRich.attributed("a ||secret|| b", hide: true).characters).contains("secret"))
    }

    /// a link card from a friend keeps only an http(s) url, its words and a data: picture (the laptop's msg.rs link_card)
    func testLinkCard() throws {
        let ok = MsgLink(try JSONValue.parse(#"{"url":"https://chem.org/t","title":"Titration","desc":"pH","site":"Chem","img":"data:image/png;base64,AAAA"}"#))
        XCTAssertEqual(ok?.title, "Titration"); XCTAssertEqual(ok?.img, "data:image/png;base64,AAAA")
        XCTAssertNil(MsgLink(try JSONValue.parse(#"{"url":"javascript:alert(1)","title":"x"}"#)))
        XCTAssertNil(MsgLink(try JSONValue.parse(#"{"url":"https://a.org","title":"x","img":"data:text/html;base64,AA"}"#))?.img)
    }

    /// pins (shared, latest first, an unpin takes it off) and @mentions, as the laptop's msg.rs
    func testPinsAndMentions() throws {
        let lines = try [
            #"{"at":1,"id":"m1","from":"k","m":{"t":"text","text":"Exam Tuesday 9:00"}}"#,
            #"{"at":2,"id":"m2","from":"k","m":{"t":"text","text":"@murtaza notes?"}}"#,
            #"{"at":3,"id":"p1","from":"me","m":{"t":"pin","to":"m1"}}"#,
            #"{"at":4,"id":"p2","from":"k","m":{"t":"pin","to":"m2"}}"#,
            #"{"at":5,"id":"p3","from":"k","m":{"t":"pin","to":"m2","on":false}}"#,
        ].map { try JSONValue.parse($0) }
        let f = MsgModel.fold(lines: lines, me: "me", members: ["me", "k"], nameOf: { $0 == "k" ? "Kyra" : "Murtaza Khan" })
        XCTAssertEqual(f[2].text, "You pinned \"Exam Tuesday 9:00\"")
        XCTAssertTrue(f[1].mention)
        XCTAssertFalse(f[0].mention)
        XCTAssertEqual(MsgModel.pinned(lines: lines, items: f).map(\.id), ["m1"])
        XCTAssertTrue(MsgModel.mentions("hey @Everyone", "Zara"))
        XCTAssertFalse(MsgModel.mentions("email me@zara.com", "Zara Ali"))
        XCTAssertTrue(MsgModel.mentions("(@zara!)", "Zara Ali"))
        // a poll: one vote each, a new vote replaces hers
        let pl = try [
            #"{"at":1,"id":"q1","from":"me","m":{"t":"poll","q":"Study when?","opts":["6 pm","8 pm"]}}"#,
            #"{"at":2,"id":"v1","from":"k","m":{"t":"vote","to":"q1","picks":[0]}}"#,
            #"{"at":3,"id":"v2","from":"k","m":{"t":"vote","to":"q1","picks":[1]}}"#,
            #"{"at":4,"id":"v3","from":"me","m":{"t":"vote","to":"q1","picks":[1, 0]}}"#,
            #"{"at":5,"id":"f1","from":"k","m":{"t":"text","text":"from #general","fwd":true}}"#,
            #"{"at":6,"id":"c1","from":"k","m":{"t":"text","text":"Lab write-up","card":{"kind":"task","title":"Lab write-up","due":"2026-12-09"}}}"#,
        ].map { try JSONValue.parse($0) }
        let pf = MsgModel.fold(lines: pl, me: "me", members: ["me", "k"], nameOf: { $0 })
        XCTAssertEqual(pf[0].poll?.opts.map(\.who.count), [0, 2])
        XCTAssertEqual(pf[0].gist, "📊 Study when?")
        XCTAssertTrue(pf[1].fwd)
        XCTAssertEqual(pf[2].card, MsgCard(title: "Lab write-up", due: "2026-12-09"))
        XCTAssertEqual(pf[2].gist, "✅ Lab write-up")
    }
}
