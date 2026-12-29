import Foundation
import NexusRust

// The Wallet for the iPad and iPhone (nexus docs/wallet.md): the Swift side of the Rust bridge. No UI, no Keychain (the app's
// Sources/Wallet has both), and nothing here writes a value or a title anywhere: errors carry only the core's own words, and a row
// says nothing of what it holds when it is printed by accident.

/// What went wrong, in words for him. Never a value or a title.
public struct WalletFailure: LocalizedError, Equatable, Sendable {
    public var words: String
    public var errorDescription: String? { words }
    public init(_ words: String) { self.words = words }
    public static let locked = WalletFailure("The Wallet is locked.")
}

/// Every bridge call goes through here, so a screen sees one kind of error.
func walletCall<T>(_ f: () throws -> T) throws -> T {
    do { return try f() } catch WalletError.Wallet(let reason) { throw WalletFailure(reason) }
}

/// The two folders: the synced one in the data folder, and this device's own copy outside it.
public struct WalletWhere: Equatable, Sendable {
    public var synced: URL
    public var keep: URL
    public init(data: URL, keep: URL) {
        synced = data.appendingPathComponent(WalletFiles.folder, isDirectory: true)
        self.keep = keep
    }
    var folders: WalletFolders { WalletFolders(synced: synced.path, keep: keep.path) }
}

/// The Wallet's folder in the data folder: sealed files, listed and read by nothing but the Wallet.
public enum WalletFiles {
    public static let folder = "wallet"
    /// `rel`: a path in the data folder
    public static func has(_ rel: String) -> Bool {
        let r = rel.lowercased()
        return r == folder || r.hasPrefix(folder + "/")
    }
}

/// One wallet at one epoch (Change the locks makes the next).
public struct WalletPlace: Codable, Hashable, Sendable {
    public var wallet: String
    public var epoch: Int
    public init(wallet: String, epoch: Int) { self.wallet = wallet; self.epoch = epoch }
}

/// What the Keychain keeps without asking him: nothing in it opens a card, an ID, a password or a key.
public struct WalletSlotKeys: Codable, Equatable, Sendable {
    public var place: WalletPlace
    /// opens the travel part
    public var travel: Data
    /// only adds
    public var drop: Data
    /// A change of the locks on the way (WalletLocks). nil: nothing is going on.
    public var step: WalletLockStep?
    /// Older epochs whose key is kept, because they may hold something he hasn't seen: known without asking his face.
    public var olds: [Int]?
    public static func of(recovery: String, _ place: WalletPlace) throws -> WalletSlotKeys {
        try walletCall {
            WalletSlotKeys(place: place, travel: try walletPartKey(recovery: recovery, wallet: place.wallet, part: "travel"),
                           drop: try walletDropKey(recovery: recovery, wallet: place.wallet))
        }
    }
}

/// A photo or a file to add. `field`: "photo", "photo2", … or "file", "file2", …; `type`: "image/jpeg".
public struct WalletPicture: Sendable {
    public var field: String
    public var type: String
    public var bytes: Data
    public init(field: String = "photo", type: String, bytes: Data) { self.field = field; self.type = type; self.bytes = bytes }
    var bridge: WalletPhoto { WalletPhoto(field: field, kind: type, bytes: bytes) }

    /// The next free name beside those in `row`: "photo", then "photo2".
    public static func next(_ stem: String, in row: WalletRow?) -> String {
        let taken = Set(row?.photos.map(\.field) ?? [])
        if !taken.contains(stem) { return stem }
        var n = 2
        while taken.contains(stem + String(n)) { n += 1 }
        return stem + String(n)
    }
}

/// Where an item belongs (core `Shelf`).
public enum WalletShelf: String, Sendable {
    case now, next, kept, undated, current, past, old, removed
}

/// One item as lists and its page have it. Secrets are only named (`secrets`); `item(_:)` adds the long texts ("text", "note", "barcode").
public struct WalletRow: Identifiable, Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public struct Photo: Equatable, Sendable {
        public var field: String
        public var type: String
        public var size: Int
        public var isFile: Bool { field.hasPrefix("file") }
    }
    public var id: String
    /// "travel", "locked" or "logins"
    public var part: String
    public var kind: String
    public var title: String
    public var shelf: WalletShelf
    /// added while the Wallet was locked, and not looked at yet
    public var new: Bool
    public var added: Date?
    public var changed: Date
    public var fields: [String: String]
    public var secrets: [String]
    public var photos: [Photo]
    public var starts: Date?
    public var ends: Date?

    public subscript(_ field: String) -> String {
        guard let t = fields[field] else { return "" }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // a print, a log or a failed check says only this
    public var description: String { "WalletRow" }
    public var debugDescription: String { "WalletRow" }
    public var customMirror: Mirror { Mirror(self, children: [Mirror.Child]()) }

    init?(_ v: JSONValue) {
        guard let id = v["id"]?.string, let kind = v["kind"]?.string, let shelf = (v["shelf"]?.string).flatMap(WalletShelf.init(rawValue:)) else { return nil }
        self.id = id
        self.kind = kind
        self.shelf = shelf
        part = v["class"]?.string ?? ""
        title = v["title"]?.string ?? ""
        new = v["new"]?.bool ?? false
        added = Self.date(v["added"])
        changed = Self.date(v["changed"]) ?? Date(timeIntervalSince1970: 0)
        var f: [String: String] = [:]
        for (n, x) in v["fields"]?.object ?? [] { f[n] = x.string ?? x.text }
        fields = f
        secrets = (v["secrets"]?.array ?? []).compactMap(\.string)
        photos = (v["photos"]?.array ?? []).compactMap { p in
            guard let n = p["field"]?.string else { return nil }
            return Photo(field: n, type: p["type"]?.string ?? "", size: Int(p["size"]?.number ?? 0))
        }
        starts = Self.date(v["starts"])
        ends = Self.date(v["ends"])
    }
    private static func date(_ v: JSONValue?) -> Date? { v?.number.map { Date(timeIntervalSince1970: $0 / 1000) } }

    static func list(_ json: String) throws -> [WalletRow] {
        guard let v = try? JSONValue.parse(json) else { throw WalletFailure("The Wallet's list can't be read.") }
        return (v.array ?? []).compactMap(WalletRow.init)
    }
}

/// What the last look at the folders found, in numbers.
public struct WalletReport: Equatable, Sendable {
    public var damaged = 0, missing = 0, drops = 0, taken = 0, putBack = 0, unwritten = 0, otherWallets = 0
    /// the locks were changed on another device: this device needs the new recovery key
    public var newerEpoch: Int?
    init(_ json: String) {
        guard let v = try? JSONValue.parse(json) else { return }
        func n(_ k: String) -> Int { Int(v[k]?.number ?? 0) }
        damaged = n("damaged"); missing = n("missing"); drops = n("drops"); taken = n("taken")
        putBack = n("put_back"); unwritten = n("unwritten"); otherWallets = n("other_wallets")
        newerEpoch = v["newer_epoch"]?.number.map { Int($0) }
    }
}

/// The Wallet, open: all of it, or only the travel part. Every call reads files, so make them off the main thread. After `lock()`
/// each says it is locked. Safe from any thread (the core takes one call at a time).
public final class WalletStore: @unchecked Sendable {
    private let core: Wallet
    /// all of it, not only the travel part
    public let whole: Bool

    private init(_ core: Wallet, whole: Bool) { self.core = core; self.whole = whole }

    /// The wallets in the folders, each with its newest epoch.
    public static func look(_ w: WalletWhere) throws -> [WalletPlace] {
        let v = try? JSONValue.parse(try walletCall { try walletLook(folders: w.folders) })
        return (v?.array ?? []).compactMap { x in
            guard let id = x["wallet"]?.string, let e = x["epochs"]?.array?.compactMap(\.number).max() else { return nil }
            return WalletPlace(wallet: id, epoch: Int(e))
        }
    }
    /// Every epoch of one wallet that has files here, in the synced folder or in this device's own copy.
    public static func epochs(_ w: WalletWhere, of wallet: String) throws -> [Int] {
        guard let v = try? JSONValue.parse(try walletCall { try walletLook(folders: w.folders) }), let all = v.array else { throw WalletFailure("The Wallet's folders can't be read.") }
        return all.first { $0["wallet"]?.string == wallet }?["epochs"]?.array?.compactMap(\.number).map { Int($0) }.sorted() ?? []
    }
    public static func newKey() throws -> String { try walletCall { try walletNewKey() } }

    /// The first wallet, only where there is none. Keep `recovery` before calling this.
    public static func make(_ w: WalletWhere, recovery: String, device: String, now: Date = Date()) throws -> WalletStore {
        WalletStore(try walletCall { try Wallet.make(folders: w.folders, recovery: recovery, device: device, now: ms(now)) }, whole: true)
    }
    /// All of it. What was added while it was locked is taken in.
    public static func open(_ w: WalletWhere, _ p: WalletPlace, recovery: String, device: String) throws -> WalletStore {
        WalletStore(try walletCall { try Wallet.open(folders: w.folders, wallet: p.wallet, epoch: UInt32(clamping: p.epoch), recovery: recovery, device: device) }, whole: true)
    }
    public static func openTravel(_ w: WalletWhere, _ s: WalletSlotKeys, device: String) throws -> WalletStore {
        WalletStore(try walletCall {
            try Wallet.openPart(folders: w.folders, wallet: s.place.wallet, epoch: UInt32(clamping: s.place.epoch), part: "travel", partKey: s.travel, device: device)
        }, whole: false)
    }

    public func lock() { core.lock() }
    public func place() throws -> WalletPlace {
        let v = try? JSONValue.parse(try walletCall { try core.place() })
        guard let w = v?["wallet"]?.string, let e = v?["epoch"]?.number else { throw WalletFailure.locked }
        return WalletPlace(wallet: w, epoch: Int(e))
    }
    /// Read the folders again, after a sync.
    @discardableResult public func load() throws -> WalletReport { WalletReport(try walletCall { try core.load() }) }
    public func report() throws -> WalletReport { WalletReport(try walletCall { try core.report() }) }

    // MARK: reading

    public func list(now: Date = Date(), zone: TimeZone = .current) throws -> [WalletRow] {
        try WalletRow.list(walletCall { try core.list(now: Self.ms(now), here: Self.here(zone, now)) })
    }
    public func search(_ words: String, now: Date = Date(), zone: TimeZone = .current) throws -> [WalletRow] {
        try WalletRow.list(walletCall { try core.search(query: words, now: Self.ms(now), here: Self.here(zone, now)) })
    }
    /// One item with its long texts too; its secrets only by name.
    public func item(_ id: String, now: Date = Date(), zone: TimeZone = .current) throws -> WalletRow {
        let t = try walletCall { try core.item(item: id, now: Self.ms(now), here: Self.here(zone, now)) }
        guard let v = try? JSONValue.parse(t), let r = WalletRow(v) else { throw WalletFailure("That item can't be read.") }
        return r
    }
    public func secret(_ id: String, _ field: String) throws -> String { try walletCall { try core.secret(item: id, field: field) } }
    public func photo(_ id: String, _ field: String) throws -> Data { try walletCall { try core.photo(item: id, field: field) } }

    // MARK: writing (an empty or nil value empties the field)

    public func add(_ kind: String, _ fields: [String: String], photos: [WalletPicture] = [], now: Date = Date()) throws -> String {
        let f = WalletFields.json(WalletCard.added(kind, fields), adding: true)
        return try walletCall { try core.add(kind: kind, fields: f, photos: photos.map(\.bridge), now: Self.ms(now)) }
    }
    public func edit(_ id: String, _ changes: [String: String?], now: Date = Date()) throws {
        var c = changes
        if c.keys.contains("number") { c = WalletCard.edited(try item(id, now: now), c) }
        let f = WalletFields.json(c)
        try walletCall { try core.edit(item: id, changes: f, now: Self.ms(now)) }
    }
    public func addPhoto(_ id: String, _ p: WalletPicture, now: Date = Date()) throws {
        try walletCall { try core.addPhoto(item: id, photo: p.bridge, now: Self.ms(now)) }
    }
    /// Says what it is; the answer is its id from now on (a pass is sealed apart from a card, so the id can change).
    public func setKind(_ id: String, _ kind: String, now: Date = Date()) throws -> String {
        try walletCall { try core.setKind(item: id, kind: kind, now: Self.ms(now)) }
    }
    public func putAway(_ id: String, now: Date = Date()) throws { try edit(id, ["away": "true"], now: now) }
    public func bringBack(_ id: String, now: Date = Date()) throws { try edit(id, ["away": "false"], now: now) }
    /// Under Recently removed, where it stays until he removes it for good.
    public func remove(_ id: String, now: Date = Date()) throws { try edit(id, ["removed": "true"], now: now) }
    public func restore(_ id: String, now: Date = Date()) throws { try edit(id, ["removed": "false"], now: now) }
    /// He has looked at it: no longer under Just added.
    public func seen(_ id: String, now: Date = Date()) throws { try edit(id, ["new": "false"], now: now) }
    public func removeForGood(_ id: String, now: Date = Date()) throws { try walletCall { try core.removeForGood(item: id, now: Self.ms(now)) } }

    // MARK: changing the locks (WalletLocks has the order)

    /// Everything sealed again under `new`, at the next epoch; again: goes on. Nothing of this epoch is touched.
    func changeLocks(_ new: String, now: Date = Date()) throws { _ = try walletCall { try core.changeLocks(recovery: new, now: Self.ms(now)) } }
    /// Takes a started change back: the next epoch's files go.
    func leaveLocks(_ new: String) throws { try walletCall { try core.leaveLocks(recovery: new) } }
    /// On the new epoch: the old one's files go, each only once its content is here. `rest`: those that are only there too. How many stayed.
    func finishLocks(_ w: WalletWhere, _ old: WalletOldKey, rest: Bool) throws -> Int {
        let t = try walletCall { try core.finishLocks(folders: w.folders, oldRecovery: old.key, oldEpoch: UInt32(clamping: old.epoch), rest: rest) }
        guard let n = (try? JSONValue.parse(t))?["left"]?.number else { throw WalletFailure("The old files can't be counted.") }
        return Int(n)
    }
    /// What a device changed under the old key and this epoch hasn't got, as the old one has it.
    func changedUnderOld(_ w: WalletWhere, _ old: WalletOldKey, now: Date = Date(), zone: TimeZone = .current) throws -> [WalletRow] {
        try WalletRow.list(walletCall {
            try core.changedUnderOld(folders: w.folders, oldRecovery: old.key, oldEpoch: UInt32(clamping: old.epoch), now: Self.ms(now), here: Self.here(zone, now))
        })
    }

    // MARK: adding while locked

    /// Sealed so that nobody can open it before the Wallet is open again. The answer is for `takeBack`.
    public static func drop(_ w: WalletWhere, _ s: WalletSlotKeys, device: String, _ kind: String, _ fields: [String: String], photos: [WalletPicture] = [], now: Date = Date()) throws -> String {
        let f = WalletFields.json(WalletCard.added(kind, fields), adding: true)
        return try walletCall { try walletDrop(folders: w.folders, slot: slot(s, device), kind: kind, fields: f, photos: photos.map(\.bridge), now: ms(now)) }
    }
    /// Undo of `drop`; false: the Wallet has taken it in already.
    public static func takeBack(_ w: WalletWhere, _ s: WalletSlotKeys, device: String, _ drop: String) throws -> Bool {
        try walletCall { try walletTakeBack(folders: w.folders, slot: slot(s, device), drop: drop) }
    }

    private static func slot(_ s: WalletSlotKeys, _ device: String) -> WalletSlot {
        WalletSlot(wallet: s.place.wallet, epoch: UInt32(clamping: s.place.epoch), dropKey: s.drop, device: device)
    }
    static func ms(_ d: Date) -> Int64 { Int64((d.timeIntervalSince1970 * 1000).rounded()) }
    static func here(_ z: TimeZone, _ d: Date) -> Int64 { Int64(z.secondsFromGMT(for: d) / 60) }
}

/// Fields as typed (all text) into what the core takes.
public enum WalletFields {
    private static let numbers: Set<String> = ["zone", "zone_end"]
    private static let marks: Set<String> = ["away", "removed", "new"]

    static func json(_ f: [String: String?], adding: Bool = false) -> String {
        var out: [(String, JSONValue)] = []
        for n in f.keys.sorted() {
            let t = (f[n] ?? nil)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if t.isEmpty { if !adding { out.append((n, .null)) } }
            else if numbers.contains(n) { if let i = Int(t) { out.append((n, .number(Double(i)))) } }
            else if marks.contains(n) { out.append((n, .bool(t == "true"))) }
            else { out.append((n, .string(t))) }
        }
        return JSONValue.object(out).text
    }
    static func json(_ f: [String: String], adding: Bool) -> String { json(f.mapValues { Optional($0) }, adding: adding) }
}

/// An airline's barcode, read on the device.
public enum WalletBarcode {
    public static let formats = ["aztec", "qr", "pdf417", "code128"]

    /// Each flight's fields for a pass, the title and the barcode with them; empty when it isn't an airline's.
    public static func flights(_ code: String, format: String, today: String = Days.today()) -> [[String: String]] {
        let v = try? JSONValue.parse(walletBoardingPass(code: code, today: today))
        return (v?.array ?? []).compactMap { leg in
            guard let o = leg.object else { return nil }
            var f: [String: String] = [:]
            for (n, x) in o where x != .null { f[n] = x.string ?? x.text }
            if f["title"] == nil, let a = f["from"], let b = f["to"] { f["title"] = "\(a) to \(b)" }
            f["barcode"] = code
            f["barcode_format"] = format
            return f
        }
    }
}
