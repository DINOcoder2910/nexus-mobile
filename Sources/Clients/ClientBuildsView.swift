import NexusCore
import SwiftUI

/// Builds: what a client's co-developers made (nexus docs/co-developers.md, the laptop's `desktop/src/clients/builds`). Who is starting
/// something at the top, then the features, the ones with something new first; one opened shows everyone's build of it, and a change opens
/// into its code. A wide window has the features beside the open one. Looking is all it does: taking parts, answering and what they get are the
/// laptop's.
struct ClientBuildsView: View {
    let client: String
    let person: String?
    /// the feature to open at first, or a build in it
    let first: String?
    let pushed: Bool
    let go: (ClientPage) -> Void

    @Environment(NexusStore.self) private var store
    @State private var lib = ClientsLibrary.shared
    @State private var model: ClientBuildsModel
    /// the feature opened: beside the features, in their place, or pushed
    @State private var open: String?
    @State private var code: ClientCodeAt?
    @State private var width: CGFloat = 0

    init(client: String, person: String?, first: String?, pushed: Bool, go: @escaping (ClientPage) -> Void) {
        self.client = client
        self.person = person
        self.first = first
        self.pushed = pushed
        self.go = go
        _model = State(initialValue: ClientBuildsModel(client: client, person: person))
        _open = State(initialValue: pushed ? nil : first)
    }

    private var wide: Bool { width >= 640 }

    var body: some View {
        Group {
            if pushed, model.feature(first) != nil, let first {
                ClientFeaturePage(model: model, feature: first)
            } else if model.builds == nil {
                waiting
            } else if pushed {
                features.modifier(ClientBar(pushed: true, title: "Builds"))
                    .navigationDestination(item: $open) { id in ClientFeaturePage(model: model, feature: id) }
            } else {
                beside
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Kit.page)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .modifier(ReadsBuilds(model: model))
        .onChange(of: model.features.map(\.id)) { settle() }
        .onChange(of: wide) { settle() }
    }

    /// Beside the features one is always open; it stays the one he has when something new comes in.
    private func settle() {
        guard !pushed, wide, model.feature(open) == nil else { return }
        open = model.features.first?.id
    }

    @ViewBuilder private var waiting: some View {
        Group {
            if let problem = lib.problem {
                ProblemNote(what: "The builds couldn't be read.", safe: "What they sent is kept.", details: problem, action: { Task { await lib.load(store.folder) } })
                    .padding(16).frame(maxHeight: .infinity, alignment: .top)
            } else if model.gone {
                EmptyNote(title: "This client isn't in your list any more", icon: "briefcase").frame(maxHeight: .infinity)
            } else {
                LoadingNote(what: "Reading what they built", page: true)
            }
        }
        .modifier(ClientBar(pushed: pushed, title: "Builds"))
    }

    // MARK: beside the list (the iPad)

    @ViewBuilder private var beside: some View {
        if wide, !model.features.isEmpty {
            HStack(spacing: 0) {
                features.frame(width: width >= 860 ? 320 : 270)
                Rectangle().fill(Kit.line).frame(width: 1).ignoresSafeArea(edges: .bottom)
                Group {
                    if let f = model.feature(open) { opened(f, back: nil) } else { Kit.page }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else if let f = model.feature(open) {
            opened(f, back: { open = nil })
        } else {
            features
        }
    }

    @ViewBuilder private func opened(_ f: ClientBuildFeature, back: (() -> Void)?) -> some View {
        if let code, f.builds.contains(where: { $0.person == code.person && $0.key == code.key }) {
            VStack(spacing: 0) {
                backBar(f.name) { self.code = nil }
                ClientCodeView(model: model, at: code).id(code)
            }
        } else {
            VStack(spacing: 0) {
                if let back { backBar("Builds", back) }
                ClientFeatureView(model: model, feature: f, titled: true, onCode: { code = $0 }, onChat: { go(.person(client: client, person: $0)) }).id(f.id)
            }
        }
    }

    private func backBar(_ to: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) { Label(to, systemImage: "chevron.left").lineLimit(1) }
            .buttonStyle(KitButtonStyle(kind: .plain, small: true))
            .keyboardShortcut(.cancelAction)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8).padding(.top, 8)
            .accessibilityIdentifier("client-builds-back")
    }

    // MARK: the features

    private var features: some View {
        List {
            PageHead(title: pushed ? nil : "Builds", sub: about).bareRow()
            if !pushed, let person {
                Button { go(.person(client: client, person: person)) } label: { Label("Chat", systemImage: "bubble.left") }
                    .buttonStyle(KitButtonStyle(small: true))
                    .padding(.horizontal, 16).padding(.vertical, 4)
                    .bareRow()
                    .accessibilityIdentifier("client-builds-chat")
            }
            ForEach(model.starting) { b in notice(b).bareRow() }
            if model.features.isEmpty {
                EmptyNote(title: person == nil ? "Nothing sent yet" : "\(who) hasn't sent anything yet", detail: "What they build shows here, one change at a time.", icon: "terminal").bareRow()
            } else {
                Section {
                    ForEach(model.features) { f in
                        let on: Bool = !pushed && wide && model.feature(open)?.id == f.id
                        Button { code = nil; open = f.id } label: { row(f) }
                            .buttonStyle(.plain)
                            .listRowBackground(on ? Kit.selected : Kit.rests)
                            .accessibilityAddTraits(on ? .isSelected : [])
                            .accessibilityIdentifier("client-feature-\(f.feature ?? f.own)")
                    }
                } footer: {
                    Text("On your laptop you can put parts into Nexus, ask for a change, or change what they build with.")
                        .accessibilityIdentifier("client-builds-laptop")
                }
            }
        }
        .contentMargins(.bottom, 80, for: .scrollContent)
        .refreshable { await lib.load(store.folder) }
    }

    private var who: String {
        guard let person, let p = lib.list?[client]?.people.first(where: { $0.id == person }) else { return "They" }
        return BuildWords.first(p.name)
    }

    private var about: String {
        if person != nil { return "What \(who) built" }
        guard let c = lib.list?[client] else { return "" }
        return "What people built for \(c.appName)"
    }

    /// "Sam is starting: one tap a day for how it went."
    private func notice(_ b: ClientBuild) -> some View {
        let name = Text("\(BuildWords.first(b.personName)) is starting: ").font(.nx(.subheadline, .semibold))
        let what = Text(BuildWords.inside(b.about.isEmpty ? b.name : b.about) + ".").font(.nx(.subheadline))
        return HStack(alignment: .firstTextBaseline, spacing: 10) {
            (name + what).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("client-starting")
            if store.snapshot.readOnlyReason == nil {
                Button("OK") { Task { await model.ok(b, store) } }.buttonStyle(KitButtonStyle(kind: .plain, small: true))
                    .accessibilityLabel("OK, \(BuildWords.first(b.personName)) is starting \(b.name)")
                    .accessibilityIdentifier("client-starting-ok")
            }
        }
        .padding(.leading, 14).padding(.trailing, 4).padding(.vertical, 8)
        .background(Kit.accentWash, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
        .padding(.vertical, 4)
    }

    private func row(_ f: ClientBuildFeature) -> some View {
        let changes = f.builds.flatMap(\.changes)
        let n: Int = f.builds.filter { model.isNew($0) }.count
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                FlowRow(spacing: 8) {
                    Text(f.name).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink)
                    if f.isNew { Chip(text: "New feature", color: Theme.accent) }
                }
                Text(BuildWords.names(f.builds.map(\.personName))).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                Text(stands(changes)).font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 4)
            if n > 0 { ClientCount(n: n, words: "new") }
            Image(systemName: "chevron.right").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.faint).accessibilityHidden(true)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }

    /// "1 of 3 in Nexus"
    private func stands(_ changes: [ClientBuildChange]) -> String {
        if changes.isEmpty { return "Starting" }
        let taken: Int = changes.filter { $0.state == .taken }.count
        return taken > 0 ? "\(taken) of \(changes.count) in Nexus" : BuildWords.many(changes.count, "change")
    }
}
