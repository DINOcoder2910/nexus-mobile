import CryptoKit
import XCTest
@testable import NexusCore

/// Claude's three tools over the real core, with made-up data. Each secret is marked and looked for wherever it may not be.
final class WalletClaudeTests: XCTestCase {
    private var root = URL(fileURLWithPath: NSTemporaryDirectory())
    private let utc = TimeZone(secondsFromGMT: 0)!
    private let now = Date(timeIntervalSince1970: 1_798_573_320)
    private var w: WalletStore!

    override func setUpWithError() throws {
        root = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("wallet-claude-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        w = try WalletStore.make(WalletWhere(data: root.appendingPathComponent("data"), keep: root.appendingPathComponent("keep")), recovery: try WalletStore.newKey(), device: "ipad", now: now)
        for i in WalletSample.items(now: now, zone: utc) {
            var f = i.fields
            if i.kind == "card" { f["pin"] = "41234"; f["cvv"] = "907" }
            if f["booking"] != nil { f["booking"] = "BOOKMARK" }
            if f["barcode"] != nil { f["barcode"] = "BARMARK" }
            _ = try w.add(i.kind, f, now: now)
        }
    }
    override func tearDown() { w = nil; try? FileManager.default.removeItem(at: root) }

    private func json(_ t: String) throws -> JSONValue { try JSONValue.parse(t) }
    private func row(_ title: String) throws -> WalletRow { try XCTUnwrap(w.list(now: now, zone: utc).first { $0.title == title }, title) }
    private func find(_ t: String) throws -> String { try WalletClaude.find(w, json(t), now: now, zone: utc) }
    private func read(_ id: String) throws -> WalletRow { try WalletClaude.item(w, .object([("id", .string(id))]), now: now, zone: utc) }
    private func change(_ id: String, _ more: String) throws -> WalletClaude.Changed { try WalletClaude.change(w, json(#"{"id": "\#(id)", \#(more)}"#), now: now, zone: utc) }
    private func undo(_ b: WalletClaude.Back) throws -> (id: String, kept: String?) { try WalletClaude.undo(w, b, now: now, zone: utc) }
    private func refused(_ part: String, line: UInt = #line, _ f: () throws -> Void) {
        XCTAssertThrowsError(try f(), line: line) { XCTAssertTrue("\($0)".contains(part), "\($0)", line: line) }
    }

    func testFindNamesSecretsAndGivesNone() throws {
        let all = try find(#"{"past": true}"#), ahead = try find("{}")
        XCTAssertTrue(all.contains(#""secrets":["cvv","number","pin"]"#) || (all.contains("\"pin\"") && all.contains("\"cvv\"")), all)
        // (an id is random letters and digits, and may hold any short number)
        let words = all.replacingOccurrences(of: #""id":"[^"]*""#, with: "", options: .regularExpression)
        for secret in ["41234", "907", "0000 0000", "SAMPLE-", "SAMPLE0000", "BOOKMARK", "BARMARK", "2000-01-01", "blue one"] { XCTAssertFalse(words.contains(secret), secret) }
        XCTAssertTrue(all.contains("DEL to BOM"))
        XCTAssertFalse(ahead.contains("DEL to BOM"))
        XCTAssertTrue(ahead.contains("2 more over or put away"))
        XCTAssertTrue(ahead.contains(#""group":"Tokyo""#))
        XCTAssertTrue(try find(#"{"words": "passport"}"#).contains("Passport"))
        XCTAssertTrue(try find(#"{"words": "nothing like it"}"#).hasPrefix("Nothing fits"))
        try w.remove(row("Passport").id, now: now)
        XCTAssertFalse(try find(#"{"past": true}"#).contains("Passport"))
    }

    func testReadGivesOneSecretByItsNameOnly() throws {
        let card = try read(row("Sample Bank").id)
        let t = WalletClaude.read(card)
        XCTAssertTrue(t.contains("2031-03") && t.contains("Someone Sample") && t.contains("last4"))
        for s in ["41234", "907", "0000 0000 0000"] { XCTAssertFalse(t.contains(s)) }
        XCTAssertNil(try WalletClaude.secret(card, json("{}")))
        XCTAssertEqual(try WalletClaude.secret(card, json(#"{"secret": "PIN"}"#)), "pin")
        refused("number") { _ = try WalletClaude.secret(card, try self.json(#"{"secret": "expiry"}"#)) }
        refused("one of its names") { _ = try WalletClaude.secret(card, try self.json(#"{"secret": true}"#)) }
        XCTAssertEqual(WalletClaude.question(card, "pin"), "Give Claude the PIN of Sample Bank?")
        XCTAssertTrue(WalletClaude.answer(card, "pin", try w.secret(card.id, "pin")).contains("41234"))
        let pass = WalletClaude.read(try read(row("DEL to HND").id))
        XCTAssertTrue(pass.contains("BOOKMARK") && pass.contains("he shows it from the Wallet"))
        XCTAssertFalse(pass.contains("BARMARK"))
        XCTAssertTrue(WalletClaude.read(try read(row("Bike lock").id)).contains("The blue one"))
        try w.remove(card.id, now: now)
        refused("no such item") { _ = try self.read(card.id) }
        w.lock()
        XCTAssertThrowsError(try find("{}"))
    }

    func testChangeAndUndo() throws {
        let id = try row("Sample Bank").id
        let c = try change(id, #""name": "Main card", "group": "Bank", "note": "for trips", "dates": {"expiry": "2032-01"}"#)
        XCTAssertEqual(c.words, "Changed the name, group, note, dates of Main card")
        var r = try read(id)
        XCTAssertEqual([r.title, r["group"], r["note"], r["expiry"]], ["Main card", "Bank", "for trips", "2032-01"])
        // he changes one himself: that one stays
        try w.edit(id, ["group": "Mine"], now: now.addingTimeInterval(1))
        XCTAssertEqual(try WalletClaude.undo(w, c.back, now: now.addingTimeInterval(2), zone: utc).kept, "Kept what changed since: group.")
        r = try read(id)
        XCTAssertEqual([r.title, r["group"], r["note"], r["expiry"]], ["Sample Bank", "Mine", "", "2031-03"])
        XCTAssertEqual(try w.secret(id, "pin"), "41234")
        XCTAssertFalse("\(c.back)".contains("Sample"))
    }

    func testAwayAndBack() throws {
        let card = try row("Sample Bank").id, past = try row("DEL to BOM").id
        let a = try change(card, #""away": true"#)
        XCTAssertEqual(a.words, "Put Sample Bank away")
        XCTAssertEqual(try row("Sample Bank").shelf, .old)
        _ = try undo(a.back)
        XCTAssertEqual(try row("Sample Bank").shelf, .current)
        let b = try change(past, #""away": false"#)
        XCTAssertEqual(try row("DEL to BOM").shelf, .kept)
        _ = try undo(b.back)
        XCTAssertEqual(try row("DEL to BOM").shelf, .past)
        refused("already") { _ = try self.change(past, #""away": true"#) }
    }

    func testAnotherPartsKindAndBack() throws {
        let id = try row("Bike lock").id
        let c = try change(id, #""kind": "pass", "group": "Tokyo", "dates": {"start": "2027-01-02T09:30"}"#)
        XCTAssertNotEqual(c.id, id)
        XCTAssertTrue(c.text.contains(c.id))
        var r = try read(c.id)
        XCTAssertEqual([r.kind, r["trip"], r["start"], r["text"]], ["pass", "Tokyo", "2027-01-02T09:30", ""])
        XCTAssertTrue(r.secrets.contains("hidden") && r.secrets.contains("text"), "a field the new kind doesn't list is a secret")
        let back = try undo(c.back)
        XCTAssertNil(back.kept)
        r = try read(back.id)
        XCTAssertEqual([r.kind, r["trip"], r["start"], r["text"]], ["note", "", "", "The blue one"])
        XCTAssertEqual(try w.secret(back.id, "hidden"), "SAMPLE-0000")
    }

    /// A change of kind must not open what was a secret: "wallet_change, then wallet_read" would be a way round the question.
    func testNoKindOpensAnothersSecret() throws {
        let kinds = WalletKinds.all
        for k in kinds { for f in k.fields where f.secret { for o in kinds { XCTAssertFalse(o.fields.contains { $0.id == f.id && !$0.secret }, "\(k.id) \(f.id) is open in \(o.id)") } } }
    }

    func testWhatChangeRefuses() throws {
        let id = try row("Sample Bank").id
        for (more, why) in [(#""pin": "1111""#, "not pin"), (#""removed": true"#, "not removed"), (#""photo": "x""#, "not photo"), (#""kind": "purse""#, "one of"), (#""name": """#, "needs a name"),
                            (#""dates": {"cvv": "1"}"#, "are expiry"), (#""dates": {"expiry": "soon"}"#, "YYYY-MM"), (#""name": "Sample Bank""#, "already"), (#""note": 5"#, "is words")] {
            refused(why) { _ = try self.change(id, more) }
        }
        refused("Say which item") { _ = try WalletClaude.change(self.w, try self.json(#"{"name": "x"}"#), now: self.now, zone: self.utc) }
        XCTAssertEqual(try row("Sample Bank").title, "Sample Bank")
    }

    func testDots() {
        var d = WalletDots()
        XCTAssertEqual(d.cover("41234"), "41234")
        d.add("41234"); d.add("12"); d.add("p@Ss-w0rd!$"); d.add("#&!*#"); d.add(#"q"uo\te9"#); d.add("a&b<c7")
        for (t, want) in [("It is 41234.", "It is ••••."), ("4 1234", "••••"), ("41-234 or 4.1.2.3.4", "•••• or ••••"), ("4 1 2 3 5", "4 1 2 3 5"), ("12 tasks", "12 tasks"),
                          ("**4**1234", "**••••"), ("the P@SS-W0RD!$ one", "the •••• one"), ("so #&!*# then", "so •••• then"), ("４１２３４", "••••"),
                          (#"{"password": "q\"uo\\te9"}"#, #"{"password": "••••"}"#), ("a&amp;b&lt;c7", "••••"), ("x?q=p%40Ss%2Dw0rd%21%24&y", "x?q=••••&y")] {
            XCTAssertEqual(d.cover(t), want)
        }
        XCTAssertTrue(d.holds("say 4123 4") && !d.holds("say 4123"))
        XCTAssertFalse("\(d)".contains("41234"))
    }

    /// As it streams, no part of a value is ever shown.
    func testDotsInPieces() {
        var d = WalletDots(); d.add("41234")
        var t = ""
        for c in "The PIN is 4 1-23 4, used at 9." {
            t.append(c)
            let seen = d.cover(t, streaming: true)
            XCTAssertFalse(seen.contains("4"), seen)
        }
        XCTAssertEqual(d.cover(t), "The PIN is ••••, used at 9.")
    }

    func testTheListIsSealed() throws {
        let f = root.appendingPathComponent("looked"), p = WalletPlace(wallet: "w", epoch: 1)
        let key = WalletLooked.key(recovery: "00000-AAAAA", p)
        XCTAssertEqual(key, WalletLooked.key(recovery: "00000 aaaaa", p))
        XCTAssertNotEqual(key, WalletLooked.key(recovery: "00000-AAAAA", WalletPlace(wallet: "w", epoch: 2)))
        let l = WalletLooked(f, key)
        try l.add(.init(title: "MARKTITLE", secret: "pin", at: now, chat: "MARKCHAT"))
        for n in 1...WalletLooked.most { try l.add(.init(title: "Item \(n)", at: now, chat: "c")) }
        XCTAssertEqual(l.lines.count, WalletLooked.most)
        XCTAssertEqual(l.lines.first?.title, "Item 500")
        let again = WalletLooked(f, key)
        XCTAssertEqual(again.lines, l.lines)
        try again.add(.init(title: "MARKTITLE", secret: "pin", at: now, chat: "MARKCHAT"))
        let raw = try Data(contentsOf: f)
        for m in ["MARKTITLE", "MARKCHAT", "pin\"", "Item"] { XCTAssertNil(raw.range(of: Data(m.utf8))) }
        // another key: nothing of it, unless the open Wallet hands it on to its new locks
        let next = SymmetricKey(size: .bits256)
        XCTAssertTrue(WalletLooked(f, next).lines.isEmpty)
        XCTAssertEqual(WalletLooked(f, next, before: again.lines).lines, again.lines)
        XCTAssertEqual(WalletLooked(f, next).lines, again.lines)
        XCTAssertTrue(WalletLooked(f, key).lines.isEmpty)
    }

    func testOutside() {
        for t in ["web_tabs", "web_tabs_do", "task_find", "task_read", "brain", "calendar_events", "capture", "task_change", "something_new"] { XCTAssertTrue(ClaudeOutside.brings(t), t) }
        for t in ["wallet_find", "wallet_read", "wallet_change", "brain_note", "calendar_add"] { XCTAssertFalse(ClaudeOutside.brings(t), t) }
    }

    func testWhatClaudeIsTold() throws {
        XCTAssertFalse(ClaudeDo.prompt(tabs: true).contains("wallet_"))
        XCTAssertFalse(ClaudeChat.system(rules: nil, device: "iPad", acts: false, wallet: true).contains("wallet_"))
        let p = ClaudeDo.prompt(tabs: true, wallet: true)
        for t in WalletClaude.tools { XCTAssertTrue(p.contains("- \(t) ")) }
        XCTAssertTrue(p.contains("unless he asked for that in his own words"))
        // his tools alone run them, not ClaudeDo's own callers; their lines name nothing
        XCTAssertTrue(WalletClaude.tools.isDisjoint(with: ClaudeDo.reads.union(ClaudeDo.changes).union(ClaudeDo.asks)))
        XCTAssertEqual(ClaudeDo.line("wallet_find", #"{"words": "MARK"}"#), "Looking in the Wallet")
        XCTAssertEqual(ClaudeDo.line("wallet_read", #"{"id": "MARK"}"#), "Reading an item in the Wallet")
        XCTAssertThrowsError(try ClaudeDo.run("wallet_find", .object([]), ClaudeDo.Hands(call: { _, _ in .null })))
        // the hub is asked to keep nothing, and gets no session to go on from
        var r = ClaudeRequest(model: "sonnet", system: "", messages: [.user("hi")], sessionId: "s1")
        XCTAssertNil(ClaudeWire.relayBody(r)["quiet"])
        r.quiet = true
        XCTAssertEqual(ClaudeWire.relayBody(r)["quiet"]?.bool, true)
        XCTAssertNil(ClaudeWire.relayBody(r)["sessionId"])
        // a card kept by an older version still reads, and the new one says only a name
        let u = try JSONDecoder().decode(ClaudeDo.Undo.self, from: Data(#"{"duet": "d1"}"#.utf8))
        XCTAssertNil(u.wallet)
    }
}
