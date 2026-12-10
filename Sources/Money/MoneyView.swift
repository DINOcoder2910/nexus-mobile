import SwiftUI
import NexusCore

/// Money › What to do now on the iPad and iPhone, as the laptop's (nexus `desktop/src/income/Money.tsx`, backend `money.rs` through
/// SharedBackend, docs/data-format.md "Money streams"): every money stream from the Money ideas project's streams.yaml, the top next
/// steps that are his ranked by what they're worth for the time, what he threw into Money ideas waiting for Claude to weigh, the
/// streams gone quiet (type a next step, or Pause), Claude's and others' streams, and every stream. Done logs the step in Money ideas.
/// The morning money run (the laptop's daily run through the connector) weighs, fills next steps and marks Reviewed.
struct MoneyView: View {
    @Environment(NexusStore.self) private var store
    @State private var v: JSONValue?
    @State private var loaded = false
    @State private var problem: String?
    @State private var nextFor: [String: String] = [:]
    @State private var allOpen = false
    @State private var brands: JSONValue?

    private func lines(_ k: String) -> [JSONValue] { v?[k]?.array ?? [] }
    private func s(_ x: JSONValue, _ k: String) -> String { x[k]?.string ?? "" }
    private func n(_ x: JSONValue, _ k: String) -> Int? { x[k]?.number.map { Int($0) } }
    private static let tier = ["go": "Go", "check": "Check first", "bet": "Bet", "watch": "Watch"]

    var body: some View {
        List {
            if let problem { Section { Text(problem).font(.nx(.callout)).foregroundStyle(Theme.late) } }
            if loaded && v?["project"]?["id"]?.string == nil {
                Section { Text("Start a project called Money ideas on the laptop's Projects: every money stream lives there, and this page tells you what to do next.").font(.nx(.callout)).foregroundStyle(Kit.muted) }
            } else if loaded && v?["set"]?.bool != true {
                Section {
                    Text("Track every way you're making money, so none gets forgotten: each stream gets a next step, who does it, how long it takes and what it could earn.").font(.nx(.callout)).foregroundStyle(Kit.muted)
                    Button { Task { await run("moneySetup", []) } } label: { Label("Set up from Money ideas", systemImage: "indianrupeesign.circle") }
                        .accessibilityIdentifier("money-setup-go")
                }
            } else if loaded {
                Section { facts }
                Section {
                    if lines("now").isEmpty { Text("Nothing waits on you right now. Claude fills the next steps in the morning run.").font(.nx(.callout)).foregroundStyle(Kit.muted) }
                    ForEach(Array(lines("now").enumerated()), id: \.offset) { i, x in nowRow(x, i + 1) }
                } header: { SectionTitle(title: "What to do now") }
                if let list = brands?["brands"]?.array, !list.isEmpty { BrandsSection(brands: list) }
                if !lines("weigh").isEmpty {
                    Section {
                        ForEach(Array(lines("weigh").enumerated()), id: \.offset) { _, w in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(s(w, "text").isEmpty ? s(w, "title") : s(w, "text")).font(.nx(.callout)).lineLimit(3)
                                Text(s(w, "date")).font(.nx(.caption)).foregroundStyle(Kit.muted)
                            }
                            .accessibilityIdentifier("money-weigh-row")
                        }
                    } header: { SectionTitle(title: "To weigh") } footer: { Text("What you threw into Money ideas; Claude weighs each one against your rules in the morning run.").font(.nx(.caption)) }
                }
                if !lines("quiet").isEmpty {
                    Section {
                        ForEach(Array(lines("quiet").enumerated()), id: \.offset) { _, x in quietRow(x) }
                    } header: { SectionTitle(title: "Need a look") } footer: { Text("So no stream is forgotten.").font(.nx(.caption)) }
                }
                if !lines("claude").isEmpty {
                    Section { ForEach(Array(lines("claude").enumerated()), id: \.offset) { _, x in mini(x, s(x, "next")) } } header: { SectionTitle(title: "Claude is on it") }
                }
                if !lines("others").isEmpty {
                    Section { ForEach(Array(lines("others").enumerated()), id: \.offset) { _, x in mini(x, s(x, "waits").isEmpty ? s(x, "next") : s(x, "waits")) } } header: { SectionTitle(title: "Waiting on others") }
                }
                Section {
                    DisclosureGroup(isExpanded: $allOpen) {
                        ForEach(Array(lines("streams").enumerated()), id: \.offset) { _, x in streamRow(x) }
                    } label: { Text("Every stream (\(lines("streams").count))").font(.nx(.body, .semibold)) }
                        .accessibilityIdentifier("money-streams")
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Money")
        .task(id: store.snapshot.loadedAt) { await load() }
        .refreshable { await load() }
    }

    private var facts: some View {
        let q = lines("quiet").count, w = lines("weigh").count
        let reviewed = v?["reviewed"]?.string ?? ""
        let due = v?["reviewDue"]?.bool == true
        return VStack(alignment: .leading, spacing: 4) {
            Text(Self.factLine(open: n(v ?? .null, "open") ?? 0, quiet: q, weigh: w)).font(.nx(.callout, .semibold))
            Text(reviewed.isEmpty ? "Not reviewed yet" : reviewed == store.today ? "Reviewed today" : "Reviewed \(reviewed)")
                .font(.nx(.caption)).foregroundStyle(due ? Theme.late : Kit.muted).accessibilityIdentifier("money-reviewed")
        }
    }

    static func factLine(open: Int, quiet: Int, weigh: Int) -> String {
        var out: String = "\(open) streams open"
        if quiet > 0 { out += " · \(quiet) need a look" }
        if weigh > 0 { out += " · \(weigh) to weigh" }
        return out
    }

    private func nowFacts(_ x: JSONValue) -> String {
        var parts: [String] = [s(x, "title")]
        if let t = Self.tier[s(x, "tier")] { parts.append(t) }
        if let m = n(x, "mins") { parts.append("\(m) min") }
        if let w = n(x, "worth") { parts.append("₹\(w)/mo") }
        parts.append(contentsOf: brandNames(s(x, "id")))
        return parts.joined(separator: " · ")
    }

    private func nowRow(_ x: JSONValue, _ i: Int) -> some View {
        let id = s(x, "id")
        return HStack(alignment: .center, spacing: 12) {
            Text("\(i)").font(.nx(.title3, .semibold)).foregroundStyle(i == 1 ? Theme.accent : Kit.muted).frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(s(x, "who") == "parent" ? "Ask a parent: \(s(x, "next"))" : s(x, "next")).font(.nx(.body, .semibold))
                Text(nowFacts(x)).font(.nx(.caption)).foregroundStyle(Kit.muted)
            }
            Spacer(minLength: 8)
            Button { Task { await run("moneyStream", [("stream", .string(id)), ("did", .bool(true))]) } } label: { Label("Done", systemImage: "checkmark") }
                .buttonStyle(.bordered).accessibilityIdentifier("money-did-\(id)")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("money-now-\(id)")
    }

    private func quietRow(_ x: JSONValue) -> some View {
        let id = s(x, "id")
        let q = n(x, "quiet") ?? 0
        let why = s(x, "why") == "no next step" ? "no next step" : q >= 999 ? "quiet" : "quiet \(q) days"
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(s(x, "title")).font(.nx(.body, .semibold))
                Text(why).font(.nx(.caption, .semibold)).foregroundStyle(Theme.late)
                Spacer()
                Button("Pause") { Task { await run("moneyStream", [("stream", .string(id)), ("state", .string("paused"))]) } }.font(.nx(.caption)).buttonStyle(.borderless)
            }
            TextField("Its next step…", text: Binding(get: { nextFor[id] ?? "" }, set: { nextFor[id] = $0 }))
                .textFieldStyle(.roundedBorder)
                .onSubmit {
                    let t = (nextFor[id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !t.isEmpty else { return }
                    nextFor[id] = nil
                    Task { await run("moneyStream", [("stream", .string(id)), ("next", .string(t))]) }
                }
                .accessibilityIdentifier("money-next-\(id)")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("money-quiet-\(id)")
    }

    private func mini(_ x: JSONValue, _ sub: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(s(x, "title")).font(.nx(.body, .semibold))
            Text(sub).font(.nx(.caption)).foregroundStyle(Kit.muted)
        }
    }

    private func streamRow(_ x: JSONValue) -> some View {
        let open = x["open"]?.bool != false
        return VStack(alignment: .leading, spacing: 2) {
            Text(s(x, "title")).font(.nx(.callout, .semibold))
            Text(streamFacts(x, open: open))
                .font(.nx(.caption)).foregroundStyle(Kit.muted)
        }
        .opacity(open ? 1 : 0.55)
    }

    private func streamFacts(_ x: JSONValue, open: Bool) -> String {
        var parts: [String] = [Self.tier[s(x, "tier")] ?? "Bet"]
        parts.append(s(x, "next").isEmpty ? "no next step" : s(x, "next"))
        if !open, let st = x["state"]?.string { parts.append(st) }
        parts.append(contentsOf: brandNames(s(x, "id")))
        return parts.joined(separator: " · ")
    }

    /// the brands a stream is part of (Money › Brands), named on its row
    private func brandNames(_ id: String) -> [String] {
        (brands?["byStream"]?[id]?.array ?? []).compactMap { $0["name"]?.string }
    }

    private func load() async {
        let folder = store.folder
        do {
            v = try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("money", [], folder: folder) }.value
            problem = nil
        } catch { problem = "Couldn't read the money streams: \(error.localizedDescription)" }
        // a core built before brands.rs has no `brands`: the section stays away
        brands = try? await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("brands", [], folder: folder) }.value
        loaded = true
    }

    private func run(_ cmd: String, _ args: [(String, JSONValue)]) async {
        guard store.snapshot.readOnlyReason == nil else { problem = "The folder is read-only here, so nothing was written."; return }
        let folder = store.folder
        do {
            _ = try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call(cmd, args, folder: folder) }.value
            problem = nil
            store.reload()
        } catch { problem = "Couldn't save that: \(error.localizedDescription)" }
        await load()
    }
}
