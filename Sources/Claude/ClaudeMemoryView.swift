import SwiftUI
import NexusCore

/// What every Claude remembers about you, on the iPad and iPhone (nexus desktop/src/claude/MemoryCard.tsx, backend claudemem.rs):
/// the topic files in `claude/memory/`, each fact a line. Tap a fact to change it in place, swipe to forget it, add one to a topic
/// or start a new topic, each with Undo. A new fact goes in through the backend's `claudeRemember` (the index and Claude's memory
/// log stay right); a change or a removal rewrites the topic file with that one line changed, so it keeps its place.
/// `only`: one topic as a Brain page (Brain › What Claude knows), else every topic (Settings › Claude › What Claude remembers).
/// Where each fact came from (Dec 14 2026, the laptop's MemoryCard.tsx): a chip beside a fact says where it was learned or how often
/// it was seen again, and opens its sources under it (ClaudeMemory.Source), a web link opening in the browser.
struct ClaudeMemoryView: View {
    @Environment(NexusStore.self) private var store
    var only: String?
    /// the Claude place's Memory tab: Claude's rules (NEXUS.md) on top, as the laptop's Memory
    var rules = false
    @State private var topics: [ClaudeMemory.Topic] = []
    @State private var loaded = false
    @State private var editing: String?
    @State private var draft = ""
    /// a topic's file being added to, or "" for a new topic
    @State private var adding: String?
    @State private var newTopic = ""
    @State private var newFact = ""
    /// the fact whose sources show (`file:line`)
    @State private var opened: String?
    @Environment(\.openURL) private var openURL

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
            if rules {
                Section {
                    NavigationLink { ClaudeRulesView() } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Claude’s rules")
                            Text("NEXUS.md: how this Nexus works, what every Claude here is told first").font(.nx(.caption)).foregroundStyle(Kit.muted)
                        }
                    }
                    .accessibilityIdentifier("claude-rules")
                }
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
            HStack(alignment: .firstTextBaseline) {
                Button { editing = key; draft = f.text } label: {
                    Text(written: f.text, links: false).font(.nx(.body)).foregroundStyle(Kit.ink).multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("mem-fact")
                Button { opened = opened == key ? nil : key } label: { seenChip(f) }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(Self.seenWords(f))
                    .accessibilityIdentifier("mem-seen")
                if let d = f.day { Text(d).font(.nx(.caption)).foregroundStyle(Kit.faint) }
            }
            .swipeActions {
                Button(role: .destructive) { put(t, ClaudeMemory.without(t.text, at: f.at, upto: f.upto), words: "Claude forgot that") } label: { Label("Forget", systemImage: "trash") }
                    .accessibilityIdentifier("mem-forget")
            }
            if opened == key { sources(f) }
        }
    }

    /// each kind of source: its symbol and its words (the laptop's SOURCE_KIND)
    static let kind: [String: (symbol: String, label: String, from: String)] = [
        "told": ("text.bubble", "You told Claude", "you"), "chat": ("sparkles", "Claude chat", "a Claude chat"), "mail": ("envelope", "Email", "an email"),
        "message": ("message", "Message", "a message"), "recording": ("mic", "Recording", "a recording"), "note": ("square.and.pencil", "Note", "a note"),
        "file": ("doc", "File", "a file"), "web": ("globe", "Web page", "a web page"), "other": ("link", "Elsewhere", "elsewhere"),
    ]
    static func kindOf(_ k: String) -> (symbol: String, label: String, from: String) { kind[k] ?? kind["other"]! }

    /// the chip's words: where it came from when once, how often it was seen when more, or that nobody noted it
    static func seenWords(_ f: ClaudeMemory.Fact) -> String {
        switch f.seen {
        case 0: return "source not noted"
        case 1: return "from \(kindOf(f.sources[0].kind).from)"
        default: return "seen \(f.seen) times"
        }
    }

    @ViewBuilder
    private func seenChip(_ f: ClaudeMemory.Fact) -> some View {
        let many = f.seen > 1
        HStack(spacing: 4) {
            if f.seen > 0 { Image(systemName: many ? "clock.arrow.circlepath" : Self.kindOf(f.sources[0].kind).symbol).font(.system(size: 10, weight: .semibold)) }
            Text(Self.seenWords(f)).font(.nx(.caption)).italic(f.seen == 0)
        }
        .foregroundStyle(many ? Theme.accent : (f.seen == 0 ? Kit.faint : Kit.muted))
        .padding(.horizontal, f.seen == 0 ? 0 : 8).padding(.vertical, 3)
        .background(f.seen == 0 ? Color.clear : (many ? Theme.accent.opacity(0.12) : Kit.muted.opacity(0.12)), in: Capsule())
        .fixedSize()
    }

    /// a fact opened up: every source, the first where Claude learned it, each later one a time it saw it again
    @ViewBuilder
    private func sources(_ f: ClaudeMemory.Fact) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if f.sources.isEmpty {
                Text("Claude kept this before it noted where facts came from. If it looks wrong, change it or forget it.")
                    .font(.nx(.footnote)).foregroundStyle(Kit.muted)
            } else {
                Text(f.seen > 1 ? "Seen \(f.seen) times, first \(f.sources[0].day), last \(f.sources[f.sources.count - 1].day)" : "Learned \(f.sources[0].day)")
                    .font(.nx(.caption)).foregroundStyle(Kit.muted)
                ForEach(Array(f.sources.enumerated()), id: \.offset) { i, s in
                    let k = Self.kindOf(s.kind)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Label(k.label, systemImage: k.symbol).font(.nx(.footnote)).foregroundStyle(Kit.muted).frame(width: 150, alignment: .leading)
                        if let r = s.ref, r.hasPrefix("https://") || r.hasPrefix("http://"), let u = URL(string: r) {
                            Button(s.title) { openURL(u) }.buttonStyle(.borderless).font(.nx(.footnote)).lineLimit(1)
                        } else {
                            Text(s.title).font(.nx(.footnote)).foregroundStyle(Kit.ink).lineLimit(1)
                        }
                        Spacer(minLength: 6)
                        Text("\(i == 0 ? "first" : "seen again") · \(s.day)").font(.nx(.caption)).foregroundStyle(Kit.faint)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("mem-source")
                }
            }
        }
        .padding(.leading, 10)
        .overlay(alignment: .leading) { Rectangle().fill(Theme.accent.opacity(0.4)).frame(width: 2) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("mem-sources")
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
                try SharedBackend.shared.call("claudeRemember", [("topic", .string(topic)), ("fact", .string(fact)),
                                                                 ("source", .object([("kind", .string("told")), ("title", .string("You added it in Nexus"))]))], folder: folder)
            }).value
            adding = nil; newTopic = ""; newFact = ""
            load()
            let saved = r["saved"]?.string ?? "", rel = r["file"]?.string ?? "", again = r["again"]?.bool ?? false, source = r["source"]?.string
            store.toast = .init(message: again ? "Claude knew that already: counted as seen again" : "Claude will remember that", action: .init(label: "Undo", testId: "mem-undo") {
                let u = folder.appendingPathComponent(rel)
                if !rel.isEmpty, let now = try? FolderAccess.read(u) {
                    // seen again: only the source line it added under the fact; a new fact: its line and what is under it
                    let lines = now.components(separatedBy: "\n")
                    if let f = ClaudeMemory.facts(now).facts.first(where: { lines[$0.at] == saved }) {
                        if !again {
                            try? FolderAccess.write(u, ClaudeMemory.without(now, at: f.at, upto: f.upto))
                        } else if let source, let i = (f.at + 1 ..< f.upto).last(where: { lines[$0] == source }) {
                            try? FolderAccess.write(u, ClaudeMemory.without(now, at: i, upto: i + 1))
                        }
                    }
                }
                load()
            })
        } catch {
            store.toast = .init(message: "Could not save that: \(error.localizedDescription)")
        }
    }
}
