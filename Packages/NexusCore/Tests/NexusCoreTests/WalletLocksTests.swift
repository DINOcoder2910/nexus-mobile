import XCTest
@testable import NexusCore

/// Change the locks over the real core, stopped at every point it can stop at: nothing is lost, the right key opens, and it goes on.
/// Made-up data in folders of its own.
final class WalletLocksTests: XCTestCase {
    private struct Dead: Error {}
    private struct Away: Error {}

    /// The kept keys, and a counter of every step. At step `stopAt` everything stops, as when the app is ended: from then on nothing works
    /// until `revive`. A write stops before it is done, after it, or halfway (what was there gone, the new one not there).
    private final class Fake: WalletKeeper, @unchecked Sendable {
        enum Where: CaseIterable { case before, halfway, after }
        private let lock = NSLock()
        private var items: [WalletKept: String] = [:]
        private var slotData: Data?
        private(set) var steps = 0
        private(set) var questions = 0
        var stopAt = Int.max
        var stop = Where.before
        private(set) var dead = false
        var saysNo = false

        func revive() { dead = false; stopAt = .max; steps = 0 }
        /// true: this is where it stops
        private func here() throws -> Bool {
            if dead { throw Dead() }
            steps += 1
            if steps == stopAt { dead = true; return true }
            return false
        }
        private func write(halfway: () -> Void = {}, _ f: () -> Void) throws {
            try lock.withLock {
                guard try here() else { return f() }
                switch stop {
                case .before: break
                case .halfway: halfway()
                case .after: f()
                }
                throw Dead()
            }
        }
        var going: @Sendable () async -> Bool { { [self] in lock.withLock { ((try? here()) ?? true) == false } } }

        func read(_ which: [WalletKept], reason: String) async throws -> [WalletKept: String] {
            try lock.withLock {
                if try here() { throw Dead() }
                questions += 1
                if saysNo { throw Away() }
                return items.filter { which.contains($0.key) }
            }
        }
        // (the old keys' list is never gone in between: the app keeps a second one while it changes it)
        func keep(_ which: WalletKept, _ value: String) throws { try write(halfway: { if which != .old { self.items[which] = nil } }) { self.items[which] = value } }
        func remove(_ which: WalletKept) throws { try write { self.items[which] = nil } }
        func slot() throws -> WalletSlotKeys? { try slotData.map { try JSONDecoder().decode(WalletSlotKeys.self, from: $0) } }
        func setSlot(_ s: WalletSlotKeys) throws { let d = try JSONEncoder().encode(s); try write { self.slotData = d } }
        subscript(_ k: WalletKept) -> String? { get { lock.withLock { items[k] } } set { lock.withLock { items[k] = newValue } } }
    }

    private var root = URL(fileURLWithPath: NSTemporaryDirectory())
    private let now = Date(timeIntervalSince1970: 1_798_573_320)
    private func place(_ data: String, _ keep: String) -> WalletWhere { WalletWhere(data: root.appendingPathComponent(data), keep: root.appendingPathComponent(keep)) }
    private var at: WalletWhere { place("data", "keep") }

    override func setUpWithError() throws {
        root = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("locks-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: root) }

    private func locks(_ f: Fake, _ w: WalletWhere? = nil) -> WalletLocks { WalletLocks(w ?? at, device: "ipad", kept: f, going: f.going) }

    /// A Wallet of a card with a photo, a pass and a password, open and kept.
    private func made(_ w: WalletWhere? = nil) throws -> (WalletStore, Fake, String) {
        let w = w ?? at, key = try WalletStore.newKey(), f = Fake()
        let s = try WalletStore.make(w, recovery: key, device: "ipad", now: now)
        _ = try s.add("card", ["title": "Sample Bank", "pin": "0000"], photos: [WalletPicture(type: "image/jpeg", bytes: Data(repeating: 7, count: 100))], now: now)
        _ = try s.add("pass", ["title": "DEL to HND", "type": "flight"], now: now)
        _ = try s.add("login", ["title": "shop.example", "password": "SAMPLE"], now: now)
        f[.recovery] = key
        try f.setSlot(WalletSlotKeys.of(recovery: key, s.place()))
        f.revive()
        return (s, f, key)
    }
    private func titles(_ s: WalletStore) throws -> [String] { try s.list(now: now).map(\.title).sorted() }
    private let all = ["DEL to HND", "Sample Bank", "shop.example"]
    private func whole(_ s: WalletStore, _ why: String) throws {
        XCTAssertEqual(try titles(s), all, why)
        let card = try XCTUnwrap(s.list(now: now).first { $0.title == "Sample Bank" }, why)
        XCTAssertEqual(try s.secret(card.id, "pin"), "0000", why)
        XCTAssertEqual(try s.photo(card.id, "photo").count, 100, why)
    }
    private func rest(_ f: Fake, epoch: Int, key: String, _ why: String) throws {
        let slot = try XCTUnwrap(f.slot(), why)
        XCTAssertEqual(slot.place.epoch, epoch, why)
        XCTAssertNil(slot.step, why)
        XCTAssertNil(slot.olds, why)
        XCTAssertEqual(f[.recovery], key, why)
        XCTAssertNil(f[.new], why)
        XCTAssertNil(f[.old], why)
        XCTAssertEqual(try WalletStore.epochs(at, of: slot.place.wallet), [epoch], why)
        // the travel key goes with the epoch
        XCTAssertEqual(try titles(WalletStore.openTravel(at, slot, device: "ipad")), ["DEL to HND"], why)
    }

    private func change(_ l: WalletLocks, _ s: WalletStore, _ new: String) async throws {
        let o = try await l.change(s, to: new, reason: "")
        let before = try await l.settle(o.store, o.olds, now: now)
        XCTAssertTrue(before.isEmpty)
        o.store.lock()
    }

    func testTheWholeChange() async throws {
        let (s, f, old) = try made()
        let new = try WalletStore.newKey()
        try await change(locks(f), s, new)
        XCTAssertEqual(f.questions, 1)
        try rest(f, epoch: 2, key: new, "changed")
        let o = try await locks(f).open(reason: "")
        try whole(o.store, "open after")
        XCTAssertThrowsError(try WalletStore.open(at, o.slot.place, recovery: old, device: "ipad"))
    }

    /// Every step, stopped before it, halfway and after it; then the app starts again.
    func testStoppedAnywhere() async throws {
        let base = root
        for how in Fake.Where.allCases {
            var n = 1, finished = false
            while !finished {
                root = base.appendingPathComponent("\(how)-\(n)")
                let why = "\(how) \(n)"
                let (s, f, old) = try made()
                let new = try WalletStore.newKey()
                f.stopAt = n
                f.stop = how
                do { try await change(locks(f), s, new) } catch {}
                finished = !f.dead
                s.lock()
                f.revive()

                // what shows with no question: the travel passes
                let at0 = try XCTUnwrap(f.slot(), why)
                XCTAssertEqual(try titles(WalletStore.openTravel(at, at0, device: "ipad")), ["DEL to HND"], why)
                var o = try await locks(f).open(reason: "")
                XCTAssertEqual(f.questions, finished ? 2 : f.questions, why)
                try whole(o.store, why)
                if o.slot.step == .sealing {
                    XCTAssertEqual(o.slot.place.epoch, 1, why)
                    let store = o.store
                    o = try await locks(f).goOn(store, reason: "")
                    store.lock()
                }
                let left = try await locks(f).settle(o.store, o.olds, now: now)
                XCTAssertTrue(left.isEmpty, why)
                try whole(o.store, why)
                // once more, so that what was left over is cleared too
                o = try await locks(f).open(reason: "")
                try whole(o.store, why)
                let epoch = o.slot.place.epoch
                try rest(f, epoch: epoch, key: epoch == 1 ? old : new, why)
                n += 1
            }
            XCTAssertGreaterThan(n, 15, "it should have had more steps to stop at")
        }
        root = base
    }

    func testTakenBackAnywhere() async throws {
        let base = root
        for how in Fake.Where.allCases {
            var n = 1, finished = false
            while !finished {
                root = base.appendingPathComponent("\(how)-\(n)")
                let why = "\(how) \(n)"
                let (s, f, old) = try made()
                let new = try WalletStore.newKey()
                // everything sealed, the new locks not in use yet
                try f.keep(.new, new)
                var slot = try XCTUnwrap(f.slot())
                slot.step = .sealing
                try f.setSlot(slot)
                try s.changeLocks(new, now: now)
                try f.keep(.old, WalletOldKey.json([WalletOldKey(epoch: 1, key: old)]))
                f.revive()
                f.stopAt = n
                f.stop = how
                do { _ = try await locks(f).takeBack(s, reason: "") } catch {}
                finished = !f.dead
                s.lock()
                f.revive()
                let o = try await locks(f).open(reason: "")
                if o.slot.step == .sealing { _ = try await locks(f).takeBack(o.store, reason: "") }
                try whole(o.store, why)
                let again = try await locks(f).open(reason: "")
                try whole(again.store, why)
                try rest(f, epoch: 1, key: old, why)
                n += 1
            }
        }
        root = base
    }

    func testTheNewKeyIsGoneWhileSealing() async throws {
        let (s, f, old) = try made()
        let new = try WalletStore.newKey()
        f.stopAt = 5 // new kept, read, asked, the slot, asked: nothing sealed yet
        do { try await change(locks(f), s, new); XCTFail("it didn't stop") } catch {}
        f.revive()
        XCTAssertEqual(try f.slot()?.step, .sealing)
        try s.changeLocks(new, now: now)
        f[.new] = nil
        let o = try await locks(f).open(reason: "")
        do { _ = try await locks(f).goOn(o.store, reason: ""); XCTFail("it went on without the key") } catch { XCTAssertTrue(error is WalletLocks.NewKeyGone) }
        do { _ = try await locks(f).takeBack(o.store, reason: ""); XCTFail("it went back without the key") } catch { XCTAssertTrue(error is WalletLocks.NewKeyGone) }
        do { _ = try await locks(f).goOn(o.store, typed: old, reason: ""); XCTFail("it took the old key") } catch { XCTAssertTrue(error is WalletFailure) }
        let done = try await locks(f).goOn(o.store, typed: new.lowercased(), reason: "")
        _ = try await locks(f).settle(done.store, done.olds, now: now)
        try rest(f, epoch: 2, key: new, "typed")
    }

    // MARK: another device

    /// The phone was offline with a changed PIN and a new note while the iPad changed the locks. Its own copy has them; the synced folder
    /// has the new locks only.
    private func offline() async throws -> (phone: Fake, old: String, new: String) {
        let ipad = place("data", "ipad-keep")
        let (s, f, old) = try made(ipad)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("apart"), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: root.appendingPathComponent("data/wallet"), to: root.appendingPathComponent("apart/wallet"))
        let phone = Fake()
        phone[.recovery] = old
        try phone.setSlot(XCTUnwrap(f.slot()))
        phone.revive()
        let p = try WalletStore.open(place("apart", "keep"), s.place(), recovery: old, device: "phone")
        let card = try XCTUnwrap(p.list(now: now).first { $0.title == "Sample Bank" })
        try p.edit(card.id, ["pin": "1111"], now: now + 60)
        _ = try p.add("note", ["title": "Bike lock", "hidden": "SAMPLE-0000"], now: now + 60)
        p.lock()
        let new = try WalletStore.newKey()
        try await change(WalletLocks(ipad, device: "ipad", kept: f), s, new)
        return (phone, old, new)
    }
    private func look(_ o: WalletLocks.Opened, _ f: Fake, _ why: String) async throws {
        try whole(o.store, why)
        XCTAssertEqual(o.slot.olds, [1], why)
        let before = try await locks(f).settle(o.store, o.olds, now: now)
        XCTAssertEqual(before.map(\.epoch), [1], why)
        let b = try XCTUnwrap(before.first, why)
        XCTAssertEqual(b.rows.map(\.title).sorted(), ["Bike lock", "Sample Bank"], why)
        let card = try XCTUnwrap(b.rows.first { $0.kind == "card" }, why)
        let (epoch, item) = try XCTUnwrap(WalletBefore.split(card.id), why)
        XCTAssertEqual(epoch, 1)
        XCTAssertNil(WalletBefore.split(item))
        XCTAssertEqual(try b.store?.secret(item, "pin"), "1111", why)
        XCTAssertEqual(try b.store?.photo(item, "photo").count, 100, why)
        XCTAssertEqual(try o.store.secret(item, "pin"), "0000", why)
        b.store?.lock()
    }

    func testJoiningFromAnOlderEpoch() async throws {
        let (f, _, new) = try await offline()
        let o = try await locks(f).join(new, reason: "")
        XCTAssertEqual(f.questions, 1)
        try await look(o, f, "joined")

        // not seen yet: the locks aren't changed again, and it is all there at the next opening
        do { _ = try await locks(f).change(o.store, to: WalletStore.newKey(), reason: ""); XCTFail("changed over what he hasn't seen") } catch {
            XCTAssertEqual(error as? WalletFailure, WalletLocks.waits)
        }
        let again = try await locks(f).open(reason: "")
        try await look(again, f, "opened again")

        try await locks(f).seen(again.store, 1, reason: "")
        try rest(f, epoch: 2, key: new, "seen")
        try whole(again.store, "seen")
    }

    func testJoiningStoppedAnywhere() async throws {
        let base = root
        for how in Fake.Where.allCases {
            var n = 1, finished = false
            while !finished {
                root = base.appendingPathComponent("\(how)-\(n)")
                let why = "\(how) \(n)"
                let (f, _, new) = try await offline()
                f.stopAt = n
                f.stop = how
                do { _ = try await locks(f).join(new, reason: "") } catch {}
                finished = !f.dead
                f.revive()
                // it opens by itself with what is kept, or asks for a key again: the new one then does
                var o: WalletLocks.Opened?
                do { o = try await locks(f).open(reason: "") } catch { XCTAssertTrue(error is WalletLocks.KeyGone, why) }
                if o?.slot.place.epoch != 2 {
                    if let o { XCTAssertTrue(try titles(o.store).contains("Bike lock"), why) }
                    o = try await locks(f).join(new, reason: "")
                }
                try await look(XCTUnwrap(o), f, why)
                n += 1
            }
        }
        root = base
    }

    func testJoiningAskedAndRefused() async throws {
        let (f, old, new) = try await offline()
        f.saysNo = true
        do { _ = try await locks(f).join(new, reason: ""); XCTFail("joined without his face") } catch { XCTAssertTrue(error is Away) }
        XCTAssertEqual(f[.recovery], old)
        XCTAssertEqual(try f.slot()?.place.epoch, 1)
        XCTAssertNil(try f.slot()?.olds)
        // the passcode was off for a while: the old key is gone, and it goes on without
        f.saysNo = false
        f[.recovery] = nil
        let o = try await locks(f).join(new, reason: "")
        XCTAssertNil(o.slot.olds)
        try whole(o.store, "without the old key")
    }

    func testAnotherDevicesLocksWhileSealingHere() async throws {
        let (f, old, new) = try await offline()
        var slot = try XCTUnwrap(f.slot())
        slot.step = .sealing
        try f.setSlot(slot)
        // the same key as the one being changed to: only part may be sealed under it
        f[.new] = new
        do { _ = try await locks(f).join(new, reason: ""); XCTFail("joined its own half change") } catch { XCTAssertTrue(error is WalletFailure) }
        XCTAssertEqual(f[.recovery], old)
        XCTAssertEqual(try f.slot()?.step, .sealing)
        // another device's: that one wins, and what is here stays readable
        f[.new] = try WalletStore.newKey()
        let mine = try await locks(f).open(reason: "")
        do { _ = try await locks(f).goOn(mine.store, reason: ""); XCTFail("two changes at once") } catch { XCTAssertTrue(error is WalletFailure) }
        let o = try await locks(f).join(new, reason: "")
        XCTAssertNil(o.slot.step)
        XCTAssertNil(f[.new])
        try await look(o, f, "the other's")
    }

    func testDamagedFilesDontWaitForEver() async throws {
        let (f, _, new) = try await offline()
        let o = try await locks(f).join(new, reason: "")
        // every file of the old epoch is broken in the only copy there is
        let dir = root.appendingPathComponent("keep")
        let files = try XCTUnwrap(FileManager.default.enumerator(at: dir, includingPropertiesForKeys: [.isRegularFileKey])?.allObjects as? [URL])
        for u in files where try u.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true && u.deletingLastPathComponent().path.hasSuffix("1") {
            try Data("broken".utf8).write(to: u)
        }
        let before = try await locks(f).settle(o.store, o.olds, now: now)
        XCTAssertEqual(before.count, 1)
        XCTAssertTrue(before.first?.rows.isEmpty == true)
        try await locks(f).seen(o.store, 1, reason: "")
        XCTAssertNil(f[.old])
        XCTAssertNil(try f.slot()?.olds)
        try whole(o.store, "after")
    }

    // MARK: small things

    func testAnOldSlotStillReads() throws {
        let t = #"{"place":{"wallet":"00","epoch":1},"travel":"AAAA","drop":"AAAA"}"#
        let s = try JSONDecoder().decode(WalletSlotKeys.self, from: Data(t.utf8))
        XCTAssertEqual(s.place.epoch, 1)
        XCTAssertNil(s.step)
        XCTAssertNil(s.olds)
        XCTAssertFalse("\(WalletOldKey(epoch: 1, key: "MARKED"))".contains("MARKED"))
    }

    func testWhatToBlockAndChange() throws {
        let key = try WalletStore.newKey()
        let w = try WalletStore.make(at, recovery: key, device: "ipad", now: now)
        for i in WalletSample.items(now: now) { _ = try w.add(i.kind, i.fields, now: now) }
        let rows = try w.list(now: now)
        XCTAssertEqual(WalletLocks.toBlock(rows).map(\.title), ["Sample Bank"])
        XCTAssertEqual(WalletLocks.toBlock(rows).first?["lost"], "0000 000 000")
        XCTAssertEqual(WalletLocks.toChange(rows).count, 8)
        XCTAssertEqual(WalletLocks.toChange(rows).first?.title, "films.example")
    }

    func testTheSecondTestKey() throws { XCTAssertEqual(try WalletKeyTyping.read(WalletSample.newKey), WalletSample.newKey) }
}
