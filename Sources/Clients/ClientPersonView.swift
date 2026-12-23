import NexusCore
import QuickLook
import SwiftUI

/// One person at a client: the talk as a chat, with the updates that went out between the words, Claude's draft (or his own) under it, and
/// their computers. Opens at the newest and marks it read. A reply is kept here as his draft; it goes from the laptop.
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
    @State private var width: CGFloat = 0
    @State private var tall: CGFloat = 0
    /// how many of the latest items show; Earlier adds more
    @State private var most = 80
    @State private var keeping = false
    @FocusState private var writing: Bool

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
                            .frame(width: 280)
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
            if pushed && page != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { computers = true } label: { Label("Computers", systemImage: "laptopcomputer") }
                        .accessibilityIdentifier("client-computers")
                }
            }
        }
        .sheet(isPresented: $computers) {
            if let page { ClientComputersSheet(page: page) }
        }
        .quickLookPreview($preview)
        .ownFoot()
        .task(id: lib.version) { await load() }
    }

    private func load() async {
        let data = store.folder
        let (c, p) = (client, person)
        let got = await Task.detached(priority: .userInitiated) { Clients.person(p, of: c, in: data) }.value
        guard !Task.isCancelled else { return }
        page = got
        gone = got == nil
        if got != nil { await lib.markRead(c, p, store) }
    }

    // MARK: the talk

    private func talk(_ page: ClientPersonPage) -> some View {
        let all = TalkRow.all(page)
        let days = TalkDay.split(Array(all.suffix(most)))
        return VStack(spacing: 0) {
            if !pushed { head(page) }
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if all.count > most {
                        Button("Earlier messages") { most += 80 }.buttonStyle(.kit).frame(maxWidth: .infinity)
                            .accessibilityIdentifier("client-earlier")
                    }
                    if all.isEmpty {
                        Text("Nothing said yet").font(.nx(.subheadline)).foregroundStyle(Kit.muted).frame(maxWidth: .infinity).padding(.vertical, 30)
                    }
                    ForEach(days) { d in
                        Text(d.title).font(.nx(.footnote)).foregroundStyle(Kit.muted).frame(maxWidth: .infinity).padding(.top, 8)
                            .accessibilityAddTraits(.isHeader)
                        ForEach(d.rows) { r in row(r, page) }
                    }
                    if let d = page.draft, typed == nil { draft(d).padding(.top, 8) }
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity, minHeight: tall, alignment: .top)
            }
            .defaultScrollAnchor(.bottom)
            .scrollDismissesKeyboard(.interactively)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall = $0 }
            .accessibilityIdentifier("client-talk")
            foot(page)
        }
        .frame(maxWidth: .infinity)
    }

    private func head(_ page: ClientPersonPage) -> some View {
        HStack(spacing: 12) {
            ClientFace(name: page.person.name, look: page.client.look)
            VStack(alignment: .leading, spacing: 1) {
                Text(page.person.name).font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink)
                Text(page.person.role.isEmpty ? page.client.name : "\(page.person.role), \(page.client.name)")
                    .font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
            Spacer(minLength: 8)
            if !sideColumn {
                Button { computers = true } label: { Label("Computers", systemImage: "laptopcomputer") }.buttonStyle(.kit)
                    .accessibilityIdentifier("client-computers")
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
    }

    @ViewBuilder private func row(_ r: TalkRow, _ page: ClientPersonPage) -> some View {
        switch r.what {
        case .update(let v): went(v)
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

    // MARK: the draft and the reply

    private func draft(_ d: ClientDraft) -> some View {
        let tint: Color = d.mine ? Kit.ink : Theme.claude
        return VStack(alignment: .leading, spacing: 10) {
            Label(d.mine ? "Your draft" : "Claude's draft", systemImage: d.mine ? "pencil" : "sparkles")
                .font(.nx(.subheadline, .semibold)).foregroundStyle(tint)
                .accessibilityIdentifier("client-draft-by")
            words(d.text)
            if !d.why.isEmpty {
                Text(d.why).font(.nx(.footnote)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
            }
            if canWrite {
                HStack(spacing: 10) {
                    Button("Edit") { edit(d) }.buttonStyle(.kit)
                        .accessibilityIdentifier("client-draft-edit")
                    Button("Not now") { Task { await notNow() } }.buttonStyle(KitButtonStyle(kind: .plain))
                        .accessibilityIdentifier("client-draft-not-now")
                }
            }
            Text("Send it from your laptop").font(.nx(.footnote)).foregroundStyle(Kit.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Kit.page, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous)
                .strokeBorder(d.mine ? Kit.line : Theme.claude.opacity(0.5)).allowsHitTesting(false)
        }
    }

    @ViewBuilder private func foot(_ page: ClientPersonPage) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let problem { ProblemNote(what: "The draft couldn't be kept.", safe: "Your words are still here.", details: problem) }
            if page.person.off {
                Text("\(page.person.name) is off the app, so nothing goes to them.").font(.nx(.footnote)).foregroundStyle(Kit.muted)
            } else if canWrite && (typed != nil || page.draft == nil) {
                TextField("Write a reply", text: Binding(get: { typed ?? "" }, set: { write($0, page) }), axis: .vertical)
                    .textFieldStyle(.kit)
                    .lineLimit(1...8)
                    .focused($writing)
                    .accessibilityIdentifier("client-reply")
                if typed != nil {
                    HStack(spacing: 10) {
                        Button("Keep draft") { Task { await keep() } }.mainButton()
                            .disabled(keeping || blank)
                            .accessibilityIdentifier("client-reply-keep")
                        Button("Cancel") { writing = false; lib.setTyped(nil, client, person) }.buttonStyle(KitButtonStyle(kind: .plain))
                            .accessibilityIdentifier("client-reply-cancel")
                        Spacer(minLength: 4)
                        Text("Send it from your laptop").font(.nx(.footnote)).foregroundStyle(Kit.muted).multilineTextAlignment(.trailing)
                    }
                }
            }
        }
        .frame(maxWidth: 728)
        .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 12)
        .frame(maxWidth: .infinity)
    }

    /// His words from here: the box takes the draft's place, with the keyboard once it is there.
    private func edit(_ d: ClientDraft) {
        lib.setTyped(d.text, client, person)
        Task { try? await Task.sleep(for: .milliseconds(120)); writing = true }
    }

    private var blank: Bool { (typed ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// An empty box with no draft behind it is just the field again.
    private func write(_ t: String, _ page: ClientPersonPage) {
        lib.setTyped(t.isEmpty && page.draft == nil ? nil : t, client, person)
    }

    private func keep() async {
        guard let text = typed, let w = Clients.keepDraft(text, for: person, of: client) else { return }
        keeping = true
        defer { keeping = false }
        do {
            try await lib.write(w, store)
            problem = nil
            writing = false
            await load()
            // what he typed while it was being kept stays in the box
            if typed == text { lib.setTyped(nil, client, person) }
        } catch {
            problem = "\(error)"
        }
    }

    private func notNow() async {
        do {
            guard let was = try await lib.throwAway(client, person, store) else { return }
            let store = store
            store.toast = .init(message: "Draft put away", action: .init(label: "Undo", testId: "client-draft-undo", run: {
                Task { @MainActor in
                    do { try await ClientsLibrary.shared.write(was, store) } catch { store.toast = .init(message: "The draft couldn't be put back: \(error)") }
                }
            }))
        } catch {
            store.toast = .init(message: "The draft couldn't be put away: \(error.localizedDescription)")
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

/// A person's computers: the version each has, when it was last seen, how fast the app opens there and what went wrong.
struct ClientComputers: View {
    var page: ClientPersonPage

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("\(page.person.name)'s computers").font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader)
            if page.computers.isEmpty {
                Text("None has opened \(page.client.appName) yet").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            }
            ForEach(page.computers) { c in card(c) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
                .navigationTitle("Computers")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("client-computers-done") }
                }
        }
        .presentationDetents([.medium, .large])
    }
}
