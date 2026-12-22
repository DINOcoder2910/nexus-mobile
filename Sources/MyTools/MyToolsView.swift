import SwiftUI
import NexusCore

/// Your tools on the iPad and iPhone, as the laptop's (nexus desktop/src/mytools/MyTools.tsx): he says what small tool he wants and
/// Claude makes it, a page that works on his real tasks, exams and hours. This is the place: the box to ask in, ideas to start from,
/// and every tool, made here or on another device.
struct MyToolsView: View {
    let go: (Screen) -> Void
    @Environment(NexusStore.self) private var store
    private var tools: MyTools { .shared }
    @State private var text = ""
    @State private var rename: MyTool?

    private var busy: Bool { tools.making?.going == true }
    private var mine: MyTools.Making? { tools.making.flatMap { $0.of == nil ? $0 : nil } }

    var body: some View {
        List {
            Section {
                if let m = mine, m.going {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(m.ask).font(.nx(.body)).foregroundStyle(Kit.ink)
                        LoadingNote(what: m.step, claude: true, since: m.since, onStop: { tools.stop() }, now: true)
                    }
                    .padding(.vertical, 4)
                } else {
                    MyToolAsk(hint: "I want a tool that…", button: "Make it", id: "mytools-ask", busy: busy, text: $text) { send($0) }
                }
            } footer: {
                if mine?.going != true { Text("Say what small tool you want. Claude makes it and it works on your own tasks, exams and hours.").font(.nx(.caption)) }
            }
            if let e = mine?.error {
                Section {
                    ProblemNote(what: "Claude didn’t finish that tool.", safe: "What you asked for is back in the box.", details: e, id: "mytools-problem") { send(text.isEmpty ? mine?.ask ?? "" : text) }.bareRow()
                }
            }
            if let p = tools.problem { Section { ProblemNote(what: "Your tools did not open.", details: p).bareRow() } }
            if !tools.list.isEmpty {
                Section {
                    ForEach(tools.list) { t in row(t) }
                } header: { SectionTitle(title: "Made for you") }
            }
            if tools.loaded, tools.problem == nil, tools.list.count < 3, !busy {
                Section {
                    ForEach(Array(MyTool.ideas.enumerated()), id: \.offset) { i, idea in
                        Button { text = idea } label: {
                            Text(idea).font(.nx(.callout)).foregroundStyle(Kit.ink).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("mytools-idea-\(i)")
                    }
                } header: { SectionTitle(title: tools.list.isEmpty ? "To start with" : "More to try") }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Your tools")
        .task(id: tools.version) { await tools.load(store) }
        .refreshable { await tools.load(store) }
        .onAppear { tools.onMade = { go(.mytools($0)) } }
        .onDisappear { tools.onMade = nil }
        .onChange(of: tools.making?.error) { _, e in
            // what he asked comes back into the box when it didn't work, to send again or change
            if e != nil, text.isEmpty, let m = mine { text = m.ask }
        }
        .modifier(MyToolRename(tool: $rename))
    }

    private func send(_ t: String) {
        text = ""
        tools.clear()
        tools.make(store, of: nil, ask: t)
    }

    private func row(_ t: MyTool) -> some View {
        Button { go(.mytools(t.id)) } label: {
            HStack(spacing: 14) {
                Image(systemName: t.symbol).font(.system(size: 19, weight: .medium)).foregroundStyle(Theme.accent).frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(t.name).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink)
                    if !t.about.isEmpty { Text(t.about).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(2) }
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Kit.faint)
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("mytool-row-\(t.id)")
        .contextMenu { MyToolMenu(tool: t, rename: $rename) }
        .swipeActions {
            Button("Remove", role: .destructive) { MyToolMenu.remove(t, store) }
            Button("Rename") { rename = t }
        }
    }
}

/// Where he says what he wants.
struct MyToolAsk: View {
    let hint: String
    let button: String
    let id: String
    var busy: Bool
    @Binding var text: String
    let send: (String) -> Void
    @FocusState private var typing: Bool

    private var said: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField(hint, text: $text, axis: .vertical)
                .lineLimit(2...8)
                .font(.nx(.body))
                .submitLabel(.send)
                .focused($typing)
                .onChange(of: text) { _, now in
                    // Return sends (a box this tall takes it as a new line)
                    if now.hasSuffix("\n") {
                        text = String(now.dropLast())
                        press()
                    }
                }
                .accessibilityIdentifier(id)
            Button(button) { press() }
                .buttonStyle(KitButtonStyle(kind: .primary, small: true))
                .disabled(busy || said.isEmpty)
                .accessibilityIdentifier("\(id)-send")
        }
        .padding(.vertical, 4)
    }

    private func press() {
        let t = said
        guard !t.isEmpty, !busy else { return }
        typing = false
        send(t)
    }
}

/// What a tool's ⋯ and a long press on its row offer.
struct MyToolMenu: View {
    let tool: MyTool
    @Binding var rename: MyTool?
    var removed: () -> Void = {}
    @Environment(NexusStore.self) private var store

    var body: some View {
        Button { rename = tool } label: { Label("Rename…", systemImage: "pencil") }.accessibilityIdentifier("mytool-rename")
        Button(role: .destructive) { Self.remove(tool, store, then: removed) } label: { Label("Remove", systemImage: "trash") }.accessibilityIdentifier("mytool-remove")
    }

    static func remove(_ t: MyTool, _ store: NexusStore, then: @escaping () -> Void = {}) {
        Task { @MainActor in if await MyTools.shared.set(store, t.id, "myToolSet", [("gone", .bool(true))]) { then() } }
    }
}

struct MyToolRename: ViewModifier {
    @Binding var tool: MyTool?
    @Environment(NexusStore.self) private var store
    @State private var name = ""

    func body(content: Content) -> some View {
        content
            .onChange(of: tool) { _, t in if let t { name = t.name } }
            .alert("Rename this tool", isPresented: Binding(get: { tool != nil }, set: { if !$0 { tool = nil } })) {
                TextField("Name", text: $name)
                Button("Rename") {
                    let to = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard let t = tool, !to.isEmpty, to != t.name else { return }
                    Task { @MainActor in await MyTools.shared.set(store, t.id, "myToolSet", [("name", .string(to))]) }
                }
                Button("Cancel", role: .cancel) {}
            }
    }
}
