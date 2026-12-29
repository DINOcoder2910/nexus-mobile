import CryptoKit
import Foundation

// Change the locks (nexus docs/wallet.md "If something is lost"): a new recovery key, everything sealed again under it, and what
// another device changed under the old key kept readable. No UI and no Keychain here. The order is what makes a stop anywhere safe:
// a key only goes once what takes its place is kept, so whatever is there at the next opening opens all of it.

/// How far a change has come, kept in the slot. `sealing`: the old key and epoch still are the Wallet; `swapping`: the new ones are.
public enum WalletLockStep: String, Codable, Sendable { case sealing, swapping }

/// The kept keys, each its own guarded item.
public enum WalletKept: String, CaseIterable, Sendable {
    case recovery
    /// the key being changed to
    case new
    /// a list of `WalletOldKey`
    case old
}

/// The key of an epoch that may still hold something he hasn't seen.
public struct WalletOldKey: Codable, Equatable, Sendable, CustomStringConvertible, CustomReflectable {
    public var epoch: Int
    public var key: String
    public init(epoch: Int, key: String) { self.epoch = epoch; self.key = key }
    public var description: String { "WalletOldKey" }
    public var customMirror: Mirror { Mirror(self, children: [Mirror.Child]()) }

    static func list(_ json: String?) -> [WalletOldKey] { json.flatMap { try? JSONDecoder().decode([WalletOldKey].self, from: Data($0.utf8)) } ?? [] }
    static func json(_ l: [WalletOldKey]) throws -> String { String(decoding: try JSONEncoder().encode(l), as: UTF8.self) }
}

/// Where the keys are kept: the Keychain in the app, a list in the tests.
public protocol WalletKeeper: Sendable {
    /// One question for his face opens all that is asked for. One that isn't kept is left out; it throws when he puts the question away.
    func read(_ which: [WalletKept], reason: String) async throws -> [WalletKept: String]
    /// In the place of what was there.
    func keep(_ which: WalletKept, _ value: String) throws
    func remove(_ which: WalletKept) throws
    func slot() throws -> WalletSlotKeys?
    func setSlot(_ s: WalletSlotKeys) throws
}

/// What an older epoch still has that the Wallet hasn't, to look at and enter again by hand.
public struct WalletBefore: Sendable {
    public var epoch: Int
    /// as that epoch has them, their ids marked (`id(_:_:)`): the same item can be in the Wallet too, as it is there. Empty: only files
    /// that can't be read are left
    public var rows: [WalletRow]
    /// that epoch, open, for the secrets and photos. nil: it can't be opened
    public var store: WalletStore?

    static func id(_ epoch: Int, _ item: String) -> String { "before-\(epoch)-\(item)" }
    /// nil: an id of the Wallet as it is now
    public static func split(_ id: String) -> (epoch: Int, item: String)? {
        let p = id.split(separator: "-", maxSplits: 2)
        guard p.count == 3, p[0] == "before", let e = Int(p[1]) else { return nil }
        return (e, String(p[2]))
    }
}

/// The steps of a change, of opening and of joining, over the core and a keeper. Every call reads and writes files: not on the main
/// thread. `going` is asked between steps: false (the Wallet closed) stops there, and the next opening goes on.
public struct WalletLocks: Sendable {
    public struct Stopped: Error {}
    /// The recovery key isn't kept here any more.
    public struct KeyGone: Error {}
    /// A change is under way and its new key isn't kept here any more: he has to type it.
    public struct NewKeyGone: Error {}
    public enum Phase: Int, Sendable { case sealing, keeping, dropping }

    public struct Opened: Sendable {
        public var store: WalletStore
        public var slot: WalletSlotKeys
        /// for `settle`
        public var olds: [WalletOldKey]
        /// opens What Claude looked at, and nothing else (WalletLooked)
        public var looked: SymmetricKey
    }

    let at: WalletWhere
    let device: String
    let kept: any WalletKeeper
    let going: @Sendable () async -> Bool
    let tell: @Sendable (Phase) async -> Void

    public init(_ at: WalletWhere, device: String, kept: any WalletKeeper, going: @escaping @Sendable () async -> Bool = { true },
                tell: @escaping @Sendable (Phase) async -> Void = { _ in }) {
        self.at = at
        self.device = device
        self.kept = kept
        self.going = going
        self.tell = tell
    }

    private func carry() async throws { if !(await going()) { throw Stopped() } }
    private func mine() throws -> WalletSlotKeys {
        guard let s = try kept.slot() else { throw KeyGone() }
        return s
    }

    // MARK: changing

    /// The new key is kept and read back (one question, the old one with it), and only then does anything begin.
    public func change(_ store: WalletStore, to new: String, reason: String) async throws -> Opened {
        var slot = try mine()
        guard slot.step == nil else { throw WalletFailure("The locks are being changed already.") }
        guard (slot.olds ?? []).isEmpty else { throw Self.waits }
        let old: String
        do {
            try kept.keep(.new, new)
            let keys = try await kept.read([.recovery, .new], reason: reason)
            guard let was = keys[.recovery] else { throw KeyGone() }
            guard keys[.new] == new else { throw WalletFailure("The new key didn't come back as it was kept, so nothing was changed.") }
            old = was
            try await carry()
        } catch {
            try? kept.remove(.new)
            throw error
        }
        slot.step = .sealing
        try kept.setSlot(slot)
        return try await seal(store, slot, from: old, to: new)
    }
    public static let waits = WalletFailure("First look at what changed here before the last new locks, at the top of the Wallet.")

    /// Goes on after a stop while sealing. `typed`: the new key, where it isn't kept any more.
    public func goOn(_ store: WalletStore, typed: String? = nil, reason: String) async throws -> Opened {
        let slot = try mine()
        guard slot.step == .sealing else { throw WalletFailure("The locks aren't being changed.") }
        let keys = try await kept.read([.recovery, .new], reason: reason)
        guard let old = keys[.recovery] else { throw KeyGone() }
        var new = keys[.new]
        if new == nil, let typed {
            let t = try WalletKeyTyping.read(typed)
            // (the core seals under any key where nothing is sealed yet: the old one would change nothing)
            guard t != old else { throw WalletFailure("That is the key from before. Type the new one.") }
            try kept.keep(.new, t)
            new = t
        }
        guard let new else { throw NewKeyGone() }
        return try await seal(store, slot, from: old, to: new)
    }

    private func seal(_ store: WalletStore, _ slot: WalletSlotKeys, from old: String, to new: String) async throws -> Opened {
        await tell(.sealing)
        try await carry()
        try store.changeLocks(new)
        try await carry()
        await tell(.keeping)
        let was = WalletOldKey(epoch: slot.place.epoch, key: old)
        // (a change only starts with no other old epoch waiting, so there is no list to add it to)
        try kept.keep(.old, WalletOldKey.json([was]))
        try await carry()
        var next = try WalletSlotKeys.of(recovery: new, WalletPlace(wallet: slot.place.wallet, epoch: was.epoch + 1))
        next.step = .swapping
        next.olds = [was.epoch]
        try kept.setSlot(next)
        try await carry()
        try await swap(new, &next)
        let s = try WalletStore.open(at, next.place, recovery: new, device: device)
        do { try await carry() } catch { s.lock(); throw error }
        return Opened(store: s, slot: next, olds: [was], looked: WalletLooked.key(recovery: new, next.place))
    }

    /// The new key takes the old one's place.
    private func swap(_ new: String, _ slot: inout WalletSlotKeys) async throws {
        try kept.keep(.recovery, new)
        try await carry()
        var s = slot
        s.step = nil
        try kept.setSlot(s)
        slot = s
        try await carry()
        try kept.remove(.new)
    }

    /// Takes a change back while sealing: the old key and epoch are the Wallet, as before.
    public func takeBack(_ store: WalletStore, typed: String? = nil, reason: String) async throws -> WalletSlotKeys {
        var slot = try mine()
        guard slot.step == .sealing else { throw WalletFailure("The new locks are in use already, so the change can't be taken back.") }
        // (nothing sealed yet: there is nothing the new key is needed for)
        if try WalletStore.epochs(at, of: slot.place.wallet).contains(slot.place.epoch + 1) {
            guard let new = try await kept.read([.new], reason: reason)[.new] ?? typed.map(WalletKeyTyping.read) else { throw NewKeyGone() }
            try await carry()
            try store.leaveLocks(new)
        }
        try await carry()
        slot.step = nil
        try kept.setSlot(slot)
        try? kept.remove(.new)
        try? kept.remove(.old)
        return slot
    }

    // MARK: opening

    /// Opens what the kept keys open, wherever a change stopped, and finishes the change of keys where the new ones are the Wallet.
    public func open(reason: String) async throws -> Opened {
        var slot = try mine()
        let had = slot.olds ?? []
        let ask: [WalletKept] = [.recovery] + (slot.step == nil ? [] : [.new]) + (had.isEmpty ? [] : [.old])
        let keys = try await kept.read(ask, reason: reason)
        try await carry()
        let list = WalletOldKey.list(keys[.old])
        let s: WalletStore, used: String
        if slot.step == .swapping {
            guard let key = keys[.new] ?? keys[.recovery] else { throw KeyGone() }
            used = key
            s = try WalletStore.open(at, slot.place, recovery: key, device: device)
            do { try await carry(); try await swap(key, &slot) } catch let e as Stopped { s.lock(); throw e } catch {
                // (it is open and nothing is lost: the next opening tries again)
            }
        } else {
            guard let key = keys[.recovery] else { throw KeyGone() }
            used = key
            if slot.step == nil, had.contains(slot.place.epoch) {
                (s, slot) = try joined(key, slot, list)
            } else {
                s = try WalletStore.open(at, slot.place, recovery: key, device: device)
            }
        }
        if slot.step == nil {
            // left over from a stop just before or after a change
            try? kept.remove(.new)
            if had.isEmpty { try? kept.remove(.old) }
        }
        do { try await carry() } catch { s.lock(); throw error }
        // an old epoch whose key isn't kept can't be read here: it isn't waited for
        let olds = list.filter { had.contains($0.epoch) }
        let real = had.filter { e in e == slot.place.epoch || olds.contains { $0.epoch == e } }
        if real != had {
            slot.olds = real.isEmpty ? nil : real
            try? kept.setSlot(slot)
        }
        return Opened(store: s, slot: slot, olds: olds, looked: WalletLooked.key(recovery: used, slot.place))
    }

    /// A join that stopped halfway: the kept key is the new one already, or still the one from before.
    private func joined(_ key: String, _ slot: WalletSlotKeys, _ list: [WalletOldKey]) throws -> (WalletStore, WalletSlotKeys) {
        if let newest = try WalletStore.epochs(at, of: slot.place.wallet).last, newest > slot.place.epoch {
            let p = WalletPlace(wallet: slot.place.wallet, epoch: newest)
            if let s = try? WalletStore.open(at, p, recovery: key, device: device) {
                var next = try WalletSlotKeys.of(recovery: key, p)
                next.olds = slot.olds
                try kept.setSlot(next)
                return (s, next)
            }
        }
        do { return (try WalletStore.open(at, slot.place, recovery: key, device: device), slot) } catch {
            guard let old = list.first(where: { $0.epoch == slot.place.epoch }) else { throw error }
            return (try WalletStore.open(at, slot.place, recovery: old.key, device: device), slot)
        }
    }

    /// This device takes in a Wallet that is there, or its new locks: the key opens it, and only then is kept. What it had before, it can
    /// still read after.
    public func join(_ typed: String, reason: String) async throws -> Opened {
        let key = try WalletKeyTyping.read(typed)
        let had = try kept.slot()
        let found = try WalletStore.look(at)
        if let had, had.step == .sealing, let s = try? WalletStore.open(at, had.place, recovery: key, device: device) {
            // the key from before: the change goes on from where it was
            do { try await carry(); try kept.keep(.recovery, key) } catch { s.lock(); throw error }
            return Opened(store: s, slot: had, olds: [], looked: WalletLooked.key(recovery: key, had.place))
        }
        var last: Error = WalletFailure("There is no Wallet in the data folder yet. Sync first.")
        // (more than one: two devices made theirs at the same time; the key says which)
        for p in found.filter({ $0.wallet == had?.place.wallet }) + found.filter({ $0.wallet != had?.place.wallet }) {
            let s: WalletStore
            do { s = try WalletStore.open(at, p, recovery: key, device: device) } catch { last = error; continue }
            do {
                let (slot, olds) = try await takeIn(key, p, had?.place.wallet == p.wallet ? had : nil, reason)
                try await carry()
                return Opened(store: s, slot: slot, olds: olds, looked: WalletLooked.key(recovery: key, slot.place))
            } catch {
                s.lock()
                throw error
            }
        }
        throw last
    }
    private func takeIn(_ key: String, _ p: WalletPlace, _ had: WalletSlotKeys?, _ reason: String) async throws -> (WalletSlotKeys, [WalletOldKey]) {
        var next = try WalletSlotKeys.of(recovery: key, p)
        var list: [WalletOldKey] = []
        if var was = had, was.place.epoch < p.epoch || !(was.olds ?? []).isEmpty {
            let keys = try await kept.read([.recovery, .old] + (was.step == nil ? [] : [.new]), reason: reason)
            try await carry()
            if was.step == .sealing, keys[.new] == nil || keys[.new] == key {
                // (only part of it may be sealed under that one yet)
                throw WalletFailure("That is the new key of a change that isn't finished on this device. Open the Wallet here with the key from before, then go on.")
            }
            list = WalletOldKey.list(keys[.old]).filter { (was.olds ?? []).contains($0.epoch) && $0.epoch != was.place.epoch }
            if was.place.epoch < p.epoch, let old = was.step == .swapping ? keys[.new] ?? keys[.recovery] : keys[.recovery] {
                // (a join that stopped halfway has it in the list already, and the new key in its place)
                let there = WalletOldKey.list(keys[.old]).first { $0.epoch == was.place.epoch && (was.olds ?? []).contains($0.epoch) }
                list.append(there ?? WalletOldKey(epoch: was.place.epoch, key: old))
                try kept.keep(.old, WalletOldKey.json(list))
                try await carry()
                was.olds = list.map(\.epoch)
                was.step = nil
                try kept.setSlot(was)
                try await carry()
            } else if was.place.epoch < p.epoch, let there = WalletOldKey.list(keys[.old]).first(where: { $0.epoch == was.place.epoch }) {
                list.append(there)
            }
            next.olds = list.isEmpty ? nil : list.map(\.epoch)
        }
        try kept.keep(.recovery, key)
        try await carry()
        try kept.setSlot(next)
        try? kept.remove(.new)
        return (next, list)
    }

    // MARK: what older epochs still have

    /// With the Wallet open: an old epoch that has nothing more goes, and its key with it; the others are the answer.
    public func settle(_ store: WalletStore, _ olds: [WalletOldKey], now: Date = Date(), zone: TimeZone = .current) async throws -> [WalletBefore] {
        let p = try store.place()
        var out: [WalletBefore] = []
        for o in olds.sorted(by: { $0.epoch < $1.epoch }) where o.epoch < p.epoch {
            try await carry()
            let there = try WalletStore.epochs(at, of: p.wallet)
            // (its own files not found: a folder that can't be seen just now, never a reason to let a key go)
            guard there.contains(p.epoch) else { return out }
            if !there.contains(o.epoch) { try drop(o.epoch, olds); continue }
            let rows = try? store.changedUnderOld(at, o, now: now, zone: zone)
            if let rows, rows.isEmpty {
                try await carry()
                // (it couldn't take them all away just now: again at the next opening)
                guard let left = try? store.finishLocks(at, o, rest: false) else { continue }
                if left == 0 { try drop(o.epoch, olds); continue }
            }
            try await carry()
            let old = try? WalletStore.open(at, WalletPlace(wallet: p.wallet, epoch: o.epoch), recovery: o.key, device: device)
            out.append(WalletBefore(epoch: o.epoch, rows: (rows ?? []).map { r in
                var r = r
                r.id = WalletBefore.id(o.epoch, r.id)
                return r
            }, store: old))
        }
        do { try await carry() } catch { out.forEach { $0.store?.lock() }; throw error }
        return out
    }

    /// He has seen what an older epoch had: its files go, and its key, whatever in it is damaged.
    public func seen(_ store: WalletStore, _ epoch: Int, reason: String) async throws {
        let olds = WalletOldKey.list(try await kept.read([.old], reason: reason)[.old])
        try await carry()
        if let o = olds.first(where: { $0.epoch == epoch }) {
            let p = try store.place()
            let there = try WalletStore.epochs(at, of: p.wallet)
            guard there.contains(p.epoch) else { throw WalletFailure("The Wallet's folders can't be read just now.") }
            if there.contains(epoch) {
                do { _ = try store.finishLocks(at, o, rest: true) } catch {
                    // (one that opens is tried again; one that can't be opened holds nothing for anyone)
                    if (try? WalletStore.open(at, WalletPlace(wallet: p.wallet, epoch: epoch), recovery: o.key, device: device)) != nil { throw error }
                }
            }
        }
        try drop(epoch, olds)
    }

    /// The slot first: a key left over in the list is cleared away later, one missing from it would be waited for.
    private func drop(_ epoch: Int, _ olds: [WalletOldKey]) throws {
        var slot = try mine()
        let rest = (slot.olds ?? []).filter { $0 != epoch }
        slot.olds = rest.isEmpty ? nil : rest
        try kept.setSlot(slot)
        let list = olds.filter { rest.contains($0.epoch) }
        if list.isEmpty { try kept.remove(.old) } else { try kept.keep(.old, WalletOldKey.json(list)) }
    }

    // MARK: if it was taken while it was open

    /// The cards to block.
    public static func toBlock(_ rows: [WalletRow]) -> [WalletRow] { listed(rows, ["card"]) }
    /// The passwords and keys to change.
    public static func toChange(_ rows: [WalletRow]) -> [WalletRow] { listed(rows, ["login", "key"]) }
    private static func listed(_ rows: [WalletRow], _ kinds: [String]) -> [WalletRow] {
        rows.filter { kinds.contains($0.kind) && $0.shelf != .removed }.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }
}
