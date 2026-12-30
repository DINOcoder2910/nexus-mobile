import SwiftUI
import PhotosUI
import NexusCore

/// The Claude conversation, the laptop's Claude panel on the iPhone and iPad: Claude reads your files and proposes each change as a card
/// you Accept or Reject. `conversation` picks which one (`main`, or `apps` for Applications); `context` is added to every message (the
/// screen's own facts, as Applications' schools).
///
/// Each device has its own layout. The iPad shows the model menu, the Plan / API chip and the commands in view (the commands as cards on an
/// empty conversation); the iPhone keeps only the chip in view, with the model, New conversation and Earlier conversations behind the ⋯
/// menu and the commands behind the / button beside the box.
struct ClaudeChatView: View {
    var conversation: String = "main"
    var context: (@MainActor () -> String)? = nil
    /// Shown as the side column or a sheet: a close button.
    var onClose: (() -> Void)? = nil
    /// The iPad's column beside a screen: its own header row in view, since an inspector's toolbar items join the screen's toolbar.
    var inColumn = false

    @Environment(NexusStore.self) private var store
    @Environment(\.horizontalSizeClass) private var size
    @State private var showEarlier = false
    /// every item of a long conversation is drawn, not only its newest
    @State private var wholeTalk = false
    private static let newest = 60
    @State private var camera = false
    @State private var photos = false
    @State private var photoItem: PhotosPickerItem?
    @State private var focused = false

    private var convo: ClaudeConversation { ClaudeChatSession.shared.conversation(conversation) }
    /// The iPad's roomy layout (the side column on an iPad is narrow too, but still an iPad).
    private var wide: Bool { !Device.isPhone }

    var body: some View {
        let c = convo
        VStack(spacing: 0) {
            if inColumn { columnHeader(c); Divider() }
            messages(c)
            Divider()
            inputBar(c)
        }
        .background(Kit.page)
        .modifier(ScreenTitle(title: inColumn ? nil : conversation == "apps" ? "Applications · Claude" : "Claude"))
        .toolbar { if !inColumn { toolbar(c) } }
        .sheet(isPresented: $showEarlier) { EarlierConversations(conversation: conversation) }
        // a laptop chat found in the one box opens over the Claude screen (not the column or the iPhone's sheet)
        .sheet(isPresented: laptopShown) { LaptopChatSheet(id: ClaudeChatSession.shared.laptopOpen ?? "") }
        .onAppear { if let context { c.context = context } }
        // the conversation closed: talking stops with it (the microphone never stays on unseen)
        .onDisappear { if TalkSession.shared.phase != .off && TalkSession.shared.key == conversation { TalkSession.shared.stop() } }
    }

    /// A column has no title of its own: beside a pushed page (a school's), even closed, it took the page's name in the bar.
    private struct ScreenTitle: ViewModifier {
        let title: String?
        func body(content: Content) -> some View {
            if let title { content.navigationTitle(title).navigationBarTitleDisplayMode(.inline) } else { content }
        }
    }

    private var laptopShown: Binding<Bool> {
        let screen: Bool = onClose == nil && !inColumn
        return Binding(get: { screen && ClaudeChatSession.shared.laptopOpen != nil },
                       set: { if !$0 { ClaudeChatSession.shared.laptopOpen = nil } })
    }

    // MARK: header

    @ToolbarContentBuilder
    private func toolbar(_ c: ClaudeConversation) -> some ToolbarContent {
        if let onClose {
            ToolbarItem(placement: .cancellationAction) {
                Button { onClose() } label: { Label("Close", systemImage: wide ? "sidebar.trailing" : "xmark") }
                    .accessibilityIdentifier("claude-close")
            }
        }
        ToolbarItemGroup(placement: .primaryAction) {
            if wide { modelMenu(c) }
            ClaudeModeChip(small: !wide, part: "ask")
            moreMenu(c)
        }
    }

    private func moreMenu(_ c: ClaudeConversation) -> some View {
        Menu {
            if !wide {
                Picker("Model", selection: Binding(get: { c.model }, set: { c.model = $0 })) {
                    ForEach(Self.models, id: \.id) { m in Text(m.name).tag(m.id) }
                }
            }
            Button { c.clear() } label: { Label("New conversation", systemImage: "square.and.pencil") }.disabled(c.busy || c.isEmpty)
            Button { showEarlier = true } label: { Label("Earlier conversations", systemImage: "clock.arrow.circlepath") }
            if c.pendingCount > 1 {
                Button { c.acceptAll() } label: { Label("Accept all \(c.pendingCount) changes", systemImage: "checkmark.circle") }
            }
        } label: {
            Label("More", systemImage: "ellipsis.circle").labelStyle(.iconOnly)
        }
        .accessibilityIdentifier("claude-menu")
    }

    private func columnHeader(_ c: ClaudeConversation) -> some View {
        HStack(spacing: 12) {
            Label(conversation == "apps" ? "Applications · Claude" : "Claude", systemImage: "sparkles")
                .font(.nx(.headline)).labelStyle(.titleAndIcon).foregroundStyle(Theme.claude).lineLimit(1)
            Spacer(minLength: 4)
            modelMenu(c)
            ClaudeModeChip(small: true, part: "ask")
            moreMenu(c)
            if let onClose {
                Button { onClose() } label: { Image(systemName: "xmark.circle.fill").font(.nx(.title3)).foregroundStyle(.secondary) }
                    .accessibilityLabel("Close").accessibilityIdentifier("claude-close")
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
    }

    struct ModelChoice: Identifiable { let id: String; let name: String }
    static let models = [ModelChoice(id: "sonnet", name: "Sonnet"), ModelChoice(id: "haiku", name: "Haiku"), ModelChoice(id: "opus", name: "Opus")]

    private func modelMenu(_ c: ClaudeConversation) -> some View {
        Menu {
            Picker("Model", selection: Binding(get: { c.model }, set: { c.model = $0 })) {
                ForEach(Self.models, id: \.id) { m in Text(m.name).tag(m.id) }
            }
        } label: {
            HStack(spacing: 3) {
                Text(Self.models.first { $0.id == c.model }?.name ?? c.model)
                Image(systemName: "chevron.down").imageScale(.small)
            }
            .font(.nx(.callout, .medium))
        }
        .accessibilityIdentifier("claude-model")
    }

    // MARK: the messages

    private func messages(_ c: ClaudeConversation) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                // (not lazy: with the keyboard up, a long message sent from the column is taller than the room left for it, and a lazy
                // stack scrolled to its end then measured itself again and again: Nexus stood still for over 30 s (Dec 26 2026,
                // WrittenWordsUITests). A long conversation draws its newest `newest` items, the rest behind a button)
                VStack(alignment: .leading, spacing: 12) {
                    if c.isEmpty && !c.busy { emptyState(c) }
                    if !wholeTalk && c.items.count > Self.newest {
                        Button("Show the \(c.items.count - Self.newest) earlier") { wholeTalk = true }
                            .font(.nx(.callout)).buttonStyle(.borderless).frame(maxWidth: .infinity, minHeight: 44)
                            .accessibilityIdentifier("claude-earlier-items")
                    }
                    ForEach(wholeTalk ? c.items : Array(c.items.suffix(Self.newest))) { item in row(item, c).id(item.id) }
                    if c.busy { working(c) }
                    // the app switcher's picture and the feedback sheet's see nothing while a secret is on it
                    if c.holdsSecret { Color.clear.frame(height: 0).walletOnScreen() }
                    #if targetEnvironment(simulator)
                    WalletLeftBehind()
                    #endif
                    Color.clear.frame(height: 1).id("end")
                }
                .padding(.horizontal, wide ? 20 : 14)
                .padding(.vertical, 14)
                .frame(maxWidth: 820)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: c.version) { _, _ in withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("end", anchor: .bottom) } }
            .onAppear { proxy.scrollTo("end", anchor: .bottom) }
        }
    }

    /// a choice pressed on Claude's last reply is sent as the user's words; older replies' choices, and any while Claude works, do nothing
    private func chooser(_ item: ChatItem, _ c: ClaudeConversation) -> ((String) -> Void)? {
        guard !c.busy, let last = c.items.last, last.id == item.id else { return nil }
        return { (o: String) in c.send(o) }
    }

    @ViewBuilder
    private func row(_ item: ChatItem, _ c: ClaudeConversation) -> some View {
        switch item.kind {
        case .user:
            HStack {
                Spacer(minLength: wide ? 80 : 40)
                Text(written: item.text)
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .background(Theme.claudeTint, in: RoundedRectangle(cornerRadius: 16))
                    .textSelection(.enabled)
            }
        case .claude:
            // words, and Nexus's parts where Claude wrote a ```ui block (ClaudePartsView); a choice on the last reply is sent as yours
            ClaudeReplyView(text: seen(item.text, c), onChoose: chooser(item, c))
        case .lookup:
            Label(item.text, systemImage: "doc.text.magnifyingglass")
                .font(.nx(.caption))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        case .change, .did:
            ChangeCard(item: item, conversation: c, wide: wide)
        case .note:
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: item.retry ? "exclamationmark.triangle" : "info.circle")
                Text(item.text).fixedSize(horizontal: false, vertical: true)
                if item.retry && item.id == c.items.last?.id {
                    Button("Try again") { c.retry() }.buttonStyle(.borderless).fontWeight(.semibold)
                }
                if item.door == true, !WalletModel.shared.isOpen {
                    Button("Open the Wallet") { Task { await WalletModel.shared.open() } }
                        .buttonStyle(.borderless).fontWeight(.semibold).disabled(WalletModel.shared.opening).accessibilityIdentifier("claude-open-wallet")
                }
            }
            .font(.nx(.callout))
            .foregroundStyle(item.retry ? Theme.late : .secondary)
            .accessibilityIdentifier("claude-note")
        }
    }

    /// A secret from the Wallet stays dots while the screen is recorded or mirrored, as in the Wallet.
    private func seen(_ t: String, _ c: ClaudeConversation) -> String { WalletCover.shared.watched ? c.hidden.cover(t, streaming: c.busy) : t }

    private func working(_ c: ClaudeConversation) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            let words = ClaudeChat.words(seen(c.streaming, c))
            if !words.isEmpty { ClaudeReplyView(text: words) }
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(c.status ?? "Thinking").font(.nx(.callout)).foregroundStyle(.secondary)
            }
            .accessibilityIdentifier("claude-working")
        }
    }

    /// An empty conversation: what Claude can do, and the commands (cards on the iPad; a short list on the iPhone).
    private func emptyState(_ c: ClaudeConversation) -> some View {
        let about = c.looking.map { $0.lowercased() == "today" ? "today" : $0 } ?? "your plans and files"
        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Label("Claude", systemImage: "sparkles").font(.nx(.title3, .semibold)).foregroundStyle(Theme.claude)
                Text("Ask about \(about). Claude changes your tasks when you ask, each with Undo; a change to a file or your calendar waits for your Accept.")
                    .font(.nx(.callout)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if conversation == "main" {
                // today in brief (Home has it too): what Claude knows about your day before you ask
                DayBriefCard(showsGreeting: true)
                if wide {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 10)], spacing: 10) {
                        ForEach(ClaudeChat.commands) { cmd in commandCard(cmd, c) }
                    }
                } else {
                    VStack(spacing: 8) { ForEach(ClaudeChat.commands.prefix(3)) { cmd in commandCard(cmd, c) } }
                }
            }
        }
        .padding(.top, wide ? 20 : 8)
    }

    private func commandCard(_ cmd: ClaudeChat.Command, _ c: ClaudeConversation) -> some View {
        Button { runCommand(cmd, c) } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: cmd.icon).foregroundStyle(Theme.claude).frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(cmd.title).font(.nx(.callout, .semibold)).foregroundStyle(.primary)
                    Text(cmd.detail).font(.nx(.caption)).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Kit.rests, in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("command" + cmd.id.replacingOccurrences(of: "/", with: "-"))
    }

    /// A command runs at once, except New meeting note, which needs a name: it goes into the box.
    private func runCommand(_ cmd: ClaudeChat.Command, _ c: ClaudeConversation) {
        if cmd.id == "/new-meeting" { c.draft = "/new-meeting "; focused = true; return }
        c.send(cmd.id)
    }

    // MARK: the box

    private func inputBar(_ c: ClaudeConversation) -> some View {
        @Bindable var c = c
        return VStack(spacing: 6) {
            TalkStrip(conversation: conversation)
            if c.pendingCount > 1 && wide {
                HStack {
                    Text("\(c.pendingCount) changes wait for you").font(.nx(.caption)).foregroundStyle(.secondary)
                    Spacer()
                    Button("Accept all") { c.acceptAll() }.font(.nx(.caption, .semibold)).buttonStyle(.borderless)
                }
            }
            if !c.pictures.isEmpty {
                HStack(spacing: 8) {
                    ForEach(Array(c.pictures.enumerated()), id: \.offset) { i, d in
                        if let img = UIImage(data: d) {
                            Image(uiImage: img).resizable().scaledToFill().frame(width: 54, height: 54)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .onTapGesture { c.pictures.remove(at: i) }
                                .accessibilityLabel("Picture \(i + 1), tap to take it off")
                        }
                    }
                    Spacer()
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("claude-pictures")
            }
            HStack(alignment: .bottom, spacing: 8) {
                Menu {
                    Button { camera = true } label: { Label("Take a photo", systemImage: "camera") }
                    Button { photos = true } label: { Label("Choose from Photos", systemImage: "photo.on.rectangle") }
                } label: {
                    Image(systemName: "camera.circle").font(.nx(.title2)).foregroundStyle(Theme.claude)
                }
                .disabled(c.busy || c.pictures.count >= 4)
                .accessibilityLabel("Add a picture")
                .accessibilityIdentifier("claude-picture")
                if conversation == "main" {
                    Menu {
                        ForEach(ClaudeChat.commands) { cmd in
                            Button { runCommand(cmd, c) } label: { Label(cmd.title, systemImage: cmd.icon) }
                        }
                    } label: {
                        Image(systemName: "slash.circle").font(.nx(.title2)).foregroundStyle(Theme.claude)
                    }
                    .disabled(c.busy)
                    .accessibilityLabel("Commands")
                    .accessibilityIdentifier("claude-commands")
                }
                // the text editor, its / menu off: / is Claude's own command here, as on the laptop
                RichTextField(text: $c.draft, placeholder: placeholder(c), minHeight: 24, id: "claude-input", chat: true, maxHeight: 24 * 8,
                              focus: $focused) { send(c) }
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Kit.rests, in: RoundedRectangle(cornerRadius: 18))
                // Talk to Claude (TalkSession): talk freely, say "go" to send
                Button { TalkSession.shared.toggle(conversation) } label: {
                    Image(systemName: TalkSession.shared.phase == .off ? "mic.circle" : "mic.circle.fill").font(.nx(.title))
                }
                .tint(TalkSession.shared.phase == .off ? Theme.claude : Color.red)
                .disabled(!store.snapshot.isDataFolder)
                .accessibilityLabel(TalkSession.shared.phase == .off ? "Talk to Claude" : "Stop talking")
                .accessibilityIdentifier("claude-talk")
                if c.busy {
                    Button { c.stop() } label: { Image(systemName: "stop.circle.fill").font(.nx(.title)) }
                        .tint(Theme.late)
                        .accessibilityLabel("Stop")
                        .accessibilityIdentifier("claude-stop")
                } else {
                    Button { send(c) } label: { Image(systemName: "arrow.up.circle.fill").font(.nx(.title)) }.accessibilityLabel("Send")
                        .tint(Theme.claude)
                        .disabled((c.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && c.pictures.isEmpty) || !store.snapshot.isDataFolder)
                        .accessibilityLabel("Send")
                        .accessibilityIdentifier("claude-send")
                }
            }
        }
        .padding(.horizontal, wide ? 16 : 10)
        .padding(.vertical, 10)
        .frame(maxWidth: 820)
        .frame(maxWidth: .infinity)
        .background(.bar)
        .sheet(isPresented: $camera) {
            SnapCamera { img in
                camera = false
                if let img, let d = Self.jpeg(img) { c.pictures.append(d) }
            }
            .ignoresSafeArea()
        }
        .photosPicker(isPresented: $photos, selection: $photoItem, matching: .images)
        .onChange(of: photoItem) {
            guard let item = photoItem else { return }
            photoItem = nil
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data), let d = Self.jpeg(img) { c.pictures.append(d) }
            }
        }
    }

    private func placeholder(_ c: ClaudeConversation) -> String {
        guard let l = c.looking, !l.isEmpty else { return "Ask Claude…" }
        return l.lowercased() == "today" ? "Ask about today…" : "Ask about \(l)…"
    }

    /// a picture for Claude: at most 1568 pixels on its long side, as JPEG
    static func jpeg(_ img: UIImage) -> Data? {
        let side: CGFloat = max(img.size.width, img.size.height)
        let k: CGFloat = side > 1568 ? 1568 / side : 1
        let size = CGSize(width: (img.size.width * k).rounded(), height: (img.size.height * k).rounded())
        let small = UIGraphicsImageRenderer(size: size).image { _ in img.draw(in: CGRect(origin: .zero, size: size)) }
        return small.jpegData(compressionQuality: 0.85)
    }

    private func send(_ c: ClaudeConversation) {
        let t = c.draft
        guard !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !c.pictures.isEmpty, !c.busy else { return }
        c.draft = ""
        c.send(t)
    }

    static func markdown(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
    }
}

/// A proposed change: the file, its changed lines, and Accept / Reject (then Saved with Undo, Rejected, or why it can't be saved). Also
/// something Claude did in Nexus (a task, the second brain, a web tab, a calendar event): where, what, and Done with Undo.
struct ChangeCard: View {
    let item: ChatItem
    let conversation: ClaudeConversation
    var wide = true
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if item.kind == .did { didHead } else { fileHead }
            Divider()
            footer.padding(.horizontal, 12).padding(.vertical, 8)
        }
        .background(Kit.rests, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(item.state == .pending ? Theme.claude.opacity(0.45) : Color.secondary.opacity(0.2)))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(item.kind == .did ? "did-card" : "change-card")
    }

    /// The file a change is to, and its changed lines.
    @ViewBuilder
    private var fileHead: some View {
        let lines = ClaudeChat.diff(item.before ?? "", item.after ?? "")
        let long = lines.count > 14
        HStack(spacing: 8) {
            Image(systemName: item.isNew ? "doc.badge.plus" : "pencil.line").foregroundStyle(Theme.claude)
            Text(item.path ?? "").font(.caption.monospaced().weight(.semibold)).lineLimit(1).truncationMode(.head)
            if item.isNew { Chip(text: "New file", color: Theme.claude, strong: true) }
            Spacer(minLength: 0)
            if item.auto { Text("Placed").font(.nx(.caption2, .semibold)).foregroundStyle(Theme.planned) }
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        if item.before != nil || item.after != nil {
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array((long && !expanded ? Array(lines.prefix(12)) : lines).enumerated()), id: \.offset) { _, l in line(l) }
                if long {
                    Button(expanded ? "Show less" : "Show all \(lines.count) lines") { expanded.toggle() }
                        .font(.nx(.caption)).buttonStyle(.borderless).padding(.horizontal, 12).padding(.vertical, 6)
                }
            }
            .padding(.vertical, 4)
        }
    }

    /// Where it did something and what, with a calendar change's events.
    private var didHead: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: areaIcon).foregroundStyle(Theme.claude)
                Text(item.area ?? "Nexus").font(.nx(.caption, .semibold)).foregroundStyle(Kit.muted)
                Spacer(minLength: 0)
            }
            Text(item.text)
                .font(.nx(.callout)).foregroundStyle(Kit.ink)
                .strikethrough(item.state == .undone || item.state == .rejected, color: Kit.muted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("did-words")
            let rows = item.rows ?? []
            ForEach(Array((expanded ? rows : Array(rows.prefix(8))).enumerated()), id: \.offset) { _, r in
                Text(r).font(.nx(.callout)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
            }
            if rows.count > 8 {
                Button(expanded ? "Show less" : "Show all \(rows.count) events") { expanded.toggle() }
                    .font(.nx(.caption)).buttonStyle(.borderless)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12).padding(.vertical, 9)
    }

    private var areaIcon: String {
        switch item.area {
        case "Tasks": return "checklist"
        case "Calendar": return "calendar"
        case "Second brain": return "brain"
        case "Web tabs": return "globe"
        case "Wallet": return "wallet.pass"
        default: return "sparkles"
        }
    }

    @ViewBuilder
    private func line(_ l: ClaudeChat.Line) -> some View {
        switch l {
        case .same(let s): code(" " + s, .secondary, .clear)
        case .removed(let s): code("−" + s, Theme.late, Theme.late.opacity(0.10))
        case .added(let s): code("+" + s, Theme.planned, Theme.planned.opacity(0.12))
        case .gap(let n): Text("⋯ \(n) unchanged line\(n == 1 ? "" : "s")").font(.nx(.caption2)).foregroundStyle(.tertiary).padding(.horizontal, 12).padding(.vertical, 2)
        }
    }

    private func code(_ s: String, _ fg: Color, _ bg: Color) -> some View {
        Text(s.isEmpty ? " " : s)
            .font(.system(size: wide ? 12 : 11, design: .monospaced))
            .foregroundStyle(fg)
            .lineLimit(wide ? 3 : 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12).padding(.vertical, 1)
            .background(bg)
    }

    @ViewBuilder
    private var footer: some View {
        switch item.state ?? .pending {
        case .pending:
            HStack(spacing: 10) {
                Button { conversation.accept(item.id) } label: { Label(item.gives ? "Give" : "Accept", systemImage: "checkmark") }
                    .mainButton().tint(Theme.accent)
                    .accessibilityIdentifier("change-accept")
                Button { conversation.reject(item.id) } label: { Label(item.gives ? "Not now" : "Reject", systemImage: "xmark") }
                    .softButton()
                    .accessibilityIdentifier("change-reject")
                Spacer(minLength: 0)
            }
            .font(.nx(.callout, .medium))
            .controlSize(.small)
        case .accepted:
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    Label(item.gives ? "Given" : item.kind == .did ? "Done" : "Saved", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.planned)
                    Spacer(minLength: 0)
                    if item.kind == .change || item.undo != nil {
                        Button("Undo") { conversation.undo(item.id) }.buttonStyle(.borderless).accessibilityIdentifier("change-undo")
                    }
                }
                .font(.nx(.callout, .medium))
                if item.kind == .did, let why = item.problem { didNote(why, item.area == "Wallet" ? Kit.muted : Theme.late) }
            }
        case .rejected:
            Label(item.gives ? "Not given" : "Rejected", systemImage: "xmark.circle").font(.nx(.callout)).foregroundStyle(.secondary)
        case .undone:
            VStack(alignment: .leading, spacing: 6) {
                Label(item.kind == .did ? "Undone" : "Put back as it was", systemImage: "arrow.uturn.backward.circle").font(.nx(.callout)).foregroundStyle(.secondary)
                    .accessibilityElement(children: .ignore).accessibilityLabel(item.kind == .did ? "Undone" : "Put back as it was")
                    .accessibilityIdentifier("change-undone")
                if item.kind == .did, let kept = item.problem { didNote(kept, Kit.muted) }
            }
        case .failed, .stale:
            Label(item.problem ?? "Couldn't use this change.", systemImage: "exclamationmark.triangle")
                .font(.nx(.callout)).foregroundStyle(Theme.late)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private func didNote(_ words: String, _ color: Color) -> some View {
    Text(words).font(.nx(.caption)).foregroundStyle(color).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("did-note")
}

/// Earlier conversations of a kind (the last 15), to read again or take back up, and the laptop's Claude panel chats of that kind
/// (claude/chats in the data folder, Dec 7 2026), newest first, to read.
struct EarlierConversations: View {
    let conversation: String
    @Environment(\.dismiss) private var dismiss
    @Environment(NexusStore.self) private var store
    @State private var list: [ClaudeArchive.File] = []
    @State private var laptop: [LaptopChats.Chat] = []

    var body: some View {
        NavigationStack {
            List {
                if list.isEmpty {
                    Text("Nothing yet. New conversation keeps the one you leave here.").foregroundStyle(.secondary)
                }
                ForEach(list, id: \.id) { f in
                    Button {
                        ClaudeChatSession.shared.conversation(conversation).resume(f)
                        dismiss()
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(written: f.items.first { $0.kind == .user }?.text ?? "Conversation", links: false).lineLimit(2).foregroundStyle(.primary)
                            Text("\(f.updated.formatted(date: .abbreviated, time: .shortened)) · \(f.items.filter { $0.kind == .user }.count) messages")
                                .font(.nx(.caption)).foregroundStyle(.secondary)
                        }
                    }
                }
                if !laptop.isEmpty {
                    Section("Claude chats from the laptop") {
                        ForEach(laptop) { c in
                            NavigationLink {
                                LaptopChatReader(chat: c)
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(c.title).lineLimit(2).foregroundStyle(.primary)
                                    Text(Self.laptopLine(c)).font(.nx(.caption)).foregroundStyle(.secondary)
                                }
                            }
                            .accessibilityIdentifier("laptop-chat-\(c.id)")
                        }
                    }
                }
            }
            .navigationTitle("Earlier conversations")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .onAppear {
                list = ClaudeArchive.list(key: conversation)
                laptop = LaptopChats.list(store.folder, kind: conversation)
            }
        }
        .presentationDetents([.medium, .large])
    }

    /// "6 Dec 2026 at 5:01 PM · 1 asked": when it last moved, and how many times he asked.
    static func laptopLine(_ c: LaptopChats.Chat) -> String {
        let when: Date = Date(timeIntervalSince1970: c.at / 1000)
        return "\(when.formatted(date: .abbreviated, time: .shortened)) · \(c.asked) asked"
    }
}

/// A laptop chat found in the one box, by its id: the reader in its own sheet, with Done.
struct LaptopChatSheet: View {
    let id: String
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if let c = LaptopChats.list(store.folder).first(where: { $0.id == id }) {
                    LaptopChatReader(chat: c)
                } else {
                    Text("This chat isn't in the data folder any more.").foregroundStyle(.secondary).padding()
                }
            }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.large])
    }
}

/// A laptop Claude panel chat to read (its claude/chats/<id>.md): read-only, since the laptop's panel keeps the chat itself.
struct LaptopChatReader: View {
    @Environment(NexusStore.self) private var store
    let chat: LaptopChats.Chat
    @State private var text: String?

    var body: some View {
        ScrollView {
            Text(ClaudeChatView.markdown(text ?? ""))
                .font(.nx(.callout))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .accessibilityIdentifier("laptop-chat-text")
        }
        .navigationTitle(chat.title)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: chat.id) {
            let md = DataFolder.text(store.folder, chat.mdPath)
            text = md.map { LaptopChats.readable($0) } ?? "This chat's readable copy hasn't come from the laptop yet."
        }
    }
}
