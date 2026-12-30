import SwiftUI
import NexusCore

/// Claude › Today (Dec 23 2026; its new layout Dec 28 2026, the laptop's desktop/src/claude/Day.tsx): the brief in one blue band with
/// what is worth knowing and the box to ask in, what needs him under it with its first drafted reply open (ClaudeDraft.swift), and
/// Claude's day down the side: what comes next (dotted, the soonest just above now), now, and what Claude did (solid), each with Open
/// and Undo; NexusCore's ClaudeDay works its order and days out. From 840 pt the two stand side by side, each scrolling on its own;
/// narrower, and on the iPhone, his day follows under everything.
struct ClaudeDayView: View {
    /// the room the Claude place has (0: not measured yet)
    let width: CGFloat
    @Environment(NexusStore.self) private var store
    @Environment(\.horizontalSizeClass) private var size
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.space) private var space
    private var now: ClaudeNow { .shared }

    private var roomy: Bool { !Device.isPhone && size == .regular && !type.isAccessibilitySize }
    private var phone: Bool { Device.isPhone && size == .compact }
    private var twoSides: Bool { roomy && (width == 0 || width >= PanesPlan.wide) }

    var body: some View {
        if twoSides {
            HStack(spacing: 0) {
                ScrollView { ClaudeBriefSide(large: true).padding(.bottom, space.partGap) }
                    .refreshable { await now.load(store) }
                    .frame(maxWidth: .infinity)
                Kit.line.frame(width: 1).ignoresSafeArea(edges: .bottom).accessibilityHidden(true)
                ScrollView { day(beside: true).padding(.vertical, space.partGap) }
                    .refreshable { await now.load(store) }
                    .frame(width: min(440, max(340, (width * 0.31).rounded())))
            }
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: phone ? 10 : space.partGap) {
                    ClaudeBriefSide(large: false)
                    if !phone { Kit.line.frame(height: 1).accessibilityHidden(true) }
                    day(beside: roomy && width >= 480)
                    VStack(alignment: .leading, spacing: 6) {
                        ClaudeStatus(now: now)
                        ClaudeCost(now: now)
                        ClaudeTokensLink()
                    }
                    .padding(.horizontal, space.colPad)
                }
                .padding(.bottom, phone ? PhonePlus.room : space.partGap)
            }
            .refreshable { await now.load(store) }
        }
    }

    private func day(beside: Bool) -> some View {
        TimelineView(.everyMinute) { t in ClaudeThread(at: t.date, beside: beside) }
            .padding(.horizontal, space.colPad)
    }
}

/// The band's blue, a little deeper towards one corner.
private struct ClaudeStage: View {
    var body: some View {
        Theme.claudeTint.overlay {
            LinearGradient(colors: [Theme.claude.opacity(0.16), Theme.claude.opacity(0)], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }
}

// MARK: the brief

private struct ClaudeBriefSide: View {
    let large: Bool
    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    private var now: ClaudeNow { .shared }
    private var route: ClaudePlaceRoute { .shared }

    /// the draft he opened, or none after Not now; until he picks, the first one that waits stands open
    private enum Pick: Equatable { case first, folded, one(String) }
    @State private var pick = Pick.first
    @Environment(\.horizontalSizeClass) private var size
    private var phone: Bool { Device.isPhone && size == .compact }
    /// (iPhone) the whole brief, not its first three lines
    @State private var all = false

    private var needs: [ClaudeNow.Need] {
        let today = now.needsToday(store.today)
        return today.isEmpty ? now.sweep?.needs ?? [] : today
    }

    var body: some View {
        let needs = self.needs
        let drafts = now.draftsToday(store.today)
        // the drafts that answer none of what needs him: they get a list of their own
        let links = Set(needs.map(\.link)).subtracting([""])
        let loose = Array(drafts.filter { !links.contains($0.link) }.prefix(3))
        let open: String? = opened(needs.compactMap { n in n.link.isEmpty ? nil : drafts.first { $0.link == n.link } } + loose)
        VStack(alignment: .leading, spacing: phone ? 6 : space.partGap) {
            band
            VStack(alignment: .leading, spacing: phone ? 6 : space.partGap) {
                if !needs.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        PagePart("Needs you", page: "claude", id: "needs", count: "\(needs.count)", startsOpen: true) {
                            ClaudeStageHead(title: "Needs you", count: needs.count)
                        } content: {
                        ForEach(needs) { n in
                            let d = n.link.isEmpty ? nil : drafts.first { $0.link == n.link }
                            ClaudeNeedRow(id: "sweep-need", icon: ClaudeSigns.need(n.kind), title: n.title, why: n.why, link: n.link, draft: d,
                                          open: d != nil && d?.id == open, pick: choose)
                        }
                        }
                    }
                }
                if !loose.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        PagePart("Drafts for you to send", page: "claude", id: "drafts", count: "\(loose.count)", startsOpen: true) {
                            ClaudeStageHead(title: "Drafts for you to send", count: nil)
                        } content: {
                        ForEach(loose) { d in
                            ClaudeNeedRow(id: "claude-draft", icon: ClaudeSigns.did("reply"), title: d.from, why: d.why, link: d.link, draft: d,
                                          open: d.id == open, pick: choose)
                        }
                        }
                    }
                }
            }
            .padding(.horizontal, space.colPad)
        }
    }

    private func choose(_ id: String?) {
        if let id { pick = Pick.one(id) } else { pick = Pick.folded }
    }

    private func opened(_ drafts: [ClaudeNow.Did]) -> String? {
        switch pick {
        case .folded: return nil
        case .one(let id): return id
        case .first: return drafts.first { !route.answered.contains($0.link) }?.id
        }
    }

    private var band: some View {
        VStack(alignment: .leading, spacing: phone ? 12 : 16) {
            if phone, let s = now.sweep { brief(s) } else { top }
            ClaudeAskBox()
        }
        .padding(.horizontal, space.colPad)
        .padding(.vertical, phone ? 14 : space.partGap)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { ClaudeStage() }
    }

    /// Which brief, and its words in three lines; a press opens the rest.
    private func brief(_ s: ClaudeNow.Sweep) -> some View {
        Button { withAnimation(Kit.snap) { all.toggle() } } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text("\(ClaudeJobs.briefName(day: s.day, slot: s.slot, today: store.today)), \(ClaudeNow.hm(s.at))")
                        .font(.nx(.subheadline, .medium)).monospacedDigit().foregroundStyle(Theme.claude)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.down").font(.system(size: 12, weight: .semibold)).foregroundStyle(Kit.muted)
                        .rotationEffect(.degrees(all ? 180 : 0)).accessibilityHidden(true)
                }
                Text(s.error.isEmpty ? s.headline : "\(s.headline) (\(s.error))")
                    .font(.nx(size: 19, .bold, display: true, relativeTo: .title3)).foregroundStyle(Kit.ink)
                    .lineLimit(all ? nil : s.fyi.isEmpty ? 3 : 2)
                if all {
                    ForEach(Array(s.fyi.enumerated()), id: \.offset) { _, f in
                        Text(f).font(.nx(.callout)).foregroundStyle(Kit.muted)
                    }
                } else if !s.fyi.isEmpty {
                    Text(s.fyi.joined(separator: " ")).font(.nx(.callout)).foregroundStyle(Kit.muted).lineLimit(1)
                }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(all ? "Open" : "Closed")
        .accessibilityIdentifier("sweep-headline")
    }

    @ViewBuilder
    private var top: some View {
        if let s = now.sweep {
            VStack(alignment: .leading, spacing: 8) {
                Text("\(ClaudeJobs.briefName(day: s.day, slot: s.slot, today: store.today)), \(ClaudeNow.hm(s.at))")
                    .font(.nx(.subheadline, .medium)).monospacedDigit().foregroundStyle(Theme.claude)
                headline(s.error.isEmpty ? s.headline : "\(s.headline) (\(s.error))").accessibilityIdentifier("sweep-headline")
                if !s.fyi.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(s.fyi.enumerated()), id: \.offset) { _, f in
                            Text(f).font(.nx(.callout)).foregroundStyle(Kit.muted)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("sweep-fyi")
                        }
                    }
                }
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

/// One thing that waits for him. The row opens it, or the reply Claude drafted for it, which then lies open under it.
private struct ClaudeNeedRow: View {
    let id: String
    let icon: String
    let title: String
    let why: String
    let link: String
    let draft: ClaudeNow.Did?
    let open: Bool
    /// a draft to open by its id; nil: Not now
    let pick: (String?) -> Void
    @Environment(\.openURL) private var openURL
    @Environment(\.space) private var space
    @Environment(\.dynamicTypeSize) private var type
    private var route: ClaudePlaceRoute { .shared }

    private var url: URL? { link.isEmpty ? nil : URL(string: link) }
    /// the Gmail conversation it answers: only that can be sent from here
    private var thread: String? { GmailLink.thread(link) }
    private var answered: Bool { draft != nil && route.answered.contains(link) }
    private var openWords: String { thread != nil ? "Open the mail" : link.hasPrefix("nexus://whatsapp") ? "Open the chat" : "Open" }
    /// little room beside the words: the button stands under them
    private var under: Bool { Device.isPhone || type.isAccessibilitySize }

    private var says: String {
        guard draft != nil, !answered else { return why }
        let stop = why.isEmpty ? "" : ".!?".contains(why.last ?? " ") ? " " : ". "
        return why + stop + "Claude wrote a reply" + (thread != nil ? ", and it goes when you send it." : ".")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 12) {
                words
                if !under { button }
            }
            if under, draft != nil { button.padding(.leading, 32) }
            if let draft, open, !answered { opened(draft).padding(.leading, under ? 0 : 32) }
        }
        .padding(.vertical, 4)
    }

    private var words: some View {
        Button {
            if let draft, !answered { withAnimation(Kit.snap) { pick(open ? nil : draft.id) } } else { go() }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Image(systemName: answered ? "checkmark" : icon).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.claude).frame(width: 20)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.nx(.body, .medium)).foregroundStyle(Kit.ink)
                    if !says.isEmpty { Text(says).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
                    if answered { Text("Answered.").font(.nx(.footnote)).foregroundStyle(Theme.claude) }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if url != nil && draft == nil { Text("Open").font(.nx(.callout, .medium)).foregroundStyle(Theme.claude) }
            }
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, minHeight: space.row, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    @ViewBuilder
    private var button: some View {
        if let draft {
            if open || answered {
                if url != nil {
                    Button(action: go) {
                        Text(openWords).font(.nx(.callout)).foregroundStyle(Kit.muted).frame(minHeight: space.tap).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("sweep-need-open")
                }
            } else {
                Button("See the draft") { withAnimation(Kit.snap) { pick(draft.id) } }.softButton().accessibilityIdentifier("need-see")
            }
        }
    }

    private func fold() { withAnimation(Kit.snap) { pick(nil) } }

    @ViewBuilder
    private func opened(_ d: ClaudeNow.Did) -> some View {
        if let thread {
            ClaudeMailDraft(d: d, thread: thread, openMail: go, fold: fold, sending: { pick(d.id) }, answered: { route.answered.insert(link) })
                .id(d.id)
        } else {
            ClaudeOtherDraft(words: d.text, openWords: openWords, canOpen: url != nil, open: go, fold: fold)
        }
    }

    private func go() { if let url { openURL(url) } }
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
    @Environment(\.horizontalSizeClass) private var size
    private var phone: Bool { Device.isPhone && size == .compact }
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
            PagePart("Claude’s day", page: "claude", id: "day", count: doneToday > 0 ? "\(doneToday) done today" : nil, startsOpen: true, gap: 0) {
                head
            } content: {
                if phone { everyJob }
                nextRows
                nowRow
                if now.read { doneRows }
            }
        }
    }

    private var head: some View {
        HStack {
            Text("Claude’s day").font(.nx(.subheadline, .semibold)).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            everyJob
        }
    }

    private var everyJob: some View {
        Button { route.tab = .jobs } label: { ClaudeWay(words: "Every job") }
            .buttonStyle(.plain)
            .accessibilityIdentifier("claude-next-all")
    }

    private var doneToday: Int { now.doneToday(store.today) }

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
            // (today's drafts are read under what needs him)
            if !d.text.isEmpty, !now.draftsToday(store.today).contains(where: { $0.id == d.id }) { draft }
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
            .background(Kit.rests, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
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
                .background(Theme.claudeTint, in: Circle())
                .background(Kit.page, in: Circle())
        }
    }
}
