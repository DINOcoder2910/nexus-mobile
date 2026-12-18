import SwiftUI
import Charts
import NexusCore

/// A Claude reply drawn with Nexus's parts (NexusCore ClaudeParts reads the ```ui blocks; the laptop's Parts.tsx): words as before,
/// each block as tables, charts, numbers, task rows and buttons. Buttons only send words back or open a place: anything that changes
/// the folder still goes through Claude's change cards. Settings › Claude chat › Answers with Nexus parts off: Claude isn't told
/// about blocks, and a block in an older reply shows as its words.
struct ClaudeReplyView: View {
    let text: String
    /// a choice pressed: sent as the user's reply (nil while Claude is busy, or on an older reply)
    var onChoose: ((String) -> Void)? = nil
    /// the room between paragraphs and parts (the Spanish tutor's reply reads as a page: more)
    var spacing: CGFloat = 10
    @AppStorage("claude.parts") private var partsOn = true

    var body: some View {
        let segs = ClaudeParts.split(text)
        if !segs.contains(where: { if case .ui = $0 { return true }; return false }) {
            words(text)
        } else {
            VStack(alignment: .leading, spacing: spacing) {
                ForEach(Array(segs.enumerated()), id: \.offset) { _, s in
                    switch s {
                    case .text(let t): words(t.trimmingCharacters(in: .newlines))
                    case .ui(let src, let done):
                        if !partsOn {
                            let w = ClaudeParts.blockWords(src)
                            if !w.isEmpty { words(w) }
                        } else if let p = ClaudeParts.parse(src) {
                            PartView(v: .part(p), onChoose: onChoose)
                                .accessibilityElement(children: .contain)
                                .accessibilityIdentifier(done ? "claude-parts" : "claude-parts-writing")
                        } else if !done {
                            RoundedRectangle(cornerRadius: Kit.controlRadius).fill(Kit.rests).frame(height: 28)
                        } else {
                            Text(src).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // words as a page: tables, headings, lists and quotes drawn as such (MarkdownView), not one run of text with pipes in it
    private func words(_ t: String) -> some View { MarkdownView(text: t, spacing: spacing) }
}

private struct PartView: View {
    let v: ClaudeParts.Val
    let onChoose: ((String) -> Void)?
    @Environment(\.openURL) private var openURL

    var body: some View {
        switch v {
        case .list(let xs):
            VStack(alignment: .leading, spacing: 8) { ForEach(Array(xs.enumerated()), id: \.offset) { _, x in PartView(v: x, onChoose: onChoose) } }
        case .part(let p):
            part(p)
        default:
            EmptyView()
        }
    }

    private func children(_ p: ClaudeParts.Part) -> [ClaudeParts.Val] { ClaudeParts.list(p.arg("children")) }

    @ViewBuilder
    private func part(_ p: ClaudeParts.Part) -> some View {
        switch p.name {
        case "Stack":
            VStack(alignment: .leading, spacing: 8) { ForEach(Array(children(p).enumerated()), id: \.offset) { _, x in PartView(v: x, onChoose: onChoose) } }
        case "Row":
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 8) { ForEach(Array(children(p).enumerated()), id: \.offset) { _, x in PartView(v: x, onChoose: onChoose).frame(maxWidth: .infinity, alignment: .leading) } }
                VStack(alignment: .leading, spacing: 8) { ForEach(Array(children(p).enumerated()), id: \.offset) { _, x in PartView(v: x, onChoose: onChoose) } }
            }
        case "Heading":
            Text(ClaudeChatView.markdown(ClaudeParts.str(p.arg("text")))).font(.nx(size: 16, .semibold, display: true))
        case "Text":
            Text(ClaudeChatView.markdown(ClaudeParts.str(p.arg("text")))).fixedSize(horizontal: false, vertical: true)
        case "Table":
            PartTable(p: p)
        case "Chart":
            PartChart(p: p)
        case "Stat":
            VStack(alignment: .leading, spacing: 1) {
                Text(ClaudeParts.str(p.arg("label"))).font(.nx(.caption)).foregroundStyle(Kit.muted)
                Text(ClaudeParts.str(p.arg("value"))).font(.nx(size: 20, .semibold, display: true)).monospacedDigit()
                let note = ClaudeParts.str(p.arg("note"))
                if !note.isEmpty { Text(note).font(.nx(.caption)).foregroundStyle(Kit.muted) }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Kit.rests, in: RoundedRectangle(cornerRadius: Kit.controlRadius))
            .accessibilityIdentifier("claude-parts-stat")
        case "Progress":
            let val = ClaudeParts.num(p.arg("value")) ?? 0
            let mx = max(ClaudeParts.num(p.arg("max")) ?? 1, 0.0001)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(ClaudeParts.str(p.arg("label")))
                    Spacer()
                    Text("\(ClaudeParts.str(p.arg("value"))) of \(ClaudeParts.str(p.arg("max")))").foregroundStyle(Kit.faint)
                }
                .font(.nx(.callout))
                ProgressView(value: min(max(val, 0), mx), total: mx).tint(Theme.accent)
            }
        case "Tasks":
            VStack(spacing: 0) { ForEach(Array(ClaudeParts.list(p.arg("items")).enumerated()), id: \.offset) { _, x in PartView(v: x, onChoose: onChoose) } }
                .padding(2)
                .background(Kit.rests, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius))
        case "Task":
            let id = ClaudeParts.str(p.arg("id")), due = ClaudeParts.str(p.arg("due"))
            Button {
                if !id.isEmpty, let u = URL(string: "nexus://task/\(id)") { openURL(u) }
            } label: {
                HStack {
                    Text(ClaudeChatView.markdown(ClaudeParts.str(p.arg("title")))).foregroundStyle(Kit.ink)
                    Spacer()
                    if !due.isEmpty { Text(PartDue.words(due)).font(.nx(.caption)).foregroundStyle(Kit.muted) }
                }
                .padding(.horizontal, 10).padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(id.isEmpty)
            .accessibilityIdentifier("claude-parts-task")
        case "Choices":
            let opts = ClaudeParts.list(p.arg("options")).map(ClaudeParts.str).filter { !$0.isEmpty }
            FlowChoices(options: opts, onChoose: onChoose)
        case "Open":
            if let u = PartDue.placeURL(ClaudeParts.str(p.arg("target"))) {
                Button { openURL(u) } label: {
                    Label(ClaudeParts.str(p.arg("label")).isEmpty ? "Open" : ClaudeParts.str(p.arg("label")), systemImage: "arrow.up.forward.square")
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("claude-parts-open")
            }
        default:
            EmptyView()
        }
    }
}

private struct PartTable: View {
    let p: ClaudeParts.Part
    static func isNumber(_ v: ClaudeParts.Val) -> Bool {
        switch v { case .num, .null: return true; default: return false }
    }
    /// a column whose every cell is a number lines up on the right
    static func numericColumns(_ rows: [[ClaudeParts.Val]], _ n: Int) -> [Bool] {
        var out: [Bool] = []
        for c in 0..<n {
            var all: Bool = !rows.isEmpty
            for r in rows where c < r.count && !isNumber(r[c]) { all = false }
            out.append(all)
        }
        return out
    }
    var body: some View {
        let cols = ClaudeParts.list(p.arg("columns")).map(ClaudeParts.str)
        let rows = ClaudeParts.list(p.arg("rows")).map(ClaudeParts.list)
        let n = max(cols.count, rows.map(\.count).max() ?? 0)
        let numeric: [Bool] = Self.numericColumns(rows, n)
        ScrollView(.horizontal, showsIndicators: false) {
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 0) {
                if !cols.isEmpty {
                    GridRow {
                        ForEach(0..<n, id: \.self) { c in
                            Text(c < cols.count ? cols[c] : "").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.muted)
                                .gridColumnAlignment(numeric[c] ? .trailing : .leading)
                        }
                    }
                    .padding(.vertical, 7)
                }
                ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                    Divider().gridCellUnsizedAxes(.horizontal)
                    GridRow {
                        ForEach(0..<n, id: \.self) { c in
                            Text(ClaudeChatView.markdown(c < r.count ? ClaudeParts.str(r[c]) : "")).font(.nx(.callout)).monospacedDigit()
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
            .padding(.horizontal, 10)
        }
        .background(Kit.rests, in: RoundedRectangle(cornerRadius: Kit.controlRadius))
        .accessibilityIdentifier("claude-parts-table")
    }
}

private struct PartChart: View {
    let p: ClaudeParts.Part
    struct Point: Identifiable { let id: Int; let series: String; let label: String; let value: Double }
    static func colours(_ n: Int) -> [Color] {
        let all: [Color] = [Theme.accent, Theme.claude, Theme.soon, Theme.late, Kit.muted]
        return Array(all.prefix(max(n, 1)))
    }
    var body: some View {
        let kind = ClaudeParts.str(p.arg("kind")) == "line" ? "line" : "bar"
        let labels = ClaudeParts.list(p.arg("labels")).map(ClaudeParts.str)
        var pts: [Point] = []
        var names: [String] = []
        for s in ClaudeParts.list(p.arg("series")) {
            guard case .part(let sp) = s else { continue }
            let name = ClaudeParts.str(sp.arg("name"))
            names.append(name)
            for (i, v) in ClaudeParts.list(sp.arg("values")).enumerated() {
                if let d = ClaudeParts.num(v) { pts.append(Point(id: pts.count, series: name, label: i < labels.count ? labels[i] : "\(i + 1)", value: d)) }
            }
        }
        return Chart(pts) { pt in
            if kind == "line" {
                LineMark(x: .value("", pt.label), y: .value(pt.series, pt.value)).foregroundStyle(by: .value("Series", pt.series))
                PointMark(x: .value("", pt.label), y: .value(pt.series, pt.value)).foregroundStyle(by: .value("Series", pt.series))
            } else {
                BarMark(x: .value("", pt.label), y: .value(pt.series, pt.value)).foregroundStyle(by: .value("Series", pt.series)).position(by: .value("Series", pt.series))
            }
        }
        .chartForegroundStyleScale(domain: names, range: Self.colours(names.count))
        .chartLegend(names.count > 1 ? .visible : .hidden)
        // one element for the chart: Swift Charts' own tree (an element per mark) made the UI test's queries time out on CI
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(names.joined(separator: ", ") + " chart")
        .frame(height: 160)
        .padding(10)
        .background(Kit.rests, in: RoundedRectangle(cornerRadius: Kit.controlRadius))
        .accessibilityIdentifier("claude-parts-chart")
    }
}

private struct FlowChoices: View {
    let options: [String]
    let onChoose: ((String) -> Void)?
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) { buttons }
            VStack(alignment: .leading, spacing: 6) { buttons }
        }
    }
    @ViewBuilder private var buttons: some View {
        ForEach(options, id: \.self) { o in
            Button(o) { onChoose?(o) }
                .buttonStyle(.bordered)
                .disabled(onChoose == nil)
                .accessibilityIdentifier("claude-parts-choice")
        }
    }
}

enum PartDue {
    /// a due day as the chat says it ("Fri 18 Dec"), or the words as Claude wrote them
    static func words(_ due: String) -> String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX")
        guard let d = f.date(from: due) else { return due }
        let o = DateFormatter(); o.dateFormat = "EEE d MMM"
        return o.string(from: d)
    }
    /// a place Claude named, as the link the app opens (App.openLink's hosts); nil for one the iPad doesn't have
    static func placeURL(_ target: String) -> URL? {
        let t = target.trimmingCharacters(in: .whitespaces).lowercased()
        let hosts: Set<String> = ["today", "planner", "calendar", "time", "mail", "recordings", "notices", "history", "messages"]
        guard hosts.contains(t) else { return nil }
        return URL(string: "nexus://\(t)")
    }
}
