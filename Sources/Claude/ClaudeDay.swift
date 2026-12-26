import SwiftUI
import NexusCore

/// Claude › Today (Dec 23 2026, the laptop's desktop/src/claude/Day.tsx): Claude's day as one thread he can read, beside the brief, on
/// one soft blue stage. The thread runs from what comes next (dotted, the soonest just above now), through now, down to what Claude did
/// (solid), each with Open and Undo, with the brief as a knot at the time it ran; NexusCore's ClaudeDay works the order and the days
/// out. Side by side where the iPad has the room; else one column, the brief first, and on the narrowest each time stands above its
/// words, so the words have the whole width.
struct ClaudeDayView: View {
    /// the room the Claude place has (0: not measured yet)
    let width: CGFloat
    @Environment(NexusStore.self) private var store
    @Environment(\.horizontalSizeClass) private var size
    @Environment(\.dynamicTypeSize) private var type
    private var now: ClaudeNow { .shared }

    private var roomy: Bool { !Device.isPhone && size == .regular && !type.isAccessibilitySize }
    private var twoSides: Bool { roomy && (width == 0 || width >= 740) }
    private var headAsks: Bool { roomy && (width == 0 || width >= 680) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if !headAsks { ClaudeAskBox() }
                TimelineView(.everyMinute) { t in stage(t.date) }
                if !headAsks { ClaudeTokensLink().padding(.horizontal, 4) }
            }
            .padding(.horizontal, twoSides ? 24 : 12)
            .padding(.vertical, twoSides ? 18 : 12)
        }
        .refreshable { await now.load(store) }
    }

    @ViewBuilder
    private func stage(_ at: Date) -> some View {
        Group {
            if twoSides {
                HStack(alignment: .top, spacing: 0) {
                    ClaudeBriefSide(large: true).padding(26).frame(maxWidth: .infinity, alignment: .topLeading)
                    ClaudeThread(at: at, beside: true).padding(.vertical, 26).padding(.trailing, 22).frame(maxWidth: .infinity, alignment: .topLeading)
                }
            } else {
                VStack(alignment: .leading, spacing: 26) {
                    ClaudeBriefSide(large: false)
                    ClaudeThread(at: at, beside: roomy && width >= 480)
                }
                .padding(roomy ? 22 : 16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background { ClaudeStage() }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

/// The one blue surface under the brief and the thread, a little deeper towards what comes next.
private struct ClaudeStage: View {
    var body: some View {
        Theme.claudeTint.overlay {
            LinearGradient(colors: [Theme.claude.opacity(0.14), Theme.claude.opacity(0)], startPoint: .topTrailing, endPoint: .center)
        }
    }
}

// MARK: the brief

private struct ClaudeBriefSide: View {
    let large: Bool
    @Environment(NexusStore.self) private var store
    private var now: ClaudeNow { .shared }

    private var needs: [ClaudeNow.Need] {
        let today = now.needsToday(store.today)
        return today.isEmpty ? now.sweep?.needs ?? [] : today
    }

    /// today's drafts that wait for him to send
    private var drafts: [ClaudeNow.Did] { now.did.filter { $0.what == "reply" && !$0.undone && $0.day == store.today } }

    private func drafted(_ n: ClaudeNow.Need) -> Bool { !n.link.isEmpty && drafts.contains { $0.link == n.link } }

    /// the drafts that answer none of what needs him: they get a list of their own
    private var loose: [ClaudeNow.Did] {
        let links = Set(needs.map(\.link)).subtracting([""])
        return Array(drafts.filter { !links.contains($0.link) }.prefix(3))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            top
            if !needs.isEmpty { needList }
            if !loose.isEmpty { draftList }
            if let fyi = now.sweep?.fyi, !fyi.isEmpty { knowing(fyi) }
        }
    }

    @ViewBuilder
    private var top: some View {
        if let s = now.sweep {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(ClaudeJobs.briefName(day: s.day, slot: s.slot, today: store.today)).font(.nx(.subheadline, .semibold)).foregroundStyle(Theme.claude)
                    Text(ClaudeNow.hm(s.at)).font(.nx(.subheadline)).monospacedDigit().foregroundStyle(Kit.muted)
                }
                headline(s.error.isEmpty ? s.headline : "\(s.headline) (\(s.error))").accessibilityIdentifier("sweep-headline")
            }
        } else if !now.read {
            LoadingNote(what: "Opening the brief", rows: 3, claude: true)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                headline(now.nextBrief.isEmpty ? "No brief yet." : "Your first brief comes at \(now.nextBrief).").accessibilityIdentifier("sweep-empty")
                Text("Claude reads what came in, your calendar and what’s due, and says here what needs you.")
                    .font(.nx(.callout)).foregroundStyle(Kit.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func headline(_ words: String) -> some View {
        Text(words)
            .font(.nx(size: large ? 26 : 22, .bold, display: true, relativeTo: .title2))
            .foregroundStyle(Kit.ink)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var needList: some View {
        VStack(alignment: .leading, spacing: 0) {
            ClaudeStageHead(title: "Needs you", count: needs.count)
            ForEach(needs) { n in
                if n.id != needs.first?.id { ClaudeStageLine() }
                ClaudeAskRow(icon: ClaudeSigns.need(n.kind), title: n.title, why: n.why, ready: drafted(n), link: n.link)
                    .accessibilityIdentifier("sweep-need")
            }
        }
    }

    private var draftList: some View {
        VStack(alignment: .leading, spacing: 0) {
            ClaudeStageHead(title: "Drafts for you to send", count: nil)
            ForEach(loose) { d in
                if d.id != loose.first?.id { ClaudeStageLine() }
                ClaudeAskRow(icon: ClaudeSigns.did("reply"), title: d.from, why: d.why, ready: false, link: d.link)
                    .accessibilityIdentifier("claude-draft")
            }
        }
    }

    private func knowing(_ fyi: [String]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ClaudeStageHead(title: "Worth knowing", count: nil)
            ForEach(Array(fyi.enumerated()), id: \.offset) { _, f in
                Text(f).font(.nx(.callout)).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("sweep-fyi")
            }
        }
    }
}

private struct ClaudeStageHead: View {
    let title: String
    let count: Int?

    var body: some View {
        HStack(spacing: 6) {
            Text(title).font(.nx(.subheadline, .semibold))
            if let count { Text("\(count)").font(.nx(.subheadline)).monospacedDigit().foregroundStyle(Kit.muted) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

private struct ClaudeStageLine: View {
    var body: some View { Rectangle().fill(Theme.claude.opacity(0.18)).frame(height: 1) }
}

/// One thing that waits for him: the whole row opens it.
private struct ClaudeAskRow: View {
    let icon: String
    let title: String
    let why: String
    let ready: Bool
    let link: String
    @Environment(\.openURL) private var openURL

    private var url: URL? { link.isEmpty ? nil : URL(string: link) }

    var body: some View {
        Button { if let url { openURL(url) } } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Image(systemName: icon).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.claude).frame(width: 20)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.nx(.body, .medium)).foregroundStyle(Kit.ink)
                    if !why.isEmpty { Text(why).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
                    if ready { Text("A reply is drafted. It goes when you send it.").font(.nx(.footnote, .medium)).foregroundStyle(Theme.claude) }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if url != nil { Text("Open").font(.nx(.callout, .medium)).foregroundStyle(Theme.claude) }
            }
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

enum ClaudeSigns {
    static func need(_ kind: String) -> String {
        switch kind {
        case "reply": return "arrowshape.turn.up.left"
        case "decide": return "questionmark.circle"
        case "read": return "envelope"
        default: return "checkmark"
        }
    }

    static func did(_ what: String) -> String {
        switch what {
        case "reply": return "arrowshape.turn.up.left"
        case "wait": return "person.2"
        case "idea": return "lightbulb"
        case "save": return "folder"
        case "date": return "calendar"
        case "flashcards": return "rectangle.stack"
        case "note": return "square.and.pencil"
        case "tell": return "bell"
        default: return "checkmark"
        }
    }
}

// MARK: the thread

/// how many of what's next and what it did show before Every job and Everything it did
private let nextShown = 4, didShown = 8

private struct ClaudeThread: View {
    let at: Date
    /// the times in a column of their own beside the line; else above each knot's words
    let beside: Bool
    @Environment(NexusStore.self) private var store
    private var now: ClaudeNow { .shared }
    private var route: ClaudePlaceRoute { .shared }

    private var above: [(next: ClaudeDay.Next, day: String)] {
        let all = ClaudeDay.next(briefs: now.times, autos: now.autos, cloud: now.cloud?.jobs ?? [], now: at)
        return ClaudeDay.above(all, today: store.today, limit: nextShown)
    }

    private var below: [ClaudeDay.Knot] {
        ClaudeDay.below(did: now.did.map { ($0.id, $0.at, $0.day) }, brief: now.sweep.map { ($0.at, $0.day) }, today: store.today, limit: didShown)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            head
            nextRows
            nowRow
            if now.read { doneRows }
        }
    }

    private var head: some View {
        HStack {
            Text("Claude’s day").font(.nx(.subheadline, .semibold)).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            Button { route.tab = .jobs } label: { ClaudeWay(words: "Every job") }
                .buttonStyle(.plain)
                .accessibilityIdentifier("claude-next-all")
        }
        // (level with the brief's own first line, which has no button beside it)
        .padding(.top, beside ? -12 : 0)
    }

    private var nextRows: some View {
        let rows = above
        return ForEach(rows, id: \.next.id) { r in
            ClaudeKnotRow(kind: .next(first: r.next.id == rows.first?.next.id), beside: beside,
                          time: r.next.at.formatted(date: .omitted, time: .shortened), day: r.day) {
                Text(r.next.name).font(.nx(.callout, .medium))
                if !r.next.sub.isEmpty { Text(r.next.sub).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("claude-next-row")
        }
    }

    private var nowRow: some View {
        ClaudeKnotRow(kind: .now, beside: beside, time: "Now", day: "") {
            Text("Watching what comes in").font(.nx(.body, .semibold))
            Text("New mail, the WhatsApp chats you follow, sorting mail").font(.nx(.footnote)).foregroundStyle(Kit.muted)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("claude-working")
    }

    @ViewBuilder
    private var doneRows: some View {
        if let note = now.note {
            aside { Text(note).font(.nx(.callout)).foregroundStyle(.orange).accessibilityIdentifier("did-note") }
        }
        ForEach(below) { k in knot(k) }
        if now.did.isEmpty {
            aside {
                Text("What Claude does for you lands here, each with Undo.")
                    .font(.nx(.callout)).foregroundStyle(Kit.muted)
                    .accessibilityIdentifier("did-empty")
            }
        } else {
            aside {
                Button { route.tab = .did } label: { ClaudeWay(words: "Everything it did") }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("claude-done-all")
            }
        }
    }

    @ViewBuilder
    private func knot(_ k: ClaudeDay.Knot) -> some View {
        if let id = k.did {
            if let d = now.did.first(where: { $0.id == id }) { ClaudeDidRow(d: d, day: k.day, beside: beside) }
        } else if let s = now.sweep {
            ClaudeKnotRow(kind: .done("sun.max"), beside: beside, time: ClaudeNow.hm(s.at), day: k.day) {
                Text(ClaudeJobs.briefName(day: s.day, slot: s.slot, today: store.today)).font(.nx(.callout, .medium))
                Text(s.needs.isEmpty ? "Nothing for you" : s.needs.count == 1 ? "1 thing for you" : "\(s.needs.count) things for you")
                    .font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("claude-done-brief")
        }
    }

    /// words under the thread, in line with the knots' own
    private func aside<C: View>(@ViewBuilder _ words: () -> C) -> some View {
        words()
            .fixedSize(horizontal: false, vertical: true)
            .padding(.leading, ClaudeKnotSize(beside: beside).words)
            .padding(.vertical, 6)
    }
}

/// A way on in Claude's blue, a finger tall.
private struct ClaudeWay: View {
    let words: String
    var body: some View {
        Text(words)
            .font(.nx(.subheadline, .medium))
            .foregroundStyle(Theme.claude)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
    }
}

/// One thing Claude did: its words, whose message asked, the draft it wrote, Open and Undo.
private struct ClaudeDidRow: View {
    let d: ClaudeNow.Did
    let day: String
    let beside: Bool
    @Environment(NexusStore.self) private var store
    @Environment(\.openURL) private var openURL
    private var now: ClaudeNow { .shared }

    private var url: URL? {
        d.link.isEmpty || d.link == "nexus://notices" || d.link == "nexus://claude" ? nil : URL(string: d.link)
    }

    var body: some View {
        ClaudeKnotRow(kind: .done(ClaudeSigns.did(d.what)), beside: beside, time: ClaudeNow.hm(d.at), day: day) {
            Text(d.words).font(.nx(.callout, .medium)).strikethrough(d.undone)
                .foregroundStyle(d.undone ? Kit.muted : Kit.ink)
            let from = [d.from, d.why].filter { !$0.isEmpty }.joined(separator: " · ")
            if !from.isEmpty { Text(from).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            if !d.text.isEmpty { draft }
            if url != nil || !d.change.isEmpty { ways }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("did-row")
    }

    private var draft: some View {
        Text(d.text)
            .font(.nx(.callout))
            .foregroundStyle(d.undone ? Kit.muted : Kit.ink)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Kit.page, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
            .padding(.top, 5)
    }

    private var ways: some View {
        HStack(spacing: 22) {
            if let url {
                Button { openURL(url) } label: { ClaudeWay(words: "Open") }.accessibilityIdentifier("did-open")
            }
            if d.undone {
                Text("Undone").font(.nx(.subheadline)).foregroundStyle(Kit.muted).frame(minHeight: 44)
            } else if !d.change.isEmpty {
                Button { Task { await now.undo(d, store: store) } } label: { ClaudeWay(words: "Undo") }
                    .disabled(now.busy)
                    .accessibilityIdentifier("did-undo")
            }
        }
        .buttonStyle(.plain)
        // the finger's height reaches into the row's own space, so the thread stays close
        .padding(.vertical, -6)
    }
}

// MARK: a knot

/// where the line and the words stand
private struct ClaudeKnotSize {
    let beside: Bool
    var time: CGFloat { beside ? 74 : 0 }
    var knot: CGFloat { 32 }
    var line: CGFloat { time + knot / 2 }
    var words: CGFloat { time + knot + 10 }
}

private enum ClaudeKnotKind: Equatable {
    case next(first: Bool), now, done(String)
}

/// One knot of the thread: its time (with the day when that changes), the knot on its line, the words.
private struct ClaudeKnotRow<Words: View>: View {
    let kind: ClaudeKnotKind
    let beside: Bool
    let time: String
    let day: String
    @ViewBuilder let words: () -> Words

    private var at: ClaudeKnotSize { ClaudeKnotSize(beside: beside) }
    private var isNow: Bool { kind == .now }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            if beside {
                besideTime.frame(width: at.time - 6, alignment: .trailing).padding(.trailing, 6)
            }
            ClaudeKnotDot(kind: kind).frame(width: at.knot, height: isNow ? 32 : 24)
            VStack(alignment: .leading, spacing: 2) {
                if !beside { aboveTime }
                words()
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 10)
            .padding(.top, isNow && beside ? 5 : 2)
        }
        .padding(.vertical, isNow ? 13 : 8)
        .background(alignment: .topLeading) { line }
    }

    private var besideTime: some View {
        VStack(alignment: .trailing, spacing: 0) {
            if !day.isEmpty { Text(day).font(.nx(.caption)).foregroundStyle(Kit.muted) }
            Text(time)
                .font(.nx(.footnote, isNow ? .semibold : .regular))
                .monospacedDigit()
                .foregroundStyle(isNow ? Theme.claude : Kit.muted)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .padding(.top, isNow ? 8 : 4)
    }

    private var aboveTime: some View {
        Text(day.isEmpty ? time : "\(day) \(time)")
            .font(.nx(.footnote, isNow ? .semibold : .regular))
            .monospacedDigit()
            .foregroundStyle(isNow ? Theme.claude : Kit.muted)
    }

    private var line: some View {
        ClaudeLine()
            .stroke(Theme.claude.opacity(0.45), style: stroke)
            .frame(width: 2)
            .padding(.leading, at.line - 1)
            // the topmost line starts at its knot: nothing is known past it
            .padding(.top, kind == .next(first: true) ? 20 : 0)
            .accessibilityHidden(true)
    }

    private var stroke: StrokeStyle {
        if case .next = kind { return StrokeStyle(lineWidth: 2, lineCap: .round, dash: [0.1, 6]) }
        return StrokeStyle(lineWidth: 2)
    }
}

private struct ClaudeLine: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.midX, y: r.minY))
        p.addLine(to: CGPoint(x: r.midX, y: r.maxY))
        return p
    }
}

private struct ClaudeKnotDot: View {
    let kind: ClaudeKnotKind

    var body: some View {
        switch kind {
        case .next:
            Circle().fill(Kit.page).frame(width: 12, height: 12)
                .overlay { Circle().stroke(Theme.claude.opacity(0.7), lineWidth: 2) }
        case .now:
            Image(systemName: "sparkles").font(.system(size: 14, weight: .semibold)).foregroundStyle(Kit.page)
                .frame(width: 32, height: 32)
                .background(Theme.claude, in: Circle())
                .background { Circle().fill(Theme.claude.opacity(0.16)).padding(-5) }
        case .done(let icon):
            Image(systemName: icon).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.claude)
                .frame(width: 24, height: 24)
                .background(Kit.page, in: Circle())
        }
    }
}
