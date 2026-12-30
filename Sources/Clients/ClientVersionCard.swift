import NexusCore
import SwiftUI

/// Something that names a version of a client's app. A tap shows what it brought (the laptop's VersionName): a popover on the iPad, a
/// sheet on the iPhone. `versions`: more than one where the line names two, as a computer that has one and waits for the next.
struct ClientVersionButton<Words: View>: View {
    let client: Client
    let versions: [String]
    let id: String
    @ViewBuilder let words: Words
    @State private var open = false
    /// how tall the cards are, measured at their own width
    @State private var tall: CGFloat = 620

    var body: some View {
        Button { open = true } label: { words.contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .hoverEffect()
            .disabled(versions.isEmpty)
            .accessibilityHint(versions.isEmpty ? "" : "Shows what is in it")
            .accessibilityIdentifier(id)
            .popover(isPresented: Binding(get: { open && !Device.isPhone }, set: { open = $0 }), arrowEdge: .top) {
                // (as tall as what it says where there is room; where there is less it scrolls. Never a fixed height: a popover with less
                // room than that cuts its top and its foot off)
                ScrollView { cards.padding(18).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall = $0 } }
                    .frame(width: 380).frame(idealHeight: min(tall, 620), maxHeight: min(tall, 620))
                    .background(Kit.page)
                    .presentationCompactAdaptation(.popover)
            }
            .sheet(isPresented: Binding(get: { open && Device.isPhone }, set: { open = $0 })) {
                NavigationStack {
                    ScrollView { cards.padding(20) }
                        .background(Kit.page)
                        .navigationTitle(client.appName)
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { open = false }.accessibilityIdentifier("client-version-done") } }
                }
                .presentationDetents([.medium, .large])
            }
    }

    private var cards: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(versions, id: \.self) { v in
                if v != versions.first { Kit.line.frame(height: 1) }
                ClientVersionCard(about: client.versionAbout(v))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One version: its name, when it was sent, what it says, what was built into it, and the long number at the foot alone.
struct ClientVersionCard: View {
    let about: ClientVersionAbout

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("Version \(about.name)").font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("client-version-name")
                    Spacer(minLength: 8)
                    Text(about.when(ClientWords.short)).font(.nx(.footnote)).foregroundStyle(Kit.muted).accessibilityIdentifier("client-version-when")
                }
                if !about.title.isEmpty { Text(about.title).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink) }
            }
            if let nothing = about.nothing { quiet(nothing) }
            ClientNoteView(note: about.note)
            if !about.built.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Built into it").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.muted).accessibilityAddTraits(.isHeader)
                    ClientBuiltList(built: about.built)
                }
            }
            if about.first { quiet("The first one you sent.") }
            if about.hasNumber {
                Text(about.version).font(.nx(.caption)).monospacedDigit().foregroundStyle(Kit.muted).textSelection(.enabled)
                    .accessibilityIdentifier("client-version-number")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func quiet(_ words: String) -> some View { Text(words).font(.nx(.subheadline)).foregroundStyle(Kit.muted) }
}

/// What a version says: its words, then New, Changed, Fixed and Removed as lists.
struct ClientNoteView: View {
    let note: ClientNote

    var body: some View {
        if !note.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                if !note.before.isEmpty { Text(note.before).font(.nx(.subheadline)).foregroundStyle(Kit.muted) }
                ForEach(note.groups) { g in group(g) }
            }
        }
    }

    private func group(_ g: ClientNote.Group) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(g.kind.rawValue).font(.nx(.footnote, .semibold)).foregroundStyle(g.kind == .removed ? Kit.muted : Theme.accent)
                .accessibilityAddTraits(.isHeader)
            ForEach(Array(g.items.enumerated()), id: \.offset) { _, i in
                ClientDotLine {
                    Text(i.title).fontWeight(.medium).foregroundStyle(Kit.ink) + Text(i.text.isEmpty ? "" : " " + i.text).foregroundStyle(Kit.muted)
                }
            }
        }
    }
}

/// The first six of what was built into a version, and the rest on a tap.
struct ClientBuiltList: View {
    let built: [ClientVersions.Built]
    @State private var all = false

    var body: some View {
        let more = built.count - ClientVersionAbout.firstBuilt
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(built.prefix(all ? built.count : ClientVersionAbout.firstBuilt).enumerated()), id: \.offset) { _, b in
                ClientDotLine { Text(b.title).foregroundStyle(Kit.ink) }
            }
            if more > 0, !all {
                Button { all = true } label: {
                    Text("and \(more) more").font(.nx(.subheadline)).foregroundStyle(Theme.accent).padding(.leading, 14).frame(minHeight: 32).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("client-version-more")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ClientDotLine: View {
    @ViewBuilder let words: Text

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("•").foregroundStyle(Kit.faint).accessibilityHidden(true)
            words.fixedSize(horizontal: false, vertical: true)
        }
        .font(.nx(.subheadline))
    }
}
