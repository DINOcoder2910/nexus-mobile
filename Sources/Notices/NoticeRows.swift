import SwiftUI
import NexusCore

/// Each kind's sign, name and colour, as the laptop's (desktop/src/notices/Stack.tsx `kindIcon`, notices.css `--k`).
enum NoticeLook {
    static func icon(_ kind: String) -> String {
        switch kind {
        case "mail": return "envelope"
        case "whatsapp", "message": return "bubble.left"
        case "call": return "phone"
        case "event": return "calendar"
        case "plan", "timer", "focus": return "clock"
        case "deadline": return "flag"
        case "paying": return "creditcard"
        case "claude", "sweep": return "sparkles"
        case "schoology": return "graduationcap"
        default: return "bell"
        }
    }

    static func name(_ kind: String) -> String {
        switch kind {
        case "mail": return "Mail"
        case "whatsapp": return "WhatsApp"
        case "message": return "Messages"
        case "call": return "Call"
        case "event": return "Calendar"
        case "plan": return "Plan"
        case "timer": return "Timer"
        case "focus": return "Focus"
        case "deadline": return "Deadlines"
        case "paying": return "What I pay for"
        case "remind": return "Reminder"
        case "claude": return "Claude"
        case "sweep": return "Claude’s sweep"
        case "schoology": return "Schoology"
        case "live": return "Live help"
        default: return "Nexus"
        }
    }

    static func colour(_ kind: String) -> Color {
        switch kind {
        case "mail": return Theme.workstream("blue", key: "")
        case "whatsapp": return Theme.workstream("green", key: "")
        case "message", "plan": return Theme.workstream("teal", key: "")
        case "call": return Theme.late
        case "deadline": return Theme.dynamic(Tok.warn)
        case "remind": return Theme.workstream("amber", key: "")
        case "claude", "sweep": return Theme.claude
        case "focus", "timer": return Theme.workstream("slate", key: "")
        case "schoology": return Theme.workstream("violet", key: "")
        default: return Theme.accent
        }
    }
}

/// What a notice's buttons do. `snooze` nil: iOS wouldn't let it come again.
struct NoticeActs {
    var open: @MainActor (NoticeEntry) -> Void
    var done: @MainActor (NoticeEntry) -> Void
    var snooze: (@MainActor (NoticeEntry) -> Void)?
    var dismiss: @MainActor (NoticeEntry) -> Void

    /// the buttons it has now, in the laptop's order
    func offered(_ n: NoticeEntry) -> [String] {
        n.actions.filter { ["done", "open"].contains($0) || ($0 == "snooze" && snooze != nil) }
    }

    static func label(_ a: String) -> String { a == "done" ? "Done" : a == "snooze" ? "Snooze 10 min" : "Open" }

    @MainActor
    func run(_ a: String, _ n: NoticeEntry) {
        switch a {
        case "done": done(n)
        case "snooze": snooze?(n)
        default: open(n)
        }
    }
}

/// The kit's small button with a finger's height round it.
struct NoticeButton: ButtonStyle {
    var main = false

    func makeBody(configuration: Configuration) -> some View {
        KitButtonStyle(kind: main ? .tone : .plain, small: true).makeBody(configuration: configuration)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
    }
}

private struct NoticeSign: View {
    let kind: String
    var size: CGFloat = 28

    var body: some View {
        let c: Color = NoticeLook.colour(kind)
        Image(systemName: NoticeLook.icon(kind)).font(.system(size: size * 0.48, weight: .medium)).foregroundStyle(c)
            .frame(width: size, height: size)
            .background(c.opacity(0.14), in: RoundedRectangle(cornerRadius: Kit.chipRadius, style: .continuous))
            .accessibilityLabel(NoticeLook.name(kind))
    }
}

// MARK: needs you

/// What still waits for a press, with its buttons in sight.
struct NoticeNeeds: View {
    let list: [NoticeEntry]
    /// the buttons beside the words; else under them
    let wide: Bool
    let acts: NoticeActs

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "Needs you", count: list.count)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("notices-needs")
            VStack(spacing: 0) {
                ForEach(list) { n in
                    if n.id != list.first?.id { Rectangle().fill(Kit.line).frame(height: 1).padding(.leading, 60) }
                    NoticeNeedRow(notice: n, wide: wide, acts: acts).id(n.id)
                }
            }
            .kitSurface()
        }
    }
}

private struct NoticeNeedRow: View {
    let notice: NoticeEntry
    let wide: Bool
    let acts: NoticeActs

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: wide ? .center : .top, spacing: 12) {
                NoticeSign(kind: notice.kind, size: 34)
                words.padding(.top, wide ? 0 : 1)
                if wide { buttons.fixedSize() }
                clear.padding(.top, wide ? 0 : -6)
            }
            if !wide { FlowRow(spacing: 4) { each }.padding(.leading, 46) }
        }
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .padding(.top, 12)
        .padding(.bottom, wide ? 12 : 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("notice-need-\(notice.kind)")
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(notice.title).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink)
            Text(under).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var under: String {
        let time: String = NoticeGroups.timeOf(notice.at)
        return notice.body.isEmpty ? time : "\(time) · \(NoticeWords.line(notice.body))"
    }

    private var buttons: some View { HStack(spacing: 4) { each } }

    private var each: some View {
        let l: [String] = acts.offered(notice)
        return ForEach(l, id: \.self) { a in
            Button(NoticeActs.label(a)) { acts.run(a, notice) }
                .buttonStyle(NoticeButton(main: a == l.first))
                .accessibilityIdentifier("notice-\(a)-\(notice.kind)")
        }
    }

    private var clear: some View {
        Button { acts.dismiss(notice) } label: {
            Image(systemName: "xmark").font(.system(size: 13, weight: .medium)).foregroundStyle(Kit.faint)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Dismiss: \(notice.title)")
        .accessibilityIdentifier("notice-dismiss-\(notice.kind)")
    }
}

enum NoticeWords {
    static func line(_ body: String) -> String {
        body.split(separator: "\n").map(String.init).joined(separator: " · ")
    }
}

// MARK: the groups

/// One group: when and how many (beside its notices on a wide page, else above them), and what is over folded to one line.
struct NoticeGroupView: View {
    let group: NoticeGroups.Group
    let wide: Bool
    let fresh: Set<String>
    let picked: String?
    let acts: NoticeActs
    @State private var more = false
    @State private var overOpen = false

    /// this many at first
    private var most: Int { group.kind == .day ? 3 : 6 }
    private var held: Bool { group.kind == .focus }

    var body: some View {
        content
            .padding(held ? 14 : 0)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(held ? Kit.rests : Color.clear, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
            .onChange(of: picked) { _, id in reveal(id) }
    }

    @ViewBuilder
    private var content: some View {
        if wide {
            HStack(alignment: .top, spacing: 20) {
                head.frame(width: 180, alignment: .leading).padding(.top, 10)
                rows
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                head
                rows
            }
        }
    }

    private var head: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(group.title).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink)
            Text(said).font(.nx(.footnote)).foregroundStyle(Kit.muted)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier(held ? "notices-held" : "notices-group-\(group.id)")
    }

    /// "4 came in, 2:20pm to 3:40pm. 1 above needs you."
    private var said: String {
        var s: String = "\(group.came) came in"
        if held {
            let from: String = NoticeGroups.timeOf(group.from)
            let to: String = NoticeGroups.timeOf(group.to)
            s += ", " + (group.day.isEmpty ? "" : "\(group.day), ") + from + (from == to ? "" : " to \(to)")
        }
        if let e = group.ended { s += ". Ended \(NoticeGroups.timeOf(e))" }
        if group.needs > 0 { s += ". \(group.needs) above need\(group.needs == 1 ? "s" : "") you" }
        return s
    }

    private var rows: some View {
        // one more than the fold is shown rather than folded
        let shown: [NoticeEntry] = more || group.rows.count <= most + 1 ? group.rows : Array(group.rows.prefix(most))
        let left: Int = group.rows.count - shown.count
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(shown) { n in row(n, over: false) }
            if left > 0 { fold("\(left) more", open: false, id: "notices-more") { more = true } }
            if !group.over.isEmpty {
                fold(NoticeGroups.overWords(group.over), open: overOpen, id: "notices-over") { overOpen.toggle() }
                if overOpen { ForEach(group.over) { n in row(n, over: true) } }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ n: NoticeEntry, over: Bool) -> some View {
        NoticeRow(notice: n, over: over, wide: wide, fresh: fresh.contains(n.id), picked: picked == n.id, acts: acts).id(n.id)
    }

    private func fold(_ words: String, open: Bool, id: String, _ run: @escaping () -> Void) -> some View {
        Button { withAnimation(Kit.snap) { run() } } label: {
            HStack(spacing: 8) {
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).rotationEffect(.degrees(open ? 90 : 0))
                    .frame(width: 28)
                Text(words).font(.nx(.subheadline))
                Spacer(minLength: 0)
            }
            .foregroundStyle(Kit.muted)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(open ? "Open" : "Closed")
        .accessibilityIdentifier(id)
    }

    /// one picked on the day line comes out of its fold
    private func reveal(_ id: String?) {
        guard let id else { return }
        if group.over.contains(where: { $0.id == id }) { overOpen = true }
        if let i = group.rows.firstIndex(where: { $0.id == id }), i >= most { more = true }
    }
}

/// A notice that asks for nothing: a press opens what it is about, ⋯ has the rest.
private struct NoticeRow: View {
    let notice: NoticeEntry
    let over: Bool
    let wide: Bool
    let fresh: Bool
    let picked: Bool
    let acts: NoticeActs

    private var offered: [String] { acts.offered(notice) }

    var body: some View {
        HStack(alignment: .center, spacing: 0) {
            if offered.contains("open") {
                Button { acts.open(notice) } label: { say }.buttonStyle(.plain)
                    .accessibilityIdentifier("notice-row-\(notice.kind)")
            } else {
                say.accessibilityElement(children: .combine).accessibilityIdentifier("notice-row-\(notice.kind)")
            }
            if !over { menu }
        }
        .background(picked ? Kit.accentWash : Color.clear, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
    }

    private var say: some View {
        HStack(alignment: .center, spacing: 12) {
            NoticeSign(kind: notice.kind)
            VStack(alignment: .leading, spacing: 1) {
                Text(notice.title).font(.nx(.callout, over ? .regular : .semibold)).foregroundStyle(over ? Kit.muted : Kit.ink)
                if !notice.body.isEmpty { Text(NoticeWords.line(notice.body)).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(3) }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .trailing, spacing: 1) {
                HStack(spacing: 5) {
                    if fresh { Circle().fill(Theme.accent).frame(width: 6, height: 6).accessibilityLabel("New") }
                    Text(NoticeGroups.timeOf(notice.at)).monospacedDigit()
                }
                if let a = notice.acted { Text(NoticeGroups.actedWord(a)) }
            }
            .font(.nx(.footnote)).foregroundStyle(Kit.muted)
            .fixedSize()
        }
        .padding(.vertical, 8)
        .padding(.trailing, over ? 8 : 0)
        .frame(minHeight: 48)
        .contentShape(Rectangle())
    }

    private var menu: some View {
        Menu {
            ForEach(offered, id: \.self) { a in Button(NoticeActs.label(a)) { acts.run(a, notice) } }
            Button("Dismiss") { acts.dismiss(notice) }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 14, weight: .medium)).foregroundStyle(Kit.faint)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .accessibilityLabel("More for \(notice.title)")
        .accessibilityIdentifier("notice-more-\(notice.kind)")
    }
}
