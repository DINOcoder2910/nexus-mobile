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
        case .did: return Device.isPhone ? "Did" : "What it did"
        case .jobs: return Device.isPhone ? "Jobs" : "On its own"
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
}

/// The Claude place on the iPad and iPhone (Dec 21 2026, the laptop's desktop/src/claude/Place.tsx; his "a separate Claude place …
/// without things scattered everywhere"): everything Claude does on its own in one place, a row in the iPad's sidebar and a tile in
/// the iPhone's Go.
/// - Today (ClaudeDay.swift, Dec 23 2026): the brief (what needs you, the drafts to send, worth knowing) beside Claude's day as one
///   thread: what comes next, now, and what it did, each with Undo. Home's Claude card shows the brief's top (DayBriefCard).
/// - Chats: the conversation (ClaudeChatView), with its earlier chats and the laptop's.
/// - What it did: History's Claude rows, each with Undo (ActionsView).
/// - On its own (ClaudeJobsList.swift): every job Claude runs by itself, where, and its Plan · API chip (the synced claude/background.json; the iPad has
///   no Local: the G14's model first is one switch), the monthly cap, his automations (automations/), each with its switch and its runs,
///   and the cloud's scheduled jobs (claude/cloud-jobs.json). Every row opens (ClaudeJobPages.swift).
/// - Memory: what every Claude remembers and Claude's rules (NEXUS.md). Setup: Plan or API key, usage, the chat's models.
/// Notifications keeps one row that opens it (the sweep and Done by Claude moved here, not copied).
struct ClaudePlace: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.horizontalSizeClass) private var size
    @Environment(\.dynamicTypeSize) private var type
    private var route: ClaudePlaceRoute { .shared }
    private var now: ClaudeNow { .shared }
    /// the room the place has: a regular iPad with its sidebar open in portrait has no more than a narrow page
    @State private var width: CGFloat = 0

    private var wide: Bool {
        guard !Device.isPhone, size == .regular, !type.isAccessibilitySize else { return false }
        return width == 0 || width >= 680
    }

    var body: some View {
        VStack(spacing: 0) {
            if route.tab != .chats { header }
            tabs
            Divider()
            content
        }
        .background(Kit.page)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .navigationTitle("Claude")
        .navigationBarTitleDisplayMode(.inline)
        .titleOnPage()
        .task(id: store.snapshot.loadedAt) { await now.ensure(store) }
        .onAppear { if ClaudeChatSession.shared.laptopOpen != nil { route.tab = .chats } }
    }

    // MARK: head

    /// Every tab's head: what Claude watches, when the next brief comes, what the background costs, and on a wide iPad the box to ask
    /// in. Where it is narrow the box and the way to Token use are on Today's page, so the head leaves the other tabs their room.
    private var header: some View {
        HStack(alignment: .center, spacing: 28) {
            VStack(alignment: .leading, spacing: 3) {
                if wide { Text(date).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
                Text("Claude").font(.nx(wide ? .largeTitle : .title, .bold))
                statusLine
                HStack(spacing: 14) {
                    ClaudeCost(now: now)
                    if wide { ClaudeTokensLink() }
                }
            }
            Spacer(minLength: 0)
            if wide { ClaudeAskBox().frame(maxWidth: 400) }
        }
        .padding(.horizontal, wide ? 28 : 16)
        .padding(.top, wide ? 14 : 6)
        .padding(.bottom, wide ? 4 : 8)
    }

    private var date: String {
        let f = DateFormatter()
        f.dateFormat = "EEEE d MMMM"
        return f.string(from: Date())
    }

    private var statusLine: some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Circle().fill(Theme.claude).frame(width: 7, height: 7).accessibilityHidden(true)
            Text(status).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("claude-status")
        }
    }

    private var status: String {
        let next = now.nextBrief
        return "Watching your mail and WhatsApp" + (next.isEmpty ? "" : " · Next brief \(next)")
    }

    private var tabs: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Device.isPhone ? 2 : 6) {
                ForEach(ClaudePlaceTab.allCases) { t in
                    let on = route.tab == t
                    Button { withAnimation(Kit.snap) { route.tab = t } } label: {
                        HStack(spacing: 6) {
                            // the iPhone's row is words only, so all six tabs fit across its width
                            if !Device.isPhone { Image(systemName: t.icon).font(.system(size: 13, weight: .medium)) }
                            Text(t.label).font(.nx(.subheadline, on ? .semibold : .regular))
                            if t == .did, now.doneToday(store.today) > 0 {
                                Text("\(now.doneToday(store.today))").font(.nx(.caption2, .semibold))
                                    .padding(.horizontal, 6).padding(.vertical, 1)
                                    .background(Kit.selected, in: Capsule())
                            }
                        }
                        .foregroundStyle(on ? Theme.claude : Kit.muted)
                        .padding(.horizontal, Device.isPhone ? 9 : 12)
                        .padding(.vertical, 7)
                        .background(on ? Theme.claudeTint : .clear, in: Capsule())
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("claude-tab-\(t.rawValue)")
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(.horizontal, wide ? 24 : 10)
            .padding(.vertical, 6)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch route.tab {
        case .today: ClaudeDayView(width: width)
        case .chats: ClaudeChatView()
        case .did: ActionsView(start: .claude)
        case .jobs: ClaudeJobsList(width: width)
        case .memory: ClaudeMemoryView(rules: true)
        case .setup:
            Form {
                ClaudeSettings()
                UsageSettings()
                ClaudeChatSettings()
            }
        }
    }
}

/// Claude's rules (NEXUS.md in the data folder, the laptop's Memory › Claude's rules): what every Claude here is told about how this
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

    private var api: Bool { now.settings.mode == .api }
    private var over: Bool { now.spent >= now.settings.cap }

    private var words: String {
        guard api else { return "Background on your plan" }
        let sum = String(format: "Background $%.2f of $%.0f this month", now.spent, now.settings.cap)
        return over ? sum + ", so on your plan until it turns" : sum
    }

    var body: some View {
        Text(words)
            .font(.nx(.footnote))
            .monospacedDigit()
            .foregroundStyle(api && over ? .orange : Kit.muted)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("claude-cost-bg")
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
        ClaudePlaceRoute.shared.tab = .chats
        if !t.isEmpty { ClaudeChatSession.shared.conversation("main").send(t) }
    }
}
