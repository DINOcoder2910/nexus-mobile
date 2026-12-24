import SwiftUI
import NexusCore

/// Your day on the iPad and iPhone (Dec 4 2026), drawn from the laptop's own backend through SharedBackend, so both apps show the
/// same thing (nexus `docs/decisions.md` 2026-11-30, "one feature, both apps"):
/// - the finals: each exam to come with its countdown and that subject's practice due (`finals`), and the exam dates set or
///   changed here (`exams`, `examSet`, `examClear`), the same starred, exam-tagged tasks the laptop's Exams panel writes;
/// - the morning plan the laptop or Claude Duet drafted (`morningGet`): untick rows, Keep, Not today, Undo (`morningKeep`, …);
/// - the evening shutdown from its time (`shutdown`): what got done, what is left (each to tomorrow, done or let go), tomorrow
///   at a glance and one line on the week. Closing it is this device's own, as the laptop keeps its own in its app folder;
/// - Needs you on Home: one row per place with something waiting, from the backend's `home` and `sidebar`, as the laptop's
///   `NeedsYou.tsx` makes them (its sign-in, background and sync rows are the laptop's own and stay there), and under them To
///   confirm (`radar`, `radarAdd`, `radarDismiss`, Undo by `duetUndo`): dated things from Schoology, Mail, WhatsApp and recordings.
/// Every call runs off the main thread.
@MainActor
@Observable
final class DayLibrary {
    static let shared = DayLibrary()

    private(set) var finals: [JSONValue] = []
    /// papers that are over and not yet told how they went (`finals`' asks)
    private(set) var asks: [JSONValue] = []
    /// the backend's clock ("HH:MM") when `finals` was read, for the paper day's countdown (nil from an older core)
    private(set) var now: String?
    private(set) var morning: JSONValue?
    private(set) var shutdown: JSONValue?
    private(set) var home: JSONValue?
    private(set) var side: JSONValue?
    /// the school day (backend schoolday.rs `schoolDay`): the lesson on now, the next and the one just ended; and tomorrow's
    /// lessons with what is due by each, for the shutdown (ClassCard.swift)
    private(set) var school: JSONValue?
    private(set) var schoolTomorrow: JSONValue?
    /// To confirm (backend radar.rs `radar`): the dated things from Schoology, Mail, followed WhatsApp chats and recordings that
    /// aren't tasks yet, soonest first (empty from an older core, which has no `radar`)
    private(set) var radar: [JSONValue] = []
    /// the backend's today when `radar` was read, for its "Tomorrow" and "Thu"
    private(set) var radarToday: String?
    /// the last Add on To confirm, while its Undo is offered
    private(set) var radarAdded: RadarAdded?
    /// what went wrong with an Add, a Not now or an Undo on To confirm
    var radarProblem: String?
    private(set) var loaded = false

    /// An Add on To confirm: the task's title and Claude Duet's changes that Undo takes back (`duetUndo`, as Settings' list does).
    struct RadarAdded: Equatable {
        let stamp: UUID
        let title: String
        let changes: [String]
    }
    var problem: String?

    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private weak var store: NexusStore?
    @ObservationIgnored private var loading = false
    @ObservationIgnored private var again = false
    @ObservationIgnored private var soon: DispatchWorkItem?

    init() {
        let nc = NotificationCenter.default
        for name in [NexusStore.wrote, NexusStore.readAgain] {
            observers.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] n in
                let touched = n.userInfo?["touched"] as? [String]
                MainActor.assumeIsolated {
                    SharedBackend.shared.changed(touched)
                    self?.later()
                }
            })
        }
        observers.append(nc.addObserver(forName: NexusStore.folderChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                SharedBackend.shared.close()
                self?.later()
            }
        })
    }

    private func later() {
        soon?.cancel()
        let w = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                guard let self, let store = self.store else { return }
                await self.load(store)
            }
        }
        soon = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: w)
    }

    /// Reads the day's parts again (off the main thread).
    func load(_ store: NexusStore) async {
        self.store = store
        guard store.snapshot.isDataFolder else { return }
        if loading { again = true; return }
        loading = true
        defer { loading = false }
        repeat {
            again = false
            let folder = store.folder
            let tomorrow = Days.add(store.today, 1)
            let got: [String: JSONValue] = await Task.detached(priority: .userInitiated) {
                var out: [String: JSONValue] = [:]
                for cmd in ["finals", "morningGet", "shutdown", "home", "sidebar", "schoolDay", "radar"] {
                    if let v = try? SharedBackend.shared.call(cmd, folder: folder) { out[cmd] = v }
                }
                if let v = try? SharedBackend.shared.call("schoolDay", [("day", .string(tomorrow))], folder: folder) { out["schoolTomorrow"] = v }
                return out
            }.value
            finals = got["finals"]?["rows"]?.array ?? []
            asks = got["finals"]?["asks"]?.array ?? []
            now = got["finals"]?["now"]?.string
            morning = got["morningGet"]
            shutdown = got["shutdown"]
            home = got["home"]
            side = got["sidebar"]
            school = got["schoolDay"]
            schoolTomorrow = got["schoolTomorrow"]
            radar = got["radar"]?["items"]?.array ?? []
            radarToday = got["radar"]?["today"]?.string
            // radar.rs links a row that clearly is a task he has as it reads, and says so once: when this read did it, Home's
            // RadarCard says it, or the link is never said (train 16: this read beat the card's own after the seed)
            if let r = got["radar"] {
                let l = RadarModel.parseLinked(r)
                if !l.isEmpty { RadarModel.shared.linked += l }
            }
            loaded = true
        } while again
        draftIfDue(store)
    }

    // MARK: drafting the morning plan here

    /// Claude is drafting today's morning plan on this iPad or iPhone (one at a time, whichever screen asked first)
    private(set) var drafting = false
    /// why Draft again couldn't draft, under the card
    var draftProblem: String?
    private static let triedKey = "nexus-morning-tried"

    /// The morning's own draft, as the laptop's (nexus desktop/src/claude/MorningPlan.tsx): once a day, on the first look at Today
    /// or Home while nothing is drafted yet. Not when the laptop or Claude Duet drafted it already, it is off (the laptop's Settings ›
    /// Claude, `claudeMorning`), Claude isn't set up here (API with no key), there is nothing to plan, or in the UI check.
    func draftIfDue(_ store: NexusStore) {
        guard loaded, !drafting, let m = morning, m["off"]?.bool != true, m["draft"]?["day"]?.string == nil else { return }
        let today = m["today"]?.string ?? store.today
        if UserDefaults.standard.string(forKey: Self.triedKey) == today { return }
        if ProcessInfo.processInfo.arguments.contains(where: { $0.hasPrefix("-Nexus") }) { return }
        let account = ClaudeAccount.shared
        if account.mode == .api, !account.hasKey { return }
        let tasks = side?["counts"]?["tasks"]?.number ?? 1
        let planned = side?["counts"]?["today"]?.number ?? 0
        if tasks + planned <= 0 { return }
        Task { await draftMorning(store, again: false) }
    }

    /// Claude drafts today's plan (the backend's `claudePlanDay` with the exams and the asks waiting from Mail and WhatsApp, as on
    /// the laptop), and it is saved as the day's draft (`morningSet`, by "claude") for Keep on any device. Draft again (`again`) says
    /// why when it can't; the morning's own draft fails quietly (Plan with Claude is still there).
    func draftMorning(_ store: NexusStore, again: Bool) async {
        if drafting { return }
        drafting = true
        draftProblem = nil
        defer { drafting = false }
        BackendClaude.install()
        let folder = store.folder
        let today = morning?["today"]?.string ?? store.today
        let v: JSONValue
        do {
            v = try await Self.job("claudePlanDay", [("morning", .bool(true))], folder: folder)
        } catch {
            UserDefaults.standard.set(today, forKey: Self.triedKey)
            if again { draftProblem = "Claude couldn't draft the plan: \(error.localizedDescription)" }
            return
        }
        UserDefaults.standard.set(today, forKey: Self.triedKey)
        let place = v["place"]?.array ?? []
        let asks = v["asks"]?.array ?? []
        if place.isEmpty && asks.isEmpty {
            if again { draftProblem = "Claude found nothing to plan: no free time, or nothing left." }
            return
        }
        var placed: [JSONValue] = []
        for p in place {
            placed.append(.object([("id", p["id"] ?? .null), ("time", p["time"] ?? .null)]))
        }
        var asked: [JSONValue] = []
        for a in asks {
            asked.append(.object([("kind", a["kind"] ?? .null), ("key", a["key"] ?? .null), ("id", a["id"] ?? .null), ("time", a["time"] ?? .null)]))
        }
        let say = v["say"]?.string ?? ""
        let r = await write("morningSet", [("by", .string("claude")), ("say", .string(say)), ("place", .array(placed)), ("asks", .array(asked))], store: store)
        if r == nil, again { draftProblem = problem }
    }

    /// A backend job (Claude) started and asked after every second until it is done; its error is thrown.
    private static func job(_ cmd: String, _ args: [(String, JSONValue)], folder: URL) async throws -> JSONValue {
        let started = try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call(cmd, args, folder: folder) }.value
        guard let id = started["job"] else { return started }
        while true {
            try await Task.sleep(for: .seconds(1))
            let v = try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("claudeJob", [("job", id)], folder: folder) }.value
            if v["done"]?.bool == true { return v["value"] ?? .null }
        }
    }

    /// One command that writes (the morning plan's Keep, an exam date): the folder is read again after it, and sync told.
    @discardableResult
    func write(_ cmd: String, _ args: [(String, JSONValue)] = [], store: NexusStore) async -> JSONValue? {
        let folder = store.folder
        do {
            let v = try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call(cmd, args, folder: folder) }.value
            problem = nil
            store.reload()
            store.didWrite()
            await load(store)
            return v
        } catch {
            problem = "\(error)"
            return nil
        }
    }

    /// To confirm's Add (`radarAdd`: the task on its day, with its chip back to where it came from) or Not now (`radarDismiss`);
    /// both settle the same thing from the other places too. After an Add its Undo is offered for a while.
    func confirm(_ id: String, title: String, add: Bool, store: NexusStore) async {
        guard !id.isEmpty else { return }
        let folder = store.folder
        let cmd: String = add ? "radarAdd" : "radarDismiss"
        do {
            let v = try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call(cmd, [("id", .string(id))], folder: folder) }.value
            radarProblem = nil
            if add {
                var ids: [String] = []
                for c in v["changes"]?.array ?? [] { if let s = c["change"]?.string { ids.append(s) } }
                let stamp = UUID()
                radarAdded = RadarAdded(stamp: stamp, title: title, changes: ids)
                // 15 s for him; 45 under the UI tests, where a slow simulator spends ~4 s on each check before Undo is pressed
                let keep: Double = ProcessInfo.processInfo.arguments.contains(where: { $0.hasPrefix("-NexusTest") }) ? 45 : 15
                Task {
                    try? await Task.sleep(for: .seconds(keep))
                    if self.radarAdded?.stamp == stamp { self.radarAdded = nil }
                }
            }
            store.reload()
            store.didWrite()
        } catch {
            radarProblem = "\(error)"
        }
        await load(store)
    }

    /// Undo of the last Add on To confirm: Claude Duet's changes taken back, so the task goes and its row comes back.
    func undoConfirm(store: NexusStore) async {
        guard let a = radarAdded else { return }
        radarAdded = nil
        let folder = store.folder
        let by: String = Device.isPhone ? "iphone" : "ipad"
        let changes: [String] = a.changes
        do {
            try await Task.detached(priority: .userInitiated) { () throws -> Void in
                for c in changes { _ = try SharedBackend.shared.call("duetUndo", [("id", .string(c)), ("by", .string(by))], folder: folder) }
            }.value
            radarProblem = nil
            store.reload()
            store.didWrite()
        } catch {
            radarProblem = "\(error)"
        }
        await load(store)
    }

    /// The school day again, alone (the class card asks each minute: Next class turns into In class now by itself).
    func refreshSchool(_ store: NexusStore) async {
        guard store.snapshot.isDataFolder else { return }
        let folder = store.folder
        let got = try? await Task.detached(priority: .utility, operation: { try SharedBackend.shared.call("schoolDay", folder: folder) }).value
        if let got { school = got }
    }

    /// A read that isn't kept here (the Exams sheet's subjects).
    func read(_ cmd: String, store: NexusStore) async -> JSONValue? {
        let folder = store.folder
        return try? await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call(cmd, folder: folder) }.value
    }

    // MARK: the shutdown, closed on this device

    static let closedKey = "nexus.shutdown.closed"

    var closedToday: Bool {
        guard let today = shutdown?["today"]?.string else { return false }
        return UserDefaults.standard.string(forKey: Self.closedKey) == today
    }

    func closeDay(_ store: NexusStore, undo: Bool = false) {
        if undo { UserDefaults.standard.removeObject(forKey: Self.closedKey) } else {
            UserDefaults.standard.set(shutdown?["today"]?.string ?? store.today, forKey: Self.closedKey)
        }
        // the backend's own record (its app folder; none on the iPad, so this changes nothing there) and a fresh look
        Task { await write("shutdownClose", undo ? [("undo", .bool(true))] : [], store: store) }
    }

    /// The strip shows from the shutdown's time until the day is closed.
    var shutdownDue: Bool { shutdown?["evening"]?.bool == true && !closedToday }
}

extension JSONValue {
    var int: Int? { number.map { Int($0) } }
    /// the string, or "" (kept simple for the type checker: long `+` chains of `?? ""` time it out on the Mac)
    var str: String { string ?? "" }
}

/// `prefix + v` when there is a v, else "".
func pre(_ prefix: String, _ v: String?) -> String {
    guard let v else { return "" }
    return prefix + v
}

/// an exam's room as said: "207" is "room 207", "Hall B" stays (a school invite gives the bare number)
func roomWords(_ room: String?) -> String? {
    guard let room, !room.isEmpty else { return nil }
    let digits: Bool = room.allSatisfy { $0.isNumber }
    return digits ? "room \(room)" : room
}

// MARK: words

enum DayWords {
    static func inDays(_ n: Int) -> String { n < 0 ? "\(-n)d ago" : n == 0 ? "Today" : n == 1 ? "Tomorrow" : "in \(n) days" }

    static func plural(_ n: Int, _ one: String, _ many: String? = nil) -> String {
        let word: String = n == 1 ? one : (many ?? "\(one)s")
        return "\(n) \(word)"
    }

    /// "Mon 7 Dec"
    static func day(_ iso: String) -> String {
        guard let d = Days.date(iso) else { return iso }
        let f = DateFormatter()
        f.dateFormat = "EEE d MMM"
        return f.string(from: d)
    }

    static func names(_ xs: [String], max: Int = 2) -> String {
        var seen: [String] = []
        for x in xs where !x.isEmpty && !seen.contains(x) { seen.append(x) }
        let shown = seen.prefix(max).joined(separator: ", ")
        return seen.count > max ? "\(shown) and \(seen.count - max) more" : shown
    }

    static func clip(_ t: String) -> String {
        let s = t.components(separatedBy: " — ").first ?? t
        return s.count > 40 ? String(s.prefix(39)) + "…" : s
    }
}

// MARK: the finals

/// The exams to come, soonest first: the countdown, the day and time, and that subject's practice due now. Tap one for its
/// subject; Exam dates sets them.
struct FinalsStrip: View {
    @Environment(NexusStore.self) private var store
    var go: (Screen) -> Void = { _ in }
    @State private var editing = false
    /// "How did it go?": the line typed and the topics tapped, per exam id, until Well, Okay or Badly saves them
    @State private var notes: [String: String] = [:]
    @State private var hard: [String: [String]] = [:]
    /// Plan revision's revision days just added, per exam id, for its Undo (examsUnplan)
    @State private var added: [String: [String]] = [:]

    var body: some View {
        let rows = DayLibrary.shared.finals
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                SectionHead(title: "Finals", note: rows.isEmpty ? "no exam dates yet" : "\(DayWords.plural(rows.count, "exam")) to come")
                Spacer()
                Button(rows.isEmpty ? "Add exam dates" : "Exam dates") { editing = true }
                    .font(.nx(.subheadline, .semibold))
                    .accessibilityIdentifier("finals-dates")
            }
            ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                if r["days"]?.int == 0 { PaperDayCard(r: r, now: DayLibrary.shared.now) }
            }
            ForEach(Array(DayLibrary.shared.asks.enumerated()), id: \.offset) { _, a in ask(a) }
            if !rows.isEmpty {
                if rows.count == 1, let only = rows.first {
                    // one exam has the width: a small card left the rest of the line empty
                    card(only, width: nil)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 12) {
                            ForEach(Array(rows.enumerated()), id: \.offset) { _, r in card(r, width: 212) }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("finals")
        .sheet(isPresented: $editing) { ExamsSheet() }
    }

    /// A paper that is over: how did it go? Well, okay or badly ticks it (`examSat`), and its subject stops pushing that paper.
    private func ask(_ a: JSONValue) -> some View {
        let id = a["id"]?.string ?? ""
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "checkmark.seal").foregroundStyle(store.color(workstream: a["ws"]?["id"]?.string))
                VStack(alignment: .leading, spacing: 1) {
                    Text("How did \(a["ws"]?["name"]?.str ?? "") \(a["paper"]?.string ?? "the paper") go?").font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink)
                    Text(DayWords.day(a["date"]?.string ?? "")).font(.nx(.caption)).foregroundStyle(.secondary)
                }
                Spacer()
            }
            // a line on it and the topics that felt hard (optional), saved with how it went into the subject's Finals notes
            TextField("One line on it, if you like", text: Binding(get: { notes[id] ?? "" }, set: { notes[id] = $0 }))
                .textFieldStyle(.kit).font(.nx(.subheadline))
                .padding(.leading, 26)
                .accessibilityIdentifier("exam-note")
            let units: [String] = (a["units"]?.array ?? []).compactMap { $0.string }
            if !units.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        Text("Felt hard").font(.nx(.caption)).foregroundStyle(.secondary)
                        ForEach(units, id: \.self) { u in hardChip(id, u) }
                    }
                }
                .padding(.leading, 26)
            }
            HStack(spacing: 8) {
                ForEach(["well", "okay", "badly"], id: \.self) { f in
                    Button(f.capitalized) { Task { await sat(id, f) } }
                        .softButton().font(.nx(.subheadline))
                        .accessibilityIdentifier("exam-felt-\(f)")
                }
            }
            .padding(.leading, 26)
        }
        .padding(12)
        .background(Kit.rests, in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("finals-ask")
    }

    private func hardChip(_ id: String, _ u: String) -> some View {
        let on: Bool = (hard[id] ?? []).contains(u)
        return Button {
            var list: [String] = hard[id] ?? []
            if on { list.removeAll { $0 == u } } else { list.append(u) }
            hard[id] = list
        } label: {
            Text(u).font(.nx(.caption)).padding(.horizontal, 8).padding(.vertical, 4)
                .background(on ? Theme.accent.opacity(0.22) : Kit.hover, in: Capsule())
                .foregroundStyle(Kit.ink)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("exam-hard-chip")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// saves how it went with the line and hard topics; the backend keeps them in the subject's Finals notes.md and reshapes
    /// the next paper's revision onto the days left (an older core takes only how it went)
    private func sat(_ id: String, _ felt: String) async {
        let line: String = (notes[id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let topics: [JSONValue] = (hard[id] ?? []).map { .string($0) }
        _ = await DayLibrary.shared.write("examSat", [("id", .string(id)), ("felt", .string(felt)), ("note", .string(line)), ("hard", .array(topics))], store: store)
        notes[id] = nil
        hard[id] = nil
    }

    /// An exam to come: how far off it is, what and when, that subject's practice due, and Plan revision. `width` nil fills the line.
    private func card(_ r: JSONValue, width: CGFloat?) -> some View {
        let n = r["days"]?.int ?? 0
        let wsId = r["ws"]?["id"]?.string
        let examId = r["id"]?.string ?? ""
        let practice = (r["practice"]?.array ?? []).map { p in "\(p["count"]?.int ?? 0) \(p["label"]?.string ?? "")" }
        let tone: Color = n <= 2 ? Theme.late : n <= 7 ? Theme.soon : Theme.accent
        let color = store.color(workstream: wsId)
        let figure = VStack(alignment: .leading, spacing: 0) {
            Text(n == 0 ? "Today" : "\(n)").font(.nx(size: width == nil ? 40 : 32, .bold, display: true, relativeTo: .title)).foregroundStyle(tone)
            if n > 0 { Text(n == 1 ? "day" : "days").font(.nx(.caption, .semibold)).foregroundStyle(tone) }
        }
        let facts = VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                SubjectDot(color: color)
                Text("\(r["ws"]?["name"]?.str ?? "") · \(r["paper"]?.str ?? "")")
                    .font(.nx(width == nil ? .headline : .subheadline, .semibold)).foregroundStyle(Kit.ink).lineLimit(2).multilineTextAlignment(.leading)
            }
            Text("\(DayWords.day(r["date"]?.str ?? ""))\(pre(" at ", r["time"]?.string))\(pre(" · ", roomWords(r["room"]?.string)))")
                .font(.nx(.footnote)).foregroundStyle(Kit.muted)
            if !practice.isEmpty {
                Text("Due now: " + practice.joined(separator: ", ")).font(.nx(.footnote)).foregroundStyle(color).lineLimit(2).multilineTextAlignment(.leading)
            }
        }
        return VStack(alignment: .leading, spacing: 12) {
            Button { if let wsId { go(.subject(wsId)) } } label: {
                Group {
                    if width == nil {
                        HStack(alignment: .center, spacing: 18) { figure; facts; Spacer(minLength: 0) }
                    } else {
                        VStack(alignment: .leading, spacing: 8) { figure; facts }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("finals-exam")
            InviteWaitLine(exam: examId, compact: true)
            if width != nil { Spacer(minLength: 0) }
            revision(r, examId)
        }
        .padding(16)
        .frame(width: width, alignment: .leading)
        .frame(maxWidth: width == nil ? .infinity : nil, maxHeight: width == nil ? nil : .infinity, alignment: .topLeading)
        .kitSurface(Kit.rests, radius: 16)
    }

    /// Plan revision (the laptop's FinalCard): one revision block a day on the free days before it, with Undo
    private func revision(_ r: JSONValue, _ examId: String) -> some View {
        let planned = r["planned"]?.int ?? 0
        return HStack(spacing: 10) {
            Button { Task { await planRevision(examId, name: r["ws"]?["name"]?.str ?? "") } } label: {
                Label("Plan revision", systemImage: "calendar.badge.plus").labelStyle(.titleAndIcon)
            }
            .buttonStyle(KitButtonStyle(kind: .tone, small: true))
            .disabled((r["free"]?.int ?? 0) == 0 || !store.snapshot.isDataFolder)
            .accessibilityIdentifier("final-plan")
            if let ids = added[examId] {
                Button("Undo") { Task { await unplan(examId, ids) } }
                    .font(.nx(.footnote, .semibold)).buttonStyle(.borderless).accessibilityIdentifier("final-unplan")
            } else if planned > 0 {
                Text("\(planned) day\(planned == 1 ? "" : "s") planned").font(.nx(.caption)).foregroundStyle(Kit.muted)
                    .accessibilityIdentifier("final-planned")
            }
        }
    }

    private func planRevision(_ id: String, name: String) async {
        do {
            let folder = store.folder
            let p = try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("examsPlan", [("id", .string(id))], folder: folder) }.value
            let ids = (p["added"]?.array ?? []).compactMap(\.string)
            store.didWrite(listChanged: true)
            store.reload()
            await DayLibrary.shared.load(store)
            if ids.isEmpty { store.toast = .init(message: "No free day left before it"); return }
            added[id] = ids
            store.toast = .init(message: "Planned \(ids.count) revision day\(ids.count == 1 ? "" : "s") for \(name)")
        } catch {
            store.toast = .init(message: "Could not plan it: \((error as? SharedBackend.Failure)?.description ?? error.localizedDescription)")
        }
    }

    private func unplan(_ id: String, _ ids: [String]) async {
        do {
            try SharedBackend.shared.call("examsUnplan", [("ids", .array(ids.map { .string($0) }))], folder: store.folder)
            added[id] = nil
            store.didWrite(listChanged: true)
            store.reload()
            await DayLibrary.shared.load(store)
            store.toast = .init(message: "Took the revision days away")
        } catch {
            store.toast = .init(message: "Could not undo it: \((error as? SharedBackend.Failure)?.description ?? error.localizedDescription)")
        }
    }
}

/// On a paper's day, at the top of the finals: the paper, its room, a countdown, a quiet leave by and what to bring (the
/// laptop's PaperDay card, from the same `finals` row: room, leaveBy, bringBy). The countdown counts from the backend's clock
/// when it gives one, else the iPad's, every 30 seconds.
struct PaperDayCard: View {
    @Environment(NexusStore.self) private var store
    let r: JSONValue
    let now: String?
    @State private var shown = Date()

    var body: some View {
        let wsId = r["ws"]?["id"]?.string
        let time = r["time"]?.string
        TimelineView(.periodic(from: .now, by: 30)) { tl in
            let left: Int? = Self.minutesLeft(time: time, now: now, since: shown, at: tl.date)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Circle().fill(store.color(workstream: wsId)).frame(width: 8, height: 8)
                    Text("Paper day").font(.nx(.footnote, .semibold)).foregroundStyle(store.color(workstream: wsId))
                    if let room = r["room"]?.string, !room.isEmpty {
                        // a real place opens in Google Maps (PlaceLink); a school room stays words
                        if let url = PlaceLink.url(room) {
                            Link(destination: url) { Text("· \(room)").underline() }
                                .font(.nx(.caption, .semibold)).foregroundStyle(store.color(workstream: wsId))
                                .accessibilityIdentifier("paper-day-room")
                        } else {
                            Text("· \(room)").font(.nx(.caption, .semibold)).foregroundStyle(store.color(workstream: wsId))
                                .accessibilityIdentifier("paper-day-room")
                        }
                    }
                }
                HStack(alignment: .firstTextBaseline) {
                    Text("\(r["ws"]?["name"]?.str ?? "") \(r["paper"]?.str ?? "") today\(pre(" at ", time))")
                        .font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink)
                    Spacer()
                    if let left {
                        Text(left > 0 ? "in \(Self.words(left))" : "under way")
                            .font(.nx(.title3, .bold)).foregroundStyle(store.color(workstream: wsId))
                            .accessibilityIdentifier("paper-day-count")
                    }
                }
                if let leave = r["leaveBy"]?.string, let left, left > 0 {
                    Text("Leave by \(leave)\(r["leave"]?.string == nil ? ", 45 minutes before" : "").")
                        .font(.nx(.subheadline)).foregroundStyle(.secondary)
                        .accessibilityIdentifier("paper-day-leave")
                }
                if let bring = r["bringBy"]?.string {
                    Text("Bring: \(bring)").font(.nx(.subheadline)).foregroundStyle(Kit.ink)
                        .accessibilityIdentifier("paper-day-bring")
                }
                InviteWaitLine(exam: r["id"]?.string)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(store.color(workstream: wsId).opacity(0.10), in: RoundedRectangle(cornerRadius: 14))
        .overlay(alignment: .leading) { RoundedRectangle(cornerRadius: 2).fill(store.color(workstream: wsId)).frame(width: 3).padding(.vertical, 12) }
        .contentShape(Rectangle())
        // tapped: the exam's task, its room at the top (Dec 11 2026)
        .onTapGesture { if let id = r["id"]?.string, let t = store.task(id) { store.open(t) } }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("paper-day")
        .onChange(of: now) { shown = Date() }
    }

    static func minutes(_ hm: String?) -> Int? {
        guard let hm else { return nil }
        let parts: [Substring] = hm.split(separator: ":")
        guard parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]) else { return nil }
        return h * 60 + m
    }

    /// minutes until the paper starts: its time less the clock (the backend's, counted on since it was read, or the iPad's)
    static func minutesLeft(time: String?, now: String?, since: Date, at: Date) -> Int? {
        guard let start = minutes(time) else { return nil }
        let clock: Int
        if let base = minutes(now) {
            let gone: Int = Int(at.timeIntervalSince(since) / 60)
            clock = base + gone
        } else {
            let c: DateComponents = Calendar.current.dateComponents([.hour, .minute], from: at)
            clock = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        }
        return start - clock
    }

    /// "1 h 15 min", "5 min"
    static func words(_ m: Int) -> String {
        let h: Int = m / 60
        let r: Int = m % 60
        if h == 0 { return "\(r) min" }
        return r == 0 ? "\(h) h" : "\(h) h \(r) min"
    }
}

/// Exam dates: each class subject with its next exam; set its day, start time and paper, or take it away. The same exam task the
/// laptop's Exams panel writes (a starred task tagged exam in the subject's own tasks file).
struct ExamsSheet: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var subjects: [JSONValue] = []
    @State private var open: String?
    @State private var date = Date()
    @State private var timed = true
    @State private var time = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: Date()) ?? Date()
    @State private var paper = "Paper 1"

    var body: some View {
        NavigationStack {
            List {
                if let p = DayLibrary.shared.problem { Text(p).foregroundStyle(Theme.late).font(.nx(.footnote)) }
                Section {
                    ForEach(Array(subjects.enumerated()), id: \.offset) { _, s in row(s) }
                } footer: {
                    Text("An exam is a starred task on its day, so it also counts down in Key dates and sits on that day's Today.")
                }
            }
            .navigationTitle("Exam dates")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .task { await reload() }
        }
    }

    private func reload() async {
        subjects = await DayLibrary.shared.read("exams", store: store)?["subjects"]?.array ?? []
    }

    @ViewBuilder
    private func row(_ s: JSONValue) -> some View {
        let id = s["id"]?.string ?? ""
        let exam = s["exam"]
        let has = exam?["date"]?.string != nil
        VStack(alignment: .leading, spacing: 8) {
            Button {
                let opening = open != id
                if opening { start(exam) }
                withAnimation { open = opening ? id : nil }
            } label: {
                HStack {
                    Circle().fill(store.color(workstream: id)).frame(width: 9, height: 9)
                    Text(s["name"]?.string ?? id).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink)
                    Spacer()
                    if has, let e = exam {
                        Text("\(e["paper"]?.str ?? "") · \(DayWords.day(e["date"]?.str ?? ""))\(pre(" ", e["time"]?.string))")
                            .font(.nx(.subheadline)).foregroundStyle(.secondary)
                        Text(DayWords.inDays(e["days"]?.int ?? 0)).font(.nx(.caption, .semibold)).foregroundStyle(Theme.accent)
                    } else {
                        Text("No exam").font(.nx(.subheadline)).foregroundStyle(.tertiary)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("exam-subject-\(id)")
            ForEach(Array((s["sat"]?.array ?? []).enumerated()), id: \.offset) { _, p in sat(p) }
            if open == id {
                TextField("Paper", text: $paper).textFieldStyle(.kit)
                DatePicker("Day", selection: $date, displayedComponents: .date)
                Toggle("Start time", isOn: $timed)
                if timed { DatePicker("Starts", selection: $time, displayedComponents: .hourAndMinute) }
                HStack {
                    Button("Save") { Task { await save(id, exam) } }.mainButton().accessibilityIdentifier("exam-save")
                    if has, let eid = exam?["id"]?.string {
                        Button("Remove", role: .destructive) { Task { await remove(eid) } }.softButton()
                    }
                }
            }
        }
        .padding(.vertical, 2)
    }

    /// A paper sat: when, how it went, and its score once known (`examScore`).
    private func sat(_ p: JSONValue) -> some View {
        let felt = p["felt"]?.string
        let score = p["score"]?.string ?? p["score"]?.number.map { String(Int($0)) } ?? ""
        return HStack(spacing: 8) {
            Text("\(p["paper"]?.str ?? "") · \(DayWords.day(p["date"]?.str ?? ""))\(pre(", went ", felt))")
                .font(.nx(.subheadline)).foregroundStyle(.secondary)
            Spacer()
            ScoreField(value: score) { v in
                Task { await DayLibrary.shared.write("examScore", [("id", .string(p["id"]?.string ?? "")), ("score", .string(v))], store: store) }
            }
        }
        .padding(.leading, 17)
    }

    private func start(_ exam: JSONValue?) {
        paper = exam?["paper"]?.string ?? "Paper 1"
        date = exam?["date"]?.string.flatMap { Days.date($0) } ?? Calendar.current.date(byAdding: .day, value: 7, to: Date()) ?? Date()
        if let t = exam?["time"]?.string {
            let parts = t.split(separator: ":").compactMap { Int($0) }
            timed = true
            if parts.count == 2 { time = Calendar.current.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: Date()) ?? time }
        } else { timed = exam == nil || exam?["date"]?.string == nil }
    }

    private static func iso(_ d: Date) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: d)
    }

    private static func hm(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        return String(format: "%02d:%02d", c.hour ?? 9, c.minute ?? 0)
    }

    private func save(_ subject: String, _ exam: JSONValue?) async {
        var args: [(String, JSONValue)] = [("subject", .string(subject)), ("date", .string(Self.iso(date))), ("paper", .string(paper.isEmpty ? "Paper 1" : paper))]
        if timed { args.append(("time", .string(Self.hm(time)))) }
        if let eid = exam?["id"]?.string, exam?["date"]?.string != nil { args.append(("id", .string(eid))) }
        if await DayLibrary.shared.write("examSet", args, store: store) != nil {
            open = nil
            await reload()
        }
    }

    private func remove(_ id: String) async {
        if await DayLibrary.shared.write("examClear", [("id", .string(id))], store: store) != nil {
            open = nil
            await reload()
        }
    }
}

/// A paper's score, saved when typed in (as "78/110" or "6").
private struct ScoreField: View {
    let value: String
    let save: (String) -> Void
    @State private var text = ""

    var body: some View {
        TextField("Score", text: $text)
            .textFieldStyle(.kit)
            .frame(width: 90)
            .multilineTextAlignment(.trailing)
            .onAppear { text = value }
            .onSubmit { if text != value { save(text) } }
    }
}

// MARK: the morning plan

/// Today's morning plan, as the laptop or Claude Duet drafted it: each row to keep or untick, then Keep (the times go on), Not
/// today, or Undo after keeping. Nothing shows when there is no draft, or it was skipped.
struct MorningPlanCard: View {
    @Environment(NexusStore.self) private var store
    @State private var off: Set<String> = []
    @State private var busy = false
    @State private var said: String?

    var body: some View {
        let lib = DayLibrary.shared
        if let d = lib.morning?["draft"], d["day"]?.string != nil, lib.morning?["off"]?.bool != true {
            let state = d["state"]?.string ?? "draft"
            if state == "draft" { draft(d) } else if state == "kept" { kept(d) }
        } else if lib.drafting {
            drafting
        }
    }

    /// While Claude drafts the morning's plan here and there is none yet.
    private var drafting: some View {
        HStack(spacing: 10) {
            ProgressView()
            Text("Claude is drafting your morning plan…").font(.nx(.subheadline)).foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(Kit.accentWash, in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("morning-drafting")
    }

    private func toKeep(_ offered: Int) -> some View {
        Text("\(DayWords.plural(offered - off.count, "thing")) to keep").font(.nx(.caption)).foregroundStyle(.secondary).lineLimit(1)
    }

    private func draft(_ d: JSONValue) -> some View {
        let place = d["place"]?.array ?? []
        let asks = d["asks"]?.array ?? []
        let by = d["by"]?.string == "duet" ? "Claude Duet" : "Claude"
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Label("Morning plan", systemImage: "sun.horizon").font(.nx(.headline)).foregroundStyle(Kit.ink)
                Text("by \(by)\(pre(" at ", d["at"]?.string))").font(.nx(.subheadline)).foregroundStyle(.secondary)
                Spacer()
            }
            if let say = d["say"]?.string, !say.isEmpty { Text(say).font(.nx(.subheadline)).foregroundStyle(.secondary) }
            VStack(spacing: 0) {
                ForEach(Array(place.enumerated()), id: \.offset) { _, p in
                    row(key: p["id"]?.string ?? "", time: p["time"]?.string, title: p["title"]?.string ?? "",
                        sub: p["from"]?.string.map { "from " + DayWords.day($0) })
                }
                ForEach(Array(asks.enumerated()), id: \.offset) { _, q in
                    row(key: "ask:\(q["kind"]?.string ?? ""):\(q["key"]?.string ?? ""):\(q["id"]?.string ?? "")", time: q["time"]?.string,
                        title: q["title"]?.string ?? "", sub: "new task, asked in \(q["label"]?.string ?? "a chat")")
                }
            }
            if let said { Text(said).font(.nx(.footnote)).foregroundStyle(Theme.late) }
            if let p = DayLibrary.shared.draftProblem { Text(p).font(.nx(.footnote)).foregroundStyle(Theme.late) }
            let redrafting = DayLibrary.shared.drafting
            HStack(spacing: 10) {
                Button { keep() } label: { Text(busy ? "Keeping…" : "Keep").frame(minWidth: 70) }
                    .mainButton().disabled(busy || redrafting || store.snapshot.readOnlyReason != nil)
                    .accessibilityIdentifier("morning-keep")
                Button { again() } label: { Text(redrafting ? "Drafting…" : "Draft again").lineLimit(1).fixedSize() }
                    .softButton().disabled(busy || redrafting || store.snapshot.readOnlyReason != nil)
                    .accessibilityIdentifier("morning-again")
                Button { Task { await DayLibrary.shared.write("morningSkip", store: store) } } label: { Text("Not today").lineLimit(1).fixedSize() }
                    .softButton().disabled(busy || redrafting)
                if !Device.isPhone { Spacer(); toKeep(place.count + asks.count) }
            }
            // on the iPhone under the buttons: beside them it was squeezed to a column of letters, which made the card tall and the
            // whole page wider than the screen
            if Device.isPhone { toKeep(place.count + asks.count) }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Kit.accentWash, in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("morning-plan")
    }

    private func row(key: String, time: String?, title: String, sub: String?) -> some View {
        let on = !off.contains(key)
        return Button {
            if on { off.insert(key) } else { off.remove(key) }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle").foregroundStyle(on ? Theme.accent : Color.secondary)
                Text(time ?? "today").font(.nx(.subheadline, .semibold).monospacedDigit()).foregroundStyle(Kit.ink).frame(width: 52, alignment: .leading)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.nx(.body)).foregroundStyle(on ? Kit.ink : Kit.faint).strikethrough(!on).multilineTextAlignment(.leading)
                    if let sub { Text(sub).font(.nx(.caption)).foregroundStyle(.secondary) }
                }
                Spacer()
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func kept(_ d: JSONValue) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "sun.horizon").foregroundStyle(Theme.accent)
            Text("Morning plan kept\(pre(" at ", d["kept"]?["at"]?.string))").font(.nx(.subheadline)).foregroundStyle(.secondary)
            Spacer()
            Button("Undo") { Task { await DayLibrary.shared.write("morningUndo", store: store) } }
                .font(.nx(.subheadline, .semibold)).accessibilityIdentifier("morning-undo")
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(Kit.rests, in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("morning-kept")
    }

    /// Draft again: Claude drafts the day afresh over the one shown (Claude Duet's or the laptop's too)
    private func again() {
        off = []
        said = nil
        Task { await DayLibrary.shared.draftMorning(store, again: true) }
    }

    private func keep() {
        busy = true
        let skip: [JSONValue] = off.map { .string($0) }
        Task {
            let r = await DayLibrary.shared.write("morningKeep", [("skip", .array(skip)), ("by", .string(Device.isPhone ? "iphone" : "ipad"))], store: store)
            said = r == nil ? DayLibrary.shared.problem : nil
            off = []
            busy = false
        }
    }
}

// MARK: the evening shutdown

/// From the shutdown's time (Settings on the laptop, 21:00) until the day is closed: one strip that opens the shutdown.
struct ShutdownStrip: View {
    @State private var showing = false

    var body: some View {
        if DayLibrary.shared.shutdownDue {
            Button { showing = true } label: {
                HStack(spacing: 10) {
                    Image(systemName: "moon.stars").foregroundStyle(Theme.accent)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Shut down the day").font(.nx(.headline)).foregroundStyle(Kit.ink)
                        Text(Self.line(DayLibrary.shared.shutdown)).font(.nx(.subheadline)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                }
                .padding(14)
                .background(Kit.rests, in: RoundedRectangle(cornerRadius: 14))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("shutdown-strip")
            .sheet(isPresented: $showing) { EveningShutdownSheet() }
        }
    }

    static func line(_ s: JSONValue?) -> String {
        let done = s?["done"]?.array?.count ?? 0
        let left = s?["left"]?.array?.count ?? 0
        let rest: String = left > 0 ? ", \(left) still open" : ", nothing left open"
        return "\(done) done today\(rest)"
    }
}

/// The shutdown: what got done, what is still open from today's plan (each to tomorrow, done, or let go), tomorrow at a glance and
/// one line on the week, then Shut down.
struct EveningShutdownSheet: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    /// Shut down moves what's still open to tomorrow in the same press (on by default), as the laptop's
    @State private var carry = true

    var body: some View {
        let s = DayLibrary.shared.shutdown
        NavigationStack {
            List {
                Section("Done today") {
                    let done = s?["done"]?.array ?? []
                    if done.isEmpty { Text("Nothing ticked today.").foregroundStyle(.secondary) }
                    ForEach(Array(done.enumerated()), id: \.offset) { _, t in
                        Label(t["title"]?.string ?? "", systemImage: "checkmark.circle.fill").foregroundStyle(Kit.ink)
                    }
                }
                Section {
                    let left: [JSONValue] = leftRows(s)
                    if left.isEmpty { Text("Nothing left open. A clean finish.").foregroundStyle(.secondary) }
                    ForEach(Array(left.enumerated()), id: \.offset) { _, t in leftRow(t, tomorrow: s?["tomorrow"]?["date"]?.string) }
                } header: { Text("Still open") } footer: { Text("Move each one to tomorrow, tick it, or let it go from today.") }
                Section("Tomorrow") { tomorrow(s?["tomorrow"]); TomorrowClasses() }
                Section("The week so far") { Text(Self.week(s?["week"])).foregroundStyle(.secondary) }
                Section {
                    let open: [NexusTask] = (s?["left"]?.array ?? []).compactMap { store.task($0["id"]?.string) }.filter { !$0.done && $0.every == nil }
                    // the ones due today stay on today (NexusCore ShutdownCarry, as the laptop's)
                    let movable: [NexusTask] = ShutdownCarry.carried(open, today: day(s))
                    let staying: Int = open.count - movable.count
                    if !movable.isEmpty {
                        Toggle(ShutdownCarry.toggleWords(movable.count, whenShuttingDown: false), isOn: $carry)
                            .tint(Theme.accent)
                            .accessibilityIdentifier("shutdown-carry")
                    }
                    if let note = ShutdownCarry.stayNote(staying) {
                        Text(note).font(.nx(.footnote)).foregroundStyle(.secondary)
                            .accessibilityIdentifier("shutdown-stays")
                    }
                    Button {
                        let to = s?["tomorrow"]?["date"]?.string ?? Days.add(store.today, 1)
                        let carrying: Bool = carry && store.snapshot.readOnlyReason == nil
                        let moving: [NexusTask] = carrying ? movable : []
                        for task in moving { store.move(task, from: store.today, to: to) }
                        DayLibrary.shared.closeDay(store)
                        let kept: Int = carrying ? staying : 0
                        if !moving.isEmpty || kept > 0 { store.toast = .init(message: ShutdownCarry.closedMessage(moved: moving.count, kept: kept)) }
                        dismiss()
                    } label: { Label("Shut down", systemImage: "moon.zzz").frame(maxWidth: .infinity) }
                        .accessibilityIdentifier("shutdown-close")
                }
            }
            .navigationTitle("Evening shutdown")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Later") { dismiss() } } }
            .accessibilityIdentifier("shutdown")
        }
    }

    /// The shutdown's day (the backend's, else this device's).
    private func day(_ s: JSONValue?) -> String { s?["today"]?.string ?? store.today }

    /// The still-open rows, the ones due today first.
    private func leftRows(_ s: JSONValue?) -> [JSONValue] {
        let rows: [JSONValue] = s?["left"]?.array ?? []
        let today: String = day(s)
        return ShutdownCarry.dueFirst(rows, today: today) { (r: JSONValue) -> String? in store.task(r["id"]?.string)?.due }
    }

    @ViewBuilder
    private func leftRow(_ r: JSONValue, tomorrow: String?) -> some View {
        let task = store.task(r["id"]?.string)
        let dueWords: String? = ShutdownCarry.dueWords(task?.due, today: day(DayLibrary.shared.shutdown))
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(r["title"]?.string ?? task?.text ?? "").foregroundStyle(Kit.ink)
                if let dueWords {
                    Text(dueWords).font(.nx(.caption, .semibold)).foregroundStyle(dueWords == "due today" ? Theme.late : Theme.soon)
                        .fixedSize()
                        .accessibilityIdentifier("shutdown-due-\(task?.id ?? "")")
                }
            }
            if let task {
                HStack(spacing: 8) {
                    if let tomorrow {
                        Button("Tomorrow") { store.move(task, from: store.today, to: tomorrow) }.softButton()
                    }
                    Button("Done") { store.toggleDone(task) }.softButton()
                    Button("Let go") { store.unplan(task, from: store.today) }.softButton()
                }
                .font(.nx(.subheadline))
                .disabled(store.snapshot.readOnlyReason != nil)
            }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private func tomorrow(_ t: JSONValue?) -> some View {
        let planned = t?["list"]?.array?.count ?? 0
        let due = t?["due"]?.array ?? []
        let events = t?["events"]?.int ?? 0
        if let first = t?["first"], let start = first["start"]?.string {
            Text("First: \(first["title"]?.string ?? "an event") at \(String(start.suffix(5)))")
        }
        // the backend's calendar is the laptop's; the iPad's own events aren't in it, so the count shows only when it has some
        let evs: String = events > 0 ? ", \(DayWords.plural(events, "event"))" : ""
        Text("\(DayWords.plural(planned, "thing")) planned\(evs)")
        if !due.isEmpty {
            Text("Due: " + DayWords.names(due.compactMap { $0["title"]?.string }, max: 3)).foregroundStyle(Theme.soon)
        }
    }

    static func week(_ w: JSONValue?) -> String {
        let done = w?["done"]?.int ?? 0
        let ms = w?["trackedMs"]?.number ?? 0
        let mins = Int(ms / 60000)
        let due = w?["due"]?.int ?? 0
        var s = DayWords.plural(done, "task") + " done since Monday"
        if mins > 0 { s += ", " + HomeView.hours(Double(mins) / 60) + " tracked" }
        s += due > 0 ? ", " + DayWords.plural(due, "deadline") + " in the next 7 days." : ", no deadlines in the next 7 days."
        return s
    }
}

// MARK: tomorrow's classes

/// Tomorrow's classes in the shutdown, each with what is due by then (backend `schoolDay` for tomorrow, DayLibrary.schoolTomorrow).
struct TomorrowClasses: View {
    @Environment(NexusStore.self) private var store

    var body: some View {
        let lessons = (DayLibrary.shared.schoolTomorrow?["lessons"]?.array ?? []).filter { $0["ws"]?["id"]?.string != nil }
        if !lessons.isEmpty {
            VStack(alignment: .leading, spacing: 5) {
                ForEach(Array(lessons.enumerated()), id: \.offset) { _, l in
                    let hw = (l["homework"]?.array ?? []).compactMap { $0["title"]?.string }
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        SubjectDot(color: store.color(workstream: l["ws"]?["id"]?.string))
                        Text(String((l["start"]?.string ?? "").prefix(5))).foregroundStyle(.secondary).monospacedDigit()
                        Text(l["ws"]?["name"]?.string ?? "").foregroundStyle(Kit.ink)
                        if !hw.isEmpty { Text("· due: " + DayWords.names(hw, max: 2)).foregroundStyle(Theme.soon).lineLimit(1) }
                    }
                    .font(.nx(.subheadline))
                }
            }
            .padding(.top, 4)
            .accessibilityIdentifier("shutdown-classes")
        }
    }
}

// MARK: Needs you

/// Home's Needs you: one row per place with something waiting, the most pressing first, each opening where it is dealt with.
struct NeedsYouCard: View {
    @Environment(NexusStore.self) private var store
    var go: (Screen) -> Void = { _ in }

    struct Need: Identifiable {
        let id: String
        let icon: String
        let n: Int?
        let text: String
        let sub: String
        let to: Screen
        /// the page of Clients it opens
        var page: ClientPage?
    }

    var body: some View {
        let rows = Self.rows(home: DayLibrary.shared.home, side: DayLibrary.shared.side, replies: MailService.shared.needsReply.count, clients: ClientsLibrary.shared.clients)
        let confirming: Bool = !DayLibrary.shared.radar.isEmpty
        let note: String? = Self.note(rows.count, confirming: confirming)
        VStack(alignment: .leading, spacing: 8) {
            SectionHead(title: "Needs you", note: note)
            if rows.isEmpty && !confirming {
                Text("Nothing is waiting on you right now.").font(.nx(.subheadline)).foregroundStyle(.secondary)
                    .accessibilityIdentifier("needs-you-clear")
            } else if !rows.isEmpty {
                VStack(spacing: 0) {
                    ForEach(rows) { r in
                        Button { open(r) } label: { line(r) }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("needs-you-\(r.id)")
                        if r.id != rows.last?.id { Divider().padding(.leading, 40) }
                    }
                }
                .background(Kit.rests, in: RoundedRectangle(cornerRadius: 14))
            }
            // the dated things from Schoology, Mail, WhatsApp and recordings that aren't tasks yet (the laptop's Home "To confirm")
            ToConfirmList(go: go)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("needs-you")
        .task(id: store.snapshot.loadedAt) { await ClientsLibrary.shared.load(store.folder) }
    }

    /// A client's row opens that client's requests, or what its co-developers built.
    private func open(_ r: Need) {
        if let p = r.page { ClientsLibrary.shared.ask = p }
        go(r.to)
    }

    /// "3 things, the most pressing first"; "all clear" only when To confirm has nothing either.
    static func note(_ n: Int, confirming: Bool) -> String? {
        if n > 0 { return "\(DayWords.plural(n, "thing")), the most pressing first" }
        return confirming ? nil : "all clear"
    }

    private func line(_ r: Need) -> some View {
        HStack(spacing: 10) {
            Image(systemName: r.icon).foregroundStyle(Theme.accent).frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                (r.n.map { Text("\($0) ").bold() } ?? Text("")) + Text(r.text)
                Text(r.sub).font(.nx(.caption)).foregroundStyle(.secondary).lineLimit(1)
            }
            .font(.nx(.subheadline))
            .foregroundStyle(Kit.ink)
            Spacer()
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    /// The laptop's `needsYou` rows (NeedsYou.tsx), for what the iPad has: the day, people, clients' fixes, applications, the Inbox, cards, recordings.
    static func rows(home v: JSONValue?, side: JSONValue?, replies: Int, clients: [Client] = []) -> [Need] {
        var out: [Need] = []
        guard let v else { return out }
        let due = v["dueToday"]?.int ?? 0
        if due > 0 {
            let names = (v["dueNames"]?.array ?? []).compactMap { $0.string.map(DayWords.clip) }
            out.append(Need(id: "due", icon: "flag", n: due, text: "due today", sub: DayWords.names(names), to: .today))
        }
        let slipped = v["slipped"]?.int ?? 0
        if slipped > 0 {
            out.append(Need(id: "slipped", icon: "clock", n: slipped, text: slipped == 1 ? "task slipped" : "tasks slipped",
                            sub: "missed their day or deadline: replan or let go", to: .today))
        }
        if replies > 0 {
            out.append(Need(id: "reply", icon: "bubble.left.and.bubble.right", n: replies, text: "waiting on your reply", sub: "in Mail and WhatsApp", to: .mail))
        }
        for c in clients {
            let (ready, stuck) = (c.requests.ready, c.requests.stuck)
            guard ready + stuck > 0 else { continue }
            let text: String = stuck == 0 ? (ready == 1 ? "fix to look at" : "fixes to look at") : ready == 0 ? (stuck == 1 ? "fix is stuck" : "fixes are stuck") : "requests to look at"
            out.append(Need(id: "clients-\(c.id)", icon: "briefcase", n: ready + stuck, text: text, sub: "for \(c.name)", to: .clients, page: .requests(client: c.id, open: nil)))
        }
        // what co-developers sent, not looked at yet
        for c in clients where c.newBuilds > 0 {
            let from: [ClientPerson] = c.people.filter { $0.builds.new > 0 }
            let one: ClientBuildCounts.Newest? = c.newBuilds == 1 ? from.first?.builds.newest : nil
            let sub: String = one.map { "\(from.first?.name ?? "") \($0.text)" } ?? "from \(DayWords.names(from.map(\.name), max: 3))"
            out.append(Need(id: "clients-builds-\(c.id)", icon: "terminal", n: c.newBuilds, text: c.newBuilds == 1 ? "build to look at" : "builds to look at",
                            sub: sub, to: .clients, page: .builds(client: c.id, person: nil, open: one?.key)))
        }
        let quiet = v["waits"]?["quiet"]?.array ?? []
        if !quiet.isEmpty {
            let names = quiet.compactMap { $0["title"]?.string.map(DayWords.clip) }
            out.append(Need(id: "quiet", icon: "person.2", n: quiet.count, text: quiet.count == 1 ? "wait has gone quiet" : "waits have gone quiet",
                            sub: "worth a nudge: " + DayWords.names(names), to: .tasks))
        }
        if let next = v["apps"]?["next"], let days = next["days"]?.int, days <= 7 {
            out.append(Need(id: "apps", icon: "graduationcap", n: nil, text: "Application due " + DayWords.inDays(days).lowercased(),
                            sub: next["name"]?.string ?? "", to: .applications))
        }
        let inbox = v["inbox"]?.array ?? []
        if !inbox.isEmpty {
            let names = inbox.compactMap { $0["title"]?.string.map(DayWords.clip) }
            out.append(Need(id: "inbox", icon: "tray", n: inbox.count, text: "in the Inbox to file", sub: DayWords.names(names), to: .inbox))
        }
        var decks: [(id: String, name: String, due: Int)] = []
        for g in side?["groups"]?.array ?? [] {
            for s in g["subjects"]?.array ?? [] {
                let n: Int = s["studyDue"]?.int ?? 0
                if n > 0 { decks.append((s["id"]?.string ?? "", s["name"]?.string ?? "", n)) }
            }
        }
        decks.sort { $0.due > $1.due }
        var cards = 0
        for d in decks { cards += d.due }
        if cards > 0, let top = decks.first {
            let names: [String] = decks.map { "\($0.name) \($0.due)" }
            out.append(Need(id: "cards", icon: "rectangle.stack", n: cards, text: cards == 1 ? "card to review" : "cards to review",
                            sub: DayWords.names(names, max: 3), to: .subject(top.id)))
        }
        let recs = side?["counts"]?["recordings"]?.int ?? 0
        if recs > 0 {
            out.append(Need(id: "recordings", icon: "mic", n: recs, text: recs == 1 ? "recording to review" : "recordings to review",
                            sub: "what Claude took from a class", to: .recordings))
        }
        return out
    }
}

// MARK: To confirm

/// To confirm in Needs you (Dec 7 2026; the laptop's Home "To confirm", ToConfirm.tsx, from the shared backend's radar.rs): the
/// dated things that reached him from Schoology (an assignment still to come), a teacher's deadline in Mail or a followed WhatsApp
/// group, and a date said in a recording, each once, soonest first. Add makes the task on its day with its chip back to where it
/// came from (Undo takes it back, through Claude Duet's change log); Not now lets it go. The source line opens where it came from.
struct ToConfirmList: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.openURL) private var openURL
    var go: (Screen) -> Void = { _ in }
    @State private var busy = ""

    /// One row, read from the backend's item.
    struct ConfirmRow: Identifiable {
        let id: String
        let title: String
        let when: String
        let near: Bool
        let source: String
        let from: String
        let link: String
    }

    var body: some View {
        let lib = DayLibrary.shared
        let rows: [ConfirmRow] = Self.rows(lib.radar, today: lib.radarToday ?? store.today)
        VStack(alignment: .leading, spacing: 8) {
            if !rows.isEmpty || lib.radarAdded != nil {
                SectionHead(title: "To confirm", note: rows.isEmpty ? nil : "dates from Schoology, Mail and WhatsApp, not tasks yet")
                    .padding(.top, 6)
            }
            if let a = lib.radarAdded {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent)
                    Text("Added “\(a.title)”").font(.nx(.subheadline)).foregroundStyle(Kit.ink).lineLimit(1)
                    Spacer(minLength: 8)
                    Button("Undo") { Task { await lib.undoConfirm(store: store) } }
                        .font(.nx(.subheadline, .semibold))
                        .accessibilityIdentifier("confirm-undo")
                }
                .padding(.horizontal, 12)
            }
            if let p = lib.radarProblem {
                Text(p).font(.nx(.caption)).foregroundStyle(Theme.late).accessibilityIdentifier("confirm-problem")
            }
            if !rows.isEmpty {
                VStack(spacing: 0) {
                    ForEach(rows) { r in
                        line(r)
                        if r.id != rows.last?.id { Divider().padding(.leading, 12) }
                    }
                }
                .background(Kit.rests, in: RoundedRectangle(cornerRadius: 14))
            }
        }
    }

    private func line(_ r: ConfirmRow) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Text(r.when).font(.nx(.subheadline, .semibold)).foregroundStyle(r.near ? Theme.soon : Kit.faint)
                .frame(width: Device.isPhone ? 64 : 86, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(r.title).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink).lineLimit(2)
                Button { open(r) } label: {
                    Text(r.source).font(.nx(.caption)).foregroundStyle(.secondary).lineLimit(1)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("confirm-source-\(r.id)")
            }
            Spacer(minLength: 8)
            Button("Add") { act(r, add: true) }
                .mainButton()
                .controlSize(.small)
                .disabled(busy == r.id)
                .accessibilityIdentifier("confirm-add-\(r.id)")
            Button("Not now") { act(r, add: false) }
                .softButton()
                .controlSize(.small)
                .disabled(busy == r.id)
                .accessibilityIdentifier("confirm-dismiss-\(r.id)")
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
    }

    private func act(_ r: ConfirmRow, add: Bool) {
        busy = r.id
        Task {
            await DayLibrary.shared.confirm(r.id, title: r.title, add: add, store: store)
            busy = ""
        }
    }

    /// The source line opens where it came from: the mail or the chat in Mail, the recording, the assignment on Schoology.
    private func open(_ r: ConfirmRow) {
        switch r.from {
        // the conversation itself in Mail (the row's id is "mail|<conversation>|…", as the laptop's ToConfirm reads it)
        case "mail":
            let parts = r.id.split(separator: "|").map(String.init)
            if parts.count > 1, !parts[1].isEmpty { MailService.shared.openNext = parts[1] }
            go(.mail)
        case "whatsapp": go(.mail)
        case "recording": go(.recordings)
        default:
            if let u = URL(string: r.link), !r.link.isEmpty { openURL(u) }
        }
    }

    /// The backend's items as rows.
    static func rows(_ items: [JSONValue], today: String) -> [ConfirmRow] {
        var out: [ConfirmRow] = []
        for x in items {
            let id: String = x["id"]?.string ?? ""
            let due: String = x["due"]?.string ?? ""
            guard !id.isEmpty, Days.isIso(due) else { continue }
            let n: Int = Days.between(today, due)
            var also: [String] = []
            for a in x["also"]?.array ?? [] { if let s = a.string { also.append(s) } }
            out.append(ConfirmRow(id: id, title: x["title"]?.string ?? "", when: when(today: today, due: due, time: x["time"]?.string),
                                  near: n <= 1, source: source(label: x["label"]?.string ?? "", also: also, why: x["why"]?.string ?? ""),
                                  from: x["from"]?.string ?? "", link: x["link"]?.string ?? ""))
        }
        return out
    }

    /// "Today", "Tomorrow", "Thu", "In 9 days" (the laptop's radarWhen), with the time when there is one.
    static func when(today: String, due: String, time: String?) -> String {
        let n: Int = Days.between(today, due)
        var day: String
        if n <= 0 { day = "Today" } else if n == 1 { day = "Tomorrow" } else if n < 7 { day = weekday(due) } else { day = "In \(n) days" }
        if let t = time, !t.isEmpty { day += " \(t)" }
        return day
    }

    static func weekday(_ iso: String) -> String {
        guard let d = Days.date(iso) else { return iso }
        let f = DateFormatter()
        f.dateFormat = "EEE"
        return f.string(from: d)
    }

    /// "Schoology · Chemistry HL · also WhatsApp · Chem HL · Homework"
    static func source(label: String, also: [String], why: String) -> String {
        var bits: [String] = []
        if !label.isEmpty { bits.append(label) }
        if !also.isEmpty { bits.append("also " + also.joined(separator: ", ")) }
        if !why.isEmpty { bits.append(why) }
        return bits.joined(separator: " · ")
    }
}
