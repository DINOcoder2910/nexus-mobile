import SwiftUI
import NexusCore

/// "Say it" on the iPad and iPhone (the laptop's dock pill): talk (Apple's speech recognition, on the device when it can) or type a
/// few things at once, then the one sorter files them (Dec 10, flow map pick 7: SortIt.run, the backend's captureSort and
/// captureApply, the same Claude and places as the Add sheet and the laptop): tasks under their class, events, ideas, a project's
/// log (anything about earning money to Money ideas), notes kept in the Brain, and a change to what's there shown back for Claude.
/// Opened from Go anywhere (its mic, or "Say it").
struct SayItSheet: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var said = ""
    @State private var dictation = Dictation()
    @State private var working = false
    @State private var outcome: SortIt.Outcome?
    @State private var problem: String?
    @State private var undone: String?
    /// went to the Wallet: what kind of thing, and what Undo takes back
    @State private var kept: (line: String, added: [WalletModel.Added])?
    @State private var walletAsk = false

    /// What a file was before and after (the evening check-in's one Undo, EveningCheckIn.swift).
    struct FileBefore {
        let file: String
        let before: String?
        let after: String
    }
    @FocusState private var typing: Bool

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("Say or type a few things: “physics sheet by friday, call the dentist, maybe a CAD app for FTC”", text: $said, axis: .vertical)
                        .lineLimit(3...10)
                        .focused($typing)
                        .font(.nx(.body))
                        .accessibilityIdentifier("sayit-field")
                    HStack(spacing: 12) {
                        DictationMic(title: dictation.listening ? "Stop" : "Talk", icon: dictation.listening ? "stop.circle.fill" : "mic.circle.fill") {
                            Task { problem = await dictation.toggle($said, folder: store.folder) }
                        }
                        .font(.nx(.body, .semibold))
                        .softButton()
                        .tint(dictation.listening ? Theme.late : Theme.accent)
                        .accessibilityIdentifier("sayit-mic")
                        Spacer()
                        if working { ProgressView().controlSize(.small) }
                        Button("File them") { Task { await file() } }
                            .mainButton()
                            .disabled(working || dictation.listening || said.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            .accessibilityIdentifier("sayit-file")
                    }
                    DictationLine(dictation: dictation, text: said)
                } footer: {
                    Text("Claude files each thing where it belongs, as the Add sheet does: a task under its course, an event, an idea, a project's log, or kept in your Brain.")
                }
                if let problem {
                    Section { Text(problem).foregroundStyle(Theme.late) }
                }
                if let k = kept {
                    Section {
                        Label(k.line, systemImage: "lock").accessibilityIdentifier("sayit-wallet")
                        if undone == nil && !k.added.isEmpty {
                            Button { takeOut(k.added) } label: { Label("Undo", systemImage: "arrow.uturn.backward") }.accessibilityIdentifier("sayit-wallet-undo")
                        } else if let undone { Text(undone).font(.nx(.callout)).foregroundStyle(Kit.muted) }
                    }
                }
                if let o = outcome {
                    Section {
                        if !o.say.isEmpty { Text(o.say).font(.nx(.callout)).foregroundStyle(Kit.muted) }
                        // Undo first, over what was filed: under a long list it sat below the sheet's fold (train 12, Dec 11)
                        if o.undo != nil && undone == nil {
                            Button { Task { await takeBack() } } label: { Label("Undo all of it", systemImage: "arrow.uturn.backward") }
                                .accessibilityIdentifier("sayit-undo")
                        }
                        if undone == nil {
                            ForEach(o.filed, id: \.self) { a in
                                Label(a, systemImage: SortIt.icon(a))
                                    .accessibilityIdentifier("sayit-added")
                            }
                        }
                        if let undone {
                            Text(undone).font(.nx(.callout)).foregroundStyle(Kit.muted).accessibilityIdentifier("sayit-undone")
                        }
                        if !o.rest.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Not filed").font(.nx(.caption, .semibold)).foregroundStyle(Kit.muted)
                                Text(o.rest)
                                Button("Ask Claude about it") {
                                    let rest = o.rest
                                    dismiss()
                                    ClaudeChatSession.open(looking: nil, draft: rest, typed: true)
                                }
                                .buttonStyle(.borderless)
                            }
                        }
                    } header: { Text("Filed") }
                }
            }
            .navigationTitle("Say it")
            .walletCovered(WalletCatch.read(said) != .no)
            .walletAsk($walletAsk) { yes in
                Task { if yes { await keepInWallet(said.trimmingCharacters(in: .whitespacesAndNewlines)) } else { await file(asked: true) } }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(outcome == nil && kept == nil ? "Cancel" : "Done") { dictation.leave(); dismiss() } }
            }
        }
        .onDisappear { dictation.leave() }
    }

    // MARK: filing

    private func keepInWallet(_ words: String) async {
        guard !working else { return }
        typing = false
        dictation.leave()
        working = true
        defer { working = false }
        guard !words.isEmpty else { problem = "Say what to keep, then “add to wallet”."; return }
        switch await WalletIn.keep(said: words) {
        case .failed(let why): problem = why
        case .kept(let added, let line):
            said = ""
            problem = nil
            outcome = nil
            undone = nil
            kept = (line, added)
        }
    }
    private func takeOut(_ added: [WalletModel.Added]) {
        Task { undone = await WalletIn.takeBack(added) ?? "Taken back." }
    }

    /// `asked`: he said that a line with "wallet" in it isn't for the Wallet
    private func file(asked: Bool = false) async {
        let words = said.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return }
        switch WalletCatch.read(words) {
        case .yes(let rest): await keepInWallet(rest); return
        case .maybe where !asked: walletAsk = true; return
        default: kept = nil
        }
        // the keyboard goes, so what was filed shows under it
        typing = false
        dictation.leave()
        working = true
        defer { working = false }
        let o = await SortIt.run(words: words, photo: nil, voice: true, folder: store.folder, demo: Self.demoPlan)
        store.reload()
        outcome = o
        problem = o.problem
        undone = nil
        if o.sorted { said = "" }
    }

    /// The files filing can change: the Inbox, every list of tasks, Ideas.
    static func touchable(_ s: Snapshot) -> [String] {
        ["inbox.yaml", Ideas.file] + s.workstreams.values.map(\.tasksFile).sorted()
    }

    /// Take back everything Say it filed, through the backend's one Undo (captureUndo).
    private func takeBack() async {
        guard let u = outcome?.undo else { return }
        let folder = store.folder
        let r = try? await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("captureUndo", [("undo", u)], folder: folder) }.value
        let failed = (r?["failed"]?.array ?? []).compactMap(\.string)
        undone = failed.isEmpty ? "Undone. Nothing Say it filed is left." : "Undone, except \(failed.joined(separator: "; "))."
        store.reload()
    }

    /// One task as the capture sheet adds it, under the subject Claude named (else where its words land): the evening check-in
    /// (EveningCheckIn.swift) files what you said you'd do tomorrow with it.
    static func addTask(_ t: SayIt.Todo, store: NexusStore) -> String? {
        let s = store.snapshot
        guard s.isDataFolder, s.readOnlyReason == nil else { return nil }
        let p = CaptureParse.parseLine(t.line, in: s, today: store.today, plan: nil, commands: false)
        guard p.kind == .task, p.ok else { return nil }
        let named: String? = s.workstreams[t.subject] != nil ? t.subject : nil
        let ws: String? = named ?? CaptureParse.land(p, in: s).workstream?.id
        guard let id = store.add(title: p.title, workstream: ws, due: p.facts.due, plan: p.facts.planEntries, key: p.facts.key, est: p.facts.est,
                                 extras: p.facts) else { return nil }
        for sub in p.subtasksToAdd {
            store.add(title: sub.title, workstream: ws, parent: store.task(id), due: sub.facts.due, plan: sub.facts.planEntries,
                      key: sub.facts.key, est: sub.facts.est, extras: sub.facts)
        }
        let place: String = ws.flatMap { s.workstreams[$0]?.name } ?? "Inbox"
        return "\(p.title) · \(place)"
    }

    /// The UI check's Claude (-NexusClaudeDemo), in the one sorter's shape: two tasks, an idea and a change for Claude.
    static let demoPlan = """
    {"say": "Two tasks and an idea.", "items": [{"place": "task", "line": "Physics sheet by fri 45m", "subject": "physics-hl"}, {"place": "task", "line": "Call the dentist", "subject": ""}, {"place": "idea", "text": "A CAD app for FTC"}, {"place": "change", "text": "Move the redox worksheet to Monday"}]}
    """
}
