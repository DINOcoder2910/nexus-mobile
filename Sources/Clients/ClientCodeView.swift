import NexusCore
import SwiftUI

/// Some lines of a piece that were all added, all taken out or all kept: one run of words, so they are selected together.
struct ClientCodeRun: Identifiable, Sendable {
    var id: Int
    var kind: ClientBuildCode.Line.Kind
    var count: Int
    var text: String
    /// the sign in front of each line
    var signs: String

    /// At most 40 lines each, so a long piece is laid out in parts. A line of a packed file can hold everything: its start is enough to look at.
    static func all(_ lines: [ClientBuildCode.Line]) -> [ClientCodeRun] {
        var out: [ClientCodeRun] = []
        var from = 0
        while from < lines.count {
            let kind = lines[from].kind
            var to = from
            while to < lines.count, to - from < 40, lines[to].kind == kind { to += 1 }
            let sign: String = kind == .added ? "+" : kind == .removed ? "\u{2212}" : " "
            let words: [String] = lines[from..<to].map { l in l.text.utf8.count > 2000 ? String(l.text.prefix(2000)) + "…" : l.text }
            out.append(ClientCodeRun(id: from, kind: kind, count: to - from, text: words.joined(separator: "\n"),
                                     signs: Array(repeating: sign, count: to - from).joined(separator: "\n")))
            from = to
        }
        return out
    }
}

/// A change's code as they sent it, piece by piece: each file with the lines that go in and come out.
struct ClientCodeView: View {
    let model: ClientBuildsModel
    let at: ClientCodeAt

    @Environment(NexusStore.self) private var store
    @State private var lib = ClientsLibrary.shared
    @State private var shown: Shown?
    @State private var missing = false
    @State private var again = 0
    @State private var width: CGFloat = 0

    private struct Shown: Sendable {
        var round: String
        var pieces: [Piece]
    }
    fileprivate struct Piece: Identifiable, Sendable {
        var id: String
        var file: String
        var movedFrom: String?
        var isPicture: Bool
        var lines: Int
        var runs: [ClientCodeRun]
    }
    private struct Want: Equatable {
        var round: String?
        var version: Int
        var again: Int
    }

    private var build: ClientBuild? { model.build(at) }
    private var change: ClientBuildChange? { build?.changes.first { $0.id == at.change } }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                if let build, let change { head(build, change) }
                if let shown {
                    ForEach(shown.pieces) { p in
                        ClientCodePiece(piece: p, about: change?.pieces.first { $0.id == p.id }, taken: change?.piecesIn.contains(p.id) == true, width: max(0, width - 32))
                    }
                } else if missing || (model.builds != nil && change == nil) {
                    ProblemNote(what: "The code didn't open.", safe: "What they sent is kept.", action: { missing = false; again += 1 })
                } else {
                    LoadingNote(what: "Opening the code", rows: 4)
                }
            }
            .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 80)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .background(Kit.page)
        .accessibilityIdentifier("client-code")
        .modifier(ReadsBuilds(model: model))
        .task(id: Want(round: change?.round, version: lib.version, again: again)) { await load() }
    }

    private func load() async {
        // the same round again is the same code: what he reads stays as it is
        guard let round = change?.round, shown?.round != round else { return }
        let data = store.folder
        let (c, a) = (model.client, at)
        let got = await Task.detached(priority: .userInitiated) { () -> [Piece]? in
            guard let code = Clients.buildCode(a.change, key: a.key, by: a.person, of: c, round: round, in: data) else { return nil }
            return code.pieces.map { p in
                Piece(id: p.id, file: p.file, movedFrom: p.movedFrom, isPicture: p.isPicture, lines: p.lines.count, runs: ClientCodeRun.all(p.lines))
            }
        }.value
        guard !Task.isCancelled else { return }
        shown = got.map { Shown(round: round, pieces: $0) }
        missing = got == nil
    }

    private func head(_ b: ClientBuild, _ c: ClientBuildChange) -> some View {
        let also: String = BuildWords.names(c.touches.map(\.personName))
        var facts: String = "From \(BuildWords.first(b.personName)). \(c.size)."
        if !also.isEmpty { facts += " \(also) changed some of the same lines." }
        return VStack(alignment: .leading, spacing: 6) {
            Text(c.title).font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader).accessibilityIdentifier("client-code-title")
            if !c.why.isEmpty { Text(c.why).font(.nx(.body)).foregroundStyle(Kit.ink) }
            Text(facts).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            if b.sentLevel == .kit {
                Text("As they sent it. Names of features they don't have are stand-ins here; the laptop shows the real ones.")
                    .font(.nx(.footnote)).foregroundStyle(Kit.muted).accessibilityIdentifier("client-code-standins")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// One piece: its file, how much of it changed, and its lines, which scroll sideways on their own.
private struct ClientCodePiece: View {
    let piece: ClientCodeView.Piece
    let about: ClientBuildChange.Piece?
    let taken: Bool
    let width: CGFloat

    private static let first = 300
    private static let step = 1000
    /// how many lines show
    @State private var most = ClientCodePiece.first

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            head.padding(.horizontal, 12).padding(.vertical, 10)
            Rectangle().fill(Kit.line).frame(height: 1)
            if piece.runs.isEmpty {
                Text(none).font(.nx(.footnote)).foregroundStyle(Kit.muted).padding(12)
            } else {
                ScrollView(.horizontal) {
                    // every run as wide as the longest line, so the colour runs to the edge
                    VStack(alignment: .leading, spacing: 0) { ForEach(runs) { r in lines(r) } }
                        .fixedSize(horizontal: true, vertical: false)
                }
                .accessibilityIdentifier("client-code-lines")
                if rest > 0 {
                    Button(rest > Self.step ? "Show \(Self.step.formatted()) more of \(rest.formatted()) lines" : "Show the rest, \(BuildWords.many(rest, "line"))") { most = shown + Self.step }
                        .buttonStyle(KitButtonStyle(small: true)).padding(12)
                        .accessibilityIdentifier("client-code-rest")
                }
            }
        }
        .background(Kit.rests)
        .clipShape(RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous).strokeBorder(Kit.line).allowsHitTesting(false) }
    }

    private var runs: ArraySlice<ClientCodeRun> {
        var n = 0
        // (whole runs: a few lines over is no matter)
        let end = piece.runs.firstIndex { r in
            if n >= most { return true }
            n += r.count
            return false
        }
        return piece.runs[..<(end ?? piece.runs.endIndex)]
    }
    private var shown: Int { runs.reduce(0) { $0 + $1.count } }
    private var rest: Int { piece.lines - shown }

    private var head: some View {
        FlowRow(spacing: 8) {
            Text(piece.file).font(.system(.footnote, design: .monospaced)).foregroundStyle(Kit.ink).textSelection(.enabled)
                .accessibilityIdentifier("client-code-file")
            if let about, about.added > 0 { count("+\(about.added)", Theme.accent, BuildWords.many(about.added, "line") + " added") }
            if let about, about.removed > 0 { count("\u{2212}\(about.removed)", Theme.late, BuildWords.many(about.removed, "line") + " taken out") }
            if taken { Chip(text: "In Nexus", icon: "checkmark", color: Theme.accent).accessibilityIdentifier("client-code-taken") }
        }
    }

    private func count(_ t: String, _ colour: Color, _ words: String) -> some View {
        Text(t).font(.nx(.footnote, .semibold)).monospacedDigit().foregroundStyle(colour).accessibilityLabel(words)
    }

    private var none: String {
        if piece.isPicture { return "A picture." }
        if let from = piece.movedFrom { return "The file itself, moved from \(from), with no lines to show." }
        return "The file itself: added, moved or taken out, with no lines to show."
    }

    private func lines(_ r: ClientCodeRun) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(r.signs).foregroundStyle(r.kind == .removed ? Theme.late : Theme.accent).accessibilityHidden(true)
            Text(r.text).foregroundStyle(r.kind == .same ? Kit.muted : Kit.ink).textSelection(.enabled)
                .accessibilityLabel(r.kind == .added ? "Added: \(r.text)" : r.kind == .removed ? "Taken out: \(r.text)" : r.text)
        }
        .font(.system(.footnote, design: .monospaced))
        .padding(.horizontal, 12).padding(.vertical, 2)
        .frame(minWidth: width, maxWidth: .infinity, alignment: .leading)
        .background(r.kind == .added ? Kit.accentWash : r.kind == .removed ? Kit.lateWash : Color.clear)
    }
}
