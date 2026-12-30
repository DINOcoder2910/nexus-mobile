import SwiftUI
import UIKit
import NexusCore

/// Sync with the hub on the G14 (the Nexus repo's docs/sync.md). While the app is open it runs NexusCore's SyncClient in a loop:
/// a cycle (send this iPad's changes, then take everyone else's), then a long poll to the hub, woken early when the app
/// writes a file or the 3-second check sees one change. Going to the background it finishes what is pending, then stops.
/// The settings live in UserDefaults, the token in the Keychain, and the sync state in Application Support.
@MainActor
@Observable
final class SyncService {
    enum Status: Equatable {
        case off
        case notSetUp
        case connecting
        case upToDate
        case syncing(Int)
        case offline
        case problem(String)
        case paused([String])
        case choose(FirstSyncSummary)
        case notDataFolder
        case hubEmpty
    }

    private enum Keys {
        static let hub = "sync.hubAddress"
        static let device = "sync.deviceName"
        static let enabled = "sync.enabled"
        static let last = "sync.lastSynced"
        static let token = "hub-token"
        static let standbyG14 = "sync.standbyG14"
        static let standbyLaptop = "sync.standbyLaptop"
    }

    private(set) var hubAddress: String
    private(set) var token: String
    private(set) var deviceName: String
    private(set) var enabled: Bool
    private(set) var status: Status = .off
    private(set) var lastSynced: Date?
    private(set) var conflictCopies: [String] = []
    private(set) var problems: [SyncProblem] = []
    /// The name of the folder "Use the hub's copy" moved this iPad's files to.
    private(set) var movedAside: String?
    /// One of the user's choices is being carried out.
    private(set) var working = false
    /// Goes up whenever a file came into Drop/ or went out from it (the Drop screen and its count look again).
    private(set) var dropVersion = 0
    /// While offline: the changes here the hub hasn't got (the chip's "Offline · N waiting").
    private(set) var waitingHere = 0
    /// If the G14 is away (StandbySection): how the last press went, and the two addresses kept while this device syncs through the laptop
    private(set) var standbyStep: StandbyStep = .idle
    private var standbyG14: String?
    private var standbyLaptop: String?
    /// Which hub answered last: "rust" for the Rust hub, nil for the Node hub.
    private(set) var hubImpl: String?
    /// The newest build waiting on the G14 for Sideloadly (What's new › What you're on says when it is newer than this one).
    private(set) var newestBuild: String?
    /// `-NexusTestSyncChip <state>` (UITests/SyncChipTests): the chip as it would be, with no hub.
    private let testChip: SyncChip? = SyncService.testChipFromLaunch()
    /// The devices that have synced, from the hub's last hello (the sync view's other devices).
    private(set) var hubDevices: [HubDevice] = []
    /// Goes up when a cycle ends, so an open sync view reads the transfers again while nothing moves.
    private(set) var transfersSeen = 0
    /// What is moving, today's totals and the last transfers (NexusCore SyncTransfers; the sync view). Kept between runs.
    @ObservationIgnored let transfers: SyncTransfers
    @ObservationIgnored private var demoFeed: Task<Void, Never>?

    @ObservationIgnored private weak var store: NexusStore?
    @ObservationIgnored private var client: SyncClient?
    @ObservationIgnored private var clientKey = ""
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var waiting: Task<Void, Never>?
    @ObservationIgnored private var pendingRestart: Task<Void, Never>?
    @ObservationIgnored private var woken = false
    /// What the app wrote since the last cycle, when every writer named it (a board's folder); `everywhere` when one didn't.
    @ObservationIgnored private var touched: Set<String> = []
    @ObservationIgnored private var everywhere = true
    @ObservationIgnored private var active = true
    @ObservationIgnored private var cycling = false
    @ObservationIgnored private var failures = 0
    @ObservationIgnored private var presenceTransport: HTTPSyncTransport?

    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.waitsForConnectivity = false
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.timeoutIntervalForResource = 60 * 60
        return URLSession(configuration: c)
    }()

    init() {
        let d = UserDefaults.standard
        transfers = Self.testMoving ? Self.demoTransfers() : SyncTransfers(saved: try? Data(contentsOf: Self.transfersURL))
        hubAddress = d.string(forKey: Keys.hub) ?? ""
        deviceName = d.string(forKey: Keys.device) ?? Device.name
        enabled = d.bool(forKey: Keys.enabled)
        token = Keychain.get(Keys.token) ?? ""
        lastSynced = d.object(forKey: Keys.last) as? Date
        standbyG14 = d.string(forKey: Keys.standbyG14)
        standbyLaptop = d.string(forKey: Keys.standbyLaptop)
        if Self.testStandby != nil {
            (hubAddress, token, enabled) = (StandbyTest.g14, "test", true)
            (standbyG14, standbyLaptop) = (nil, nil)
        }
        if Self.testTooBig {
            // `-NexusTestSyncChip toobig`: Settings › Sync as a file over the hub's limit leaves it
            problems = [SyncProblem(path: "Drop/Boards backup.zip", message: SyncClient.tooBigWords())]
        }
        // any window's store (or the shortcuts) wrote to the folder: send it soon
        NotificationCenter.default.addObserver(forName: NexusStore.wrote, object: nil, queue: .main) { [weak self] n in
            MainActor.assumeIsolated {
                guard let self else { return }
                // paths are relative to the writer's folder: used only when it is the folder this syncs
                let named = n.userInfo?["touched"] as? [String]
                let same = (n.object as? NexusStore).map { $0.folder.standardizedFileURL == self.store?.folder.standardizedFileURL } ?? false
                self.wake(touched: same ? named : nil)
            }
        }
        // another folder was picked in a window: start again on it (once the shared store has moved to it too)
        NotificationCenter.default.addObserver(forName: NexusStore.folderChanged, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.restart() }
        }
        demoDevices()
        feedDemo()
    }

    /// `-NexusTestSyncChip syncing`: the other devices as the hub would list them.
    private func demoDevices() {
        guard Self.testMoving else { return }
        let other = Device.isPhone ? "iPad" : "iPhone"
        hubDevices = [HubDevice(name: "Duo", lastSeen: Self.iso(-20)), HubDevice(name: Device.name, lastSeen: Self.iso(0)),
                      HubDevice(name: other, lastSeen: Self.iso(-3 * 3600))]
    }

    var isSetUp: Bool { HTTPSyncTransport.hubURL(hubAddress) != nil && !cleanToken.isEmpty }
    var canMoveAside: Bool { !(store?.pickedFolder ?? false) }
    private var cleanToken: String { token.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var cleanDevice: String {
        let n = deviceName.trimmingCharacters(in: .whitespacesAndNewlines)
        return n.isEmpty ? Device.name : n
    }
    /// This device's name on the hub (its file in devices/: DeviceLinkService).
    var thisDevice: String { cleanDevice }

    // MARK: settings

    func attach(_ store: NexusStore) {
        guard self.store !== store else { return }
        self.store = store
        store.onWrite = { paths in _ = Task { @MainActor in self.wake(touched: paths) } }
        restart()
    }

    func setHubAddress(_ s: String) {
        hubAddress = s
        UserDefaults.standard.set(s, forKey: Keys.hub)
        settingsChanged()
    }

    func setToken(_ s: String) {
        token = s
        Keychain.set(s.trimmingCharacters(in: .whitespacesAndNewlines), for: Keys.token)
        settingsChanged()
    }

    func setDeviceName(_ s: String) {
        deviceName = s
        UserDefaults.standard.set(s, forKey: Keys.device)
        settingsChanged()
    }

    func setEnabled(_ on: Bool) {
        enabled = on
        UserDefaults.standard.set(on, forKey: Keys.enabled)
        restart()
    }

    // MARK: if the G14 is away

    enum StandbyStep: Equatable {
        case idle, asking
        /// the laptop's hub, or the G14, gave no answer: nothing was changed
        case laptopSilent, g14Silent
        /// it answered, and didn't take the token: nothing was changed
        case laptopRefused, g14Refused
    }

    /// What Settings › Sync offers (`laptop`: the standby address in the laptop's device file). Nothing while sync is off.
    func standbyOffer(_ laptop: String?) -> StandbyHub.Offer {
        guard enabled, isSetUp else { return .none }
        return StandbyHub.offer(current: hubAddress, g14: standbyG14, laptop: standbyLaptop, standby: laptop)
    }

    /// Sync through the laptop: its hub has to answer first, then the present address is kept and the laptop's takes its place.
    func syncThroughLaptop(_ address: String) async {
        guard let answer = await askBeforeMoving(to: address) else { return }
        switch answer {
        case .silent: standbyStep = .laptopSilent
        case .refused: standbyStep = .laptopRefused
        case .yes:
            keepStandby(g14: hubAddress, laptop: address)
            move(to: address)
        }
    }

    /// Back to the G14 once it answers; `anyway` without asking it.
    func backToG14(_ address: String, anyway: Bool = false) async {
        if !anyway {
            guard let answer = await askBeforeMoving(to: address) else { return }
            if answer != .yes {
                standbyStep = answer == .refused ? .g14Refused : .g14Silent
                return
            }
        }
        move(to: address)
        keepStandby(g14: nil, laptop: nil)
    }

    private enum StandbyAnswer { case yes, refused, silent }

    /// Does a hub answer there with this device's token? nil when one is being asked already, or the address was edited meanwhile.
    private func askBeforeMoving(to address: String) async -> StandbyAnswer? {
        guard standbyStep != .asking else { return nil }
        let from = hubAddress
        standbyStep = .asking
        let answer = await askHub(address)
        standbyStep = .idle
        return hubAddress == from ? answer : nil
    }

    private func askHub(_ address: String) async -> StandbyAnswer {
        if let t = Self.testStandby { return t.answers(address) ? .yes : .silent }
        guard let url = HTTPSyncTransport.hubURL(address) else { return .silent }
        let c = URLSessionConfiguration.ephemeral
        c.waitsForConnectivity = false
        c.timeoutIntervalForResource = 8
        let session = URLSession(configuration: c)
        defer { session.finishTasksAndInvalidate() }
        do {
            _ = try await HTTPSyncTransport(base: url, token: cleanToken, device: cleanDevice, session: session).hello()
            return .yes
        } catch SyncError.unauthorized {
            return .refused
        } catch {
            return .silent
        }
    }

    private func move(to address: String) {
        pendingRestart?.cancel()
        standbyStep = .idle
        hubAddress = address
        if Self.testStandby == nil { UserDefaults.standard.set(address, forKey: Keys.hub) }
        status = .connecting // what the other hub said last says nothing about this one
        restart()
    }

    private func keepStandby(g14: String?, laptop: String?) {
        (standbyG14, standbyLaptop) = (g14, laptop)
        guard Self.testStandby == nil else { return }
        let d = UserDefaults.standard
        d.set(g14, forKey: Keys.standbyG14)
        d.set(laptop, forKey: Keys.standbyLaptop)
    }

    /// Typing in a field restarts sync once the typing pauses.
    private func settingsChanged() {
        pendingRestart?.cancel()
        pendingRestart = Task {
            try? await Task.sleep(for: .seconds(1.2))
            if !Task.isCancelled { self.restart() }
        }
    }

    // MARK: running

    /// Starts (or starts again) with the current settings and data folder.
    func restart() {
        everywhere = true // whatever happened while stopped is looked for
        loop?.cancel()
        loop = nil
        waiting?.cancel()
        guard enabled else { status = .off; LivePresence.shared.stop(); return }
        if let t = Self.testStandby { status = t.answers(hubAddress) ? .upToDate : .offline; return }
        guard let store, let url = HTTPSyncTransport.hubURL(hubAddress), !cleanToken.isEmpty else { status = .notSetUp; return }
        let key = Self.folderKey(store.folder) + "|" + url.absoluteString
        let full = key + "|" + cleanToken + "|" + cleanDevice
        if client == nil || clientKey != full {
            let transport = HTTPSyncTransport(base: url, token: cleanToken, device: cleanDevice, session: Self.session,
                                              appInfo: HTTPSyncTransport.appInfo(build: LivePresence.build), transfers: transfers)
            client = SyncClient(folder: store.folder, stateURL: Self.stateURL(key), hubUrl: url.absoluteString, transport: transport, device: cleanDevice,
                                transfers: transfers)
            presenceTransport = transport
            clientKey = full
            conflictCopies = []
            problems = []
            failures = 0
        }
        if status == .off || status == .notSetUp { status = .connecting }
        guard active else { return }
        if let presenceTransport { LivePresence.shared.start(presenceTransport) }
        loop = Task { await self.run() }
    }

    /// Something changed here (the app wrote a file, or the folder changed underneath): sync soon. `touched`: the paths written,
    /// relative to the folder, when the writer named them all; nil, and the next cycle looks over the whole folder.
    func wake(touched paths: [String]? = nil) {
        if let paths { touched.formUnion(paths) } else { everywhere = true }
        guard enabled else { return }
        woken = true
        waiting?.cancel()
        if loop == nil && active { restart() }
    }

    func syncNow() {
        if loop == nil { restart() } else { wake() }
    }

    func becameActive() {
        active = true
        if loop == nil { restart() } else { wake() }
    }

    /// Going to the background: finish sending what is pending (iOS gives a little time), then stop until the app is back.
    func enteredBackground() {
        active = false
        loop?.cancel()
        loop = nil
        waiting?.cancel()
        LivePresence.shared.stop()
        guard enabled, let client else { return }
        let box = BackgroundTask()
        let hints = takeHints()
        let work = Task { () -> Void in
            await Self.hand(hints, to: client)
            _ = try? await client.cycle()
        }
        box.id = UIApplication.shared.beginBackgroundTask(withName: "Nexus sync") {
            MainActor.assumeIsolated {
                work.cancel()
                box.end()
            }
        }
        Task {
            await work.value
            box.end()
        }
    }

    /// Files came into Drop/ from another device (or went out from here): say so in a note, and the Drop screen looks again.
    private func droppedIn(_ d: [DropItem]) {
        guard !d.isEmpty else { return }
        dropVersion += 1
        if let n = DropFolder.arrivalNotice(d) { store?.toast = .init(message: "\(n.title): \(n.body)") }
    }

    /// iOS woke the app in the background: one cycle, so reminders see what changed on the laptop.
    /// (The client takes one cycle at a time, so this waits for the loop's own if one is running.)
    /// The answer: what it moved; nil when it didn't go through.
    @discardableResult
    func backgroundCycle(_ shared: NexusStore) async -> SyncReport? {
        if store == nil { attach(shared) } // launched straight into the background: no window attached it yet
        guard enabled, let client else { return nil }
        await Self.hand(takeHints(), to: client)
        if case .synced(let r)? = try? await client.cycle() {
            lastSynced = Date()
            UserDefaults.standard.set(lastSynced, forKey: Keys.last)
            if !r.pulled.isEmpty {
                store?.reload()
                NotificationCenter.default.post(name: NexusStore.readAgain, object: store, userInfo: ["touched": r.pulled])
            }
            return r
        }
        return nil
    }

    /// What the hub says of itself now (the Wallet asks it before the first one is made).
    func hubHello() async throws -> HubHello {
        guard let presenceTransport else { throw SyncError.offline("") }
        return try await presenceTransport.hello()
    }

    private enum Next {
        case longPoll
        case after(Double)
    }

    private func run() async {
        while !Task.isCancelled {
            woken = false
            let next = await runCycle()
            if Task.isCancelled { return }
            if !woken {
                switch next {
                case .longPoll:
                    guard let client else { return }
                    // the Rust hub's change feed tells the moment something changes, so a cycle every 5 minutes is only the backstop;
                    // the long poll of the Node hub comes back every 25 s
                    let feeds = await client.followsFeed
                    let seconds = feeds ? 300 : 25
                    await waitFor { _ = try await client.waitForHub(seconds: seconds) }
                case .after(let seconds):
                    await waitFor { try await Task.sleep(for: .seconds(seconds)) }
                }
            }
            if Task.isCancelled { return }
            // a board saves soon after each stroke and each save wakes sync: gather a couple of seconds of them into one cycle (a cycle
            // looks at the board's folder only, but each one still asks the hub)
            if woken { try? await Task.sleep(for: .seconds(2)) }
        }
    }

    /// What the app wrote since the last cycle, handed to the client once (nil: anything may have changed).
    private func takeHints() -> [String]? {
        defer { touched = []; everywhere = false }
        return everywhere ? nil : Array(touched)
    }

    private static func hand(_ hints: [String]?, to client: SyncClient) async {
        await client.useQuickScans()
        if let hints { await client.changed(hints) } else { await client.changedEverywhere() }
    }

    /// Runs `op` until it ends, `wake()` cancels it, or the loop is cancelled.
    private func waitFor(_ op: @escaping @Sendable () async throws -> Void) async {
        let t = Task { _ = try? await op() }
        waiting = t
        await withTaskCancellationHandler {
            await t.value
        } onCancel: {
            t.cancel()
        }
        waiting = nil
    }

    private func runCycle() async -> Next {
        guard let client else { return .after(60) }
        HangWatch.note("sync: cycle starts")
        defer { HangWatch.note("sync: cycle ends") }
        cycling = true
        defer { cycling = false }
        await Self.hand(takeHints(), to: client)
        transfers.setDay(store?.today ?? "")
        defer { keepTransfers() }
        do {
            let outcome = try await client.cycle(progress: { p in _ = Task { @MainActor in self.showProgress(p) } })
            failures = 0
            waitingHere = 0
            hubImpl = await client.hubImpl
            hubDevices = await client.hubDevices
            newestBuild = await client.newestBuild
            switch outcome {
            case .synced(let r):
                conflictCopies = r.conflictCopies
                problems = Array(Set(r.problems)).sorted { $0.path < $1.path }
                status = .upToDate
                let now = Date()
                lastSynced = now
                UserDefaults.standard.set(now, forKey: Keys.last)
                if !r.pulled.isEmpty {
                    store?.reload()
                    // the windows read it too; the paths go with it, so the shared backend takes in those files only instead of walking the
                    // whole folder again at its next call (3-4 s on the main thread in his iPhone's freeze reports, Dec 18 2026)
                    NotificationCenter.default.post(name: NexusStore.readAgain, object: store, userInfo: ["touched": r.pulled])
                    NotificationCenter.default.post(name: LivePresence.pulled, object: r.pulled) // an open board reads them now
                }
                droppedIn(r.dropped)
                // a snip made on the laptop (Ctrl+Alt+S) opens here by itself (SnipArrival.swift)
                if let store, !r.pulled.isEmpty { SnipArrival.handle(r.pulled, store) }
                return .longPoll
            case .notADataFolder:
                status = .notDataFolder
                return .after(30)
            case .hubEmpty:
                status = .hubEmpty
                return .after(60)
            case .needsFirstSyncChoice where standbyG14 != nil:
                // the laptop stands in for the G14 (StandbySection): always merged, never asked, so nothing written here while the
                // G14 was gone is put aside
                try await client.mergeWithHub()
                return .after(0.2)
            case .needsFirstSyncChoice(let s):
                status = .choose(s)
                return .after(600)
            case .pausedForDeletions(let paths):
                status = .paused(paths)
                return .after(600)
            }
        } catch is CancellationError {
            return .after(1)
        } catch let e as SyncError {
            if e.isTransient {
                failures += 1
                if case .offline = e {
                    status = .offline
                    waitingHere = await client.waitingHere()
                } else {
                    status = .problem(e.plainWords)
                }
                return .after(min(60, pow(2, Double(failures))))
            }
            status = .problem(e.plainWords)
            return .after(60)
        } catch {
            status = .problem(error.localizedDescription)
            return .after(60)
        }
    }

    /// A cycle ended: anything it left moving didn't arrive (it broke off), and what the tracker keeps is written (a few KB).
    private func keepTransfers() {
        if transfers.busy {
            let why: String
            switch status {
            case .offline: why = "The hub couldn't be reached: it goes again when it can."
            case .problem(let w): why = "Stopped: \(w)"
            default: why = "Stopped before it finished: it goes again next time."
            }
            transfers.stop(at: SyncTransfers.now(), note: why)
        }
        transfersSeen += 1
        guard let data = transfers.saved() else { return }
        let url = Self.transfersURL
        Task.detached(priority: .utility) {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
        }
    }

    /// The tracker's file in Application Support/Sync.
    static var transfersURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Sync", isDirectory: true)
            .appendingPathComponent("sync-transfers.json")
    }

    /// Something is on its way now (the sync view reads the bytes once a second only then).
    var isMoving: Bool {
        if Self.testMoving { return true }
        if case .syncing = status { return true }
        return false
    }

    private func showProgress(_ p: SyncProgress) {
        guard cycling, p.remaining > 0 else { return }
        status = .syncing(p.remaining)
    }

    // MARK: the user's choices

    /// First sync: move this iPad's folder aside and download everything from the hub.
    func useHubCopy() {
        guard let client else { return }
        working = true
        Task {
            defer { working = false }
            do {
                let moved = try await client.useHubCopy()
                movedAside = moved?.lastPathComponent
                status = .connecting
                store?.reload()
                NotificationCenter.default.post(name: NexusStore.readAgain, object: store)
                wake()
            } catch {
                status = .problem(Self.words(error))
            }
        }
    }

    /// First sync: keep both sides' files; where a file differs, this iPad's version becomes a conflict copy.
    func mergeWithThisIPad() {
        guard let client else { return }
        working = true
        Task {
            defer { working = false }
            do {
                try await client.mergeWithHub()
                status = .connecting
                wake()
            } catch {
                status = .problem(Self.words(error))
            }
        }
    }

    /// After a pause: the files really were deleted here, so delete them on the hub (and the laptop) too.
    func deleteOnHubToo() {
        guard let client else { return }
        Task {
            await client.allowPendingDeletions()
            status = .connecting
            wake()
        }
    }

    /// After a pause: download the missing files again.
    func bringBack() {
        guard let client else { return }
        working = true
        Task {
            defer { working = false }
            do {
                let back = try await client.bringBackDeleted()
                if !back.isEmpty { store?.reload(); NotificationCenter.default.post(name: NexusStore.readAgain, object: store) }
                status = .connecting
                wake()
            } catch {
                status = .problem(Self.words(error))
            }
        }
    }

    // MARK: wording

    var statusText: String {
        switch status {
        case .off: return "Off"
        case .notSetUp: return "Add the hub's address and token"
        case .connecting: return "Connecting…"
        case .upToDate: return "Up to date"
        case .syncing(let n): return n == 1 ? "Syncing 1 file" : "Syncing \(n) files"
        case .offline: return "Offline, retrying"
        case .problem(let why): return why
        case .paused(let paths): return "Paused: \(paths.count) files would be deleted"
        case .choose: return "Waiting for you to choose how to start"
        case .notDataFolder: return "Waiting: this folder has no nexus.yaml"
        case .hubEmpty: return "The hub is empty. Sync the laptop with it first."
        }
    }

    var statusColor: Color {
        switch status {
        case .upToDate: return Theme.planned
        case .problem, .paused, .notDataFolder: return Theme.late
        case .offline, .choose, .hubEmpty: return Theme.soon
        default: return .secondary
        }
    }

    /// The sync chip (the iPad's sidebar foot, the top of the iPhone's More), in the laptop's words (NexusCore SyncChip).
    var chip: SyncChip {
        if let testChip { return testChip }
        let state: SyncChip.State
        switch status {
        case .off: state = .off
        case .notSetUp: state = .notSetUp
        case .connecting: state = .connecting
        case .upToDate: state = .inSync
        case .syncing(let n): state = .syncing(n)
        case .offline: state = .offline
        case .problem(let why): state = .problem(why)
        case .paused(let paths): state = .deletionsHeld(paths.count)
        case .choose: state = .waiting("Waiting for you to choose how to start, in Settings › Sync.")
        case .notDataFolder: state = .waiting("This folder has no nexus.yaml.")
        case .hubEmpty: state = .waiting("The hub is empty. Sync the laptop with it first.")
        }
        return SyncChip.of(state, waiting: waitingHere, conflicts: conflictCopies.count, lastSynced: lastSynced)
    }

    /// `-NexusTestSyncChip syncing`: the sync view as it would be a minute into a busy cycle (a film coming from the laptop).
    nonisolated static var testMoving: Bool {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-NexusTestSyncChip"), i + 1 < args.count else { return false }
        return args[i + 1] == "syncing"
    }

    private static func iso(_ seconds: Double) -> String {
        ISO8601DateFormatter().string(from: Date().addingTimeInterval(seconds))
    }

    /// The tracker for `-NexusTestSyncChip syncing`: two transfers done, a film coming from Duo (5 MB/s, kept going by
    /// `feedDemo` while the app runs), a photo from the other phone or iPad, a board tile going up and a deletion waiting.
    private static func demoTransfers() -> SyncTransfers {
        let t = SyncTransfers()
        let now = SyncTransfers.now()
        let mb: Int64 = 1 << 20
        let other = Device.isPhone ? "iPad" : "iPhone"
        t.setDay("demo")
        t.plan("out", [SyncTransfer(path: "Drop/Boards export.zip", dir: "out", size: 30 * mb)], at: now - 50_000)
        t.begin("out", "Drop/Boards export.zip", at: now - 50_000)
        t.finish("out", "Drop/Boards export.zip", at: now - 44_000)
        t.plan("in", [SyncTransfer(path: "projects/personal/reading-list.md", dir: "in", peer: "Duo", size: 2300)], at: now - 40_000)
        t.begin("in", "projects/personal/reading-list.md", at: now - 40_000)
        t.finish("in", "projects/personal/reading-list.md", at: now - 39_000)
        let film = "recordings/2026-12-10 0910 Chem/video.mov"
        t.plan("in", [SyncTransfer(path: film, dir: "in", peer: "Duo", size: 612 * mb),
                      SyncTransfer(path: "Drop/IMG_2041.HEIC", dir: "in", peer: other, size: 3 * mb),
                      SyncTransfer(path: "old/notes.md", dir: "in", kind: "delete", peer: "Duo")], at: now - 30_000)
        t.plan("out", [SyncTransfer(path: "boards/chem/tiles/0_0.json", dir: "out", size: 180_000)], at: now - 30_000)
        t.begin("in", film, at: now - 30_000)
        for s in 1...30 { t.bytes("in", film, 5 * mb, at: now - 30_000 + Double(s) * 1000) }
        return t
    }

    /// Keeps the demo film coming at 5 MB/s while the app runs (tests only).
    func feedDemo() {
        guard Self.testMoving, demoFeed == nil else { return }
        let t = transfers
        demoFeed = Task.detached(priority: .utility) {
            let film = "recordings/2026-12-10 0910 Chem/video.mov"
            for _ in 0..<300 {
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
                t.bytes("in", film, 5 << 20, at: SyncTransfers.now())
            }
        }
    }

    nonisolated private static var testTooBig: Bool {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-NexusTestSyncChip"), i + 1 < args.count else { return false }
        return args[i + 1] == "toobig"
    }

    /// `-NexusTestSyncChip insync|syncing|offline|conflicts|problem|toobig|fixed` (UITests/SyncChipTests).
    nonisolated private static func testChipFromLaunch() -> SyncChip? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-NexusTestSyncChip"), i + 1 < args.count else { return nil }
        switch args[i + 1] {
        case "insync", "toobig", "fixed": return SyncChip.of(.inSync, lastSynced: Date().addingTimeInterval(-120))
        case "syncing": return SyncChip.of(.syncing(3))
        case "offline": return SyncChip.of(.offline, waiting: 3)
        case "conflicts": return SyncChip.of(.inSync, conflicts: 2)
        case "problem": return SyncChip.of(.problem("The hub didn't accept the token. Copy it again from the hub."))
        default: return nil
        }
    }

    /// `-NexusTestStandby laptop|g14|both` (UITests/SettingsLookTests): made-up addresses, and which of the two answers. No network,
    /// and nothing kept in the settings.
    struct StandbyTest {
        static let g14 = "http://100.70.1.1:8743"
        static let laptop = "http://100.70.1.2:8743"
        let who: String
        func answers(_ address: String) -> Bool { who == "both" || who == (address == Self.laptop ? "laptop" : "g14") }
    }
    nonisolated static let testStandby: StandbyTest? = {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-NexusTestStandby"), i + 1 < args.count else { return nil }
        return StandbyTest(who: args[i + 1])
    }()

    private static func words(_ error: Error) -> String {
        (error as? SyncError)?.plainWords ?? error.localizedDescription
    }

    // MARK: where the state lives

    /// The data folder as a key that survives app updates (the app's container path changes when a new build is installed).
    static func folderKey(_ folder: URL) -> String {
        let docs = FolderAccess.documents.standardizedFileURL.path
        let path = folder.standardizedFileURL.path
        if path.hasPrefix(docs + "/") { return "documents:" + String(path.dropFirst(docs.count + 1)) }
        return path
    }

    static func stateURL(_ key: String) -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Sync", isDirectory: true)
            .appendingPathComponent(SyncState.fileName(forKey: key))
    }
}

/// A background task iOS lets the app finish after it leaves the screen.
@MainActor
private final class BackgroundTask {
    var id = UIBackgroundTaskIdentifier.invalid

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}
