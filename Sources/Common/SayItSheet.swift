import SwiftUI
import NexusCore

/// "Say it" on the iPad and iPhone (the laptop's dock pill): talk (Apple's speech recognition, on the device when it can) or type a
/// few things at once, then one call to Claude files them: each task in capture words under its subject, each loose thought into
/// Ideas, and anything else (a question, a change to what's there) shown back. Rules and prompt: NexusCore SayIt (as the laptop).
/// Opened from Go anywhere (its mic, or "Say it").
struct SayItSheet: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var said = ""
    @State private var listener: Listener?
    @State private var listening = false
    @State private var working = false
    @State private var plan: SayIt.Plan?
    @State private var added: [String] = []
    @State private var problem: String?
    /// What filing changed, file by file (nil before: the file was made), so one Undo takes it all back.
    @State private var undo: [FileBefore] = []
    @State private var undone: String?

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
                        Button { Task { await toggleMic() } } label: {
                            Label(listening ? "Stop" : "Talk", systemImage: listening ? "stop.circle.fill" : "mic.circle.fill")
                                .font(.nx(.body, .semibold))
                        }
                        .buttonStyle(.bordered)
                        .tint(listening ? Theme.late : Theme.accent)
                        .accessibilityIdentifier("sayit-mic")
                        Spacer()
                        if working { ProgressView().controlSize(.small) }
                        Button("File them") { Task { await file() } }
                            .buttonStyle(.borderedProminent)
                            .disabled(working || listening || said.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            .accessibilityIdentifier("sayit-file")
                    }
                } footer: {
                    Text("Claude makes each thing to do a task under its subject and each maybe an idea. Nothing else changes.")
                }
                if let problem {
                    Section { Text(problem).foregroundStyle(Theme.late) }
                }
                if let plan {
                    Section {
                        if !plan.say.isEmpty { Text(plan.say).font(.nx(.callout)).foregroundStyle(Kit.muted) }
                        ForEach(added, id: \.self) { a in
                            Label(a, systemImage: a.hasPrefix("Idea: ") ? "lightbulb" : "checkmark.circle")
                                .accessibilityIdentifier("sayit-added")
                        }
                        if !undo.isEmpty {
                            Button { takeBack() } label: { Label("Undo all of it", systemImage: "arrow.uturn.backward") }
                                .accessibilityIdentifier("sayit-undo")
                        }
                        if let undone {
                            Text(undone).font(.nx(.callout)).foregroundStyle(Kit.muted).accessibilityIdentifier("sayit-undone")
                        }
                        if !plan.rest.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Not filed").font(.nx(.caption, .semibold)).foregroundStyle(Kit.muted)
                                Text(plan.rest)
                                Button("Ask Claude about it") {
                                    let rest = plan.rest
                                    dismiss()
                                    ClaudeChatSession.open(looking: nil, draft: rest)
                                }
                                .buttonStyle(.borderless)
                            }
                        }
                    } header: { Text("Filed") }
                }
            }
            .navigationTitle("Say it")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(added.isEmpty ? "Cancel" : "Done") { stopMic(); dismiss() } }
            }
        }
        .onDisappear { stopMic() }
    }

    // MARK: listening

    private func toggleMic() async {
        if listening {
            guard let l = listener else { return }
            listening = false
            let text = await l.stop()
            if !text.isEmpty { said = text }
            return
        }
        if let why = await Listener.ask() { problem = why; return }
        let l = Listener()
        let before = said.trimmingCharacters(in: .whitespacesAndNewlines)
        l.onPartial = { t in said = before.isEmpty ? t : before + " " + t }
        if let why = l.start() { problem = why; return }
        listener = l
        listening = true
        problem = nil
    }

    private func stopMic() {
        if listening { listener?.cancel() }
        listening = false
    }

    // MARK: filing

    private func file() async {
        let words = said.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return }
        // the keyboard goes, so what was filed shows under it
        typing = false
        working = true
        defer { working = false }
        let s = store.snapshot
        var subjects: [(id: String, name: String)] = []
        for g in s.groups {
            for w in s.workstreams(in: g) where !w.finished && w.kind != "school" { subjects.append((id: w.id, name: w.name)) }
        }
        let prompt = SayIt.prompt(said: words, today: store.today, subjects: subjects)
        let reply: String
        do {
            if ClaudeDemo.active {
                try? await Task.sleep(for: .milliseconds(500))
                reply = Self.demoReply
            } else {
                reply = try await BackendClaude.ask(system: SayIt.system, content: [.text(prompt)], model: "sonnet", maxTokens: 2048).0
            }
        } catch {
            problem = "Claude couldn't file them: \(error.localizedDescription)"
            return
        }
        guard let p = SayIt.read(reply) else { problem = "Claude's answer couldn't be read. Try again."; return }
        problem = nil
        let files = Self.touchable(store.snapshot)
        let before = files.map { (f: String) -> String? in try? FolderAccess.read(store.folder.appendingPathComponent(f)) }
        var out: [String] = []
        for t in p.tasks {
            if let a = addTask(t) { out.append(a) }
        }
        for i in p.ideas where IdeasFile.add(i, store: store) { out.append("Idea: " + i) }
        added = out
        plan = p
        said = ""
        undone = nil
        undo = zip(files, before).compactMap { f, b in
            guard let a = try? FolderAccess.read(store.folder.appendingPathComponent(f)), a != b else { return nil }
            return FileBefore(file: f, before: b, after: a)
        }
    }

    /// The files filing can change: the Inbox, every list of tasks, Ideas.
    static func touchable(_ s: Snapshot) -> [String] {
        ["inbox.yaml", Ideas.file] + s.workstreams.values.map(\.tasksFile).sorted()
    }

    /// Take back everything Say it filed: each file as it was, unless it changed again since (then it is left, and said so).
    private func takeBack() {
        var left: [String] = []
        let files = undo.map(\.file)
        for k in undo {
            let url = store.folder.appendingPathComponent(k.file)
            guard (try? FolderAccess.read(url)) == k.after else { left.append(k.file); continue }
            if let b = k.before { try? FolderAccess.write(url, b) } else { try? FileManager.default.removeItem(at: url) }
        }
        undo = []
        added = []
        undone = left.isEmpty ? "Undone. Nothing Say it filed is left." : "Undone, except \(left.joined(separator: ", ")), which changed since."
        store.reload()
        store.didWrite(listChanged: true, touched: files)
    }

    /// One task as the capture sheet adds it, under the subject Claude named (else where its words land).
    private func addTask(_ t: SayIt.Todo) -> String? { Self.addTask(t, store: store) }

    /// The same, for the evening check-in (EveningCheckIn.swift), which files what you said you'd do tomorrow.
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

    /// The UI check's Claude (-NexusClaudeDemo): two tasks and an idea.
    static let demoReply = """
    {"say": "Two tasks and an idea.", "tasks": [{"line": "Physics sheet by fri 45m", "subject": "physics-hl"}, {"line": "Call the dentist", "subject": ""}], "ideas": ["A CAD app for FTC"], "rest": "Move the redox worksheet to Monday"}
    """
}
