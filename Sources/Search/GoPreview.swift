import SwiftUI
import NexusCore

/// The one box's side (Dec 16 2026, the laptop's Search reads the result you're on beside the list, his "every screen uses the full
/// width with useful panels"): on the iPad, the row the arrows (or the last look) are on, read without opening it. A task is its
/// own row (tick it, tap it open); a note shows every line holding the words, lit, and the note from the top; anything else its
/// place and the words around the hit. Open does what the row does.
struct GoPreview: View {
    @Environment(NexusStore.self) private var store
    let item: GoAnywhereSheet.Item?
    let query: String
    let open: (GoAnywhereSheet.Item) -> Void

    @State private var text: String?
    @State private var readFor = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let it = item {
                    head(it)
                    content(it)
                    Button { open(it) } label: {
                        HStack(spacing: 6) { Text("Open"); Text("↩").font(.nx(.caption)).foregroundStyle(Kit.muted) }
                    }
                    .buttonStyle(KitButtonStyle(kind: .tone))
                    .accessibilityIdentifier("go-preview-open")
                } else {
                    Text("Type to find anything. The row you're on is read here before you open it.")
                        .font(.nx(.callout)).foregroundStyle(Kit.muted)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
        .background(Kit.rests)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("go-preview")
        .task(id: notePath(item) ?? "") { await read() }
    }

    private func head(_ it: GoAnywhereSheet.Item) -> some View {
        HStack(alignment: .top, spacing: 10) {
            if let dot = it.dot {
                Circle().fill(dot).frame(width: 10, height: 10).padding(.top, 6)
            } else {
                Image(systemName: it.icon ?? "circle").foregroundStyle(Kit.muted).padding(.top, 2)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(lit(it.title)).font(.nx(.headline)).foregroundStyle(Kit.ink)
                if let sub = it.sub, !sub.isEmpty, notePath(it) == nil {
                    Text(lit(sub)).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(4)
                }
            }
        }
    }

    @ViewBuilder
    private func content(_ it: GoAnywhereSheet.Item) -> some View {
        if case .task(let id) = it.act, let t = store.task(id) {
            TaskRow(task: t, compact: true)
                .padding(10)
                .background(Kit.paper, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("go-preview-task")
            if let note = t.note, !note.isEmpty {
                Text(String(note.prefix(600))).font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
        } else if notePath(it) != nil, let text {
            let lines = GoPreview.hitLines(text, query)
            if !lines.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(lines) { l in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("\(l.n)").font(.nx(.caption2)).monospacedDigit().foregroundStyle(Kit.faint).frame(width: 26, alignment: .trailing)
                            Text(lit(l.line)).font(.nx(.footnote)).foregroundStyle(Kit.ink)
                        }
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("go-preview-lines")
            }
            Divider()
            Text(GoPreview.body(text)).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(24)
        }
    }

    /// A note this row opens (a markdown file), relative to the data folder.
    private func notePath(_ it: GoAnywhereSheet.Item?) -> String? {
        guard let it, case .file(let path) = it.act, path.lowercased().hasSuffix(".md") else { return nil }
        return path
    }

    private func read() async {
        guard let path = notePath(item) else { text = nil; readFor = ""; return }
        if readFor == path, text != nil { return }
        if readFor != path { text = nil }
        // a moment's wait, so running the arrows down the list doesn't read every note on the way
        try? await Task.sleep(nanoseconds: 120_000_000)
        if Task.isCancelled { return }
        let url = store.folder.appendingPathComponent(path)
        let got: String? = await Task.detached(priority: .userInitiated) { try? FolderAccess.read(url) }.value
        if Task.isCancelled { return }
        text = got
        readFor = path
    }

    /// The words typed, lit wherever they are (case and accents don't matter).
    private func lit(_ s: String) -> AttributedString {
        var a = AttributedString(s)
        for w in GoPreview.words(query) {
            var from = a.startIndex
            while from < a.endIndex, let r = a[from...].range(of: w, options: [.caseInsensitive, .diacriticInsensitive]) {
                a[r].backgroundColor = Kit.warnWash
                from = r.upperBound
            }
        }
        return a
    }

    static func words(_ q: String) -> [String] {
        q.split(whereSeparator: { $0.isWhitespace }).map(String.init).filter { !$0.isEmpty && !$0.hasPrefix("+") && !$0.hasPrefix("?") }
    }

    /// The note's lines holding any of the words, each with its line number (the laptop's SearchAside hitLines).
    struct HitLine: Identifiable { let n: Int; let line: String; var id: Int { n } }

    static func hitLines(_ text: String, _ q: String, max: Int = 6) -> [HitLine] {
        let ws = words(q)
        guard !ws.isEmpty else { return [] }
        var out: [HitLine] = []
        for (i, raw) in text.components(separatedBy: "\n").enumerated() {
            if out.count >= max { break }
            var line = raw.trimmingCharacters(in: .whitespaces)
            while line.hasPrefix("#") { line.removeFirst() }
            if line.hasPrefix("- ") || line.hasPrefix("* ") { line.removeFirst(2) }
            line = line.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, i > 0 || !raw.hasPrefix("#") else { continue }
            if ws.contains(where: { line.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }) {
                out.append(HitLine(n: i + 1, line: line.count > 180 ? String(line.prefix(177)) + "…" : line))
            }
        }
        return out
    }

    /// The note from the top: its front matter and first heading left out, the heading marks taken off.
    static func body(_ text: String) -> String {
        var lines = text.components(separatedBy: "\n")
        if lines.first == "---", let end = lines.dropFirst().firstIndex(of: "---") { lines.removeSubrange(0...end) }
        if let first = lines.firstIndex(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }), lines[first].hasPrefix("# ") { lines.remove(at: first) }
        let out = lines.map { l -> String in
            guard l.hasPrefix("#") else { return l }
            return String(l.drop(while: { $0 == "#" })).trimmingCharacters(in: .whitespaces)
        }.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return String(out.prefix(1600))
    }
}
