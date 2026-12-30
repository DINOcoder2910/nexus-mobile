import SwiftUI
import NexusCore

/// Claude's brief on Notifications, short (the laptop's notices/Brief.tsx): today's headline, when the next one comes and what Claude did
/// by itself today. The whole brief, what needs him from it and every Undo are in the Claude place.
struct NoticesBrief: View {
    let open: () -> Void
    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    @Environment(\.horizontalSizeClass) private var across
    private var now: ClaudeNow { .shared }
    /// (iPhone) the last brief he had open here, and what he pressed since the page came up
    @AppStorage("notices.brief.read") private var readBrief = ""
    @State private var pressed: Bool?

    private var sweep: ClaudeNow.Sweep? {
        guard let s = now.sweep, s.day == store.today, !s.headline.isEmpty else { return nil }
        return s
    }

    /// "2 need you. The next brief comes at 9:00 PM. Today Claude added two tasks."
    private var line: String {
        var l: [String] = []
        let needs: Int = now.needsToday(store.today).count
        if needs > 0 { l.append("\(needs) need\(needs == 1 ? "s" : "") you.") }
        if !now.nextBrief.isEmpty { l.append("The next brief comes at \(now.nextBrief).") }
        l.append(NoticeGroups.didWords(now.did.filter { $0.day == store.today && !$0.undone }.map(\.what)))
        return l.filter { !$0.isEmpty }.joined(separator: " ")
    }

    private var name: String { sweep.map { ClaudeJobs.briefName(day: $0.day, slot: $0.slot, today: store.today) } ?? "Claude’s brief" }
    private var key: String { sweep.map { "\($0.day) \($0.slot)" } ?? "" }
    /// In the morning the brief stands open until he has read it; after that it is its one line.
    private var isOpen: Bool { pressed ?? (!key.isEmpty && key != readBrief && Calendar.current.component(.hour, from: .now) < 12) }

    var body: some View {
        if Device.isPhone && across == .compact { folded } else { whole }
    }

    private var folded: some View {
        VStack(alignment: .leading, spacing: 0) {
            PhoneFold(name, page: "notices", id: "brief", count: isOpen ? nil : sweep?.headline,
                      held: Binding(get: { isOpen }, set: { now in pressed = now; readBrief = key })) {
                VStack(alignment: .leading, spacing: 4) {
                    if let sweep { Text(sweep.headline).font(.nx(.callout)).foregroundStyle(Kit.ink) }
                    if now.read && !line.isEmpty { Text(line).font(.nx(.callout)).foregroundStyle(Kit.muted) }
                    Button("Open Claude", action: open).buttonStyle(NoticeButton()).accessibilityIdentifier("notices-claude")
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 8)
                .onDisappear { if !key.isEmpty { readBrief = key } }
            }
        }
        .padding(.horizontal, space.colPad)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var whole: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center, spacing: 8) {
                SectionTitle(title: name)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Button("Open Claude", action: open).buttonStyle(NoticeButton()).accessibilityIdentifier("notices-claude")
            }
            if let sweep { Text(sweep.headline).font(.nx(.callout)).foregroundStyle(Kit.ink) }
            if now.read && !line.isEmpty { Text(line).font(.nx(.callout)).foregroundStyle(Kit.muted) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, space.colPad)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
