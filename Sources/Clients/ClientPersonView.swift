import NexusCore
import QuickLook
import SwiftUI

/// One person at a client: the talk as a chat, with the updates that went out between the words, the drafts that wait (Claude's
/// and his own) under it, and their computers. Opens at the newest and marks it read. A draft is written and changed here; it goes from
/// the laptop.
struct ClientPersonView: View {
    let client: String
    let person: String
    /// pushed on the iPhone, beside the list on the iPad
    let pushed: Bool
    let go: (ClientPage) -> Void

    @Environment(NexusStore.self) private var store
    @State private var lib = ClientsLibrary.shared
    @State private var page: ClientPersonPage?
    @State private var gone = false
    @State private var problem: String?
    @State private var preview: URL?
    @State private var computers = false
    /// what they have of the app, over the talk
    @State private var access = false
    @State private var width: CGFloat = 0
    @State private var tall: CGFloat = 0
    /// how many of the latest items show; Earlier adds more
    @State private var most = 80
    @State private var keeping = false
    /// the draft that is open; none pressed yet is the first
    @State private var opened: String?
    /// goes up when an edit is over (told by this, not by the focus: Save takes that away before the words are kept)
    @State private var ended = 0
    /// why a change to the open draft couldn't be kept
    @State private var trouble: String?
    @State private var presses = ClientPresses.shared
    /// their builds, over the talk on the iPhone, so Back is the talk again
    @State private var over: ClientPage?
    @FocusState private var focus: Box?

    private enum Box: Hashable { case reply, draft(String) }

    private var sideColumn: Bool { !pushed && width > 780 }
    private var typed: String? { lib.typed(client, person) }
    private var canWrite: Bool { store.snapshot.readOnlyReason == nil }

    var body: some View {
        Group {
            if let page {
                HStack(spacing: 0) {
                    talk(page)
                    if sideColumn {
                        ScrollView { ClientComputers(page: page).padding(20) }
                            .frame(width: width > 900 ? 340 : 280)
                            .background(Kit.page)
                    }
                }
            } else if gone {
                EmptyNote(title: "They aren't in your clients any more", icon: "briefcase").frame(maxHeight: .infinity)
            } else {
                LoadingNote(what: "Reading the chat", page: true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Kit.rests)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .modifier(ClientBar(pushed: pushed, title: page?.person.name ?? ""))
        .toolbar {
            if pushed, page != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { access = true } label: { Label("What they get", systemImage: "lock") }
                        .accessibilityIdentifier("client-access-open")
                }
            }
            if pushed, let page {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { computers = true } label: { Label(page.hasActivity ? "Activity and computers" : "Computers", systemImage: page.hasActivity ? "chart.bar" : "laptopcomputer") }
                        .accessibilityIdentifier("client-computers")
                }
            }
        }
        .sheet(isPresented: $computers) {
            if let page { ClientComputersSheet(page: page) }
        }
        .sheet(isPresented: $access) { ClientAccessSheet(client: client, item: .person(person)) }
        .navigationDestination(item: $over) { p in ClientPageView(page: p, pushed: true, go: { back($0) }).id(p) }
        .quickLookPreview($preview)
        .ownFoot()
        .task(id: lib.version) { await load() }
    }

    private func builds(_ key: String?) {
        let p = ClientPage.builds(client: client, person: person, open: key)
        if pushed { over = p } else { go(p) }
    }

    /// (their own chat is the page under it)
    private func back(_ p: ClientPage) { over = p == .person(client: client, person: person) ? nil : p }

    private func load() async {
        let data = store.folder
        let (c, p) = (client, person)
        let got = await Task.detached(priority: .userInitiated) { Clients.person(p, of: c, in: data) }.value
        guard !Task.isCancelled else { return }
        let had = page?.drafts ?? []
        page = got
        gone = got == nil
        if let got {
            lib.forgetGone(c, p, data, had: had, now: got.drafts)
            await lib.markRead(c, p, store)
        }
    }

    // MARK: the talk

    private func talk(_ page: ClientPersonPage) -> some View {
        let all = TalkRow.all(page)
        let days = TalkDay.split(Array(all.suffix(most)))
        return ScrollViewReader { proxy in
            VStack(spacing: 0) {
                if !pushed { head(page) }
                if pushed, page.person.hasBuilds { strip(page.person) }
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        if all.count > most {
                            Button("Earlier messages") { most += 80 }.buttonStyle(.kit).frame(maxWidth: .infinity)
                                .accessibilityIdentifier("client-earlier")
                        }
                        if all.isEmpty && sending(page).isEmpty && refused.isEmpty {
                            Text("Nothing said yet").font(.nx(.subheadline)).foregroundStyle(Kit.muted).frame(maxWidth: .infinity).padding(.vertical, 30)
                        }
                        ForEach(days) { d in
                            Text(d.title).font(.nx(.footnote)).foregroundStyle(Kit.muted).frame(maxWidth: .infinity).padding(.top, 8)
                                .accessibilityAddTraits(.isHeader)
                            ForEach(d.rows) { r in row(r, page) }
                        }
                        pressed(page)
                        let left: [ClientDraft] = waitingDrafts(page)
                        if !left.isEmpty { drafts(left, proxy).padding(.top, 8) }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    .frame(maxWidth: 760)
                    .frame(maxWidth: .infinity, minHeight: tall, alignment: .top)
                }
                .defaultScrollAnchor(.bottom)
                .scrollDismissesKeyboard(.interactively)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall = $0 }
                .accessibilityIdentifier("client-talk")
                // the box he writes a draft in has the room to itself
                if !inDraft { foot(page) }
            }
            .frame(maxWidth: .infinity)
            .onChange(of: focus) {
                // the card's foot over the keyboard, once that is up
                if case .draft(let id)? = focus { show(id, proxy, after: 500, anchor: .bottom) }
            }
            .onChange(of: ended) {
                // saved or let go: its buttons stay in sight over the reply box, which is back
                if let opened { show(opened, proxy, after: 500, anchor: .bottom) }
            }
        }
    }

    private func head(_ page: ClientPersonPage) -> some View {
        HStack(spacing: 12) {
            ClientFace(name: page.person.name, look: page.client.look)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 8) {
                    Text(page.person.name).font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink)
                    if page.person.build != nil { chip }
                }
                Text(page.person.role.isEmpty ? page.client.name : "\(page.person.role), \(page.client.name)")
                    .font(.nx(.footnote)).foregroundStyle(Kit.muted)
                if let level = page.person.build { levelLine(level) }
            }
            Spacer(minLength: 8)
            Button { access = true } label: { Label("What they get", systemImage: "lock") }.buttonStyle(.kit)
                .accessibilityIdentifier("client-access-open")
            if page.person.hasBuilds { buildsButton(page.person) }
            if !sideColumn {
                Button { computers = true } label: { Label(page.hasActivity ? "Activity" : "Computers", systemImage: page.hasActivity ? "chart.bar" : "laptopcomputer") }.buttonStyle(.kit)
                    .accessibilityIdentifier("client-computers")
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
    }

    /// a co-developer, under their name in the bar (the iPhone)
    private func strip(_ p: ClientPerson) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                if p.build != nil { chip }
                if let level = p.build { levelLine(level) }
            }
            Spacer(minLength: 8)
            buildsButton(p)
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .overlay(alignment: .bottom) { Rectangle().fill(Kit.line).frame(height: 1) }
    }

    private var chip: some View { Chip(text: "Co-developer", color: Theme.accent).accessibilityIdentifier("client-codev-chip") }

    private func levelLine(_ level: ClientBuildLevel) -> some View {
        Text("\(level.words). You change that on your laptop.").font(.nx(.footnote)).foregroundStyle(Kit.muted)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("client-codev-level")
    }

    private func buildsButton(_ p: ClientPerson) -> some View {
        Button { builds(nil) } label: {
            HStack(spacing: 6) {
                Label("Builds", systemImage: "terminal")
                if p.builds.new > 0 { ClientCount(n: p.builds.new, words: "new") }
            }
            .fixedSize()
        }
        .buttonStyle(.kit)
        .accessibilityIdentifier("client-person-builds")
    }

    @ViewBuilder private func row(_ r: TalkRow, _ page: ClientPersonPage) -> some View {
        switch r.what {
        case .update(let v): went(v)
        case .item(let i) where i.tryout != nil: if let t = i.tryout { tryout(i, t, page.person.name) }
        case .item(let i) where i.build != nil: built(i, page.person.name)
        case .item(let i) where i.from == .me: mine(i, page.person.name)
        case .item(let i) where i.kind == .feedback: feedback(i)
        case .item(let i): theirs(i)
        }
    }

    private func went(_ v: ClientVersion) -> some View {
        VStack(spacing: 1) {
            Label("\(v.version) went out for \(v.systems)", systemImage: "arrow.down.to.line").font(.nx(.footnote, .medium))
            if !v.title.isEmpty { Text(v.title).font(.nx(.footnote)) }
        }
        .foregroundStyle(Kit.muted).multilineTextAlignment(.center)
        .frame(maxWidth: .infinity).padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    /// A change that went out to try, or what they said of it: a quiet line that opens its request.
    private func tryout(_ i: ClientTalkItem, _ t: ClientTalkItem.Tryout, _ name: String) -> some View {
        let theirs: Bool = i.from == .them
        let head: String = theirs ? "\(name) tried it: \(t.said.prefix(1).lowercased() + t.said.dropFirst())" : "You sent a change to try"
        return Button { if let w = t.work { go(.requests(client: client, open: w)) } } label: {
            VStack(spacing: 1) {
                Label(i.date.map { "\(head), \(ClientWords.clock($0))" } ?? head, systemImage: "macwindow").font(.nx(.footnote, .medium))
                if !t.title.isEmpty { Text(t.title).font(.nx(.footnote)) }
                if theirs, !i.text.isEmpty { Text("“\(i.text)”").font(.nx(.subheadline)).foregroundStyle(Kit.ink) }
            }
            .foregroundStyle(Kit.muted).multilineTextAlignment(.center)
            .frame(maxWidth: .infinity).padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .allowsHitTesting(t.work != nil)
        .accessibilityIdentifier("client-talk-tryout")
    }

    /// Something a co-developer sent or starts, or what he answered: a line of the talk that opens the build.
    private func built(_ i: ClientTalkItem, _ name: String) -> some View {
        let his: Bool = i.from == .me
        return Button { builds(i.build?.key) } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: "terminal").font(.nx(.footnote)).foregroundStyle(Kit.muted).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    if his { Text("Your answer").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.muted) }
                    Text(his ? i.text : "\(BuildWords.first(name)) \(i.text)").font(.nx(.subheadline)).foregroundStyle(Kit.ink)
                    if his { Text(stands(i, name)).font(.nx(.caption)).foregroundStyle(i.why == nil ? Kit.muted : Theme.soon) } else { time(i) }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Text("Open").font(.nx(.subheadline, .medium)).foregroundStyle(Theme.accent).fixedSize()
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .overlay { RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous).strokeBorder(Kit.line) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("client-build-line")
    }

    private func theirs(_ i: ClientTalkItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if !i.text.isEmpty { words(i.text) }
            ClientFiles(files: i.files, preview: $preview)
            asked(i)
            time(i)
        }
        .bubble(Kit.page)
        .padding(.trailing, 36)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func feedback(_ i: ClientTalkItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            FlowRow(spacing: 8) {
                Text("Feedback").font(.nx(.subheadline, .semibold)).foregroundStyle(Theme.planned)
                if let p = i.place { Text(p).font(.nx(.subheadline)).foregroundStyle(Kit.muted) }
                if let v = i.version { Text("version \(v)").font(.nx(.subheadline)).foregroundStyle(Kit.muted) }
            }
            if !i.text.isEmpty { words(i.text) }
            ClientFiles(files: i.files, preview: $preview)
            asked(i)
            time(i)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .bubble(Kit.page)
        .overlay {
            RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous).strokeBorder(Kit.line).allowsHitTesting(false)
        }
    }

    private func mine(_ i: ClientTalkItem, _ name: String) -> some View {
        VStack(alignment: .trailing, spacing: 3) {
            VStack(alignment: .leading, spacing: 8) {
                if !i.text.isEmpty { words(i.text) }
                ClientFiles(files: i.files, preview: $preview)
            }
            .bubble(Kit.accentWash)
            Text(stands(i, name)).font(.nx(.caption)).foregroundStyle(i.why == nil ? Kit.muted : Theme.soon).multilineTextAlignment(.trailing)
        }
        .padding(.leading, 36)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    /// What he sent from here that isn't in the talk yet, and what the laptop said no to.
    private func sending(_ page: ClientPersonPage) -> [ClientPressed] { ClientPressed.unsent(presses.all, page.talk, client: client, person: person) }
    private var refused: [ClientPressed] { presses.failed(client, [.send]).filter { $0.about == person }.sorted { $0.at < $1.at } }

    @ViewBuilder private func pressed(_ page: ClientPersonPage) -> some View {
        ForEach(sending(page)) { sent($0) }
        ForEach(refused) { p in PressFailedRow(press: p) { again(p, page) } }
    }

    /// One he sent from here that isn't in the talk yet.
    private func sent(_ p: ClientPressed) -> some View {
        VStack(alignment: .trailing, spacing: 3) {
            words(p.text ?? "").bubble(Kit.accentWash)
            if p.state == .waiting { PressWaits(press: p) } else { Text("Sent by your laptop").font(.nx(.caption)).foregroundStyle(Kit.muted) }
        }
        .padding(.leading, 36)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("client-talk-sending")
    }

    /// The drafts but for one that is on its way: the laptop takes it away once it is sent.
    private func waitingDrafts(_ page: ClientPersonPage) -> [ClientDraft] {
        let gone = Set(sending(page).compactMap(\.draft))
        return page.drafts.filter { !gone.contains($0.id) }
    }

    /// Sends his words, once he has shown it is him. true: they are on their way.
    private func send(_ text: String, draft: String?) async -> Bool {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let page, !text.isEmpty else { return false }
        return await presses.ask(.send(person: person, text: text, draft: draft), "Send this to \(page.person.name)", seen: ClientPressed.seen(page.talk), client: client, store)
    }

    /// A refused one's words, back in its draft while that is there, else in the reply box under what he has there.
    private func again(_ p: ClientPressed, _ page: ClientPersonPage) {
        let text = p.text ?? ""
        if let d = page.drafts.first(where: { $0.id == p.draft }), lib.typed(client, person, d.id) == nil {
            if d.text != text { lib.setTyped(text, client, person, d.id) }
            opened = d.id
        } else {
            lib.moveToReply(text, client, person)
        }
        presses.markRead(p.id)
    }

    /// "8:14am, Asha has it"
    private func stands(_ i: ClientTalkItem, _ name: String) -> String {
        var parts: [String] = []
        if let d = i.date { parts.append(ClientWords.clock(d)) }
        switch i.state {
        case .waiting?: parts.append("Waiting to go")
        case .sent?: parts.append("Sent")
        case .got?: parts.append("\(name) has it")
        case nil: break
        }
        if let why = i.why { parts.append(why) }
        return parts.joined(separator: ", ")
    }

    private func words(_ t: String) -> some View {
        Text(t).font(.nx(.body)).foregroundStyle(Kit.ink).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private func time(_ i: ClientTalkItem) -> some View {
        if let d = i.date { Text(ClientWords.clock(d)).font(.nx(.caption)).foregroundStyle(Kit.muted) }
    }

    /// the requests it went into
    @ViewBuilder private func asked(_ i: ClientTalkItem) -> some View {
        if !i.requests.isEmpty {
            FlowRow(spacing: 6) {
                ForEach(i.requests) { r in
                    Button { go(.requests(client: client, open: r.id)) } label: {
                        HStack(spacing: 6) {
                            Circle().fill(r.state.tone.color).frame(width: 7, height: 7)
                            Text(r.title).foregroundStyle(Kit.ink).multilineTextAlignment(.leading)
                            Image(systemName: "chevron.right").imageScale(.small).foregroundStyle(Kit.faint)
                        }
                        .font(.nx(.footnote, .medium))
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(Kit.hover, in: RoundedRectangle(cornerRadius: Kit.chipRadius, style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Request, \(r.title), \(r.state.word)")
                    .accessibilityIdentifier("client-chip")
                }
            }
        }
    }

    // MARK: the drafts and the reply

    private var inDraft: Bool {
        if case .draft? = focus { return true }
        return false
    }

    @ViewBuilder private var fromLaptop: some View {
        if !presses.paired { PressPairHere(client: client, words: "Send it from your laptop") }
    }
    private var canSend: Bool { presses.paired && page?.person.off == false }

    /// The drafts that wait, the oldest first: one open, the others a line each, so the talk stays in sight.
    private func drafts(_ all: [ClientDraft], _ proxy: ScrollViewProxy) -> some View {
        let open: String? = all.first { $0.id == opened }?.id ?? all.first?.id
        return VStack(alignment: .leading, spacing: 8) {
            ForEach(all) { d in
                Group {
                    if d.id == open { card(d, proxy) } else { closed(d, proxy) }
                }
                .id("draft-" + d.id)
            }
            fromLaptop
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func by(_ d: ClientDraft) -> some View {
        Label(d.mine ? "Your draft" : "Claude's draft", systemImage: d.mine ? "pencil" : "sparkles")
            .font(.nx(.subheadline, .semibold)).foregroundStyle(d.mine ? Kit.ink : Theme.claude)
            .fixedSize()
    }

    /// One line: whose it is and its first words (the ones he hasn't saved, when there are any).
    private func closed(_ d: ClientDraft, _ proxy: ScrollViewProxy) -> some View {
        let unsaved: String? = lib.typed(client, person, d.id)
        let line = ClientDraft.line(unsaved ?? d.text)
        return Button {
            focus = nil
            trouble = nil
            withAnimation(Kit.spring) { opened = d.id }
            show(d.id, proxy)
        } label: {
            HStack(spacing: 10) {
                by(d)
                Text(line).font(.nx(.subheadline)).foregroundStyle(Kit.muted).lineLimit(1)
                Spacer(minLength: 4)
                if unsaved != nil { Text("Not saved").font(.nx(.footnote)).foregroundStyle(Theme.soon).fixedSize() }
                Image(systemName: "chevron.down").imageScale(.small).foregroundStyle(Kit.faint)
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .modifier(DraftSurface(mine: d.mine))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel((d.mine ? "Your draft, " : "Claude's draft, ") + line)
        .accessibilityIdentifier("client-draft-line")
    }

    private func card(_ d: ClientDraft, _ proxy: ScrollViewProxy) -> some View {
        let unsaved: String? = canWrite ? lib.typed(client, person, d.id) : nil
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                by(d).accessibilityIdentifier("client-draft-by")
                if d.edited {
                    Text("Edited").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                        .accessibilityIdentifier("client-draft-edited")
                }
            }
            if let unsaved { box(d, unsaved, proxy) } else if canWrite { ready(d) } else { words(d.text) }
            if !d.why.isEmpty {
                Text(d.why).font(.nx(.footnote)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
            }
            if let trouble { ProblemNote(what: "The draft couldn't be kept.", safe: "Your words are still here.", details: trouble) }
            if canWrite { acts(d, unsaved) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .modifier(DraftSurface(mine: d.mine))
    }

    /// the words in an outline from the start, as on the laptop: they can be changed, and a tap on them does it (Edit is the same)
    private func ready(_ d: ClientDraft) -> some View {
        Text(d.text).font(.nx(.body)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12).padding(.vertical, 10)
            .overlay { RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous).strokeBorder(Kit.line) }
            .contentShape(Rectangle())
            .onTapGesture { edit(d) }
            .accessibilityIdentifier("client-draft-words")
    }

    private func box(_ d: ClientDraft, _ unsaved: String, _ proxy: ScrollViewProxy) -> some View {
        TextField("What to say", text: Binding(get: { lib.typed(client, person, d.id) ?? unsaved }, set: { typing($0, d) }), axis: .vertical)
            .textFieldStyle(.kit)
            .lineLimit(1...8)
            .focused($focus, equals: .draft(d.id))
            .disabled(keeping)
            .accessibilityIdentifier("client-draft-box")
            // Save stays over the keyboard as the words grow
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { _ in
                if focus == .draft(d.id) { proxy.scrollTo("draft-" + d.id, anchor: .bottom) }
            }
    }

    @ViewBuilder private func acts(_ d: ClientDraft, _ unsaved: String?) -> some View {
        // Claude's words can come back once they were changed, saved or not
        let changed: Bool = d.edited || (!d.mine && unsaved != nil && unsaved != d.text)
        FlowRow(spacing: 10) {
            if canSend {
                PressButton("Send", .main, icon: "paperplane", id: "client-draft-send") { Task { await sendDraft(d, unsaved) } }
                    .disabled(keeping || presses.busy || ClientDraft.line(unsaved ?? d.text).isEmpty)
            }
            if let unsaved {
                keepButton("Save", "client-draft-save") { await save(d, unsaved) }
                    .disabled(keeping || ClientDraft.line(unsaved).isEmpty)
                Button("Cancel") { stop(d) }.buttonStyle(KitButtonStyle(kind: .plain))
                    .accessibilityIdentifier("client-draft-cancel")
            } else {
                Button("Edit") { edit(d) }.buttonStyle(.kit)
                    .accessibilityIdentifier("client-draft-edit")
            }
            if changed {
                Button("Revert to original") { Task { await revert(d, unsaved) } }.buttonStyle(KitButtonStyle(kind: .plain))
                    .disabled(keeping)
                    .accessibilityIdentifier("client-draft-revert")
            }
            if unsaved == nil {
                Button("Not now") { Task { await notNow(d) } }.buttonStyle(KitButtonStyle(kind: .plain))
                    .accessibilityIdentifier("client-draft-not-now")
            }
        }
    }

    /// The filled button where nothing can be sent from here; beside Send, a soft one.
    @ViewBuilder private func keepButton(_ title: String, _ id: String, _ run: @escaping () async -> Void) -> some View {
        if canSend {
            PressButton(title, id: id) { Task { await run() } }
        } else {
            Button(title) { Task { await run() } }.mainButton().accessibilityIdentifier(id)
        }
    }

    private func sendDraft(_ d: ClientDraft, _ unsaved: String?) async {
        guard await send(unsaved ?? d.text, draft: d.id) else { return }
        focus = nil
        // (the words are with the press now: not left here to be moved to the reply when the draft goes)
        lib.setTyped(nil, client, person, d.id)
    }

    private func sendReply() async {
        guard let text = typed, await send(text, draft: nil) else { return }
        focus = nil
        // what he typed since stays in the box
        if typed == text { lib.setTyped(nil, client, person) }
    }

    @ViewBuilder private func foot(_ page: ClientPersonPage) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let problem { ProblemNote(what: "The draft couldn't be kept.", safe: "Your words are still here.", details: problem) }
            if page.person.off {
                Text("\(page.person.name) is off the app, so nothing goes to them.").font(.nx(.footnote)).foregroundStyle(Kit.muted)
            } else if canWrite {
                TextField("Write a reply", text: Binding(get: { typed ?? "" }, set: { lib.setTyped($0.isEmpty ? nil : $0, client, person) }), axis: .vertical)
                    .textFieldStyle(.kit)
                    .lineLimit(1...8)
                    .focused($focus, equals: .reply)
                    .accessibilityIdentifier("client-reply")
                if typed != nil {
                    HStack(spacing: 10) {
                        if canSend {
                            PressButton("Send", .main, icon: "paperplane", id: "client-reply-send") { Task { await sendReply() } }.disabled(keeping || blank || presses.busy)
                        }
                        keepButton("Keep draft", "client-reply-keep") { await keep() }.disabled(keeping || blank)
                        Button("Cancel") { focus = nil; lib.setTyped(nil, client, person) }.buttonStyle(KitButtonStyle(kind: .plain))
                            .accessibilityIdentifier("client-reply-cancel")
                        Spacer(minLength: 4)
                        // (the drafts above say it already)
                        if page.drafts.isEmpty { fromLaptop }
                    }
                }
            }
        }
        .frame(maxWidth: 728)
        .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 12)
        .frame(maxWidth: .infinity)
    }

    private var blank: Bool { (typed ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private func keep() async {
        guard let text = typed, let c = Clients.newDraft(text, for: person, of: client) else { return }
        keeping = true
        defer { keeping = false }
        do {
            try await lib.change(c, store)
            problem = nil
            focus = nil
            opened = c.id
            await load()
            // what he typed while it was being kept stays in the box
            if typed == text { lib.setTyped(nil, client, person) }
        } catch {
            problem = "\(error)"
        }
    }

    // MARK: what a draft's buttons do

    /// The card in sight, once it has its new height.
    private func show(_ id: String, _ proxy: ScrollViewProxy, after ms: Int = 150, anchor: UnitPoint? = nil) {
        Task {
            try? await Task.sleep(for: .milliseconds(ms))
            withAnimation(Kit.spring) { proxy.scrollTo("draft-" + id, anchor: anchor) }
        }
    }

    /// Its words become a box, with the keyboard once it is there.
    private func edit(_ d: ClientDraft) {
        opened = d.id
        trouble = nil
        lib.setTyped(d.text, client, person, d.id)
        Task {
            try? await Task.sleep(for: .milliseconds(120))
            focus = .draft(d.id)
        }
    }

    /// (a last change from the box after Save or Cancel took it away doesn't open it again)
    private func typing(_ text: String, _ d: ClientDraft) {
        guard lib.typed(client, person, d.id) != nil else { return }
        lib.setTyped(text, client, person, d.id)
    }

    private func stop(_ d: ClientDraft) {
        focus = nil
        trouble = nil
        lib.setTyped(nil, client, person, d.id)
        if opened == nil { opened = d.id }
        ended += 1
    }

    private func save(_ d: ClientDraft, _ text: String) async {
        guard !keeping else { return }
        if text == d.text { return stop(d) }
        let (c, p, id, data) = (client, person, d.id, store.folder)
        keeping = true
        defer { keeping = false }
        let change = await Task.detached(priority: .userInitiated) { Clients.editDraft(id, to: text, for: p, of: c, in: data) }.value
        guard let change else {
            // it went while he was writing: his words aren't lost with it
            lib.moveToReply(text, c, p)
            store.toast = .init(message: "That draft is gone. Your words are in the reply box.")
            stop(d)
            await lib.load(data)
            return
        }
        do {
            try await lib.change(change, store)
            await load()
            opened = change.id
            stop(d)
        } catch {
            trouble = "\(error)"
        }
    }

    /// Claude's words again, whether his were saved or only typed. Undo brings back both.
    private func revert(_ d: ClientDraft, _ unsaved: String?) async {
        let (c, p, id, data) = (client, person, d.id, store.folder)
        guard d.edited else {
            stop(d)
            if let unsaved { undo("Back to Claude's words", "client-revert-undo", nil, id, unsaved) }
            return
        }
        keeping = true
        defer { keeping = false }
        let change = await Task.detached(priority: .userInitiated) { Clients.revertDraft(id, for: p, of: c, in: data) }.value
        guard let change else { return await lib.load(data) }
        do {
            try await lib.change(change, store)
            await load()
            opened = change.id
            stop(d)
            undo("Back to Claude's words", "client-revert-undo", change.back, change.id, unsaved)
        } catch {
            trouble = "\(error)"
        }
    }

    private func notNow(_ d: ClientDraft) async {
        let (c, p, id, data) = (client, person, d.id, store.folder)
        let change = await Task.detached(priority: .userInitiated) { Clients.removeDraft(id, for: p, of: c, in: data) }.value
        trouble = nil
        guard let change else { return await lib.load(data) }
        do {
            try await lib.change(change, store)
            undo("Draft put away", "client-draft-undo", change.back, change.id, nil)
        } catch {
            store.toast = .init(message: "The draft couldn't be put away: \(error.localizedDescription)")
        }
    }

    /// The bar with Undo: the draft's file as it was, and the words he hadn't saved.
    private func undo(_ message: String, _ testId: String, _ back: ClientWrite?, _ id: String, _ unsaved: String?) {
        let store = store
        let (c, p) = (client, person)
        store.toast = .init(message: message, action: .init(label: "Undo", testId: testId, run: {
            Task { @MainActor in
                do {
                    if let back { try await ClientsLibrary.shared.write(back, store) }
                    if let unsaved { ClientsLibrary.shared.setTyped(unsaved, c, p, id) }
                    opened = id
                } catch {
                    store.toast = .init(message: "The draft couldn't be put back: \(error)")
                }
            }
        }))
    }
}

/// A draft's ground, open or not: Claude's has its colour at the edge.
private struct DraftSurface: ViewModifier {
    let mine: Bool

    func body(content: Content) -> some View {
        content
            .background(Kit.page, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous)
                    .strokeBorder(mine ? Kit.line : Theme.claude.opacity(0.5)).allowsHitTesting(false)
            }
    }
}

private extension View {
    func bubble(_ fill: Color) -> some View {
        padding(.horizontal, 14).padding(.vertical, 10)
            .background(fill, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
    }
}

/// One thing in the talk: something said, or an update that went out.
private struct TalkRow: Identifiable {
    enum What { case item(ClientTalkItem), update(ClientVersion) }
    var id: String
    var date: Date?
    var what: What

    /// The talk as the file has it, each update before the first thing said after it went out.
    static func all(_ page: ClientPersonPage) -> [TalkRow] {
        let sent = page.updates.filter { $0.state == .sent && !$0.withdrawn && !$0.byHand }
        var updates = ClientVersion.group(sent).filter { $0.date != nil }
        updates.sort { ($0.date ?? .distantPast) < ($1.date ?? .distantPast) }
        var out: [TalkRow] = []
        var next = 0
        for i in page.talk {
            if let at = i.date {
                while next < updates.count, let d = updates[next].date, d <= at {
                    out.append(TalkRow(id: "update-" + updates[next].version, date: d, what: .update(updates[next])))
                    next += 1
                }
            }
            out.append(TalkRow(id: i.id, date: i.date, what: .item(i)))
        }
        for u in updates[next...] { out.append(TalkRow(id: "update-" + u.version, date: u.date, what: .update(u))) }
        return out
    }
}

private struct TalkDay: Identifiable {
    var id: String
    var title: String
    var rows: [TalkRow]

    static func split(_ rows: [TalkRow]) -> [TalkDay] {
        var out: [TalkDay] = []
        for r in rows {
            let title: String = r.date.map(ClientWords.day) ?? out.last?.title ?? ""
            if let last = out.indices.last, out[last].title == title { out[last].rows.append(r) } else { out.append(TalkDay(id: r.id, title: title, rows: [r])) }
        }
        return out
    }
}

// MARK: their computers

/// When they use the app and how they get on with a course he gave them (ClientActivityView), then their computers: the version each has, when it was last seen, how fast the app opens there and what went wrong.
struct ClientComputers: View {
    var page: ClientPersonPage

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if page.hasActivity { ClientActivityView(page: page).id(page.person.id).padding(.bottom, 8) }
            Text("\(page.person.name)'s computers").font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader)
            if page.computers.isEmpty {
                Text("None has opened \(page.client.appName) yet").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            }
            ForEach(page.computers) { c in card(c) }
            if let b = page.client.board { testing(b) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private static let most = 3

    /// where there is a board: whether they get beta updates, and what they voted for
    private func testing(_ b: ClientBoard) -> some View {
        let voted: [ClientAsk] = b.voted(by: page.person.id)
        let first: String = page.person.name.split(separator: " ").first.map { String($0) } ?? page.person.name
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("Testing").font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 4)
                if b.beta.contains(page.person.id) {
                    Chip(text: "Beta updates", color: Theme.accent).accessibilityIdentifier("client-person-beta")
                }
            }
            Text(voted.isEmpty ? "No votes on the board yet." : "\(first) voted for").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            ForEach(voted.prefix(Self.most)) { a in
                VStack(alignment: .leading, spacing: 1) {
                    Text(a.title).font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink)
                    Text(a.state.word).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("client-person-vote")
            }
            if voted.count > Self.most { Text("and \(voted.count - Self.most) more").font(.nx(.footnote)).foregroundStyle(Kit.muted) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, 8)
    }

    /// "Windows 11, seen 4 min ago"
    private func seen(_ c: ClientComputer) -> String {
        let when = c.seenDate.map { "seen " + MadeAgo.ago($0, now: Date()) } ?? "not seen yet"
        return c.osVersion.isEmpty ? when.prefix(1).uppercased() + when.dropFirst() : "\(c.osVersion), \(when)"
    }

    private func card(_ c: ClientComputer) -> some View {
        let up = c.updateWords
        return VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Label(c.os?.word ?? "Computer", systemImage: c.os == .macos ? "laptopcomputer" : "desktopcomputer")
                    .font(.nx(.body, .semibold)).foregroundStyle(Kit.ink)
                Text(seen(c)).font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(up.text).font(.nx(.subheadline, .medium)).foregroundStyle(up.tone == .plain ? Kit.ink : up.tone.color)
                if let why = up.why { Text(why).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            }
            HStack(alignment: .top, spacing: 20) {
                if let ms = c.startMs { fact("Opens in", String(format: "%.1f s", Double(ms) / 1000), Kit.ink) }
                if let n = c.errors { fact("Errors", n == 0 ? "None" : "\(n)", n == 0 ? Kit.ink : Theme.soon) }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .kitSurface()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("client-computer")
    }

    private func fact(_ name: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(name).font(.nx(.footnote)).foregroundStyle(Kit.muted)
            Text(value).font(.nx(.subheadline, .medium)).foregroundStyle(color)
        }
    }
}

private struct ClientComputersSheet: View {
    var page: ClientPersonPage
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView { ClientComputers(page: page).padding(20) }
                .background(Kit.page)
                .navigationTitle(page.hasActivity ? "Activity and computers" : "Computers")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("client-computers-done") }
                }
        }
        // (when they use it is a page to read: half a sheet showed two of its days)
        .presentationDetents(page.hasActivity ? [.large] : [.medium, .large])
    }
}
