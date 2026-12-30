import SwiftUI
import NexusCore

/// Which tab the Claude place shows. A way in that means a chat (an earlier chat found in Go anywhere, a laptop chat) sets Chats first.
enum ClaudePlaceTab: String, CaseIterable, Identifiable {
    case today, chats, did, jobs, memory, setup
    var id: String { rawValue }
    var label: String {
        switch self {
        case .today: return "Today"
        case .chats: return "Chats"
        case .did: return "What it did"
        case .jobs: return "On its own"
        case .memory: return "Memory"
        case .setup: return "Setup"
        }
    }
    var icon: String {
        switch self {
        case .today: return "sun.max"
        case .chats: return "bubble.left"
        case .did: return "arrow.uturn.backward"
        case .jobs: return "clock"
        case .memory: return "lightbulb"
        case .setup: return "gearshape"
        }
    }
}

@MainActor
@Observable
final class ClaudePlaceRoute {
    static let shared = ClaudePlaceRoute()
    var tab: ClaudePlaceTab = .today
    /// Chats where the list and the chat take turns: the chat is up
    var reading = false
    /// replies seen answered since Nexus opened, by their link: their drafts don't open again
    var answered: Set<String> = []

    /// Chats with the conversation up, not its list
    func chat() {
        ClaudeChatSession.shared.laptopOpen = nil
        reading = true
        tab = .chats
    }

    func pick(_ t: ClaudePlaceTab) {
        if t == .chats { reading = false; ClaudeChatSession.shared.laptopOpen = nil }
        tab = t
    }
}

/// The Claude place on the iPad and iPhone (Dec 21 2026, the laptop's desktop/src/claude/Place.tsx; his "a separate Claude place …
/// without things scattered everywhere"): everything Claude does on its own in one place, a row in the iPad's sidebar and a tile in
/// the iPhone's Go.
/// - The bar (Dec 28 2026): the six tabs, one menu under 760 pt, and what the background costs. What Claude watches and when the next
///   brief comes stand quietly at the foot, on Today's page where it is narrow. (No Catch up now: only a computer runs the brief.)
/// - Today (ClaudeDay.swift): the brief in one band with the box to ask in, what needs him with its first draft open to send
///   (ClaudeDraft.swift), and Claude's day at the side: what comes next, now, and what it did, each with Undo. Home's Claude card
///   shows the brief's top (DayBriefCard).
/// - Chats (ClaudeChats.swift): every chat by day, this device's and the laptop's, with the open one (ClaudeChatView) beside them.
/// - What it did (ClaudeDid.swift): Claude's days, a line for each change with Undo, one Claude alone from the bar's menu.
/// - On its own (ClaudeJobsList.swift): his automations and every job Claude runs by itself, in four groups: name, when, last run,
///   switch. A picked one's details stand at the side (ClaudeJobPages.swift), else All background work: the month's limit, Plan or API
///   (the synced claude/background.json; the iPad has no Local: the G14's model first is one switch).
/// - Memory (ClaudeMemoryTab.swift): topics, their facts and Claude's rules (NEXUS.md) as text. Setup (ClaudeSetup.swift): Plan or API
///   key, what runs where, the chat's models, usage.
/// Notifications keeps one row that opens it (the sweep and Done by Claude moved here, not copied).
struct ClaudePlace: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.horizontalSizeClass) private var size
    @Environment(\.dynamicTypeSize) private var type
    private var route: ClaudePlaceRoute { .shared }
    private var now: ClaudeNow { .shared }
    @Environment(\.space) private var space
    /// the room the place has: a regular iPad with its sidebar open in portrait has no more than a narrow page
    @State private var width: CGFloat = 0

    private var roomy: Bool { !Device.isPhone && size == .regular && !type.isAccessibilitySize }
    /// the tabs stand side by side in the bar; else one menu
    private var phone: Bool { Device.isPhone && size == .compact }
    private var inRow: Bool { roomy && (width == 0 || width >= 760) }
    private var foot: Bool { roomy && width >= PanesPlan.wide && route.tab != .chats }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .safeAreaInset(edge: .bottom, spacing: 0) { if foot { footLine } }
            .background(Kit.page)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .navigationTitle("Claude")
            .navigationBarTitleDisplayMode(.inline)
            .phoneName(route.tab == .today ? "Claude" : route.tab.label, id: "claude-tabs", hint: route.tab.label) { tabRows }
            .toolbar { bar }
            .task(id: store.snapshot.loadedAt) { await now.ensure(store) }
            .onAppear { if ClaudeChatSession.shared.laptopOpen != nil { route.tab = .chats } }
    }

    // MARK: the bar

    @ToolbarContentBuilder private var bar: some ToolbarContent {
        // (the bar's one middle item, whatever the tab: a tab's own page puts nothing there)
        if !phone { ToolbarItem(placement: .principal) {
            HStack(spacing: 14) {
                if inRow && width >= 1000 { Text("Claude").font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink) }
                if inRow { tabs } else { tabMenu }
            }
        } }
        if inRow && width >= PanesPlan.wide && (route.tab == .today || route.tab == .jobs) {
            ToolbarItem(placement: .topBarTrailing) { ClaudeCost(now: now, short: width < 1000) }
        }
        if route.tab == .chats {
            ToolbarItem(placement: .topBarTrailing) { newChat }
        }
    }

    private var newChat: some View {
        let c = ClaudeChatSession.shared.conversation("main")
        return Button {
            // (the one he leaves stays in the list)
            c.clear()
            route.chat()
        } label: {
            if inRow && width >= 1000 { Label("New chat", systemImage: "plus").labelStyle(.titleAndIcon) } else { Label("New chat", systemImage: "plus") }
        }
        .disabled(c.busy)
        .accessibilityIdentifier("claude-new-chat")
    }

    /// how much Claude did today, beside What it did
    private var doneToday: Int { now.doneToday(store.today) }

    private var tabs: some View {
        HStack(spacing: 2) {
            ForEach(ClaudePlaceTab.allCases) { t in
                let on = route.tab == t
                Button { withAnimation(Kit.snap) { route.pick(t) } } label: {
                    HStack(spacing: 5) {
                        Text(t.label).font(.nx(.subheadline, on ? .semibold : .regular)).foregroundStyle(on ? Kit.ink : Kit.muted)
                        if t == .did, doneToday > 0 {
                            Text("\(doneToday)").font(.nx(.subheadline, .semibold)).monospacedDigit().foregroundStyle(Theme.claude)
                        }
                    }
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 10)
                    .frame(minHeight: space.tap)
                    .background(on ? Kit.selected : .clear, in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("claude-tab-\(t.rawValue)")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    private var tabRows: some View {
        ForEach(ClaudePlaceTab.allCases) { t in
            Button { route.pick(t) } label: {
                Label(t == .did && doneToday > 0 ? "\(t.label) (\(doneToday))" : t.label, systemImage: t == route.tab ? "checkmark" : t.icon)
            }
            .accessibilityIdentifier("claude-tab-\(t.rawValue)")
        }
    }

    private var tabMenu: some View {
        Menu { tabRows } label: {
            HStack(spacing: 5) {
                Text(route.tab == .today ? "Claude" : route.tab.label).font(.nx(.headline, .semibold))
                Image(systemName: "chevron.down").font(.nx(.caption2, .semibold))
            }
            .foregroundStyle(Kit.ink)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Claude, \(route.tab.label)")
        .accessibilityIdentifier("claude-tabs")
    }

    // MARK: the foot

    private var footLine: some View {
        HStack(spacing: 18) {
            ClaudeStatus(now: now)
            ClaudeTokensLink()
            Spacer(minLength: 0)
        }
        .padding(.horizontal, space.colPad)
        // (the feedback button floats over the page's corner)
        .padding(.trailing, 56)
        .frame(maxWidth: .infinity)
        .background(Kit.page)
        .overlay(alignment: .top) { Kit.line.frame(height: 1).accessibilityHidden(true) }
    }

    @ViewBuilder
    private var content: some View {
        switch route.tab {
        case .today: ClaudeDayView(width: width)
        case .chats: ClaudeChatsTab(width: width)
        case .did: ClaudeDid()
        case .jobs: ClaudeJobsList()
        case .memory: ClaudeMemoryTab()
        case .setup: ClaudeSetup(width: width)
        }
    }
}

/// Claude's rules as the file they are (NEXUS.md in the data folder; Memory's Edit opens it): what every Claude here is told about how this
/// Nexus works; the built-in text until it is changed. Saved whole (it is his own prose file).
struct ClaudeRulesView: View {
    @Environment(NexusStore.self) private var store
    @State private var text = ""
    @State private var saved = ""
    @State private var note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextEditor(text: $text)
                .font(.system(.callout, design: .monospaced))
                .scrollContentBackground(.hidden)
                .padding(10)
                .background(Kit.hover, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
                .accessibilityIdentifier("claude-rules-text")
            if let note { Text(note).font(.nx(.caption)).foregroundStyle(Kit.muted) }
        }
        .padding(16)
        .navigationTitle("Claude’s rules")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { save() }.disabled(text == saved).accessibilityIdentifier("claude-rules-save")
            }
        }
        .task {
            let t = (try? FolderAccess.read(store.folder.appendingPathComponent(ClaudeRules.file))).flatMap { $0.isEmpty ? nil : $0 } ?? ClaudeRules.defaultText
            text = t
            saved = t
        }
    }

    private func save() {
        do {
            try FolderAccess.write(store.folder.appendingPathComponent(ClaudeRules.file), text)
            saved = text
            store.didWrite(touched: [ClaudeRules.file])
            note = "Saved: every Claude here reads it from its next message."
        } catch {
            note = "Couldn't save it: \(error)"
        }
    }
}

/// "Background $0.42 of $5 this month", or that it is part of the plan: the head's line on what the jobs without him cost.
struct ClaudeCost: View {
    let now: ClaudeNow
    /// only the sum: a bar with little room
    var short = false

    private var api: Bool { now.settings.mode == .api }
    private var over: Bool { now.spent >= now.settings.cap }

    private var words: String {
        guard api else { return "Background on your plan" }
        let sum = String(format: "Background $%.2f of $%.0f this month", now.spent, now.settings.cap)
        return over ? sum + ", so on your plan until it turns" : sum
    }

    private var shown: String {
        guard short else { return words }
        return api ? String(format: "$%.2f of $%.0f", now.spent, now.settings.cap) : "On your plan"
    }

    var body: some View {
        Text(shown)
            .accessibilityLabel(words)
            .font(.nx(.footnote))
            .monospacedDigit()
            .foregroundStyle(api && over ? .orange : Kit.muted)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("claude-cost-bg")
    }
}

/// What Claude watches, and when the next brief comes.
struct ClaudeStatus: View {
    let now: ClaudeNow

    private var words: String {
        let next = now.nextBrief
        return "Watching your mail and WhatsApp" + (next.isEmpty ? "" : ", next brief \(next)")
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Circle().fill(Theme.claude).frame(width: 7, height: 7).accessibilityHidden(true)
            Text(words).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("claude-status")
        }
    }
}

struct ClaudeTokensLink: View {
    var body: some View {
        NavigationLink { TokenUseView() } label: {
            Text("Where every token went")
                .font(.nx(.footnote, .medium))
                .foregroundStyle(Theme.claude)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("claude-tokens")
    }
}

/// Ask or tell Claude: the Chats tab with the words sent (with none, the tab as it stands).
struct ClaudeAskBox: View {
    @State private var ask = ""

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles").foregroundStyle(Theme.claude).accessibilityHidden(true)
            WrittenField(text: $ask, placeholder: "Ask or tell Claude anything…", id: "claude-ask", hint: "send") { if !words.isEmpty { send() } }
            Button { send() } label: {
                Image(systemName: "arrow.up")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Kit.page)
                    .frame(width: 34, height: 34)
                    .background(Theme.claude, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(words.isEmpty ? "Open chats" : "Ask Claude")
            .accessibilityIdentifier("claude-ask-go")
        }
        .padding(.leading, 14)
        .padding(.trailing, 4)
        .padding(.vertical, 3)
        .background(Kit.page, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.claude.opacity(0.55), lineWidth: 1.5))
    }

    private var words: String { ask.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func send() {
        let t = words
        ask = ""
        ClaudePlaceRoute.shared.chat()
        if !t.isEmpty { ClaudeChatSession.shared.conversation("main").send(t) }
    }
}
