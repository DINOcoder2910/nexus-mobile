import CryptoKit
import ImageIO
import NexusCore
import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// The Wallet as the app has it (nexus docs/wallet.md): which state it is in, what is open, and when it closes. The screens read this and
/// call it; the sealed store is NexusCore's `WalletStore`, the keys are in `WalletVault`.
///
/// What it holds in plain (rows, shown secrets, photos) is here and nowhere else, and goes when it closes: a screen keeps no copy.
/// `problem` is its own line of words, never the app's toast.
@MainActor
@Observable
final class WalletModel {
    static let shared = WalletModel()

    enum State: Equatable {
        case looking
        /// no Wallet anywhere yet
        case none
        /// there is one in the folder and this device hasn't its key: type the recovery key (`join`)
        case needsKey
        /// its locks were changed on another device: the new recovery key is needed (`join`). `open` still opens what was here before
        case locksChanged
        /// only travel passes show
        case locked
        case open
    }
    /// Making the first one.
    enum Making: Equatable {
        case checking
        /// shown to write down; then he types the `group`th (0 to 4) of its five groups (`confirmKey`)
        case show(key: String, group: Int)
        case keeping
    }
    enum Why {
        case him, idle, away, device, remote, secondScreen
        var words: String? {
            switch self {
            case .him, .device: return nil
            case .idle: return "Closed after 2 minutes without a touch."
            case .away: return "Closed while Nexus was away."
            case .remote: return "Closed because the laptop's remote started."
            case .secondScreen: return "Closed because the Second screen started."
            }
        }
    }
    /// What `add` did, for its Undo.
    enum Added: Equatable, Sendable { case item(String), drop(String) }

    static var copiedFor: TimeInterval { WalletClock.copied }

    private(set) var state: State = .looking
    private(set) var making: Making?
    /// the system's question is up, or the Wallet is being opened
    var opening = false
    var problem: String?
    /// why it closed by itself, until it is opened again
    private(set) var closedWhy: String?
    /// everything open (locked: the travel passes), without secrets
    private(set) var rows: [WalletRow] = []
    private(set) var report: WalletReport?
    /// "<item>/<field>" -> the value, for 30 seconds
    private(set) var shown: [String: String] = [:]
    /// "<item>/<field>" -> when it hides again
    private(set) var shownUntil: [String: Date] = [:]
    private(set) var pictures: [String: UIImage] = [:]
    /// the recovery key of the open Wallet, after `showRecoveryKey`
    private(set) var recoveryShown: String?

    /// what a device changed under older locks, as they have it (WalletModel+Locks)
    var before: [WalletBefore] = []
    /// the sheet of Change the locks
    var locks: Locks?
    /// a change of the locks stopped here on the way
    private(set) var lockStep: WalletLockStep?

    /// What Claude looked at, while it is open; what takes its changes back, by the name on their cards; the ids they changed
    /// (WalletModel+Claude)
    var claudeLooked: WalletLooked?
    @ObservationIgnored var claudeBacks: [String: WalletClaude.Back] = [:]
    @ObservationIgnored var claudeMoved: [String: String] = [:]

    var isOpen: Bool { state == .open }
    /// The pass to have at hand, for Today's quiet line. Travel passes need no face.
    var passNow: WalletRow? { rows.first { $0.shelf == .now } }
    func shelves(_ filter: WalletFilter = .everything) -> WalletShelves { WalletShelves(rows, filter) }

    @ObservationIgnored private(set) var store: WalletStore?
    @ObservationIgnored var slot: WalletSlotKeys? { didSet { if lockStep != slot?.step { lockStep = slot?.step } } }
    @ObservationIgnored private var newerLocks = false
    /// the change of the locks that is running: an opening waits for the call it is in
    @ObservationIgnored var changing: Task<Void, Never>?
    @ObservationIgnored var newKeyShown = 0.0
    /// Goes up at each lock: what a call brings back from before it is thrown away, so a lock during an open wins.
    @ObservationIgnored private(set) var generation = 0
    @ObservationIgnored private var clock: WalletClock?
    @ObservationIgnored private var ticking: Task<Void, Never>?
    @ObservationIgnored private var hiding: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var minutes: Task<Void, Never>?
    @ObservationIgnored private var started = false
    @ObservationIgnored private var away: UIBackgroundTaskIdentifier = .invalid

    // MARK: start

    /// Once, at launch: always closed, the travel passes open.
    func start() {
        guard !started else { return }
        started = true
        WalletCover.shared.start()
        let nc = NotificationCenter.default
        func on(_ name: Notification.Name, _ f: @escaping @MainActor (Notification) -> Void) {
            _ = nc.addObserver(forName: name, object: nil, queue: .main) { n in MainActor.assumeIsolated { f(n) } }
        }
        on(UIApplication.didEnterBackgroundNotification) { [weak self] _ in self?.leftTheScreen() }
        on(UIApplication.willEnterForegroundNotification) { [weak self] _ in self?.cameBack() }
        on(UIApplication.protectedDataWillBecomeUnavailableNotification) { [weak self] _ in self?.lock(.device) }
        // typing is a touch too: the keyboard is a window of its own
        on(UITextField.textDidChangeNotification) { [weak self] _ in self?.touched() }
        on(UITextView.textDidChangeNotification) { [weak self] _ in self?.touched() }
        on(NexusStore.readAgain) { [weak self] n in
            guard let paths = n.userInfo?["touched"] as? [String], paths.contains(where: WalletFiles.has) else { return }
            Task { await self?.reload() }
        }
        Task { await look() }
    }

    var at: WalletWhere { WalletWhere(data: AppServices.store.folder, keep: Self.keep) }
    var device: String { AppServices.sync.thisDevice }

    /// This device's own copy of the sealed files, outside the synced folder: what vanishes there comes back from here. Not in a backup.
    nonisolated static let keep: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        var u = base.appendingPathComponent("wallet-keep", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        var v = URLResourceValues()
        v.isExcludedFromBackup = true
        try? u.setResourceValues(v)
        return u
    }()

    /// The files and the keys are never touched on the main thread.
    nonisolated static func off<T: Sendable>(_ f: @escaping @Sendable () async throws -> T) async throws -> T {
        try await Task.detached(priority: .userInitiated) { try await f() }.value
    }

    /// What there is in the folder and in the Keychain, then the travel passes.
    func look() async {
        guard state != .open else { return }
        let g = generation, w = at
        do {
            let (found, slot) = try await Self.off { (try WalletStore.look(w), try WalletVault.slot()) }
            guard g == generation, state != .open else { return }
            settle(found, slot)
            await openTravel()
        } catch {
            if g == generation { say(error) }
        }
    }
    private func settle(_ found: [WalletPlace], _ slot: WalletSlotKeys?) {
        self.slot = slot
        newerLocks = slot.map { s in found.contains { $0.wallet == s.place.wallet && isNewer($0.epoch) } } ?? false
        state = slot != nil ? resting : found.isEmpty ? .none : .needsKey
    }
    /// Locks of another device's making. While they are being changed here, the next ones are this device's own.
    private func isNewer(_ epoch: Int) -> Bool { slot.map { epoch > $0.place.epoch + ($0.step == .sealing ? 1 : 0) } ?? false }
    private var resting: State { newerLocks ? .locksChanged : .locked }

    private func openTravel() async {
        guard store == nil, let slot, state != .open else { return }
        let g = generation, w = at, d = device
        do {
            let s = try await Self.off { try WalletStore.openTravel(w, slot, device: d) }
            guard g == generation, store == nil else { Self.close(s); return }
            store = s
            await refresh()
        } catch {
            if g == generation { say(error) }
        }
    }

    // MARK: open and close

    /// His face or the passcode, then everything; what was added while it was locked is taken in.
    func open() async {
        guard state == .locked || state == .locksChanged, !opening, slot != nil else { return }
        opening = true
        defer { opening = false }
        problem = nil
        closedWhy = nil
        let g = generation
        await changing?.value
        guard g == generation else { return }
        do {
            let l = locksmith()
            let o = try await Self.off { try await l.open(reason: "Open the Wallet") }
            guard g == generation else { Self.close(o.store); return }
            await take(o)
            Task { await settle(o) }
        } catch is WalletVault.Cancelled {
        } catch is WalletLocks.Stopped {
        } catch is WalletLocks.KeyGone {
            if g == generation { state = .needsKey; say(WalletVault.Gone()) }
        } catch {
            if g == generation { say(error) }
        }
    }

    /// What opening, joining or a change of the locks gave. The caller has `settle` look at what older locks still have.
    func take(_ o: WalletLocks.Opened) async {
        slot = o.slot
        newerLocks = false
        await take(o.store, looked: o.looked)
    }
    private func take(_ s: WalletStore, looked: SymmetricKey) async {
        if let store { Self.close(store) }
        store = s
        state = .open
        closedWhy = nil
        clock = WalletClock(openedAt: Self.clockNow)
        // (he went away while it was opening)
        if !UIApplication.shared.isProtectedDataAvailable { lock(.device); return }
        if UIApplication.shared.applicationState == .background { leftTheScreen() }
        tick()
        let g = generation
        await openLooked(looked)
        let r = try? await Self.off { try s.report() }
        guard g == generation else { return }
        noted(r)
        await refresh()
    }

    /// Nothing answers from here on: the keys, the rows, what was shown and every photo are let go of. Then the travel passes again.
    func lock(_ why: Why = .him) {
        guard state == .open else {
            // the system's question may be up: what it brings is thrown away
            if opening {
                generation += 1
                Task { await openTravel() }
            }
            return
        }
        generation += 1
        let was = store
        store = nil
        state = resting
        clock = nil
        ticking?.cancel()
        ticking = nil
        rows = []
        report = nil
        problem = nil
        recoveryShown = nil
        hideAll()
        pictures = [:]
        before.forEach { b in if let s = b.store { Self.close(s) } }
        before = []
        claudeLooked = nil
        claudeBacks = [:]
        claudeMoved = [:]
        ClaudeChatSession.shared.walletClosed()
        locks = nil
        closedWhy = why.words
        if let was { Self.close(was) }
        endAway()
        Task { await openTravel() }
    }
    /// The live remote or the Second screen started.
    func closeFor(_ why: Why) { lock(why) }

    /// (not on the main thread: the core takes one call at a time, and this one waits for what is running)
    static func close(_ s: WalletStore) { Task.detached(priority: .high) { s.lock() } }

    // MARK: closing by itself

    private static let clockStart = ContinuousClock.now
    /// seconds, going on while the device sleeps, and not moved by setting the time
    static var clockNow: TimeInterval { (ContinuousClock.now - clockStart) / .seconds(1) }

    func touched() { clock?.touched(at: Self.clockNow) }

    private func tick() {
        ticking?.cancel()
        ticking = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, let c = self.clock else { return }
                // sealing everything again counts as a touch (away, it still closes)
                if case .sealing = self.locks { self.touched() }
                // and so does a new key he is writing down, for ten minutes
                if case .show = self.locks, Self.clockNow - self.newKeyShown < 600 { self.touched() }
                if c.isOver(at: Self.clockNow) { self.lock(self.away == .invalid ? .idle : .away); return }
                WalletTouches.watch()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }
    private func leftTheScreen() {
        guard clock != nil else { return }
        clock?.left(at: Self.clockNow)
        hideAll()
        recoveryShown = nil
        // time to close while away; iOS taking it back early closes it at once
        guard away == .invalid else { return }
        away = UIApplication.shared.beginBackgroundTask(withName: "Wallet closes") { [weak self] in
            MainActor.assumeIsolated {
                self?.lock(.away)
                self?.endAway()
            }
        }
        // (no time given at all: nothing would close it, so it closes now)
        if away == .invalid { lock(.away) }
    }
    private func cameBack() {
        // iOS stops timers, so the clock says it here, before anything is drawn
        if clock?.cameBack(at: Self.clockNow) == false { lock(.away) }
        endAway()
        Task { await refresh() }
    }
    private func endAway() {
        guard away != .invalid else { return }
        UIApplication.shared.endBackgroundTask(away)
        away = .invalid
    }

    // MARK: reading

    /// The Wallet's view came up: what is for now is worked out again.
    func cameUp() {
        start()
        guard minutes == nil else { Task { await refresh() }; return }
        minutes = Task { [weak self] in
            while WalletCover.shared.viewUp {
                await self?.refresh()
                try? await Task.sleep(for: .seconds(60))
            }
            self?.minutes = nil
        }
    }

    /// The list again: after a change, and as time goes on (a pass that is over steps aside).
    func refresh() async {
        guard let s = store else { return }
        let g = generation
        do {
            let list = try await Self.off { try s.list() }
            // (still the same part: opening puts all of it in the place of the travel part)
            if g == generation, store === s { rows = list }
        } catch {
            if g == generation, store === s { say(error) }
        }
    }
    /// Sync brought files under wallet/.
    func reload() async {
        guard let s = store else { await look(); return }
        let g = generation
        do {
            let r = try await Self.off { try s.load() }
            guard g == generation, store === s else { return }
            noted(r)
            await refresh()
        } catch {
            if g == generation { say(error) }
        }
    }
    private func noted(_ r: WalletReport?) {
        guard let r else { return }
        report = r
        newerLocks = r.newerEpoch.map(isNewer) ?? false
        if state == .locked || state == .locksChanged { state = resting }
        // it wrote files of its own: they go to the other devices
        if r.taken > 0 || r.putBack > 0 { AppServices.sync.wake() }
    }

    /// Over what is open: names, sites, places, dates and note words, never a secret or a number.
    func search(_ words: String) async -> [WalletRow] {
        guard let s = store else { return [] }
        let g = generation
        let hits = try? await Self.off { try s.search(words) }
        return g == generation ? hits ?? [] : []
    }
    /// One item with its long texts (note, words, barcode). `rows` has all of the rest.
    func item(_ id: String) async -> WalletRow? {
        guard let (s, i) = holds(id) else { return nil }
        let g = generation
        do {
            let r = try await Self.off { () throws -> WalletRow in
                var r = try s.item(i)
                r.id = id
                return r
            }
            return g == generation ? r : nil
        } catch {
            if g == generation { say(error) }
            return nil
        }
    }

    /// Which store has it: the Wallet, or its older locks (`WalletBefore`).
    private func holds(_ id: String) -> (WalletStore, String)? {
        guard let old = WalletBefore.split(id) else { return store.map { ($0, id) } }
        return before.first { $0.epoch == old.epoch }?.store.map { ($0, old.item) }
    }
    func row(_ id: String) -> WalletRow? { rows.first { $0.id == id } ?? before.lazy.flatMap(\.rows).first { $0.id == id } }

    static func key(_ item: String, _ field: String) -> String { item + "/" + field }

    /// Puts a photo in `pictures` (drawn from there, so that it goes with the rest), at most 2400 points long.
    func loadPicture(_ item: String, _ field: String) async {
        let k = Self.key(item, field)
        guard pictures[k] == nil, let (s, i) = holds(item) else { return }
        let g = generation
        do {
            let p = try await Self.off { Self.picture(try s.photo(i, field)) }
            if g == generation, let p { pictures[k] = p }
        } catch {
            if g == generation { say(error) }
        }
    }
    func dropPicture(_ item: String, _ field: String) { pictures[Self.key(item, field)] = nil }
    /// A kept file's bytes (a PDF). The caller lets go of them when `isOpen` ends, and writes them nowhere.
    func file(_ item: String, _ field: String) async -> Data? {
        guard let (s, i) = holds(item) else { return nil }
        let g = generation
        do {
            let d = try await Self.off { try s.photo(i, field) }
            return g == generation ? d : nil
        } catch {
            if g == generation { say(error) }
            return nil
        }
    }
    private nonisolated static func picture(_ d: Data) -> UIImage? {
        let how: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 2400]
        guard let s = CGImageSourceCreateWithData(d as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let i = CGImageSourceCreateThumbnailAtIndex(s, 0, how as CFDictionary) else { return nil }
        return UIImage(cgImage: i)
    }

    // MARK: secrets

    /// The value in `shown`, for 30 seconds; then dots.
    func show(_ item: String, _ field: String) async {
        guard let (s, i) = holds(item) else { return }
        guard !WalletCover.shared.watched else { problem = "The screen is being recorded or mirrored, so this stays covered."; return }
        let k = Self.key(item, field), g = generation
        do {
            let v = try await Self.off { try s.secret(i, field) }
            guard g == generation, !WalletCover.shared.watched else { return }
            shownUntil[k] = Date().addingTimeInterval(WalletClock.shown)
            shown[k] = v
            hiding[k]?.cancel()
            hiding[k] = Task { [weak self] in
                try? await Task.sleep(for: .seconds(WalletClock.shown))
                if !Task.isCancelled { self?.hide(item, field) }
            }
        } catch {
            if g == generation { say(error) }
        }
    }
    func shownValue(_ item: String, _ field: String) -> String? { shown[Self.key(item, field)] }
    func hidesAt(_ item: String, _ field: String) -> Date? { shownUntil[Self.key(item, field)] }
    func hide(_ item: String, _ field: String) {
        let k = Self.key(item, field)
        shown[k] = nil
        shownUntil[k] = nil
        hiding.removeValue(forKey: k)?.cancel()
    }
    func hideAll() {
        shown = [:]
        shownUntil = [:]
        hiding.values.forEach { $0.cancel() }
        hiding = [:]
    }

    /// On this device's clipboard for a minute. true: it is there.
    @discardableResult
    func copy(_ item: String, _ field: String) async -> Bool {
        guard let (s, i) = holds(item) else { return false }
        let g = generation
        do {
            let v = try await Self.off { () throws -> String in
                let r = try s.item(i)
                let words = try r.fields[field] ?? s.secret(i, field)
                // (a card's or an Aadhaar's number is kept in groups; the box it is pasted into often takes digits only)
                return field == "number" ? words.filter { !$0.isWhitespace } : words
            }
            guard g == generation else { return false }
            WalletClipboard.put(v)
            return true
        } catch {
            if g == generation { say(error) }
            return false
        }
    }

    /// The recovery key again, to write down: his face again, and gone when the Wallet closes or the app leaves the screen.
    func showRecoveryKey() async {
        guard state == .open, !opening else { return }
        opening = true
        defer { opening = false }
        let g = generation
        do {
            let key = try await WalletVault.recovery(reason: "Show the recovery key")
            if g == generation, state == .open { recoveryShown = key }
        } catch is WalletVault.Cancelled {
        } catch {
            if g == generation { say(error) }
        }
    }
    func hideRecoveryKey() { recoveryShown = nil }

    // MARK: writing

    /// A new item. Locked: a pass goes in with the travel passes, anything else is sealed until the Wallet is next opened.
    func add(_ kind: String, _ fields: [String: String], photos: [WalletPicture] = []) async -> Added? {
        if let s = store, s.whole || kind == "pass" {
            return await write(s) { .item(try $0.add(kind, fields, photos: photos)) }
        }
        guard let slot else { problem = "This \(Device.name) hasn't the Wallet's key yet. Open the Wallet here once first."; return nil }
        let w = at, d = device
        problem = nil
        do {
            let id = try await Self.off { try WalletStore.drop(w, slot, device: d, kind, fields, photos: photos) }
            AppServices.sync.wake()
            return .drop(id)
        } catch {
            say(error)
            return nil
        }
    }
    /// Undo of `add`: an item goes under Recently removed, one added while locked is gone. false: it couldn't be.
    func undo(_ a: Added) async -> Bool {
        switch a {
        case .item(let id): return await remove(id)
        case .drop(let id):
            guard let slot else { return false }
            let w = at, d = device
            do {
                let gone = try await Self.off { try WalletStore.takeBack(w, slot, device: d, id) }
                if gone { AppServices.sync.wake() } else { problem = "The Wallet has taken it in already. It is under Just added." }
                return gone
            } catch {
                say(error)
                return false
            }
        }
    }
    /// Changed fields; nil or empty empties one.
    @discardableResult func edit(_ id: String, _ changes: [String: String?]) async -> Bool { await done { try $0.edit(id, changes) } }
    @discardableResult func addPhoto(_ id: String, _ p: WalletPicture) async -> Bool {
        let ok = await done { try $0.addPhoto(id, p) }
        if ok { dropPicture(id, p.field) }
        return ok
    }
    /// Its id from now on; nil: it couldn't be.
    func setKind(_ id: String, _ kind: String) async -> String? { await write(store) { try $0.setKind(id, kind) } }
    @discardableResult func putAway(_ id: String) async -> Bool { await done { try $0.putAway(id) } }
    @discardableResult func bringBack(_ id: String) async -> Bool { await done { try $0.bringBack(id) } }
    @discardableResult func remove(_ id: String) async -> Bool { await done { try $0.remove(id) } }
    @discardableResult func restore(_ id: String) async -> Bool { await done { try $0.restore(id) } }
    /// He opened its page: it leaves Just added.
    @discardableResult func seen(_ id: String) async -> Bool { await done { try $0.seen(id) } }
    /// The screen asks twice before this.
    @discardableResult func removeForGood(_ id: String) async -> Bool { await done { try $0.removeForGood(id) } }

    private func done(_ f: @escaping @Sendable (WalletStore) throws -> Void) async -> Bool {
        await write(store) { s -> Bool in
            try f(s)
            return true
        } ?? false
    }
    private func write<T: Sendable>(_ s: WalletStore?, _ f: @escaping @Sendable (WalletStore) throws -> T) async -> T? {
        guard let s else { problem = WalletFailure.locked.words; return nil }
        let g = generation
        problem = nil
        do {
            let r = try await Self.off { try f(s) }
            AppServices.sync.wake()
            if g == generation { await refresh() }
            return r
        } catch {
            if g == generation { say(error) }
            return nil
        }
    }

    // MARK: the first one

    /// The hub is asked first, then one sync, then the folder is looked at again. Nothing is made, and `problem` says why, unless all of it
    /// is well; then the key is shown.
    func startMaking() async {
        guard state == .none, making == nil else { return }
        making = .checking
        problem = nil
        do {
            try WalletVault.ready()
            try await WalletHub.check()
            await look()
            guard state == .none else {
                making = nil
                problem = "There is a Wallet already, made on another device. Type its recovery key to open it here."
                return
            }
            making = .show(key: try await Self.off { try WalletStore.newKey() }, group: Int.random(in: 1...3))
        } catch {
            making = nil
            say(error)
        }
    }
    func cancelMaking() { if making != .keeping { making = nil } }

    /// `typed`: the group asked for. Then the key is kept, read back (his face), and only then the Wallet is made.
    @discardableResult
    func confirmKey(_ typed: String) async -> Bool {
        guard case .show(let key, let group) = making else { return false }
        guard WalletKeyTyping.confirms(key, group: group, typed: typed) else { problem = "That isn't what stands there. Check it against what you wrote down."; return false }
        making = .keeping
        problem = nil
        let w = at, d = device
        do {
            try WalletVault.keep(key)
            guard try await WalletVault.recovery(reason: "Keep the Wallet's key") == key else { throw WalletVault.Failure("The key didn't come back as it was kept, so nothing was made.") }
            let (s, slot) = try await Self.off { () throws -> (WalletStore, WalletSlotKeys) in
                let s = try WalletStore.make(w, recovery: key, device: d)
                let slot = try WalletSlotKeys.of(recovery: key, s.place())
                try WalletVault.setSlot(slot)
                return (s, slot)
            }
            self.slot = slot
            newerLocks = false
            making = nil
            generation += 1
            await take(s, looked: WalletLooked.key(recovery: key, slot.place))
            AppServices.sync.wake()
            return true
        } catch {
            // the same key again, since he has written it down; unless there is a Wallet now: then the key is typed as on any device
            let there = (try? await Self.off { try WalletStore.look(w) })?.isEmpty == false
            if there {
                making = nil
                await look()
            } else {
                WalletVault.removeRecovery()
                making = .show(key: key, group: group)
            }
            if !(error is WalletVault.Cancelled) { say(error) }
            return false
        }
    }

    /// This device takes in a Wallet that is there, or its new locks: the key is read, opens it, and only then is kept.
    @discardableResult
    func join(_ typed: String) async -> Bool {
        guard state != .open, !opening else { return false }
        opening = true
        defer { opening = false }
        problem = nil
        let g = generation
        await changing?.value
        guard g == generation else { return false }
        do {
            try WalletVault.ready()
            let l = locksmith()
            let o = try await Self.off { try await l.join(typed, reason: "Keep what was here before readable") }
            guard g == generation else { Self.close(o.store); return false }
            await take(o)
            Task { await settle(o) }
            return true
        } catch is WalletVault.Cancelled {
        } catch is WalletLocks.Stopped {
        } catch {
            if g == generation { say(error) }
        }
        return false
    }
    /// His new locks were made on another device while they were being changed here: that key is asked for.
    func othersLocks() {
        lock()
        newerLocks = true
        state = .locksChanged
    }

    /// Only words written for him; another error's own can name a file.
    func say(_ e: Error) {
        if e is WalletFailure || e is WalletVault.Failure || e is WalletVault.Gone { problem = e.localizedDescription } else { problem = "The Wallet's files can't be read or written just now." }
    }

    #if targetEnvironment(simulator)
    /// After a test's folder was made.
    func startAgain() {
        lock()
        generation += 1
        store = nil
        rows = []
        making = nil
        state = .looking
        if started { Task { await look() } } else { start() }
    }
    #endif
}

/// Whether a first Wallet may be made: only with a hub that keeps `wallet/` out of the backup that keeps everything for ever.
@MainActor
enum WalletHub {
    /// `locks`: before its locks are changed, so that the newest of every device is in what is sealed again.
    static func check(locks: Bool = false) async throws {
        #if targetEnvironment(simulator)
        if let has = testHasWallet {
            if !has { throw old }
            return
        }
        #endif
        let nothing = locks ? "so nothing was changed" : "so nothing was made"
        let sync = AppServices.sync
        guard sync.enabled, sync.isSetUp else {
            throw locks ? WalletFailure("The other devices get the new locks through your hub, and it isn't set up here. Settings › Sync has it.") :  WalletFailure("The Wallet needs your hub first, so that it is never on one device only. Set it up in Settings › Sync, then make it.")
        }
        guard let hello = try? await sync.hubHello() else { throw WalletFailure("Your hub can't be reached just now, \(nothing). Try again when it can.") }
        guard hello.features.contains("wallet") else { throw old }
        guard let r = await sync.backgroundCycle(AppServices.store), !r.problems.contains(where: { WalletFiles.has($0.path) }) else {
            throw WalletFailure("The sync didn't finish, \(nothing): another device may have \(locks ? "something newer" : "a Wallet already"). Try again in a moment.")
        }
    }
    private static var old: WalletFailure { WalletFailure("Your hub needs its update first: the one it runs would keep the Wallet's files in its backup for ever. Nothing was made.") }

    #if targetEnvironment(simulator)
    static let testHasWallet: Bool? = {
        let a = ProcessInfo.processInfo.arguments
        return a.contains("-NexusTestWalletOldHub") ? false : a.contains("-NexusTestWalletNone") || a.contains("-NexusTestWalletLocks") ? true : nil
    }()
    #endif
}

/// Sees every touch in the app's windows while the Wallet is open, and takes none.
private final class WalletTouches: UIGestureRecognizer {
    static func watch() {
        for case let s as UIWindowScene in UIApplication.shared.connectedScenes {
            for w in s.windows where !(w.gestureRecognizers ?? []).contains(where: { $0 is WalletTouches }) {
                let g = WalletTouches(target: nil, action: nil)
                g.cancelsTouchesInView = false
                g.delaysTouchesEnded = false
                w.addGestureRecognizer(g)
            }
        }
    }
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        WalletModel.shared.touched()
        state = .failed
    }
}
