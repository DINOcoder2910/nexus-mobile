import NexusCore
import SwiftUI

/// The times and names Clients says.
enum ClientWords {
    /// "8:12am"
    static func clock(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        let minutes: Int = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        return TimeWords.clockAp(minutes)
    }

    /// A day's heading in a talk.
    static func day(_ d: Date) -> String {
        if Calendar.current.isDateInToday(d) { return "Today" }
        if Calendar.current.isDateInYesterday(d) { return "Yesterday" }
        return d.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }

    /// At the end of a row: today's clock, else the day.
    static func short(_ d: Date) -> String {
        if Calendar.current.isDateInToday(d) { return clock(d) }
        if Calendar.current.isDateInYesterday(d) { return "Yesterday" }
        return d.formatted(.dateTime.day().month(.abbreviated))
    }

    /// In a line of words, with its clock.
    static func when(_ d: Date) -> String {
        if Calendar.current.isDateInToday(d) { return clock(d) }
        if Calendar.current.isDateInYesterday(d) { return "yesterday, \(clock(d))" }
        return "\(d.formatted(.dateTime.day().month(.abbreviated))), \(clock(d))"
    }

    /// "Asha", "Asha and Ravi", "Asha, Ravi and Meera"
    static func names(_ n: [String]) -> String {
        guard n.count > 1, let last = n.last else { return n.first ?? "" }
        return "\(n.dropLast().joined(separator: ", ")) and \(last)"
    }
}

extension ClientTone {
    var color: Color {
        switch self {
        case .plain: return Kit.muted
        case .good: return Theme.accent
        case .warn: return Theme.soon
        case .claude: return Theme.claude
        }
    }
}

extension ClientLook {
    /// the client's own colour, Nexus's accent when it has none
    var color: Color { Self.six(main).map { Color(uiColor: Theme.uiColor($0)) } ?? Theme.accent }

    /// what reads on that colour
    var onColor: Color {
        guard let hex = Self.six(main), let n = Int(hex.dropFirst(), radix: 16) else { return Kit.onAccent }
        let r = Double((n >> 16) & 255), g = Double((n >> 8) & 255), b = Double(n & 255)
        let light: Double = (r * 0.299 + g * 0.587 + b * 0.114) / 255
        return light > 0.65 ? .black : .white
    }

    private static func six(_ s: String?) -> String? {
        guard let s, s.count == 7, s.hasPrefix("#"), Int(s.dropFirst(), radix: 16) != nil else { return nil }
        return s
    }
}

/// A client's letter on its own colour.
struct ClientTile: View {
    var client: Client
    var body: some View {
        Text(String(client.name.prefix(1)).uppercased())
            .font(.system(size: 18, weight: .bold)).foregroundStyle(client.look.onColor)
            .frame(width: 40, height: 40)
            .background(client.look.color, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// A person's letter, on a wash of their client's colour.
struct ClientFace: View {
    var name: String
    var look: ClientLook
    var body: some View {
        Text(String(name.prefix(1)).uppercased())
            .font(.system(size: 16, weight: .semibold)).foregroundStyle(Kit.ink)
            .frame(width: 40, height: 40)
            .background(look.color.opacity(0.18), in: Circle())
            .accessibilityHidden(true)
    }
}

/// "Draft ready" or "3 drafts", in Claude's colour when one is Claude's, then the last words.
struct ClientSaid: View {
    var person: ClientPerson
    var body: some View { words.font(.nx(.subheadline)).multilineTextAlignment(.leading) }

    private var words: Text {
        let last = Text(person.lastWords).foregroundStyle(person.toLook > 0 ? Kit.ink : Kit.muted)
        guard !person.off, let waits = person.draftWords else { return last }
        let ready = Text(waits).foregroundStyle(person.claudeDraft ? Theme.claude : Kit.ink)
        return ready + Text(" · ").foregroundStyle(Kit.muted) + last
    }
}

extension ClientPerson {
    /// Whether they have a Builds page: they build now, or sent something once.
    var hasBuilds: Bool { build != nil || builds.all > 0 }
    /// Unread messages and new builds, as one count.
    var toLook: Int { unread + builds.new }
    /// What that count is, for VoiceOver.
    var toLookWords: String {
        if builds.new == 0 { return "unread" }
        return unread == 0 ? BuildWords.word(builds.new, "new build") : "new, messages and builds"
    }
}

/// The quiet mark beside a co-developer's name in a list.
struct CoDeveloperMark: View {
    var person: ClientPerson
    var body: some View {
        if person.build != nil {
            Image(systemName: "terminal").font(.nx(.caption)).foregroundStyle(Kit.muted).accessibilityLabel("Co-developer")
        }
    }
}

/// How many wait, at the end of a row.
struct ClientCount: View {
    var n: Int
    var words: String
    var body: some View {
        Text("\(n)").font(.nx(.footnote, .semibold)).monospacedDigit().foregroundStyle(Kit.onAccent)
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(Theme.accent, in: Capsule())
            .fixedSize()
            .accessibilityLabel("\(n) \(words)")
    }
}

/// The name of an open page: in the bar where it was pushed (the iPhone), on the page beside the list (the iPad).
struct ClientBar: ViewModifier {
    var pushed: Bool
    var title: String
    var wordsId: String?
    func body(content: Content) -> some View {
        if pushed {
            // the bar already stands clear of the list: a grouped list's own room above it left a hand's width of nothing on the iPhone
            content.contentMargins(.top, 8, for: .scrollContent).navigationTitle(title).navigationBarTitleDisplayMode(.inline)
                .phoneName(title, wordsId: wordsId)
        } else {
            content
        }
    }
}

/// What someone sent with their words: a picture shows, colours they tried are swatches, any other file is its name. A tap opens it full size.
struct ClientFiles: View {
    @Environment(NexusStore.self) private var store
    var files: [ClientFile]
    @Binding var preview: URL?

    var body: some View {
        ForEach(files) { f in
            if f.isPicture {
                ClientPicture(url: store.folder.appendingPathComponent(f.path), name: f.name, preview: $preview)
            } else if f.isColours {
                ClientColours(url: store.folder.appendingPathComponent(f.path), preview: $preview)
            } else {
                Button { preview = store.folder.appendingPathComponent(f.path) } label: {
                    Label(f.name, systemImage: "doc").font(.nx(.subheadline, .medium)).foregroundStyle(Theme.accent).multilineTextAlignment(.leading)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("client-file")
            }
        }
    }
}

/// The colours someone tried on their own app: each as it was beside as they want it.
private struct ClientColours: View {
    let url: URL
    @Binding var preview: URL?
    @State private var tried: ClientTriedColours?

    var body: some View {
        Group {
            if let tried {
                VStack(alignment: .leading, spacing: 8) {
                    Text(tried.dark ? "Colours they want, in dark" : "Colours they want").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.muted)
                    ForEach(tried.list) { c in row(c) }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("client-colours")
            } else {
                Button { preview = url } label: {
                    Label("Colours they want", systemImage: "paintpalette").font(.nx(.subheadline, .medium)).foregroundStyle(Theme.accent)
                }
                .buttonStyle(.plain)
            }
        }
        // read again when a sync brings it
        .task(id: ClientsLibrary.shared.version) {
            guard tried == nil else { return }
            let at = url
            let text = await Task.detached(priority: .userInitiated) { try? String(contentsOf: at, encoding: .utf8) }.value
            tried = text.flatMap { ClientTriedColours($0) }
        }
    }

    private func row(_ c: ClientTriedColours.One) -> some View {
        HStack(spacing: 10) {
            HStack(spacing: 0) {
                Color(uiColor: Theme.uiColor(c.was))
                Color(uiColor: Theme.uiColor(c.now))
            }
            .frame(width: 24, height: 24)
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(Kit.muted.opacity(0.35), lineWidth: 1))
            Text(c.name).font(.nx(.subheadline, .medium))
            Text(c.now).font(.nx(.footnote)).foregroundStyle(Kit.muted).monospacedDigit()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(c.name), from \(c.was) to \(c.now)")
    }
}

private struct ClientPicture: View {
    let url: URL
    let name: String
    @Binding var preview: URL?
    @State private var image: UIImage?
    @State private var missing = false

    var body: some View {
        Group {
            if let image {
                Button { preview = url } label: {
                    Image(uiImage: image).resizable().scaledToFit()
                        .frame(maxWidth: 520, maxHeight: 300, alignment: .leading)
                        .clipShape(RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Picture, \(name)")
                .accessibilityHint("Opens it full size")
                .accessibilityIdentifier("client-picture")
            } else if missing {
                Label("The picture hasn't synced yet", systemImage: "photo").font(.nx(.footnote)).foregroundStyle(Kit.muted)
            } else {
                Color.clear.frame(height: 120)
            }
        }
        // read again when a sync brings it
        .task(id: ClientsLibrary.shared.version) {
            guard image == nil else { return }
            let at = url
            let got = await Task.detached(priority: .userInitiated) { () -> UIImage? in
                guard let whole = UIImage(contentsOfFile: at.path) else { return nil }
                let scale: CGFloat = min(1, 1200 / max(whole.size.width, whole.size.height, 1))
                return whole.preparingThumbnail(of: CGSize(width: whole.size.width * scale, height: whole.size.height * scale)) ?? whole
            }.value
            image = got
            missing = got == nil
        }
    }
}

/// One version, for each system it was made for (updates.jsonl has a line for each).
struct ClientVersion: Identifiable {
    var version: String
    var updates: [ClientUpdate]

    var id: String { version }
    var title: String { updates.first { !$0.title.isEmpty }?.title ?? "" }
    var note: String { updates.first { !$0.note.isEmpty }?.note ?? "" }
    var systems: String { ClientWords.names(updates.map { $0.os?.word ?? $0.system }) }
    /// when it went, or was made
    var date: Date? {
        var last: Date?
        for u in updates {
            guard let d = u.sentAt.flatMap(Clients.date) ?? u.date else { continue }
            if last.map({ d > $0 }) ?? true { last = d }
        }
        return last
    }

    /// The newest version first.
    static func group(_ all: [ClientUpdate]) -> [ClientVersion] {
        var out: [ClientVersion] = []
        for u in all {
            if let i = out.firstIndex(where: { $0.version == u.version }) { out[i].updates.append(u) } else { out.append(ClientVersion(version: u.version, updates: [u])) }
        }
        return out.sorted { Clients.compareVersions($0.version, $1.version) > 0 }
    }
}
