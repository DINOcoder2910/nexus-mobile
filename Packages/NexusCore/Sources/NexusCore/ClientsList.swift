import Foundation

/// The list at the left of Clients and what an app's page says, in the laptop's rules and words (nexus `desktop/src/clients`: List.tsx,
/// order.ts, Overview.tsx).
extension Client {
    /// More people than this, and the list shows who needs him and the latest few, with everyone a press away.
    public static let many = 6
    static let firstFew = 4

    private var here: [ClientPerson] { people.filter { !$0.off } }

    /// An app's one fact: how many people where there are many, else the newest version.
    public var fact: String {
        let n = here.count
        let newest = [newestMac, newestWindows].compactMap { $0?.version }.max { Clients.compareVersions($0, $1) < 0 }
        if let newest, n <= Self.many { return "version \(newest)" }
        return n == 0 ? "Nobody here yet" : n == 1 ? "1 person" : "\(n) people"
    }

    /// The people the list shows. `everyone`: he pressed Everyone; `picked`: whose page is open, who never goes from the list.
    /// `more`: how many Everyone says, nil where they all fit.
    public func listed(everyone: Bool, picked: String?) -> (people: [ClientPerson], more: Int?) {
        guard people.count > Self.many else { return (people, nil) }
        let order = inOrder
        if everyone { return (order, order.count) }
        let shown = order.enumerated().filter { i, p in p.needsHim || i < Self.firstFew || p.id == picked }.map(\.element)
        return (shown, order.count)
    }

    /// Requests that wait for him.
    public var waitingOn: Int { requests.ready + requests.stuck }

    /// Over all its computers: how fast it opens, its errors, when it was last open. Empty before one has reported.
    public func runs(now: Date, calendar: Calendar = .current) -> [ClientFact] {
        let all = here.flatMap(\.runs)
        guard !all.isEmpty else { return [] }
        var out: [ClientFact] = []
        let ms: [Int] = all.compactMap(\.startMs).filter { $0 > 0 }.sorted()
        if let low = ms.first, let high = ms.last {
            let (a, b) = (Self.seconds(low), Self.seconds(high))
            out.append(ClientFact(name: "Opens in", words: a == b ? "\(a) seconds" : "\(a) to \(b) seconds"))
        }
        let bad = all.filter { $0.errors > 0 }
        let n = bad.reduce(0) { $0 + $1.errors }
        let on: String = bad.count == 1 ? "one computer" : "\(bad.count) computers"
        out.append(ClientFact(name: "Errors", words: n == 0 ? "None" : all.count == 1 ? "\(n)" : "\(n), on \(on)"))
        if let seen = all.compactMap(\.seen).max() { out.append(ClientFact(name: "Last opened", words: Clients.seenWords(seen, now: now, calendar: calendar))) }
        return out
    }

    private static func seconds(_ ms: Int) -> String { String(format: "%.1f", Double(ms) / 1000) }

    /// Its last three versions, the newest first, each with how many computers have it.
    public var lastVersions: [ClientVersionSent] {
        var by: [String: [ClientUpdate]] = [:]
        for u in updates { by[u.version, default: []].append(u) }
        let order = by.keys.sorted { Clients.compareVersions($0, $1) > 0 }.prefix(3)
        return order.map { v in
            let lines = by[v] ?? []
            return ClientVersionSent(version: v, title: lines.first { !$0.title.isEmpty }?.title ?? "", at: lines.first?.date, words: have(lines))
        }
    }

    private func have(_ lines: [ClientUpdate]) -> String {
        let live = lines.filter { !$0.withdrawn && !$0.byHand }
        if live.isEmpty { return lines.contains(where: \.withdrawn) ? "not offered now" : "given as a file" }
        let on = here.flatMap(\.computers).filter { d in live.contains { $0.os == d.os } }
        let has = on.filter { d in live.contains { $0.os == d.os && Clients.compareVersions(d.version, $0.version) >= 0 } }.count
        if has == 0 { return "nobody has it yet" }
        if has < on.count { return "\(has) of \(on.count) computers have it" }
        return has == 1 ? "on the only computer" : has == 2 ? "on both computers" : "on all \(has) computers"
    }

    /// Someone's one fact at the end of their row: what went wrong, else the version they have.
    public func standing(of p: ClientPerson) -> ClientStanding {
        if p.off { return ClientStanding(words: "Switched off") }
        let failed = p.failedInstalls
        if failed > 0 { return ClientStanding(words: failed == 1 ? "one install failed" : "\(failed) installs failed", warn: true) }
        if p.computers.isEmpty {
            let coded = access.invites.contains { $0.person == p.id && $0.used.isEmpty }
            return ClientStanding(words: coded ? "Code not used yet" : "No computer yet")
        }
        if let old = p.computers.first(where: \.behind) { return ClientStanding(words: "has \(old.version), behind") }
        let newest = p.computers.map(\.version).max { Clients.compareVersions($0, $1) < 0 } ?? ""
        return ClientStanding(words: "has \(newest)")
    }
}

/// A name and what it says.
public struct ClientFact: Equatable, Sendable, Identifiable {
    public var id: String { name }
    public var name: String
    public var words: String
}

/// `warn`: a real problem, the only thing that is amber.
public struct ClientStanding: Equatable, Sendable {
    public var words: String
    public var warn = false
}

public struct ClientVersionSent: Equatable, Sendable, Identifiable {
    public var id: String { version }
    public var version: String
    public var title: String
    public var at: Date?
    public var words: String
}

/// How the app runs on one computer, from what it last said (`status.json`).
public struct ClientRun: Equatable, Sendable {
    public var os: ClientOS?
    public var seen: Date?
    public var startMs: Int?
    public var errors: Int
    /// the version it couldn't install, only while that is newer than the one there
    public var failed: String?
}

extension ClientPerson {
    /// Unread words or a draft wait for him.
    public var needsHim: Bool { !off && (unread > 0 || drafts > 0) }

    public var runs: [ClientRun] {
        computers.map { d in ClientRun(os: d.os, seen: d.seenDate, startMs: d.startMs, errors: d.errors ?? 0, failed: d.installFailed ? d.updateState?.version : nil) }
    }

    /// How many of their computers have an install that failed.
    public var failedInstalls: Int { off ? 0 : runs.filter { $0.failed != nil }.count }

    /// Under their name: "Mac and Windows, 4 min ago", or what they do where no computer has reported.
    public func on(now: Date, calendar: Calendar = .current) -> String {
        var systems: [String] = []
        for r in runs { if let w = r.os?.word, !systems.contains(w) { systems.append(w) } }
        let seen = runs.compactMap(\.seen).max().map { Clients.seenWords($0, now: now, calendar: calendar) }
        let first: String = systems.isEmpty ? role : systems.joined(separator: " and ")
        return [first, seen ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

extension ClientRequests {
    /// The five an app's page shows: the open ones, what waits for him first, then the newest.
    public var openFirst: [ClientRequest] {
        func waits(_ r: ClientRequest) -> Bool { r.state == .ready || r.state == .stuck }
        let open = all.filter { $0.state != .sent && $0.state != .closed }
        let order = open.sorted { a, b in
            if waits(a) != waits(b) { return waits(a) }
            return Clients.ms(a.at) > Clients.ms(b.at)
        }
        return Array(order.prefix(5))
    }
}

extension Clients {
    /// "just now", "5 min ago", then the time or the day.
    public static func seenWords(_ d: Date, now: Date, calendar: Calendar = .current) -> String {
        let mins = Int((now.timeIntervalSince(d) / 60).rounded())
        if mins < 3 { return "just now" }
        if mins < 60 { return "\(mins) min ago" }
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute, .weekday], from: d)
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: d), to: calendar.startOfDay(for: now)).day ?? 0
        if days <= 0 {
            let (h, m) = (c.hour ?? 0, c.minute ?? 0)
            let clock = "\(h % 12 == 0 ? 12 : h % 12)" + (m == 0 ? "" : String(format: ":%02d", m))
            return clock + (h < 12 ? "am" : "pm")
        }
        if days == 1 { return "yesterday" }
        if days < 7 { return ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"][((c.weekday ?? 1) - 1) % 7] }
        let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        let year: String = c.year == calendar.component(.year, from: now) ? "" : " \(c.year ?? 0)"
        return "\(c.day ?? 0) \(months[((c.month ?? 1) - 1) % 12])\(year)"
    }

    // MARK: its project

    /// Which project is a client's own (nexus dev/shared/client-project.json): the one under projects/ whose workstream.yaml says
    /// `client: <id>`, the first by id when several do, else the one named as the client is that says no client of its own.
    public static func project(of client: String, named name: String, in projects: [(id: String, name: String, folder: String, client: String?)]) -> String? {
        func plain(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        let here = projects.filter { $0.folder.hasPrefix("projects/") }
        if let says = here.filter({ $0.client == client }).map(\.id).min() { return says }
        return here.filter { $0.client == nil && plain($0.name) == plain(name) }.map(\.id).min()
    }

    /// The same from the folder, with the project's goal; `projects` are the snapshot's workstreams.
    public static func project(of client: Client, among projects: [Workstream], in data: URL) -> ClientProject? {
        var goals: [String: String] = [:]
        let read = projects.filter { $0.folder.hasPrefix("projects/") }.map { w -> (id: String, name: String, folder: String, client: String?) in
            let text = (try? String(contentsOf: data.appendingPathComponent(w.folder + "/workstream.yaml"), encoding: .utf8)) ?? ""
            goals[w.id] = Projects.standing(text).goal
            let says = (try? YamlValue.document(text))?["client"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines)
            return (id: w.id, name: w.name, folder: w.folder, client: says.flatMap { $0.isEmpty ? nil : $0 })
        }
        return project(of: client.id, named: client.name, in: read).map { ClientProject(id: $0, goal: goals[$0]) }
    }

    /// The next tasks of its project, the soonest first.
    public static func next(_ project: String, from open: [NexusTask], most: Int = 4) -> [NexusTask] {
        func when(_ t: NexusTask) -> String { [t.plannedDays.min(), t.due].compactMap { $0 }.min() ?? "9999" }
        return Array(open.filter { $0.shows(in: project) && !$0.isQuestion }.sorted { (when($0), $0.order) < (when($1), $1.order) }.prefix(most))
    }
}

public struct ClientProject: Equatable, Sendable {
    public var id: String
    public var goal: String?
}
