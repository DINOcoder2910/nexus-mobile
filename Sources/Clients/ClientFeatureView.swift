import NexusCore
import QuickLook
import SwiftUI

/// One feature on the iPhone, a page of its own; a change's code and a co-developer's chat come over it.
struct ClientFeaturePage: View {
    let model: ClientBuildsModel
    let feature: String

    private enum Next: Hashable { case code(ClientCodeAt), page(ClientPage) }
    @State private var next: Next?

    var body: some View {
        Group {
            if let f = model.feature(feature) {
                ClientFeatureView(model: model, feature: f, titled: false, onCode: { next = .code($0) }, onChat: { next = .page(.person(client: model.client, person: $0)) })
            } else {
                EmptyNote(title: "This build isn't here any more", icon: "terminal").frame(maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Kit.page)
        .modifier(ClientBar(pushed: true, title: model.feature(feature)?.name ?? "Builds"))
        .navigationDestination(item: $next) { n in
            switch n {
            case .code(let at): ClientCodeView(model: model, at: at).modifier(ClientBar(pushed: true, title: "Code"))
            case .page(let p): ClientPageView(page: p, pushed: true, go: { next = .page($0) }).id(p)
            }
        }
        .modifier(ReadsBuilds(model: model))
    }
}

/// A feature and each person's build of it: what they said, how it looks, and every change with where it stands. On his screen it is
/// looked at.
struct ClientFeatureView: View {
    let model: ClientBuildsModel
    let feature: ClientBuildFeature
    /// the name on the page, where no bar has it
    let titled: Bool
    let onCode: (ClientCodeAt) -> Void
    let onChat: (String) -> Void

    @Environment(NexusStore.self) private var store
    @Environment(\.scenePhase) private var phase
    @State private var preview: URL?

    private struct Look: Equatable {
        var builds: [String]
        var active: Bool
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                head
                ForEach(feature.builds) { b in
                    ClientBuildCard(build: b, isNew: model.isNew(b), preview: $preview, onCode: onCode, onChat: { onChat(b.person) })
                }
            }
            .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 80)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .quickLookPreview($preview)
        .accessibilityIdentifier("client-feature")
        .task(id: Look(builds: model.toLook(feature).map { $0.id + $0.newest }, active: phase == .active)) {
            guard phase == .active else { return }
            // not told: it only means the count stays until the next time
            try? await ClientsLibrary.shared.markBuildsRead(model.toLook(feature), store)
        }
    }

    private var head: some View {
        VStack(alignment: .leading, spacing: 4) {
            if titled || feature.isNew {
                FlowRow(spacing: 8) {
                    if titled { Text(feature.name).font(.nx(.title2, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader) }
                    if feature.isNew { Chip(text: "New feature", color: Theme.accent) }
                }
            }
            Text(about).font(.nx(.subheadline)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("client-feature-about")
        }
    }

    private var about: String {
        let who: String = BuildWords.names(feature.builds.map(\.personName))
        let changes = feature.builds.flatMap(\.changes)
        var parts: [String] = []
        if feature.isNew, let what = feature.builds.first.map({ BuildWords.open($0.about) }), !what.isEmpty { parts.append(what + ".") }
        guard !changes.isEmpty else { return parts.joined(separator: " ") }
        parts.append(feature.isNew ? "\(who) made it. Once it is in Nexus, you pick who gets it." : "\(who) changed it.")
        let taken: Int = changes.filter { $0.state == .taken }.count
        parts.append("\(BuildWords.many(changes.count, "change")), \(taken > 0 ? "\(taken) in Nexus" : "none in Nexus yet").")
        return parts.joined(separator: " ")
    }
}

/// One person's build of a feature.
private struct ClientBuildCard: View {
    let build: ClientBuild
    let isNew: Bool
    @Binding var preview: URL?
    let onCode: (ClientCodeAt) -> Void
    let onChat: () -> Void

    @State private var lib = ClientsLibrary.shared
    @State private var older = false

    private var name: String { BuildWords.first(build.personName) }
    private var sent: [ClientBuild.Round] { build.rounds.filter { !$0.starting } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            head
            if older { rounds }
            if !note.isEmpty { words(note) }
            if !build.pictures.isEmpty {
                VStack(alignment: .leading, spacing: 8) { ClientFiles(files: build.pictures, preview: $preview) }
            }
            if build.unasked { quiet("\(name) wasn't a co-developer when this came, so it is only kept here.").accessibilityIdentifier("client-build-unasked") }
            ForEach(build.changes.reversed()) { c in
                Rectangle().fill(Kit.line).frame(height: 1)
                change(c)
            }
            if build.starting { quiet("Nothing sent yet.") }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Kit.rests, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("client-build-\(build.person)")
    }

    private var note: String { build.note.isEmpty && build.starting ? build.about : build.note }

    private var head: some View {
        HStack(alignment: .top, spacing: 12) {
            if let look = lib.list?[build.client]?.look { ClientFace(name: build.personName, look: look) }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Button(action: onChat) { Text(build.personName).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink).contentShape(Rectangle()) }
                        .buttonStyle(.plain)
                        .accessibilityHint("Opens the chat")
                        .accessibilityIdentifier("client-build-person-\(build.person)")
                    if isNew { Chip(text: "New", color: Theme.accent).accessibilityIdentifier("client-build-new") }
                }
                FlowRow(spacing: 8) {
                    Text(when).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                    if sent.count > 1 {
                        Button { withAnimation(Kit.snap) { older.toggle() } } label: {
                            HStack(spacing: 4) {
                                Text("\(sent.count) rounds")
                                Image(systemName: "chevron.down").imageScale(.small).rotationEffect(.degrees(older ? 180 : 0))
                            }
                            .font(.nx(.footnote, .medium)).foregroundStyle(Kit.ink).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityValue(older ? "Open" : "Closed")
                        .accessibilityIdentifier("client-build-rounds")
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }

    private var when: String {
        var out: String = build.starting ? "Started" : "Sent"
        if let d = build.date { out += " " + ClientWords.when(d) }
        if build.access == "ended" { out += ", no longer has access" }
        return out
    }

    /// every time they sent it, the latest first
    private var rounds: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(sent.enumerated()).reversed(), id: \.element.id) { i, r in
                VStack(alignment: .leading, spacing: 2) {
                    Text("Round \(i + 1)").font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink)
                    quiet(facts(r))
                    if !r.note.isEmpty, r.note != build.note { words(r.note) }
                }
            }
        }
        .padding(.leading, 12)
        .overlay(alignment: .leading) { Rectangle().fill(Kit.line).frame(width: 2) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("client-build-older")
    }

    /// "21 Dec, 8:12am, 2 changes"
    private func facts(_ r: ClientBuild.Round) -> String {
        let n: String = BuildWords.many(r.changes.count, "change")
        guard let d = r.date else { return n }
        return "\(ClientWords.when(d)), \(n)"
    }

    // MARK: a change

    private func change(_ c: ClientBuildChange) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if c.isIn { Image(systemName: "checkmark").font(.nx(.footnote, .semibold)).foregroundStyle(Theme.accent).accessibilityHidden(true) }
                Text(c.title).font(.nx(.body, .medium)).foregroundStyle(c.state == .left ? Kit.muted : Kit.ink)
            }
            if !c.why.isEmpty { Text(c.why).font(.nx(.subheadline)).foregroundStyle(Kit.muted) }
            marks(c)
            if c.state == .asked, let said = c.said, !said.isEmpty {
                Text("You: \(said)").font(.nx(.subheadline)).foregroundStyle(Kit.ink).accessibilityIdentifier("client-change-said")
            }
            Button("Show the code") { onCode(ClientCodeAt(person: build.person, key: build.key, change: c.id)) }
                .buttonStyle(KitButtonStyle(small: true))
                .padding(.top, 2)
                .accessibilityLabel("Show the code, \(c.title)")
                .accessibilityIdentifier("client-change-code")
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func marks(_ c: ClientBuildChange) -> some View {
        let day: String = BuildWords.day(c.stateDate)
        let also: String = BuildWords.names(c.touches.map(\.personName))
        return FlowRow(spacing: 8) {
            if c.state == .taken { Chip(text: taken(c, day), color: Theme.accent).accessibilityIdentifier("client-change-mark") }
            if c.state == .left { Chip(text: "Left \(day)", color: Kit.muted).accessibilityIdentifier("client-change-mark") }
            if c.state == .asked { Chip(text: "You asked for a change \(day)", color: Theme.soon).accessibilityIdentifier("client-change-mark") }
            if c.changedSince { Chip(text: "Sent again since, changed", color: Theme.accent) }
            quiet(c.size)
            if !c.inLast { quiet("\(name) has since taken it out of theirs") }
            if !also.isEmpty { quiet("Also changed by \(also)").accessibilityIdentifier("client-change-also") }
        }
    }

    /// "In Nexus since 21 Dec", "2 of 5 pieces in Nexus since 21 Dec"
    private func taken(_ c: ClientBuildChange, _ day: String) -> String {
        let since: String = day.isEmpty ? "" : " since \(day)"
        guard let some = c.takenPieces else { return "In Nexus" + since }
        return "\(some.count) of \(BuildWords.many(c.pieces.count, "piece")) in Nexus" + since
    }

    private func words(_ t: String) -> some View {
        Text(t).font(.nx(.body)).foregroundStyle(Kit.ink).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
    }

    private func quiet(_ t: String) -> some View { Text(t).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
}
