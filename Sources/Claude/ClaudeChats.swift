import SwiftUI
import NexusCore

/// Claude › Chats (Dec 28 2026, the laptop's desktop/src/claude/Chats.tsx): every chat kept, by day, and the open one beside them. This
/// device's chats and the laptop's are one list; a laptop chat is read here, never carried on (the laptop keeps it). From 840 pt the
/// list stands at the left; narrower, and on the iPhone, the list and the chat take turns (`ClaudePlaceRoute.reading`).
struct ClaudeChatsTab: View {
    /// the room the Claude place has (0: not measured yet)
    let width: CGFloat
    @Environment(NexusStore.self) private var store
    @Environment(\.horizontalSizeClass) private var size
    @Environment(\.dynamicTypeSize) private var type
    @State private var earlier: [ClaudeArchive.File] = []
    @State private var laptop: [LaptopChats.Chat] = []
    /// the chats kept have been read once
    @State private var known = false
    @State private var find = ""

    private var route: ClaudePlaceRoute { .shared }
    private var session: ClaudeChatSession { .shared }
    private var chat: ClaudeConversation { session.conversation("main") }

    private var beside: Bool {
        !Device.isPhone && size == .regular && !type.isAccessibilitySize && (width == 0 || width >= PanesPlan.wide)
    }

    var body: some View {
        let rows = all
        // with nothing kept there is no list to come back to
        let turns = !beside && (!rows.isEmpty || !known)
        HStack(spacing: 0) {
            if beside {
                list(rows).frame(width: 300)
                Kit.line.frame(width: 1).ignoresSafeArea(edges: .bottom).accessibilityHidden(true)
            }
            if turns && !route.reading { list(rows) } else { open(turns: turns) }
        }
        .background(Kit.page)
        .task(id: store.snapshot.loadedAt) {
            earlier = ClaudeArchive.list(key: "main")
            // (each laptop chat is a file to read: off the main thread)
            let folder = store.folder
            let kept = await Task.detached(priority: .userInitiated) { LaptopChats.list(folder, kind: "main") }.value
            guard !Task.isCancelled else { return }
            laptop = kept
            known = true
        }
        // (another chat was opened, or a new one begun: the one he left is in the list now)
        .onChange(of: chat.items.first?.id) { _, _ in earlier = ClaudeArchive.list(key: "main") }
        .onChange(of: session.laptopOpen, initial: true) { _, now in if now != nil { route.reading = true } }
    }

    private func back() {
        route.reading = false
        session.laptopOpen = nil
    }

    // MARK: the open one

    private func open(turns: Bool) -> some View {
        var onBack: (() -> Void)?
        if turns { onBack = { withAnimation(Kit.snap) { back() } } }
        return opened(onBack)
    }

    @ViewBuilder
    private func opened(_ onBack: (() -> Void)?) -> some View {
        if let id = session.laptopOpen {
            let c = laptop.first { $0.id == id } ?? LaptopChats.list(store.folder).first { $0.id == id }
            VStack(spacing: 0) {
                ClaudeChatHead(title: c?.title ?? "A chat from the laptop", onBack: onBack) {
                    if onBack == nil {
                        Button { session.laptopOpen = nil } label: {
                            Image(systemName: "xmark").font(.nx(.callout, .semibold)).frame(width: 44, height: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Kit.muted)
                        .accessibilityLabel("Close this chat")
                        .accessibilityIdentifier("laptop-chat-close")
                    }
                }
                if let c {
                    Text("From the laptop, to read here. It goes on there.")
                        .font(.nx(.footnote)).foregroundStyle(Kit.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                    LaptopChatReader(chat: c, inPlace: true)
                } else {
                    Text("This chat isn't in the data folder any more.").foregroundStyle(Kit.muted).padding()
                    Spacer(minLength: 0)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        } else {
            ClaudeChatView(inPlace: true, onBack: onBack).frame(maxWidth: .infinity)
        }
    }

    // MARK: the list

    private enum Kind { case now, earlier(ClaudeArchive.File), laptop }
    private struct Row: Identifiable {
        let id: String
        let title: String
        let at: Date
        let asked: Int
        let kind: Kind
        var fromLaptop: Bool { if case .laptop = kind { return true }; return false }
    }
    private struct Group: Identifiable { let id: String; var rows: [Row] }

    private static func title(_ items: [ChatItem]) -> String { items.first { $0.kind == .user }?.text ?? "Conversation" }
    private static func asked(_ items: [ChatItem]) -> Int { items.filter { $0.kind == .user }.count }

    /// every chat, the open one among them at its own time, the newest first
    private var all: [Row] {
        var out: [Row] = []
        if !chat.isEmpty { out.append(Row(id: "now", title: Self.title(chat.items), at: chat.updated, asked: Self.asked(chat.items), kind: .now)) }
        for f in earlier { out.append(Row(id: f.id.uuidString, title: Self.title(f.items), at: f.updated, asked: Self.asked(f.items), kind: .earlier(f))) }
        for c in laptop { out.append(Row(id: c.id, title: c.title, at: Date(timeIntervalSince1970: c.at / 1000), asked: c.asked, kind: .laptop)) }
        return out.sorted { $0.at > $1.at }
    }

    /// Find: the titles, and the words of this device's chats
    private func found(_ rows: [Row]) -> [Row] {
        let q = find.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return rows }
        return rows.filter { r in
            if r.title.localizedCaseInsensitiveContains(q) { return true }
            switch r.kind {
            case .now: return chat.items.contains { $0.text.localizedCaseInsensitiveContains(q) }
            case .earlier(let f): return f.items.contains { $0.text.localizedCaseInsensitiveContains(q) }
            case .laptop: return false
            }
        }
    }

    private func groups(_ rows: [Row]) -> [Group] {
        var out: [Group] = []
        for r in rows {
            let g = ChatDays.group(Days.iso(r.at), today: store.today)
            if out.last?.id == g { out[out.count - 1].rows.append(r) } else { out.append(Group(id: g, rows: [r])) }
        }
        return out
    }

    private func list(_ rows: [Row]) -> some View {
        let shown = found(rows)
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if !rows.isEmpty {
                    TextField("Find a chat", text: $find)
                        .textFieldStyle(KitFieldStyle())
                        .autocorrectionDisabled()
                        .padding(.horizontal, 12).padding(.top, 10)
                        .accessibilityIdentifier("claude-chats-find")
                }
                if shown.isEmpty && known {
                    Text(rows.isEmpty ? "Your chats with Claude are kept here, each to read again or carry on." : "No chat has those words.")
                        .font(.nx(.callout)).foregroundStyle(Kit.muted)
                        .padding(16)
                        .accessibilityIdentifier("claude-chats-none")
                }
                ForEach(groups(shown)) { g in
                    Text(g.id).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink)
                        .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 4)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(g.rows) { r in ChatRow(row: r, group: g.id, on: isOn(r), stopped: stopped(r)) { pick(r) } }
                }
            }
            .padding(.bottom, Device.isPhone ? 90 : 56)
        }
        .scrollDismissesKeyboard(.interactively)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("claude-chats-list")
    }

    private func isOn(_ r: Row) -> Bool {
        guard beside else { return false }
        if case .now = r.kind { return session.laptopOpen == nil }
        return session.laptopOpen == r.id
    }

    /// Claude is still answering in the open chat: another of this device's can't take its place yet
    private func stopped(_ r: Row) -> Bool {
        if case .earlier = r.kind { return chat.busy }
        return false
    }

    private func pick(_ r: Row) {
        switch r.kind {
        case .now: session.laptopOpen = nil
        case .earlier(let f):
            session.laptopOpen = nil
            chat.resume(f)
        case .laptop: session.laptopOpen = r.id
        }
        withAnimation(Kit.snap) { route.reading = true }
    }

    private struct ChatRow: View {
        let row: Row
        let group: String
        let on: Bool
        let stopped: Bool
        let press: () -> Void
        @Environment(\.space) private var space

        private var when: String {
            if group == "Today" || group == "Yesterday" { return row.at.formatted(date: .omitted, time: .shortened) }
            return row.at.formatted(.dateTime.day().month(.abbreviated))
        }

        var body: some View {
            Button(action: press) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(written: row.title, links: false).font(.nx(.callout, .medium)).foregroundStyle(Kit.ink).lineLimit(1)
                        Spacer(minLength: 4)
                        Text(when).font(.nx(.footnote)).monospacedDigit().foregroundStyle(Kit.muted).lineLimit(1).layoutPriority(1)
                    }
                    Text(ChatDays.questions(row.asked) + (row.fromLaptop ? ", on the laptop" : ""))
                        .font(.nx(.footnote)).foregroundStyle(Kit.muted)
                }
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, minHeight: space.row2, alignment: .leading)
                .background(on ? Kit.selected : .clear)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(stopped)
            .opacity(stopped ? 0.5 : 1)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
            .accessibilityIdentifier(row.fromLaptop ? "laptop-chat-\(row.id)" : row.id == "now" ? "claude-chat-now" : "claude-chat-row")
        }
    }
}

/// The open chat's own row: back to the list where they take turns, its title, its controls.
struct ClaudeChatHead<Controls: View>: View {
    let title: String
    let onBack: (() -> Void)?
    @ViewBuilder let controls: Controls

    var body: some View {
        HStack(spacing: 12) {
            if let onBack {
                Button(action: onBack) {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left").font(.nx(.footnote, .semibold))
                        Text("Chats").font(.nx(.callout, .medium))
                    }
                    .foregroundStyle(Theme.claude)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .fixedSize()
                .accessibilityIdentifier("claude-chats-back")
            }
            Text(written: title, links: false).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink).lineLimit(1)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("claude-chat-title")
            Spacer(minLength: 4)
            controls
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 48)
    }
}
