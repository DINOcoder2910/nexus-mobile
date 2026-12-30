import XCTest
@testable import NexusCore

/// The Wallet's Swift side over the real core, with made-up data in a folder of its own. Secrets are marked, and looked for in
/// everything that isn't a secret.
final class WalletCoreTests: XCTestCase {
    private var root = URL(fileURLWithPath: NSTemporaryDirectory())
    private var at: WalletWhere { WalletWhere(data: root.appendingPathComponent("data"), keep: root.appendingPathComponent("keep")) }
    private let utc = TimeZone(secondsFromGMT: 0)!
    /// 2026-12-29 19:42 UTC
    private let now = Date(timeIntervalSince1970: 1_798_573_320)

    override func setUpWithError() throws {
        root = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("wallet-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: root) }

    private func made() throws -> (WalletStore, String) {
        let key = try WalletStore.newKey()
        return (try WalletStore.make(at, recovery: key, device: "ipad", now: now), key)
    }
    private func filled() throws -> (WalletStore, String) {
        let (w, key) = try made()
        for i in WalletSample.items(now: now, zone: utc) { _ = try w.add(i.kind, i.fields, now: now) }
        return (w, key)
    }
    private func row(_ w: WalletStore, _ title: String) throws -> WalletRow { try XCTUnwrap(w.list(now: now, zone: utc).first { $0.title == title }) }
    private func fails(_ words: String, _ f: () throws -> Void) {
        XCTAssertThrowsError(try f()) { XCTAssertEqual($0.localizedDescription, words) }
    }

    func testShelvesAndFilters() throws {
        let (w, _) = try filled()
        let rows = try w.list(now: now, zone: utc)
        let s = WalletShelves(rows)
        XCTAssertEqual(s.now.map(\.title), ["DEL to HND", "Hotel Sample"])
        XCTAssertEqual(s.next.map(\.title), ["Garden tickets"])
        XCTAssertEqual(s.undated.map(\.title), ["Sample Rail open ticket"])
        XCTAssertEqual(s.rest.count, 13)
        XCTAssertEqual(s.pastTrips.map(\.name), ["Mumbai"])
        XCTAssertEqual(s.pastTrips[0].rows.map(\.title), ["DEL to BOM", "Harbour Sample Inn"])
        XCTAssertTrue(s.old.isEmpty && s.removed.isEmpty && s.justAdded.isEmpty)
        XCTAssertTrue(WalletShelves(rows, .travel).rest.isEmpty)
        XCTAssertEqual(WalletShelves(rows, .cards).rest.map(\.title), ["Aadhaar", "Passport", "Sample Bank"])
        XCTAssertEqual(WalletShelves(rows, .passwords).rest.count, 5)
        XCTAssertEqual(WalletShelves(rows, .keys).rest.count, 5)
        XCTAssertTrue(WalletShelves(rows, .keys).pastTrips.isEmpty)
    }

    func testAwayBackRemovedAndForGood() throws {
        let (w, _) = try filled()
        let card = try row(w, "Sample Bank").id, past = try row(w, "DEL to BOM").id, flight = try row(w, "DEL to HND").id
        try w.putAway(card, now: now)
        try w.putAway(flight, now: now)
        try w.bringBack(past, now: now)
        var s = WalletShelves(try w.list(now: now, zone: utc))
        XCTAssertEqual(s.old.map(\.id), [card])
        XCTAssertEqual(s.kept.map(\.id), [past])
        XCTAssertEqual(s.pastTrips.map(\.name), ["Tokyo", "Mumbai"])
        try w.remove(card, now: now)
        s = WalletShelves(try w.list(now: now, zone: utc))
        XCTAssertEqual(s.removed.map(\.id), [card])
        XCTAssertTrue(s.old.isEmpty)
        try w.restore(card, now: now)
        XCTAssertEqual(try row(w, "Sample Bank").shelf, .old)
        try w.remove(card, now: now)
        try w.removeForGood(card, now: now)
        XCTAssertFalse(try w.list(now: now, zone: utc).contains { $0.id == card })
        // two flights over without a trip are each their own
        _ = try w.add("pass", ["title": "A to B", "type": "train", "start": "2026-01-02T10:00"], now: now)
        XCTAssertEqual(WalletShelves(try w.list(now: now, zone: utc)).pastTrips.map(\.name), ["Tokyo", "Mumbai", "A to B"])
    }

    func testWords() throws {
        let (w, _) = try filled()
        func corner(_ t: String, _ later: Double = 0) throws -> String { WalletWords.corner(try row(w, t), now: now + later * 86_400, zone: utc) }
        func line(_ t: String, _ later: Double = 0) throws -> String { WalletWords.line(try row(w, t), now: now + later * 86_400, zone: utc) }
        XCTAssertEqual(try corner("DEL to HND"), "Tonight")
        XCTAssertEqual(try line("DEL to HND"), "Tokyo, tonight at 9:40 PM")
        XCTAssertEqual(WalletWords.number(try row(w, "DEL to HND")), "Flight NX 412")
        XCTAssertEqual(try corner("Hotel Sample"), "Tomorrow")
        XCTAssertEqual(try line("Hotel Sample"), "Tokyo, tomorrow, check in from 3 PM")
        XCTAssertEqual(try corner("Hotel Sample", 2), "Until 3 Jan")
        XCTAssertEqual(try line("Hotel Sample", 2), "Tokyo, until 3 Jan")
        XCTAssertEqual(try corner("Garden tickets"), "2 Jan")
        XCTAssertEqual(try corner("Garden tickets", 400), "2 Jan 2027")
        XCTAssertEqual(try corner("Sample Rail open ticket"), "No date")
        XCTAssertEqual(try corner("Sample Bank"), "Ends 0000")
        XCTAssertEqual(try line("Sample Bank"), "Visa, runs out Mar 2031")
        XCTAssertEqual(try corner("Passport"), "Runs out Mar 2031")
        XCTAssertEqual(try corner("Passport", 1600), "Ran out Mar 2031")
        XCTAssertEqual(try corner("Aadhaar"), "")
        XCTAssertEqual(try line("shop.example"), "someone@example.com")
        for (t, y, m) in [("03/31", 2031, 3), ("3/2031", 2031, 3), ("2031-03", 2031, 3)] {
            XCTAssertEqual(WalletWords.month(t)?.year, y)
            XCTAssertEqual(WalletWords.month(t)?.month, m)
        }
        XCTAssertNil(WalletWords.month("soon"))
        // the day is the one where the pass is: 1 AM on the 30th in Tokyo is still the 29th here
        let id = try w.add("pass", ["title": "Late", "type": "train", "start": "2026-12-30T06:00", "zone": "540"], now: now)
        XCTAssertEqual(WalletWords.corner(try w.item(id, now: now, zone: utc), now: now, zone: utc), "Today")
    }

    func testACardsLastFour() throws {
        let (w, _) = try made()
        let id = try w.add("card", ["title": "Sample Bank", "number": "0000 0000 0000 1234"], now: now)
        XCTAssertEqual(try w.item(id)["last4"], "1234")
        try w.edit(id, ["network": "Visa"], now: now)
        XCTAssertEqual(try w.item(id)["last4"], "1234")
        try w.edit(id, ["number": "0000000000005678"], now: now)
        XCTAssertEqual(try w.item(id)["last4"], "5678")
        XCTAssertEqual(WalletWords.corner(try w.item(id)), "Ends 5678")
        try w.edit(id, ["number": nil], now: now)
        XCTAssertEqual(try w.item(id)["network"], "Visa")
        XCTAssertEqual(try w.item(id)["last4"], "")
        // too short a number to give four of it away
        XCTAssertNil(WalletCard.lastFour("00001234"))
        // the last four of an ID stay secret
        let pass = try w.add("id", ["title": "Passport", "number": "000000001234"], now: now)
        XCTAssertFalse(try w.item(pass).fields.values.contains { $0.contains("1234") })
    }

    func testNoSecretInListsSearchAndErrors() throws {
        let (w, key) = try made()
        let marked = ["number": "0000 MARKED", "cvv": "MARKED", "pin": "MARKED"]
        let id = try w.add("card", marked.merging(["title": "TITLED"]) { $1 }, photos: [WalletPicture(type: "image/jpeg", bytes: Data("MARKED".utf8))], now: now)
        _ = try w.add("login", ["title": "Sample", "site": "shop.example", "password": "MARKED"], now: now)
        _ = try w.add("note", ["title": "Sample note", "hidden": "MARKED"], now: now)
        var rows = try w.list(now: now, zone: utc) + w.search("titled", now: now, zone: utc) + w.search("sample", now: now, zone: utc)
        rows.append(try w.item(id, now: now, zone: utc))
        XCTAssertEqual(rows.count, 7)
        for r in rows {
            XCTAssertFalse(([r.title] + Array(r.fields.values)).contains { $0.contains("MARKED") })
            XCTAssertFalse((WalletWords.corner(r, now: now) + WalletWords.line(r, now: now)).contains("MARKED"))
            XCTAssertEqual("\(r) \(String(reflecting: r))", "WalletRow WalletRow")
        }
        XCTAssertTrue(try w.search("marked", now: now).isEmpty)
        XCTAssertEqual(try w.secret(id, "pin"), "MARKED")
        XCTAssertEqual(try w.photo(id, "photo"), Data("MARKED".utf8))
        let tries: [() throws -> Void] = [
            { _ = try w.secret(id, "title") }, { _ = try w.secret(id, "otp") }, { _ = try w.photo(id, "photo2") }, { try w.edit(id, ["kind": "MARKED"]) },
            { _ = try w.item("MARKED") }, { _ = try WalletStore.make(self.at, recovery: key, device: "ipad") },
            { _ = try WalletStore.open(self.at, try w.place(), recovery: "MARKED", device: "ipad") },
        ]
        for t in tries {
            XCTAssertThrowsError(try t()) { e in
                XCTAssertTrue(e is WalletFailure)
                let said = "\(e) \(e.localizedDescription)"
                for m in ["MARKED", "TITLED", key] { XCTAssertFalse(said.contains(m)) }
            }
        }
        // nothing of it is on the disk in plain either
        let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)
        for case let u as URL in e! { if let d = try? Data(contentsOf: u) { XCTAssertNil(d.range(of: Data("MARKED".utf8))); XCTAssertNil(d.range(of: Data("TITLED".utf8))) } }
    }

    func testMakeOpenLock() throws {
        let (w, key) = try made()
        let place = try w.place()
        XCTAssertEqual(try WalletStore.look(at), [place])
        let id = try w.add("card", ["title": "Sample Bank", "pin": "0000"], now: now)
        w.lock()
        fails("The Wallet is locked.") { _ = try w.list() }
        fails("The Wallet is locked.") { _ = try w.search("sample") }
        fails("The Wallet is locked.") { _ = try w.item(id) }
        fails("The Wallet is locked.") { _ = try w.secret(id, "pin") }
        fails("The Wallet is locked.") { _ = try w.photo(id, "photo") }
        fails("The Wallet is locked.") { _ = try w.add("note", ["title": "x"]) }
        fails("The Wallet is locked.") { try w.edit(id, ["title": "x"]) }
        fails("The Wallet is locked.") { try w.edit(id, ["number": "0"]) }
        fails("The Wallet is locked.") { _ = try w.load() }
        fails("The Wallet is locked.") { _ = try w.place() }
        XCTAssertThrowsError(try WalletStore.open(at, place, recovery: WalletStore.newKey(), device: "ipad"))
        let again = try WalletStore.open(at, place, recovery: key, device: "ipad")
        XCTAssertEqual(try again.secret(id, "pin"), "0000")
    }

    func testTheTravelPartAndDrops() throws {
        let (w, key) = try filled()
        let slot = try WalletSlotKeys.of(recovery: key, w.place())
        XCTAssertEqual(try JSONDecoder().decode(WalletSlotKeys.self, from: JSONEncoder().encode(slot)), slot)
        let card = try row(w, "Sample Bank").id
        w.lock()
        let travel = try WalletStore.openTravel(at, slot, device: "ipad")
        XCTAssertFalse(travel.whole)
        XCTAssertTrue(try travel.list(now: now, zone: utc).allSatisfy { $0.kind == "pass" })
        XCTAssertTrue(try travel.search("sample bank", now: now, zone: utc).isEmpty)
        XCTAssertThrowsError(try travel.secret(card, "pin"))
        XCTAssertThrowsError(try travel.add("card", ["title": "x"], now: now))
        _ = try travel.add("pass", ["title": "Ferry", "type": "other", "start": "2027-01-05"], now: now)
        // added while locked, and one of them taken back
        _ = try WalletStore.drop(at, slot, device: "ipad", "card", ["title": "Dropped card", "number": "0000000000004321"], now: now)
        let undone = try WalletStore.drop(at, slot, device: "ipad", "note", ["title": "Undone"], now: now)
        XCTAssertTrue(try WalletStore.takeBack(at, slot, device: "ipad", undone))
        XCTAssertFalse(try travel.list(now: now, zone: utc).contains { $0.title == "Dropped card" })
        let all = try WalletStore.open(at, slot.place, recovery: key, device: "ipad")
        let s = WalletShelves(try all.list(now: now, zone: utc))
        XCTAssertEqual(s.justAdded.map(\.title), ["Dropped card"])
        XCTAssertEqual(WalletWords.corner(s.justAdded[0]), "Ends 4321")
        XCTAssertTrue(s.next.contains { $0.title == "Ferry" })
        XCTAssertFalse(s.rest.contains { $0.title == "Undone" })
        try all.seen(s.justAdded[0].id, now: now)
        XCTAssertTrue(WalletShelves(try all.list(now: now, zone: utc)).justAdded.isEmpty)
    }

    func testKinds() throws {
        XCTAssertEqual(WalletKinds.all.map(\.id), ["card", "id", "pass", "login", "key", "note", "document"])
        let card = WalletKinds.asks("card")
        XCTAssertEqual(card.map(\.id), ["title", "number", "expiry", "cvv", "pin", "name", "bank", "network", "type", "lost", "note"])
        XCTAssertEqual(card.filter(\.secret).map(\.id), ["number", "cvv", "pin"])
        XCTAssertEqual(WalletKinds.asks("login").filter(\.secret).map(\.id), ["password", "otp"])
        XCTAssertFalse(WalletKinds.asks("pass", type: "hotel").contains { $0.id == "gate" })
        XCTAssertTrue(WalletKinds.asks("pass", type: "flight").contains { $0.id == "gate" })
        for t in WalletKinds.passTypes { XCTAssertGreaterThan(WalletKinds.asks("pass", type: t.id).count, 8) }
        // every field the core has, but those never typed, has a label of its own
        for k in WalletKinds.all { for f in k.fields { XCTAssertFalse(f.label == f.id || f.label.contains("_"), "\(k.id) \(f.id)") } }
        // one the core gets later comes last, and stays secret
        let later = WalletKinds.read(#"[{"kind":"note","part":"locked","open":["text","title"],"secret":["hidden","new_one"]}]"#)[0]
        XCTAssertEqual(later.fields.map(\.id), ["title", "text", "hidden", "new_one"])
        XCTAssertEqual(later.fields.last?.label, "New one")
        XCTAssertEqual(later.fields.last?.secret, true)
    }

    func testAnAirlinesBarcode() throws {
        let f = try XCTUnwrap(WalletBarcode.flights(WalletSample.barcode(day: "2026-12-29"), format: "aztec", today: "2026-12-29").first)
        XCTAssertEqual(f["title"], "DEL to HND")
        XCTAssertEqual(f["start"], "2026-12-29")
        XCTAssertEqual([f["carrier"], f["line"], f["seat"], f["barcode_format"]], ["NX", "412", "24A", "aztec"])
        XCTAssertTrue(WalletBarcode.flights("https://shop.example", format: "qr").isEmpty)
        let (w, _) = try made()
        let id = try w.add("pass", f, now: now)
        XCTAssertEqual(try w.item(id).fields["barcode"], f["barcode"])
        XCTAssertNil(try w.list(now: now)[0].fields["barcode"])
    }

    func testClosingByItself() {
        var c = WalletClock(openedAt: 100)
        XCTAssertFalse(c.isOver(at: 219))
        c.touched(at: 200)
        XCTAssertFalse(c.isOver(at: 319))
        XCTAssertTrue(c.isOver(at: 320))
        // a touch after the time was up doesn't open it again
        c.touched(at: 321)
        XCTAssertTrue(c.isOver(at: 321))
        // away: 30 seconds, whatever happens in between
        c = WalletClock(openedAt: 0)
        c.left(at: 10)
        c.left(at: 30)
        c.touched(at: 35)
        XCTAssertEqual(c.closesAt, 40)
        XCTAssertTrue(c.cameBack(at: 39))
        XCTAssertEqual(c.closesAt, 120)
        c.left(at: 50)
        XCTAssertFalse(c.cameBack(at: 80))
        XCTAssertTrue(c.isOver(at: 81))
        // being away doesn't give more than the two minutes
        c = WalletClock(openedAt: 0)
        c.left(at: 100)
        XCTAssertEqual(c.closesAt, 120)
    }

    func testTypingARecoveryKey() throws {
        let key = try WalletStore.newKey()
        let bare = key.replacingOccurrences(of: "-", with: "")
        XCTAssertEqual(WalletKeyTyping.state("  "), .empty)
        XCTAssertEqual(WalletKeyTyping.state("abc-de f"), .more(19))
        XCTAssertEqual(WalletKeyTyping.shaped("abcdefo il"), "ABCDE-F011")
        XCTAssertEqual(WalletKeyTyping.shaped(bare.lowercased() + "AAA"), key)
        XCTAssertEqual(WalletKeyTyping.state(bare.lowercased()), .good(key))
        for bad in ["ABU", "AB!", String(bare.dropLast()) + (bare.last == "A" ? "B" : "A"), bare + "A"] {
            guard case .wrong(let words) = WalletKeyTyping.state(bad) else { XCTFail("not wrong"); continue }
            XCTAssertFalse(words.contains(bad))
        }
        let g = key.split(separator: "-").map(String.init)
        XCTAssertTrue(WalletKeyTyping.confirms(key, group: 2, typed: " " + g[2].lowercased()))
        XCTAssertFalse(WalletKeyTyping.confirms(key, group: 2, typed: g[1] == g[2] ? "" : g[1]))
        XCTAssertFalse(WalletKeyTyping.confirms(key, group: 5, typed: ""))
    }

    func testTheFolderIsKeptOut() {
        XCTAssertTrue(WalletFiles.has("wallet") && WalletFiles.has("wallet/ab/1/x.nxw") && WalletFiles.has("Wallet/x"))
        XCTAssertFalse(WalletFiles.has("wallets/x.md") || WalletFiles.has("notes/wallet/x.md"))
    }
}
