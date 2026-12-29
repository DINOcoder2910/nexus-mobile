import Foundation
import Observation
import NexusCore

/// What Claude did on its own and its latest brief (the sweep of what came in), read once for the app: the Claude place
/// (ClaudePlace.swift), Home's Claude card (DayBriefCard) and the sidebar's count (what needs you from today's brief) share it, as the
/// laptop's claude/brief.ts. The brief and what it did are the shared backend's (watch.rs `claudeSweep`, `claudeDid`; duet.rs
/// `duetUndo`, an undo here going in this device's own log and reaching the laptop by sync); the background jobs' switch, cap and
/// the cloud's jobs are the synced files ClaudeJobs reads. Read again with each folder load (`store.snapshot.loadedAt`).
@MainActor
@Observable
final class ClaudeNow {
    static let shared = ClaudeNow()

    struct Did: Identifiable, Equatable {
        let id: String
        let at: Double
        let day: String
        let what: String
        let words: String
        let from: String
        let why: String
        let text: String
        let link: String
        let change: String
        let undone: Bool
    }

    struct Need: Identifiable, Equatable {
        let id: Int
        let title: String
        let why: String
        let kind: String
        let link: String
    }

    struct Sweep: Equatable {
        let day: String
        let slot: String
        let at: Double
        let headline: String
        let error: String
        let needs: [Need]
        let fyi: [String]
    }

    private(set) var did: [Did] = []
    private(set) var sweep: Sweep?
    private(set) var times: [String] = ["07:30", "21:00"]
    private(set) var read = false
    private(set) var note: String?
    private(set) var busy = false
    /// claude/background.json, what the background jobs spent this month on every computer, the cloud's jobs
    private(set) var settings = ClaudeJobs.Settings()
    private(set) var spent = 0.0
    private(set) var cloud: (updated: String, jobs: [ClaudeJobs.CloudJob])?
    /// his automations with their runs, and Windows' own tasks on each computer (Automations, ClaudeJobs.windowsTasks)
    private(set) var autos: [Automations.Item] = []
    private(set) var windows: [ClaudeJobs.WindowsTask] = []

    /// today's brief's needs (an older brief counts none): the sidebar's number beside Claude, Home's card
    func needsToday(_ today: String) -> [Need] { sweep?.day == today ? sweep?.needs ?? [] : [] }
    /// today's replies that wait for him to send
    func draftsToday(_ today: String) -> [Did] { did.filter { $0.what == "reply" && !$0.undone && $0.day == today } }
    func doneToday(_ today: String) -> Int { did.filter { $0.day == today && !$0.undone }.count }

    @ObservationIgnored private var loadedFor: Date?

    /// read once per folder load, however many places ask (the sidebar, Home, the place)
    func ensure(_ store: NexusStore) async {
        guard loadedFor != store.snapshot.loadedAt else { return }
        loadedFor = store.snapshot.loadedAt
        await load(store)
    }

    func load(_ store: NexusStore) async {
        guard store.snapshot.isDataFolder else {
            did = []
            sweep = nil
            autos = []
            windows = []
            read = true
            return
        }
        let folder = store.folder
        do {
            let both = try await Task.detached(priority: .userInitiated) {
                (try SharedBackend.shared.call("claudeDid", [("days", .number(3))], folder: folder),
                 try SharedBackend.shared.call("claudeSweep", [], folder: folder))
            }.value
            var out: [Did] = []
            for l in both.0["list"]?.array ?? [] {
                guard let id = l["id"]?.string else { continue }
                let at = l["at"]?.number ?? 0
                out.append(Did(id: id, at: at, day: l["day"]?.string ?? Self.dayOf(at), what: l["what"]?.string ?? "", words: l["words"]?.string ?? "",
                               from: l["from"]?.string ?? "", why: l["why"]?.string ?? "", text: l["text"]?.string ?? "",
                               link: l["link"]?.string ?? "", change: l["change"]?.string ?? "", undone: l["undone"]?.bool ?? false))
            }
            did = out
            sweep = Self.sweep(both.1["latest"])
            if let t = both.1["times"]?.array?.compactMap(\.string), !t.isEmpty { times = t }
            note = nil
        } catch {
            did = []
            note = "Couldn't read what Claude did: \(error)"
        }
        readJobs(folder)
        await readAutos(store)
        read = true
    }

    /// automations/, its runs and the change log's undos, and Windows' tasks, read off the main thread
    private func readAutos(_ store: NexusStore) async {
        let folder = store.folder
        var names: [String: String] = [:]
        for (id, w) in store.snapshot.workstreams { names[id] = w.name }
        let both = await Task.detached(priority: .userInitiated) { [names] in
            let files = Self.texts(folder.appendingPathComponent(Automations.dir))
            let runs = files.isEmpty ? [:] : Self.texts(folder.appendingPathComponent(Automations.runsDir))
            let logs = runs.isEmpty ? [:] : Self.texts(folder.appendingPathComponent(Automations.logDir), ".jsonl")
            let list = Automations.list(files: files, runs: runs, undone: Automations.undone(Array(logs.values)), now: Date()) { names[$0] ?? $0 }
            return (list, ClaudeJobs.windowsTasks(Self.texts(folder.appendingPathComponent(ClaudeJobs.tasksDir))))
        }.value
        autos = both.0
        windows = both.1
    }

    /// a folder's files, name → text (not the folders in it)
    nonisolated private static func texts(_ dir: URL, _ suffix: String = ".json") -> [String: String] {
        var out: [String: String] = [:]
        for n in (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [] where n.hasSuffix(suffix) {
            if let t = try? FolderAccess.read(dir.appendingPathComponent(n)) { out[n] = t }
        }
        return out
    }

    /// background.json, usage/bg-*.json and cloud-jobs.json, read as files (any built core)
    private func readJobs(_ folder: URL) {
        settings = ClaudeJobs.settings(try? FolderAccess.read(folder.appendingPathComponent(ClaudeJobs.file)))
        cloud = ClaudeJobs.cloud(try? FolderAccess.read(folder.appendingPathComponent(ClaudeJobs.cloudFile)),
                                 edits: try? FolderAccess.read(folder.appendingPathComponent(ClaudeJobs.editsFile)))
        // the brief's times he set on any computer, over this device's own
        if let t = ClaudeJobs.times(settings) { times = t }
        let dir = folder.appendingPathComponent(ClaudeJobs.usageDir)
        var files: [String: String] = [:]
        for n in (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [] where n.hasPrefix("bg-") && n.hasSuffix(".json") {
            if let t = try? FolderAccess.read(dir.appendingPathComponent(n)) { files[n] = t }
        }
        spent = ClaudeJobs.spent(files, month: ClaudeSpend.monthKey(Date()))
    }

    /// One change to the background jobs (the switch, the cap, G14 first, one job's pick), written to the synced background.json,
    /// which the G14 and the laptop follow.
    func setJobs(_ store: NexusStore, mode: ClaudeJobs.Mode? = nil, cap: Double? = nil, g14First: Bool? = nil, job: (name: String, pick: ClaudeJobs.Mode?)? = nil) -> String? {
        rewrite(store, ClaudeJobs.file) { ClaudeJobs.set($0, mode: mode, cap: cap, g14First: g14First, job: job) }
    }

    /// one job's switch, times or model, for every computer (background.json `prefs`)
    func setPref(_ store: NexusStore, _ key: String, _ value: JSONValue) -> String? {
        rewrite(store, ClaudeJobs.file) { ClaudeJobs.setPref($0, key, value) }
    }

    /// his words for a job, added to its prompt
    func setNote(_ store: NexusStore, _ job: String, _ words: String) -> String? {
        rewrite(store, ClaudeJobs.file) { ClaudeJobs.setNote($0, job, words) }
    }

    /// a cloud job as he wants it: the difference waits in cloud-edits.json for the daily run
    func editCloud(_ store: NexusStore, _ job: ClaudeJobs.CloudJob, when: String, prompt: String?, on: Bool) -> String? {
        rewrite(store, ClaudeJobs.editsFile) { try ClaudeJobs.editCloud($0, job, when: when, prompt: prompt, on: on, now: Date()) }
    }

    /// a synced file written from what it holds now; the words of what went wrong, or nil
    private func rewrite(_ store: NexusStore, _ rel: String, _ change: (String?) throws -> String) -> String? {
        let url = store.folder.appendingPathComponent(rel)
        do {
            try FolderAccess.write(url, try change(try? FolderAccess.read(url)))
            store.didWrite(touched: [rel])
            readJobs(store.folder)
            return nil
        } catch let e as ClaudeJobs.EditProblem {
            return e.description
        } catch {
            return "Couldn't save it: \(error)"
        }
    }

    /// the prompt a job last sent, with its rules on top
    func lastPrompt(_ job: String, _ folder: URL) -> ClaudeJobs.LastPrompt? {
        ClaudeJobs.lastPrompt(try? FolderAccess.read(folder.appendingPathComponent("\(ClaudeJobs.lastDir)/\(job).json")))
    }

    // MARK: automations

    /// One automation on or off; the G14 follows its file.
    func switchAuto(_ store: NexusStore, _ a: Automations.Item, on: Bool) async -> String? {
        let rel = "\(Automations.dir)/\(a.id).json"
        let url = store.folder.appendingPathComponent(rel)
        do {
            guard let text = Automations.switched(try FolderAccess.read(url), on: on, now: Date()) else { return "Couldn't read “\(a.name)”." }
            try FolderAccess.write(url, text)
            store.didWrite(touched: [rel])
        } catch {
            return "Couldn't save it: \(error)"
        }
        await readAutos(store)
        return nil
    }

    /// A whole run taken back, its last change first; what he has changed since stays, and is named. A draft stays: it is his.
    func undoRun(_ store: NexusStore, _ r: Automations.Run) async -> String {
        busy = true
        defer { busy = false }
        var words = "Undone"
        do {
            let kept = try await Task.detached(priority: .userInitiated) { [folder = store.folder, by = Device.isPhone ? "iphone" : "ipad"] in
                var kept: [String] = []
                for change in r.standing {
                    let v = try SharedBackend.shared.call("duetUndo", [("id", .string(change)), ("by", .string(by))], folder: folder)
                    kept.append(contentsOf: (v["kept"]?.array ?? []).compactMap(\.string))
                }
                return kept
            }.value
            if !kept.isEmpty { words = "Undone. Kept what you changed since: \(kept.joined(separator: ", "))" }
        } catch {
            words = "Couldn't undo all of it: \(error)"
        }
        // some of it may have gone back even when a later one failed
        store.reload()
        store.didWrite()
        await load(store)
        return words
    }

    func undo(_ d: Did, store: NexusStore) async {
        busy = true
        defer { busy = false }
        var failed: String?
        do {
            _ = try await Task.detached(priority: .userInitiated) { [folder = store.folder, by = Device.isPhone ? "iphone" : "ipad", change = d.change] in
                try SharedBackend.shared.call("duetUndo", [("id", .string(change)), ("by", .string(by))], folder: folder)
            }.value
            store.reload()
            store.didWrite()
        } catch {
            failed = "Couldn't undo it: \(error)"
        }
        // (the row itself says Undone; only what went wrong needs words, and reading again would clear them)
        await load(store)
        if let failed { note = failed }
    }

    static func sweep(_ s: JSONValue?) -> Sweep? {
        guard let s, s.object != nil else { return nil }
        var list: [Need] = []
        for (i, n) in (s["needs"]?.array ?? []).enumerated() {
            list.append(Need(id: i, title: n["title"]?.string ?? "", why: n["why"]?.string ?? "", kind: n["kind"]?.string ?? "", link: n["link"]?.string ?? ""))
        }
        return Sweep(day: s["day"]?.string ?? "", slot: s["slot"]?.string ?? "", at: s["at"]?.number ?? 0, headline: s["headline"]?.string ?? "",
                     error: s["error"]?.string ?? "", needs: list, fyi: (s["fyi"]?.array ?? []).compactMap(\.string))
    }

    /// "2026-12-21" for a time in ms, on this device's clock
    static func dayOf(_ ms: Double) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date(timeIntervalSince1970: ms / 1000))
    }

    /// "7:31 AM" (the device's own clock style)
    static func hm(_ ms: Double) -> String {
        Date(timeIntervalSince1970: ms / 1000).formatted(date: .omitted, time: .shortened)
    }

    /// "9:00 PM" or "7:30 AM tomorrow" for a sweep time ("21:00")
    static func timeWords(_ t: String, tomorrow: Bool = false) -> String {
        var c = DateComponents()
        c.hour = Int(t.prefix(2)) ?? 0
        c.minute = Int(t.suffix(2)) ?? 0
        let d = Calendar.current.date(from: c) ?? Date()
        let w = d.formatted(date: .omitted, time: .shortened)
        return tomorrow ? w + " tomorrow" : w
    }

    /// the next brief, in words
    var nextBrief: String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: Date())
        let mins = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        guard let n = ClaudeJobs.nextBrief(times, minutes: mins) else { return "" }
        return Self.timeWords(n.time, tomorrow: n.tomorrow)
    }
}
