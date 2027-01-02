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
        case "date": return "gift"
        case "claude", "sweep": return "sparkles"
        case "schoology": return "graduationcap"
        case "page": return "globe"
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
        case "date": return "Birthdays and dates"
        case "remind": return "Reminder"
        case "claude": return "Claude"
        case "sweep": return "Claude’s sweep"
        case "schoology": return "Schoology"
        case "live": return "Live help"
        case "page": return "Page alerts"
        default: return "Nexus"
        }
    }

    static func colour(_ kind: String) -> Color {
        switch kind {
        case "mail", "page": return Theme.workstream("blue", key: "")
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
    /// Settings, Reminders: what notifies him
    var settings: @MainActor () -> Void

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
            .modifier(NoticeTap())
    }
}

/// at least what a finger needs on this device
private struct NoticeTap: ViewModifier {
    @Environment(\.space) private var space
    func body(content: Content) -> some View { content.frame(minHeight: space.tap).contentShape(Rectangle()) }
}

/// All a notice can do, for its hold menu and its ⋯: why it came as it did on top, then its buttons.
private struct NoticeMenu: View {
    let notice: NoticeEntry
    let acts: NoticeActs

    var body: some View {
        if let why = NoticeWords.why(notice) { Section(why) { items } } else { items }
        Divider()
        Button { acts.settings() } label: { Label("Choose what notifies you", systemImage: "slider.horizontal.3") }
    }

    @ViewBuilder private var items: some View {
        // (one he answered can still be opened)
        ForEach(acts.offered(notice).filter { notice.acted == nil || $0 == "open" }, id: \.self) { a in
            Button(NoticeActs.label(a)) { acts.run(a, notice) }
        }
        if notice.acted == nil { Button("Dismiss") { acts.dismiss(notice) } }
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

enum NoticeWords {
    static func line(_ body: String) -> String {
        body.split(separator: "\n").map(String.init).joined(separator: " · ")
    }

    /// what this device knows of why it came as it did: the focus mode that held it
    static func why(_ n: NoticeEntry) -> String? { n.held.map { "Came quietly: \($0) was on" } }
}

// MARK: needs you

/// What still waits for a press. The first shows its buttons; a press on another brings that one's out instead.
struct NoticeNeeds: View {
    let list: [NoticeEntry]
    let fresh: Set<String>
    /// picked by him; the first when that one is gone
    @Binding var pick: String?
    /// just pressed on the band
    let shown: String?
    let acts: NoticeActs
    @Environment(\.space) private var space

    @Environment(\.horizontalSizeClass) private var across
    private let folds = PhoneFolds("notices")
    private var phone: Bool { Device.isPhone && across == .compact }

    private var on: String? { list.contains { $0.id == pick } ? pick : list.first?.id }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PagePart("Needs you", page: "notices", id: "needs", count: list.isEmpty ? "nothing" : "\(list.count)", startsOpen: true, gap: 0,
                     held: folds("needs"), named: "notices-needs") { head } content: { rows }
                .padding(.horizontal, phone ? space.colPad : 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // (a press on the band goes to one that is in here)
        .onChange(of: shown, initial: true) { _, id in if let id, list.contains(where: { $0.id == id }) { folds("needs").wrappedValue = true } }
    }

    private var head: some View {
            SectionTitle(title: "Needs you", count: list.isEmpty ? nil : list.count)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("notices-needs")
                .padding(.horizontal, space.colPad)
                .padding(.bottom, 8)
    }

    @ViewBuilder
    private var rows: some View {
            if list.isEmpty {
                Text("Nothing is waiting for you.").font(.nx(.callout)).foregroundStyle(Kit.muted)
                    .padding(.horizontal, phone ? 0 : space.colPad)
                    .accessibilityIdentifier("notices-needs-none")
            }
            ForEach(list) { n in
                NoticeNeedRow(notice: n, on: n.id == on, fresh: fresh.contains(n.id), shown: n.id == shown, acts: acts) {
                    withAnimation(Kit.snap) { pick = n.id }
                }
                .id("row " + n.id)
            }
            .padding(.horizontal, phone ? -space.colPad : 0)
    }
}

private struct NoticeNeedRow: View {
    let notice: NoticeEntry
    let on: Bool
    let fresh: Bool
    let shown: Bool
    let acts: NoticeActs
    let pick: () -> Void
    @Environment(\.space) private var space
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Button(action: pick) { say }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier("notice-pick-\(notice.kind)")
            if on { FlowRow(spacing: 6) { each }.padding(.leading, 46) }
        }
        .padding(.horizontal, space.colPad)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: space.row2, alignment: .leading)
        .background(shown ? Kit.accentWash : on ? Kit.rests : Color.clear)
        .contentShape(Rectangle())
        .contextMenu { NoticeMenu(notice: notice, acts: acts) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("notice-need-\(notice.kind)")
    }

    private var say: some View {
        HStack(alignment: .top, spacing: 12) {
            NoticeSign(kind: notice.kind, size: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(notice.title).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink)
                if !notice.body.isEmpty { Text(NoticeWords.line(notice.body)).font(.nx(.subheadline)).foregroundStyle(Kit.muted) }
                if type.isAccessibilitySize { time }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            if !type.isAccessibilitySize { time.padding(.top, 3) }
        }
        .frame(minHeight: space.tap)
        .contentShape(Rectangle())
    }

    private var time: some View { NoticeTime(notice: notice, fresh: fresh) }

    @ViewBuilder private var each: some View {
        let l: [String] = acts.offered(notice)
        ForEach(l, id: \.self) { a in
            Button(NoticeActs.label(a)) { acts.run(a, notice) }
                .buttonStyle(NoticeButton(main: a == l.first))
                .accessibilityIdentifier("notice-\(a)-\(notice.kind)")
        }
        Button("Dismiss") { acts.dismiss(notice) }
            .buttonStyle(NoticeButton())
            .accessibilityLabel("Dismiss: \(notice.title)")
            .accessibilityIdentifier("notice-dismiss-\(notice.kind)")
    }
}

/// When it came, with a dot while he hadn't seen it before.
private struct NoticeTime: View {
    let notice: NoticeEntry
    let fresh: Bool

    var body: some View {
        HStack(spacing: 5) {
            if fresh { Circle().fill(Theme.accent).frame(width: 6, height: 6).accessibilityLabel("New") }
            Text(NoticeGroups.timeOf(notice.at)).monospacedDigit()
        }
        .font(.nx(.footnote)).foregroundStyle(Kit.muted)
        .fixedSize()
    }
}

// MARK: what came in

/// One group: when and how many (beside its notices on a wide column, else above them), and what is over folded to one line.
struct NoticeGroupView: View {
    let group: NoticeGroups.Group
    let wide: Bool
    /// among several days: a focus group says its own
    let dated: Bool
    let fresh: Set<String>
    let picked: String?
    let acts: NoticeActs
    @Environment(\.space) private var space
    @State private var more = false
    @State private var overOpen = false
    @Environment(\.horizontalSizeClass) private var across
    private let folds = PhoneFolds("notices")
    private var phone: Bool { Device.isPhone && across == .compact }

    /// this many at first
    private static let most = 6
    private var held: Bool { group.kind == .focus }

    var body: some View {
        content
            .padding(.vertical, phone ? 0 : space.partGap / 2)
            .frame(maxWidth: .infinity, alignment: .leading)
            // (a tab opened by a press on the band draws its group with the notice already picked)
            .onChange(of: picked, initial: true) { _, id in reveal(id) }
    }

    @ViewBuilder
    private var content: some View {
        if wide {
            HStack(alignment: .top, spacing: 16) {
                head.frame(width: 170, alignment: .leading).padding(.top, 10)
                rows
            }
        } else {
            PagePart(group.title, page: "notices", id: group.id, count: held ? "\(count), \(when)" : count, gap: 0,
                     held: folds(group.id), named: held ? "notices-held" : "notices-group-\(group.id)") {
                head.padding(.bottom, 4)
            } content: {
                rows
            }
        }
    }

    private var head: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(group.title).font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink)
            if wide {
                if held { Text(when) }
                Text(count)
            } else {
                Text(held ? "\(when) · \(count)" : count)
            }
        }
        .font(.nx(.footnote)).foregroundStyle(Kit.muted)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier(held ? "notices-held" : "notices-group-\(group.id)")
    }

    /// "2:20pm to 3:40pm": to the focus's end when that is known, else to the last notice it held
    private var when: String {
        let from: String = NoticeGroups.timeOf(group.from)
        let to: String = NoticeGroups.timeOf(group.ended ?? group.to)
        return (dated && !group.day.isEmpty ? "\(group.day), " : "") + from + (from == to ? "" : " to \(to)")
    }

    private var count: String {
        "\(group.came) came in" + (group.needs > 0 ? ", \(group.needs) need\(group.needs == 1 ? "s" : "") you" : "")
    }

    private var rows: some View {
        // one more than the fold is shown rather than folded
        let shown: [NoticeEntry] = more || group.rows.count <= Self.most + 1 ? group.rows : Array(group.rows.prefix(Self.most))
        let left: Int = group.rows.count - shown.count
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(shown) { n in row(n, over: false) }
            if left > 0 { fold("\(left) more", open: false, id: "notices-more") { more = true } }
            if !group.over.isEmpty {
                fold("Over: " + NoticeGroups.overWords(group.over), open: overOpen, id: "notices-over") { overOpen.toggle() }
                if overOpen { ForEach(group.over) { n in row(n, over: true) } }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ n: NoticeEntry, over: Bool) -> some View {
        NoticeRow(notice: n, over: over, fresh: fresh.contains(n.id), picked: picked == n.id, acts: acts).id("row " + n.id)
    }

    private func fold(_ words: String, open: Bool, id: String, _ run: @escaping () -> Void) -> some View {
        Button { withAnimation(Kit.snap) { run() } } label: {
            HStack(spacing: 8) {
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).rotationEffect(.degrees(open ? 90 : 0))
                    .frame(width: 16)
                Text(words).font(.nx(.subheadline)).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .foregroundStyle(Kit.muted)
            .frame(minHeight: max(space.tap, 36))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(open ? "Open" : "Closed")
        .accessibilityIdentifier(id)
    }

    /// one picked on the band comes out of its fold
    private func reveal(_ id: String?) {
        guard let id else { return }
        if (group.rows + group.over).contains(where: { $0.id == id }) { folds(group.id).wrappedValue = true }
        if group.over.contains(where: { $0.id == id }) { overOpen = true }
        if let i = group.rows.firstIndex(where: { $0.id == id }), i >= Self.most { more = true }
    }
}

/// A notice that asks for nothing: when, whose it is and what it says. A press opens what it is about, ⋯ and a hold have the rest.
private struct NoticeRow: View {
    let notice: NoticeEntry
    let over: Bool
    let fresh: Bool
    let picked: Bool
    let acts: NoticeActs
    @Environment(\.space) private var space
    @Environment(\.dynamicTypeSize) private var type
    /// the widest time ("12:20pm") with its dot
    @ScaledMetric(relativeTo: .footnote) private var timeWidth: CGFloat = 66

    var body: some View {
        HStack(alignment: .center, spacing: 0) {
            if acts.offered(notice).contains("open") {
                Button { acts.open(notice) } label: { say }.buttonStyle(.plain)
                    .accessibilityIdentifier("notice-row-\(notice.kind)")
            } else {
                say.accessibilityElement(children: .combine).accessibilityIdentifier("notice-row-\(notice.kind)")
            }
            if !over { menu }
        }
        .background(picked ? Kit.accentWash : Color.clear, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
        .contentShape(Rectangle())
        .contextMenu { NoticeMenu(notice: notice, acts: acts) }
    }

    private var say: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if !type.isAccessibilitySize { NoticeTime(notice: notice, fresh: fresh).frame(minWidth: timeWidth, alignment: .leading) }
            Image(systemName: NoticeLook.icon(notice.kind)).font(.nx(.footnote, .medium)).foregroundStyle(NoticeLook.colour(notice.kind))
                .frame(width: 22)
                .accessibilityLabel(NoticeLook.name(notice.kind))
            VStack(alignment: .leading, spacing: 2) {
                words.multilineTextAlignment(.leading).lineLimit(type.isAccessibilitySize ? nil : 3)
                if type.isAccessibilitySize { NoticeTime(notice: notice, fresh: fresh) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            if let a = notice.acted { Text(NoticeGroups.actedWord(a)).font(.nx(.footnote)).foregroundStyle(Kit.muted).fixedSize() }
        }
        .padding(.vertical, 6)
        .frame(minHeight: max(space.tap, space.row - 6))
        .contentShape(Rectangle())
        .opacity(over ? 0.75 : 1)
    }

    /// the title and what it says after it, on one line where that fits
    private var words: Text {
        let title: Text = Text(notice.title).font(.nx(.callout, over ? .regular : .semibold)).foregroundStyle(over ? Kit.muted : Kit.ink)
        guard !notice.body.isEmpty else { return title }
        let body: Text = Text(NoticeWords.line(notice.body)).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
        return Text("\(title)  \(body)")
    }

    private var menu: some View {
        Menu { NoticeMenu(notice: notice, acts: acts) } label: {
            Image(systemName: "ellipsis").font(.system(size: 14, weight: .medium)).foregroundStyle(Kit.faint)
                .frame(width: max(space.tap, 36), height: max(space.tap, 36)).contentShape(Rectangle())
        }
        .accessibilityLabel("More for \(notice.title)")
        .accessibilityIdentifier("notice-more-\(notice.kind)")
    }
}
