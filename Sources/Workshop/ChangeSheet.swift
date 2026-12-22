import SwiftUI
import NexusCore

/// A part Claude makes differently (the laptop's workshop/Changes.tsx): he says what he wants, a Claude chat with Nexus connected makes
/// it, and here he sees the part before and after, one over the other, and keeps it or not. Keeping it never prints anything. The sheet
/// closes on his answer, so the Undo bar is in sight under it.
struct ChangeSheet: View {
    enum Subject: Identifiable {
        case ask(Workshop.Part), look(Workshop.Change)
        var id: String {
            switch self {
            case .ask(let p): return "ask-" + p.id
            case .look(let c): return c.id
            }
        }
    }
    enum Side: Hashable { case before, both, after }

    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let subject: Subject
    let build: Workshop.Build?
    /// sends his answer; false: it was refused (the page says why)
    let send: ([(String, JSONValue)]) async -> Bool

    @State private var words = ""
    @State private var busy = false
    @State private var side = Side.both
    @State private var model: Model3D?
    @State private var measured: (before: String?, after: String?) = (nil, nil)
    @State private var problem: String?
    @FocusState private var typing: Bool

    var body: some View {
        NavigationStack {
            content
                .background(Kit.page)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() }.accessibilityIdentifier("change-close") } }
        }
    }

    private var title: String {
        switch subject {
        case .ask: return "What should change?"
        case .look(let c): return c.name
        }
    }

    @ViewBuilder private var content: some View {
        switch subject {
        case .ask(let p): ask(p)
        case .look(let c): look(c)
        }
    }

    // MARK: asking

    private func ask(_ p: Workshop.Part) -> some View {
        let clean = words.trimmingCharacters(in: .whitespacesAndNewlines)
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("\(p.name). Say it as you would to a person: thicker here, a longer slot, room for a bigger bolt.")
                    .font(.nx(.callout)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
                TextField("What should be different", text: $words, axis: .vertical).lineLimit(3...8).textFieldStyle(.kit).focused($typing)
                    .accessibilityIdentifier("change-words")
                Button("Ask for it") {
                    let row: [(String, JSONValue)] = [("part", .string(p.id)), ("ask", .string(clean))]
                    answer([("change", .object(row))])
                }
                .mainButton().disabled(clean.isEmpty || busy).accessibilityIdentifier("change-save")
            }
            .padding(20)
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .onAppear { typing = true }
    }

    // MARK: before and after

    private func look(_ c: Workshop.Change) -> some View {
        VStack(spacing: 0) {
            if c.after != nil { stage(c) }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    facts(c)
                    end(c)
                }
                .padding(20)
                .frame(maxWidth: 640, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
        }
        .task(id: c.id) { await load(c) }
    }

    @ViewBuilder private func stage(_ c: Workshop.Change) -> some View {
        if let model {
            let old = names(model, old: true), new = names(model, old: false)
            let both = !old.isEmpty && side == .both
            // both at once: two sheets of glass, so what was added and what was taken away show alike
            let away: Set<String> = old.isEmpty || both ? [] : (side == .before ? new : old)
            let solid: Set<String>? = both ? [] : nil
            ModelView(model: model, hidden: away, focus: solid, faint: 0.42, tints: violet(old))
                .frame(minHeight: 220)
                .overlay(alignment: .bottomLeading) { if both { legend.padding(14) } }
            if !old.isEmpty {
                KitSwitch(items: [(Side.before, "Before"), (.both, "Both"), (.after, "After")], selection: $side)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("change-look")
                    .padding(.vertical, 10)
            }
        } else if let problem {
            ProblemNote(what: "The 3D shape did not open.", safe: "Its file is unchanged.", details: problem) { Task { await load(c) } }.padding(16)
        } else {
            LoadingNote(what: "Opening the part", page: true).frame(minHeight: 220)
        }
    }

    private var legend: some View {
        HStack(spacing: 5) {
            Circle().fill(Color(uiColor: PartDot.tint(.ordered))).frame(width: 9, height: 9)
            Text("Old shape").font(.nx(.caption)).foregroundStyle(Kit.muted)
        }
        .padding(.horizontal, 12).padding(.vertical, 7)
        .background(Kit.rests, in: Capsule())
        .accessibilityElement(children: .combine)
    }

    private func names(_ m: Model3D, old: Bool) -> Set<String> { Set(m.parts.map(\.name).filter { $0.hasPrefix(Model3D.over) == old }) }
    private func violet(_ old: Set<String>) -> [String: UIColor] {
        var out: [String: UIColor] = [:]
        for n in old { out[n] = PartDot.tint(.ordered) }
        return out
    }

    private func facts(_ c: Workshop.Change) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            fact("Asked") { Text(c.ask).foregroundStyle(Kit.ink) }
            if !c.did.isEmpty { fact("Changed") { Text(c.did).foregroundStyle(Kit.ink) } }
            if c.state != .asked {
                ForEach(c.facts(measuredBefore: measured.before, measuredAfter: measured.after)) { f in
                    fact(f.name) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Before: \(f.was)").foregroundStyle(Kit.muted)
                            Text("After: \(f.now)").foregroundStyle(Kit.ink)
                        }
                    }
                }
            }
            if !c.files.isEmpty { fact(c.files.count > 1 ? "New files" : "New file") { Text(c.files.map(\.name).joined(separator: "\n")).foregroundStyle(Kit.ink) } }
        }
        .font(.nx(.callout))
    }

    private func fact<V: View>(_ name: String, @ViewBuilder _ value: () -> V) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(name).foregroundStyle(Kit.muted).frame(width: 84, alignment: .leading)
            value().fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private func note(_ words: String) -> some View {
        Text(words).font(.nx(.footnote)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private func end(_ c: Workshop.Change) -> some View {
        let part = build?.part(c.part)
        switch c.state {
        case .asked:
            note("Saved with the build. A Claude chat that has Nexus connected can make it: open one here, or tell any of them to do your Workshop changes. It comes back as a before and after.")
            HStack(spacing: 10) {
                Button { chat(c) } label: { Label("Open a chat for it", systemImage: "sparkles") }.buttonStyle(KitButtonStyle(kind: .claude)).accessibilityIdentifier("change-claude")
                Button("Take it back") { answer([("change", .object([("id", .string(c.id))])), ("remove", .bool(true))]) }
                    .buttonStyle(KitButtonStyle(kind: .plain)).accessibilityIdentifier("change-remove")
            }
        case .made:
            if let part, part.ready > 0, part.how != .buy {
                note("You have \(Workshop.figure(part.ready)) of the old shape. If you keep this, the part has to be made again.")
            }
            HStack(spacing: 10) {
                Button("Keep it") { act("keep", c) }.buttonStyle(KitButtonStyle(kind: .primary)).disabled(busy).accessibilityIdentifier("change-keep")
                Button("Not this one") { act("drop", c) }.buttonStyle(KitButtonStyle(kind: .plain)).disabled(busy).accessibilityIdentifier("change-drop")
            }
        case .kept:
            note("Kept. The part uses the new files now.")
        case .dropped:
            note("Turned down. The part is as it was.")
        }
    }

    // MARK: what he answers

    private func act(_ what: String, _ c: Workshop.Change) {
        answer([("change", .object([("id", .string(c.id))])), ("act", .string(what))])
    }

    private func answer(_ args: [(String, JSONValue)]) {
        busy = true
        Task {
            _ = await send(args)
            busy = false
            dismiss()
        }
    }

    private func chat(_ c: Workshop.Change) {
        var u = URLComponents(string: "https://claude.ai/new")
        u?.queryItems = [URLQueryItem(name: "q", value: c.brief(build: build?.name ?? ""))]
        if let url = u?.url { openURL(url) }
    }

    // MARK: the two shapes

    private func load(_ c: Workshop.Change) async {
        guard let after = c.after else { return }
        problem = nil
        let folder = store.folder
        let old = c.before
        do {
            let r = try await Task.detached(priority: .userInitiated) { () throws -> (Model3D, Model3D?) in
                func read(_ rel: String) throws -> Model3D {
                    let url = folder.appendingPathComponent(rel)
                    return try Model3D.read(try Data(contentsOf: url, options: .mappedIfSafe), name: url.lastPathComponent)
                }
                return (try read(after), try old.map { try read($0) })
            }.value
            // a shape in one piece is measured; of several, the parts list's size stands
            measured = (r.1.flatMap { ChangeSheet.size($0) }, ChangeSheet.size(r.0))
            model = r.1.map { r.0.over($0) } ?? r.0
        } catch {
            problem = (error as? Model3D.Failure)?.description ?? error.localizedDescription
        }
    }

    private static func size(_ m: Model3D) -> String? { m.parts.count == 1 ? BedFit.dims(m.parts[0].size) : nil }
}
