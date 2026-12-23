import SwiftUI
import NexusCore

/// Spanish › Listening on the iPad and iPhone, the laptop's Listening page (nexus desktop/src/screens/study/Listen.tsx): practice
/// papers for IB ab initio Paper 2, each with its best mark, how he does per kind of question, and New paper. One paper
/// (ListenPaperView.swift) is sat, marked and looked over there.
struct ListenPage: View {
    let workstreamId: String
    @Environment(NexusStore.self) private var store
    @State private var adding = false
    private var lib: ListenLibrary { .shared }

    var body: some View {
        Group {
            if let w = store.workstream(workstreamId) {
                list(w)
            } else {
                EmptyNote(title: "This workstream is gone", icon: "questionmark.folder")
            }
        }
        .navigationTitle("Listening")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { adding = true } label: { Label("New paper", systemImage: "plus") }
                    .disabled(!canMake)
                    .accessibilityIdentifier("listen-new")
            }
        }
        .sheet(isPresented: $adding) { ListenNewSheet(workstreamId: workstreamId) }
        .alert("Listening", isPresented: Binding(get: { lib.problem != nil }, set: { if !$0 { lib.problem = nil } })) {
            Button("OK") { lib.problem = nil }
        } message: { Text(lib.problem ?? "") }
        .task(id: store.snapshot.loadedAt) { await lib.load(store, workstreamId) }
    }

    private var home: JSONValue? { lib.homes[workstreamId] }
    private var papers: [JSONValue] { home?["papers"]?.array ?? [] }
    private var canMake: Bool {
        OralLibrary.shared.canWrite(store) && !lib.making.contains(workstreamId) && home?["papers"] != nil
    }

    private func list(_ w: Workstream) -> some View {
        let kinds = home?["kinds"]?.array ?? []
        let error = home?["error"]?.string ?? ""
        return List {
            Section {
                Button { adding = true } label: { newRow }
                    .disabled(!canMake)
                    .accessibilityIdentifier("listen-new-row")
                if lib.making.contains(w.id) {
                    HStack(spacing: 10) { ProgressView(); Text("Claude is writing a paper (about a minute)…").font(.nx(.callout)) }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("listen-making")
                }
                if !error.isEmpty { Label(error, systemImage: "exclamationmark.triangle").font(.nx(.callout)).foregroundStyle(Theme.late) }
            } footer: {
                Text("Paper 2 takes 45 minutes for 25 marks: three texts, each read three times by a Spanish voice of this device. For better voices, download Enhanced or Premium ones in the device's Settings › Accessibility › Spoken Content.")
            }
            Section {
                if home == nil {
                    ProgressView()
                } else if papers.isEmpty && error.isEmpty {
                    Text("No papers yet. Ask for a whole one, or one text to practise.").font(.nx(.callout)).foregroundStyle(.secondary)
                }
                ForEach(Array(papers.enumerated()), id: \.offset) { _, p in
                    paperRow(w, p)
                }
            } header: { Text("Papers").textCase(nil) }
            if !kinds.isEmpty {
                Section {
                    ForEach(Array(kinds.enumerated()), id: \.offset) { _, k in kindRow(k) }
                } header: { Text("By kind of question").textCase(nil) }
            }
        }
        .listStyle(.insetGrouped)
    }

    private var newRow: some View {
        HStack(spacing: 12) {
            Image(systemName: "headphones").font(.system(size: 17, weight: .medium)).foregroundStyle(Theme.accent).frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text("New paper").font(.nx(.body, .medium)).foregroundStyle(Color.primary)
                Text("Claude writes it from the units you have done: a whole paper, or one text").font(.nx(.caption)).foregroundStyle(.secondary)
            }
        }
    }

    private func paperRow(_ w: Workstream, _ p: JSONValue) -> some View {
        let id = p["id"]?.string ?? ""
        let title = p["title"]?.string ?? id
        let best = p["best"]?.number
        let max = Int(p["max"]?.number ?? 0)
        let open = ListenSitting.saved(w.id, id) != nil
        return NavigationLink { ListenPaperPage(workstreamId: w.id, paperId: id) } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.nx(.body, .medium)).foregroundStyle(Color.primary)
                    Text(Self.about(p)).font(.nx(.caption)).foregroundStyle(.secondary)
                    if open { Text("Not finished: carry on where you were").font(.nx(.caption, .medium)).foregroundStyle(Theme.soon) }
                }
                Spacer(minLength: 8)
                if let best {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("\(Int(best))/\(max)").font(.nx(.body, .semibold)).monospacedDigit().foregroundStyle(Color.primary)
                        Text("best").font(.nx(.caption)).foregroundStyle(.secondary)
                    }
                } else {
                    Text("New").font(.nx(.caption, .medium)).foregroundStyle(Theme.accent)
                }
            }
        }
        .accessibilityIdentifier("listen-paper")
        .swipeActions(edge: .trailing) {
            Button("Delete", role: .destructive) { lib.drop(store, w, paper: id, title: title) }
                .disabled(!OralLibrary.shared.canWrite(store))
        }
    }

    static func kind(_ k: String) -> String { k == "full" ? "Whole paper" : "Text " + k }

    /// "Whole paper · Experiencias · Wed 23 Dec · 2 tries"
    static func about(_ p: JSONValue) -> String {
        var parts: [String] = [kind(p["kind"]?.string ?? "full")]
        if let t = p["themeName"]?.string, !t.isEmpty { parts.append(t) }
        let made = String((p["made"]?.string ?? "").prefix(10))
        if !made.isEmpty { parts.append(Days.label(made)) }
        let tries = Int(p["tries"]?.number ?? 0)
        if tries > 0 { parts.append(tries == 1 ? "1 try" : "\(tries) tries") }
        return parts.joined(separator: " · ")
    }

    private func kindRow(_ k: JSONValue) -> some View {
        let got = k["got"]?.number ?? 0
        let max = k["max"]?.number ?? 1
        let share: Double = max > 0 ? got / max : 0
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(k["name"]?.string ?? "").font(.nx(.callout))
                Spacer()
                Text("\(Int(got)) of \(Int(max))").font(.nx(.callout)).monospacedDigit().foregroundStyle(.secondary)
            }
            ProgressView(value: Swift.min(Swift.max(share, 0), 1)).tint(Theme.accent)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("listen-kind")
    }
}

/// New paper: a whole one or one text, and its theme.
struct ListenNewSheet: View {
    let workstreamId: String
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var kind = "full"
    @State private var theme = ""

    var body: some View {
        let home = ListenLibrary.shared.homes[workstreamId]
        let covered = Set((home?["covered"]?.array ?? []).compactMap { $0["id"]?.string })
        let themes = (home?["themes"]?.array ?? []).map { (id: $0["id"]?.string ?? "", es: $0["es"]?.string ?? "") }
        NavigationStack {
            Form {
                Section {
                    Picker("Paper", selection: $kind) {
                        Text("Whole paper").tag("full")
                        Text("Text A").tag("A")
                        Text("Text B").tag("B")
                        Text("Text C").tag("C")
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } header: { Text("How much").textCase(nil) } footer: {
                    Text(Self.about(kind))
                }
                Section {
                    Picker("Theme", selection: $theme) {
                        Text("Any theme").tag("")
                        ForEach(themes, id: \.id) { t in
                            Text(covered.contains(t.id) ? t.es + " (done in class)" : t.es).tag(t.id)
                        }
                    }
                    .accessibilityIdentifier("listen-theme")
                }
            }
            .navigationTitle("New paper")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Write it") {
                        if let w = store.workstream(workstreamId) { ListenLibrary.shared.make(store, w, kind: kind, theme: theme) }
                        dismiss()
                    }
                    .accessibilityIdentifier("listen-make")
                }
            }
        }
    }

    static func about(_ kind: String) -> String {
        switch kind {
        case "A": return "The short one: 5 marks."
        case "B": return "Usually an interview: 10 marks."
        case "C": return "The long one, as a radio programme: 10 marks."
        default: return "Texts A, B and C: 25 marks, 45 minutes in exam mode."
        }
    }
}
