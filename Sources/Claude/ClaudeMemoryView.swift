import SwiftUI
import NexusCore

/// What every Claude remembers about you, on the iPad and iPhone (nexus desktop/src/claude/MemoryCard.tsx, backend claudemem.rs):
/// the topic files in `claude/memory/`, each fact a line. Tap a fact to change it in place, swipe to forget it, add one to a topic
/// or start a new topic, each with Undo. A new fact goes in through the backend's `claudeRemember` (the index and Claude's memory
/// log stay right); a change or a removal rewrites the topic file with that one line changed, so it keeps its place.
/// `only`: one topic as a Brain page (Brain › What Claude knows), else every topic (Settings › Claude › What Claude remembers).
struct ClaudeMemoryView: View {
    @Environment(NexusStore.self) private var store
    var only: String?
    @State private var topics: [ClaudeMemory.Topic] = []
    @State private var loaded = false
    @State private var editing: String?
    @State private var draft = ""
    /// a topic's file being added to, or "" for a new topic
    @State private var adding: String?
    @State private var newTopic = ""
    @State private var newFact = ""

    private var shown: [ClaudeMemory.Topic] { only.map { o in topics.filter { $0.name == o } } ?? topics }

    var body: some View {
        List {
            Section {
                Text(only == nil ? "Every Claude of yours reads these: the Claude panel, Claude Duet, Claude Code. Tap a line to change it; swipe to forget it."
                     : "What every Claude of yours remembers about this. Tap a line to change it; swipe to forget it.")
                    .font(.nx(.callout)).foregroundStyle(Kit.muted)
                if only == nil {
                    Button { adding = ""; newTopic = ""; newFact = "" } label: { Label("New topic", systemImage: "plus") }
                        .accessibilityIdentifier("mem-new-topic")
                }
                if adding == "" { addForm("") }
            }
            if loaded && shown.isEmpty {
                Text(only == nil ? "Nothing yet. Claude keeps lasting facts here when you tell it something worth remembering, or press New topic."
                     : "Claude doesn't remember anything under this topic now.")
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("mem-none")
            }
            ForEach(shown) { t in
                Section {
                    ForEach(t.facts, id: \.at) { f in factRow(t, f) }
                    if adding == t.name { addForm(t.name) }
                } header: {
                    HStack {
                        Text(t.title).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink).textCase(nil)
                        Spacer()
                        Button { adding = t.name; newFact = ""; newTopic = "" } label: { Image(systemName: "plus") }
                            .accessibilityLabel("Add to \(t.title)")
                            .accessibilityIdentifier("mem-add")
                        if only == nil {
                            NavigationLink { ClaudeMemoryView(only: t.name) } label: { Image(systemName: "arrow.up.right") }
                                .accessibilityLabel("Open its Brain page")
                        }
                    }
                }
                .accessibilityIdentifier("mem-topic")
            }
        }
        .navigationTitle(only.flatMap { o in topics.first { $0.name == o }?.title } ?? "What Claude remembers")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier(only == nil ? "set-claude-memory" : "brain-memory-page")
        .task(id: store.snapshot.loadedAt) { load() }
    }

    @ViewBuilder
    private func factRow(_ t: ClaudeMemory.Topic, _ f: ClaudeMemory.Fact) -> some View {
        let key = "\(t.name):\(f.at)"
        if editing == key {
            TextField("What Claude should remember", text: $draft)
                .onSubmit { saveEdit(t, f) }
                .submitLabel(.done)
                .accessibilityIdentifier("mem-fact-input")
        } else {
            Button { editing = key; draft = f.text } label: {
                HStack(alignment: .firstTextBaseline) {
                    Text(f.text).font(.nx(.body)).foregroundStyle(Kit.ink).multilineTextAlignment(.leading)
                    Spacer(minLength: 8)
                    if let d = f.day { Text(d).font(.nx(.caption)).foregroundStyle(Kit.faint) }
                }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("mem-fact")
            .swipeActions {
                Button(role: .destructive) { put(t, ClaudeMemory.lineSet(t.text, at: f.at, to: nil), words: "Claude forgot that") } label: { Label("Forget", systemImage: "trash") }
                    .accessibilityIdentifier("mem-forget")
            }
        }
    }

    @ViewBuilder
    private func addForm(_ file: String) -> some View {
        if file.isEmpty {
            TextField("Topic (School, Study habits…)", text: $newTopic).accessibilityIdentifier("mem-add-topic")
        }
        TextField("What Claude should remember", text: $newFact)
            .onSubmit { Task { await add() } }
            .accessibilityIdentifier("mem-add-fact")
        HStack {
            Button("Cancel") { adding = nil }.buttonStyle(.borderless)
            Spacer()
            Button("Remember") { Task { await add() } }
                .buttonStyle(.borderless).bold()
                .disabled(newFact.trimmingCharacters(in: .whitespaces).isEmpty || (file.isEmpty && newTopic.trimmingCharacters(in: .whitespaces).isEmpty))
                .accessibilityIdentifier("mem-add-save")
        }
    }

    private func load() {
        topics = ClaudeMemory.topics(in: store.folder)
        loaded = true
    }

    private func url(_ name: String) -> URL { store.folder.appendingPathComponent(ClaudeMemory.dir).appendingPathComponent(name) }

    /// one topic file written again; Undo writes it back as it was
    private func put(_ t: ClaudeMemory.Topic, _ text: String, words: String) {
        do {
            try FolderAccess.write(url(t.name), text)
            load()
            store.toast = .init(message: words, action: .init(label: "Undo", testId: "mem-undo") {
                try? FolderAccess.write(url(t.name), t.text)
                load()
            })
        } catch {
            store.toast = .init(message: "Could not save that: \(error.localizedDescription)")
        }
    }

    private func saveEdit(_ t: ClaudeMemory.Topic, _ f: ClaudeMemory.Fact) {
        let text = draft.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        editing = nil
        guard !text.isEmpty, text != f.text else { return }
        put(t, ClaudeMemory.lineSet(t.text, at: f.at, to: ClaudeMemory.line(text, day: store.today)), words: "Changed what Claude remembers")
    }

    private func add() async {
        let file = adding ?? ""
        let topic = newTopic.trimmingCharacters(in: .whitespaces).isEmpty ? String(file.dropLast(file.hasSuffix(".md") ? 3 : 0)) : newTopic.trimmingCharacters(in: .whitespaces)
        let fact = newFact.trimmingCharacters(in: .whitespaces)
        guard !topic.isEmpty, !fact.isEmpty else { return }
        let folder = store.folder
        do {
            let r = try await Task.detached(priority: .userInitiated, operation: {
                try SharedBackend.shared.call("claudeRemember", [("topic", .string(topic)), ("fact", .string(fact))], folder: folder)
            }).value
            adding = nil; newTopic = ""; newFact = ""
            load()
            let saved = r["saved"]?.string ?? "", rel = r["file"]?.string ?? ""
            store.toast = .init(message: "Claude will remember that", action: .init(label: "Undo", testId: "mem-undo") {
                let u = folder.appendingPathComponent(rel)
                if !rel.isEmpty, let now = try? FolderAccess.read(u) {
                    try? FolderAccess.write(u, now.components(separatedBy: "\n").filter { $0 != saved }.joined(separator: "\n"))
                }
                load()
            })
        } catch {
            store.toast = .init(message: "Could not save that: \(error.localizedDescription)")
        }
    }
}
