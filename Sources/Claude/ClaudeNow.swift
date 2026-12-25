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
    /// the user's own automations (automations/<id>.json, set up and run on the laptop or the G14; only read here)
    private(set) var autos: [ClaudeDay.Auto] = []

    /// today's brief's needs (an older brief counts none): the sidebar's number beside Claude, Home's card
    func needsToday(_ today: String) -> [Need] { sweep?.day == today ? sweep?.needs ?? [] : [] }
    func doneToday(_ today: String) -> Int { did.filter { $0.day == today && !$0.undone }.count }

    @ObservationIgnored private var loadedFor: Date?

    /// read once per folder load, however many places ask (the sidebar, Home, the place)
    func ensure(_ store: NexusStore) async {
        guard loadedFor != store.snapshot.loadedAt else { return }
        loadedFor = store.snapshot.loadedAt
        await load(store)
    }

    func load(_ store: NexusStore) async {
        guard store.snapshot.isDataFolder else { did = []; sweep = nil; autos = []; read = true; return }
        let folder = store.folder
        do {
            let both = try await Task.detached(priority: .userInitiated) {
                (try SharedBackend.shared.call("claudeDid", [("days", .number(3))], folder: folder),
                 try SharedBackend.shared.call("claudeSweep", [], folder: folder),
                 try? SharedBackend.shared.call("autoList", [], folder: folder))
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
            autos = ClaudeDay.autos(both.2)
            if let t = both.1["times"]?.array?.compactMap(\.string), !t.isEmpty { times = t }
            note = nil
        } catch {
            did = []
            note = "Couldn't read what Claude did: \(error)"
        }
        readJobs(folder)
        read = true
    }

    /// background.json, usage/bg-*.json and cloud-jobs.json, read as files (any built core)
    private func readJobs(_ folder: URL) {
        settings = ClaudeJobs.settings(try? FolderAccess.read(folder.appendingPathComponent(ClaudeJobs.file)))
        cloud = ClaudeJobs.cloud(try? FolderAccess.read(folder.appendingPathComponent(ClaudeJobs.cloudFile)))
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
        let url = store.folder.appendingPathComponent(ClaudeJobs.file)
        let text = ClaudeJobs.set(try? FolderAccess.read(url), mode: mode, cap: cap, g14First: g14First, job: job)
        do {
            try FolderAccess.write(url, text)
            store.didWrite(touched: [ClaudeJobs.file])
            readJobs(store.folder)
            return nil
        } catch {
            return "Couldn't save it: \(error)"
        }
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
