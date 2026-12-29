import NexusCore
import SwiftUI

/// The board of a client that has one, as on the laptop: what people ask for with its votes, and his news to everyone. On a paired
/// device he puts requests up, changes them, takes them off and sends the news; on any he writes or changes the news that waits for his press.
struct ClientBoardView: View {
    let client: String
    let pushed: Bool
    let go: (ClientPage) -> Void

    @Environment(NexusStore.self) private var store
    @State private var lib = ClientsLibrary.shared
    @State private var news: Bool
    @State private var open: String?
    @State private var writing = false
    @State private var presses = ClientPresses.shared
    @State private var editing: ClientAsk?

    init(client: String, news: Bool, pushed: Bool, go: @escaping (ClientPage) -> Void) {
        self.client = client
        self.pushed = pushed
        self.go = go
        _news = State(initialValue: news)
    }

    private var canWrite: Bool { store.snapshot.readOnlyReason == nil }

    var body: some View {
        List {
            if let c = lib.list?[client] {
                PageHead(title: pushed ? nil : "Board", sub: "What everyone on \(c.name) sees").bareRow()
                if let b = c.board {
                    Picker("Board", selection: $news) {
                        Text("Asks").tag(false)
                        Text("News").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .bareRow()
                    .accessibilityIdentifier("client-board-tabs")
                    let failed = presses.failed(client, [.post, .drop, .news])
                    if !failed.isEmpty {
                        Section("Didn't go through") {
                            ForEach(failed) { p in
                                if p.kind == .news { PressFailedRow(press: p) { again(p, b) } } else { PressFailedRow(press: p) }
                            }
                        }
                    }
                    if news { newsPart(b, c) } else { asksPart(b, c) }
                } else {
                    EmptyNote(title: "Nothing on the board yet", detail: presses.paired ? "Open a request and put it up." : "Put a request up on your laptop.", icon: "list.bullet").bareRow()
                }
            } else {
                LoadingNote(what: "Reading the board", rows: 3).bareRow()
            }
        }
        .contentMargins(.bottom, 80, for: .scrollContent)
        .modifier(ClientBar(pushed: pushed, title: "Board"))
        .sheet(isPresented: $writing) {
            if let c = lib.list?[client] { ClientNewsSheet(client: c) }
        }
        .sheet(item: $editing) { a in if let c = lib.list?[client] { ClientPostSheet(client: c, ask: a) } }
    }

    // MARK: the asks

    @ViewBuilder private func asksPart(_ b: ClientBoard, _ c: Client) -> some View {
        if b.asks.isEmpty {
            EmptyNote(title: "Nothing on the board yet", detail: "\(presses.paired ? "Open a request and put it up" : "Put a request up on your laptop") and everyone on \(c.name) can vote for it, so you see what they want most.", icon: "list.bullet").bareRow()
        } else {
            Section {
                ForEach(b.asks) { a in ask(a, c) }
            } header: {
                Text("On the board")
            } footer: {
                if presses.paired { Text("To put one up, open it in Requests.") } else { PressPairHere(client: client, words: "Put requests up, change them or take them off on your laptop.") }
            }
        }
    }

    private func ask(_ a: ClientAsk, _ c: Client) -> some View {
        let on = open == a.id
        return VStack(alignment: .leading, spacing: 12) {
            Button { withAnimation(.snappy(duration: 0.2)) { open = on ? nil : a.id } } label: { head(a, on) }
                .buttonStyle(.plain)
                .accessibilityValue(on ? "Open" : "Closed")
                .accessibilityIdentifier("client-board-ask-\(a.id)")
            if on { more(a, c) }
        }
        .padding(.vertical, 6)
    }

    private func head(_ a: ClientAsk, _ on: Bool) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                Text("\(a.votes)").font(.nx(.title3, .bold)).monospacedDigit().foregroundStyle(Kit.ink)
                Text(a.votes == 1 ? "vote" : "votes").font(.nx(.caption)).foregroundStyle(Kit.muted)
            }
            .fixedSize()
            .frame(minWidth: 44)
            VStack(alignment: .leading, spacing: 4) {
                Text(a.title).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink)
                if !on {
                    if !a.text.isEmpty { Text(a.text).font(.nx(.subheadline)).foregroundStyle(Kit.muted) }
                    if let line = small(a) { Text(line).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
                }
                if a.waiting { waits } else { Chip(text: a.state.word, color: a.state.tone.color) }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 4)
            Image(systemName: "chevron.right").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.faint)
                .rotationEffect(.degrees(on ? 90 : 0)).padding(.top, 4)
        }
        .contentShape(Rectangle())
    }

    private var waits: some View { Chip(text: "Waiting to send", color: Theme.soon) }

    /// "You: Planned for January · @mila, @tomas"
    private func small(_ a: ClientAsk) -> String? {
        var parts: [String] = []
        if let note = a.note { parts.append("You: \(note)") }
        if !a.by.isEmpty { parts.append(a.names) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    @ViewBuilder private func more(_ a: ClientAsk, _ c: Client) -> some View {
        if !a.text.isEmpty { words(a.text) }
        if let note = a.note {
            VStack(alignment: .leading, spacing: 2) {
                Text("Your note").font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink)
                words(note)
            }
        }
        if let why = a.why { Text(why).font(.nx(.footnote)).foregroundStyle(Theme.soon) }
        Text(a.about(put: a.date.map { ClientWords.when($0) })).font(.nx(.footnote)).foregroundStyle(Kit.muted)
            .accessibilityIdentifier("client-board-about")
        if !a.work.isEmpty {
            Button("See the request") { go(.requests(client: client, open: a.work)) }.buttonStyle(.kit)
                .accessibilityIdentifier("client-board-work")
        }
        if let held = presses.holding([.post, .drop], a.id, c) {
            PressWaits(press: held)
        } else if presses.paired {
            FlowRow(spacing: 10) {
                PressButton("Edit", id: "client-board-edit") { editing = a }
                PressButton("Take off the board", .plain, icon: PressKey.icon, id: "client-board-drop") {
                    Task { _ = await presses.ask(.drop(post: a.id), "Take “\(a.title)” off the board", seen: ClientPressed.seen(.drop, a.id, c), client: client, store) }
                }
            }
            .disabled(presses.busy)
        }
    }

    private func words(_ t: String) -> some View {
        Text(t).font(.nx(.body)).foregroundStyle(Kit.ink).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
    }

    // MARK: the news

    @ViewBuilder private func newsPart(_ b: ClientBoard, _ c: Client) -> some View {
        let unsaved: Bool = lib.newsTyped(client) != nil
        if let held = presses.holding([.news], "", c) {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text(held.title ?? "").font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink)
                    words(held.text ?? "")
                    PressWaits(press: held)
                }
                .padding(.vertical, 6)
            }
        } else if let d = b.draft {
            Section { draft(d, unsaved) } footer: { goesOut }
        } else if canWrite {
            Section {
                Button { writing = true } label: {
                    HStack(spacing: 8) {
                        Label("Write news", systemImage: "pencil").font(.nx(.body, .medium)).foregroundStyle(Kit.ink)
                        Spacer(minLength: 4)
                        if unsaved { notSaved }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("client-news-write")
            } footer: { goesOut }
        }
        if b.news.isEmpty {
            if b.draft == nil {
                EmptyNote(title: "No news yet", detail: "Say what is new or what comes next. Everyone on \(c.name) reads it in their Nexus.", icon: "bell").bareRow()
            }
        } else {
            Section("News") {
                ForEach(b.news) { n in post(n) }
            }
        }
    }

    @ViewBuilder private var goesOut: some View {
        if presses.paired {
            Text("It goes out to everyone when you press Send.").accessibilityIdentifier("client-news-goes")
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text("It goes out when you press Send on your laptop.").accessibilityIdentifier("client-news-goes")
                PressPairHere(client: client)
            }
        }
    }

    /// News the laptop said no to, open to change: under what he is writing already, when there is something.
    private func again(_ p: ClientPressed, _ b: ClientBoard) {
        let there = lib.newsTyped(client)
        let text: String = [there?.text, p.text].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n\n")
        let title: String = there.map(\.title).flatMap { $0.isEmpty ? nil : $0 } ?? p.title ?? ""
        lib.setNewsTyped(.init(title: title, text: text, was: b.draft?.raw), client)
        presses.markRead(p.id)
        news = true
        writing = true
    }

    private var notSaved: some View { Text("Not saved").font(.nx(.footnote)).foregroundStyle(Theme.soon).fixedSize() }

    private func draft(_ d: ClientNewsDraft, _ unsaved: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            // (a Label in a list takes the wide icon column of a row)
            HStack(spacing: 8) {
                Image(systemName: d.mine ? "pencil" : "sparkles").accessibilityHidden(true)
                Text(d.mine ? "Your draft" : "Claude's draft").accessibilityIdentifier("client-news-by")
                Spacer(minLength: 4)
                if unsaved { notSaved }
            }
            .font(.nx(.subheadline, .semibold)).foregroundStyle(d.mine ? Kit.ink : Theme.claude)
            Text(d.title.isEmpty ? "No title yet" : d.title).font(.nx(.headline, .semibold)).foregroundStyle(d.title.isEmpty ? Kit.muted : Kit.ink)
            if !d.text.isEmpty { words(d.text) }
            if !d.why.isEmpty { Text(d.why).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            if canWrite {
                FlowRow(spacing: 10) {
                    if presses.paired {
                        // (with words he hasn't saved, he sends from where he sees them)
                        PressButton("Send to everyone", .main, icon: "paperplane", id: "client-news-send") {
                            if unsaved { writing = true } else { Task { await send(d) } }
                        }
                        .disabled(presses.busy || d.title.isEmpty || d.text.isEmpty)
                    }
                    Button("Edit") { writing = true }.buttonStyle(.kit)
                        .accessibilityIdentifier("client-news-edit")
                    Button("Discard") { Task { await discard(d) } }.buttonStyle(KitButtonStyle(kind: .plain))
                        .accessibilityIdentifier("client-news-discard")
                }
            }
        }
        .padding(.vertical, 6)
    }

    private func post(_ n: ClientNews) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(n.title).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink)
                Spacer(minLength: 8)
                if let d = n.date { Text(ClientWords.when(d)).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            }
            words(n.text)
            if n.waiting { waits }
            if let why = n.why { Text(why).font(.nx(.footnote)).foregroundStyle(Theme.soon) }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("client-news-item")
    }

    private func send(_ d: ClientNewsDraft) async {
        guard let c = lib.list?[client] else { return }
        _ = await presses.ask(.news(title: d.title, text: d.text, draft: true), "Send “\(d.title)” to \(c.everyone)", seen: ClientPressed.seen(.news, "", c), client: client, store)
    }

    /// Puts the draft away, unless another came in its place; Undo writes it back where there is none since.
    private func discard(_ d: ClientNewsDraft) async {
        let store = store
        let (c, data) = (client, store.folder)
        let got = await Task.detached(priority: .userInitiated) { Clients.dropNewsDraft(was: d.raw, of: c, in: data) }.value
        guard case .change(let change) = got else {
            store.toast = .init(message: "The draft changed since. This is how it is now.")
            return await lib.load(data)
        }
        do {
            try await lib.change(change, store)
        } catch {
            store.toast = .init(message: "The draft couldn't be put away: \(error.localizedDescription)")
            return
        }
        store.toast = .init(message: "Draft discarded", action: .init(label: "Undo", testId: "client-news-undo", run: {
            Task { @MainActor in
                guard let back = change.back else { return }
                let there = await Task.detached(priority: .userInitiated) { Clients.hasNewsDraft(of: c, in: data) }.value
                if there {
                    store.toast = .init(message: "There is a newer draft now, so this one stays away.")
                    return
                }
                do { try await ClientsLibrary.shared.write(back, store) } catch { store.toast = .init(message: "The draft couldn't be put back: \(error)") }
            }
        }))
    }
}

/// News for everyone, his to write or change. Save keeps it as the waiting draft; closing keeps the words on this device. When the draft
/// he opened is another one by now (Claude's newer one, or sent from the laptop), it says so and he picks.
private struct ClientNewsSheet: View {
    let client: Client

    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var lib = ClientsLibrary.shared
    @State private var title: String
    @State private var text: String
    /// the draft these words began from, as its file was (nil: none)
    @State private var was: String?
    @State private var changed: Bool
    @State private var busy = false
    @State private var trouble: String?
    /// why it couldn't be sent
    @State private var problem: String?

    init(client: Client) {
        self.client = client
        let d = client.board?.draft
        let typed = ClientsLibrary.shared.newsTyped(client.id)
        _title = State(initialValue: typed?.title ?? d?.title ?? "")
        _text = State(initialValue: typed?.text ?? d?.text ?? "")
        _was = State(initialValue: typed == nil ? d?.raw : typed?.was)
        _changed = State(initialValue: typed != nil)
    }

    /// the waiting draft as it is now
    private var draft: ClientNewsDraft? { lib.list?[client.id]?.board?.draft }
    private var moved: Bool { changed && !busy && draft?.raw != was }
    private var whole: Bool { ![title, text].contains { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } }
    private var hasWords: Bool { !(title + text).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        NavigationStack {
            List {
                if moved { other }
                Section("Title") {
                    TextField("In a few words", text: Binding(get: { title }, set: { typing($0, text) }))
                        .accessibilityIdentifier("client-news-title")
                }
                Section {
                    TextField("What is new, or what comes next", text: Binding(get: { text }, set: { typing(title, $0) }), axis: .vertical)
                        .lineLimit(6...)
                        .accessibilityIdentifier("client-news-text")
                } header: {
                    Text("The news")
                } footer: {
                    Text("Everyone on \(client.name) reads this. Leave out names and anything private. \(ClientPresses.shared.paired ? "It goes out when you press Send." : "It goes out when you press Send on your laptop.")")
                }
                if ClientPresses.shared.paired && !moved {
                    PressButton("Send to everyone", .main, icon: PressKey.icon, id: "client-news-send-now") { Task { await send() } }
                        .disabled(busy || !whole)
                        .bareRow()
                }
                if let problem { ProblemNote(what: problem, safe: "Your words are still here.").bareRow() }
                if let trouble { ProblemNote(what: "The draft couldn't be kept.", safe: "Your words are still here.", details: trouble).bareRow() }
                if changed && !moved {
                    Button(draft == nil ? "Clear" : "Undo my changes") { again() }
                        .font(.nx(.body)).foregroundStyle(Kit.ink)
                        .accessibilityIdentifier("client-news-reset")
                }
            }
            .disabled(busy)
            .navigationTitle(draft.map { $0.mine ? "Edit your draft" : "Edit Claude's draft" } ?? "Write news")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }.accessibilityIdentifier("client-news-close")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save draft") { Task { await save() } }
                        .disabled(busy || moved || !changed || !hasWords)
                        .accessibilityIdentifier("client-news-save")
                }
            }
        }
        .onChange(of: draft?.raw) {
            // nothing of his in it yet: the draft as it is now
            if !changed && !busy { again() }
        }
    }

    private func send() async {
        busy = true
        defer { busy = false }
        problem = nil
        let (t, x) = (title.trimmingCharacters(in: .whitespacesAndNewlines), text.trimmingCharacters(in: .whitespacesAndNewlines))
        let c = lib.list?[client.id] ?? client
        do {
            let act = ClientPress.Act.news(title: t, text: x, draft: draft != nil)
            guard try await ClientPresses.shared.press(act, "Send “\(t)” to \(c.everyone)", seen: ClientPressed.seen(.news, "", c), client: client.id, store) else { return }
            lib.setNewsTyped(nil, client.id)
            dismiss()
        } catch {
            problem = error.localizedDescription
        }
    }

    /// the draft that is there now, over his words
    private var other: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                Text(otherWords).font(.nx(.subheadline, .semibold)).foregroundStyle(Theme.soon)
                    .accessibilityIdentifier("client-news-moved")
                if let d = draft {
                    if !d.title.isEmpty { Text(d.title).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink) }
                    if !d.text.isEmpty { Text(d.text).font(.nx(.body)).foregroundStyle(Kit.ink) }
                }
                FlowRow(spacing: 10) {
                    Button(draft == nil ? "Keep mine as a new draft" : "Use mine instead") {
                        was = draft?.raw
                        lib.setNewsTyped(.init(title: title, text: text, was: was), client.id)
                    }
                    .buttonStyle(.kit)
                    .accessibilityIdentifier("client-news-mine")
                    Button(draft == nil ? "Let mine go" : "Take this one") { again() }.buttonStyle(KitButtonStyle(kind: .plain))
                        .accessibilityIdentifier("client-news-theirs")
                }
            }
            .padding(.vertical, 6)
        }
    }

    private var otherWords: String {
        if draft == nil { return "The draft you opened is gone: it was sent or put away since." }
        return was == nil ? "There is a draft already. It says:" : "This draft changed since you opened it. It says now:"
    }

    private func typing(_ newTitle: String, _ newText: String) {
        let t = ClientNewsDraft.cut(newTitle, ClientNewsDraft.titleMax), x = ClientNewsDraft.cut(newText, ClientNewsDraft.textMax)
        // (a last change from a box after Save doesn't bring the words back)
        guard !busy, t != title || x != text else { return }
        title = t
        text = x
        let same: Bool = draft?.raw == was && t == (draft?.title ?? "") && x == (draft?.text ?? "")
        changed = !same
        lib.setNewsTyped(same ? nil : .init(title: t, text: x, was: was), client.id)
    }

    private func again() {
        lib.setNewsTyped(nil, client.id)
        title = draft?.title ?? ""
        text = draft?.text ?? ""
        was = draft?.raw
        changed = false
    }

    private func save() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        trouble = nil
        let (c, t, x, w, data) = (client.id, title, text, was, store.folder)
        let got = await Task.detached(priority: .userInitiated) { Clients.saveNewsDraft(title: t, text: x, was: w, of: c, in: data) }.value
        // moved: the list read again shows the other one over his words
        guard case .change(let change) = got else { return await lib.load(data) }
        do {
            try await lib.change(change, store)
            lib.setNewsTyped(nil, c)
            changed = false
            dismiss()
        } catch {
            trouble = "\(error)"
        }
    }
}
