import NexusCore
import QuickLook
import SwiftUI

/// What a client's people asked for, in the laptop's three groups: what waits for him, what Claude is on, what is done. A row opens in
/// place, one at a time: their words, what Claude changed, why it is stuck. On a paired device its buttons are the laptop's (ClientPresses);
/// trying a fix himself stays there, since that opens the app.
struct ClientRequestsView: View {
    let client: String
    /// the one to open at first
    let first: String?
    let pushed: Bool
    let go: (ClientPage) -> Void

    @Environment(NexusStore.self) private var store
    @State private var lib = ClientsLibrary.shared
    @State private var requests: ClientRequests?
    @State private var open: String?
    @State private var files = false
    @State private var began = false
    @State private var preview: URL?
    @State private var presses = ClientPresses.shared
    /// the one he writes a change for, and the words
    @State private var asking: String?
    @State private var change = ""
    @State private var trying: ClientRequest?
    @State private var posting: ClientRequest?

    var body: some View {
        ScrollViewReader { proxy in
            List {
                PageHead(title: pushed ? nil : "Requests", sub: about).bareRow()
                failed
                if let requests {
                    if requests.isEmpty {
                        EmptyNote(title: "Nothing asked for yet", icon: "tray").bareRow()
                    }
                    ForEach(ClientRequest.Group.allCases, id: \.self) { g in
                        if !requests[g].isEmpty {
                            Section(g.title) {
                                ForEach(requests[g]) { r in row(r).id(r.id) }
                            }
                        }
                    }
                } else {
                    LoadingNote(what: "Reading the requests", rows: 3).bareRow()
                }
            }
            .contentMargins(.bottom, 80, for: .scrollContent)
            .task(id: lib.version) {
                await load()
                guard !began, requests != nil else { return }
                began = true
                if let first, requests?[first] != nil {
                    open = first
                    // once its words have their height
                    try? await Task.sleep(for: .milliseconds(150))
                    withAnimation { proxy.scrollTo(first, anchor: .top) }
                }
            }
        }
        .modifier(ClientBar(pushed: pushed, title: "Requests"))
        .quickLookPreview($preview)
        .sheet(item: $trying) { r in if let c = lib.list?[client], let commit = r.fix?.commit { ClientTryoutSheet(client: c, request: r, commit: commit) } }
        .sheet(item: $posting) { r in if let c = lib.list?[client] { ClientPostSheet(client: c, request: r) } }
    }

    @ViewBuilder private var failed: some View {
        let all = presses.failed(client, [.work, .tryout, .tryoutEnd])
        if !all.isEmpty { Section("Didn't go through") { ForEach(all) { PressFailedRow(press: $0) } } }
    }

    private var about: String {
        guard let c = lib.list?[client] else { return "" }
        return "What \(c.name) asked for in \(c.appName)"
    }

    private func load() async {
        let data = store.folder
        let c = client
        let got = await Task.detached(priority: .userInitiated) { Clients.requests(of: c, in: data) }.value
        guard !Task.isCancelled else { return }
        requests = got ?? ClientRequests()
    }

    // MARK: a request

    private func row(_ r: ClientRequest) -> some View {
        let on = open == r.id
        return VStack(alignment: .leading, spacing: 14) {
            Button {
                files = false
                withAnimation(.snappy(duration: 0.2)) { open = on ? nil : r.id }
            } label: { head(r, on) }
                .buttonStyle(.plain)
                .accessibilityValue(on ? "Open" : "Closed")
                .accessibilityIdentifier("client-request-\(r.state.rawValue)")
            if on { more(r) }
        }
        .padding(.vertical, 6)
    }

    private func head(_ r: ClientRequest, _ on: Bool) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(r.title).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink)
                if !r.what.isEmpty { Text(r.what).font(.nx(.subheadline)).foregroundStyle(Kit.muted) }
                FlowRow(spacing: 8) {
                    Text(r.status).font(.nx(.footnote, .semibold)).foregroundStyle(r.tone.color)
                    Text(who(r)).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                    if !on, let a = ask(r) {
                        Text(a.onBoard).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                    }
                }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 4)
            Image(systemName: "chevron.right").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.faint)
                .rotationEffect(.degrees(on ? 90 : 0)).padding(.top, 4)
        }
        .contentShape(Rectangle())
    }

    /// where everyone votes for it, when he put it on the board
    private func ask(_ r: ClientRequest) -> ClientAsk? { lib.list?[client]?.board?.ask(of: r.id) }

    private func who(_ r: ClientRequest) -> String {
        var parts: [String] = []
        if !r.people.isEmpty { parts.append(ClientWords.names(r.people.map(\.name))) }
        if let d = r.changedDate { parts.append(ClientWords.when(d)) }
        return parts.joined(separator: ", ")
    }

    @ViewBuilder private func more(_ r: ClientRequest) -> some View {
        ForEach(r.words) { w in said(w) }
        if let f = r.fix, f.made || !f.summary.isEmpty { changed(f) }
        if let why = r.why, r.state == .stuck {
            VStack(alignment: .leading, spacing: 4) {
                Label("Why it is stuck", systemImage: "exclamationmark.triangle").font(.nx(.subheadline, .semibold)).foregroundStyle(Theme.soon)
                text(why)
            }
        }
        if let t = r.tryout { tried(t) }
        if presses.paired {
            if let c = lib.list?[client] { choose(r, c) }
        } else if let l = laptop(r) {
            Text(l).font(.nx(.footnote)).foregroundStyle(Kit.muted).accessibilityIdentifier("client-request-laptop")
            PressPairHere(client: client)
        }
        FlowRow(spacing: 8) {
            ForEach(r.people) { p in
                Button { go(.person(client: client, person: p.id)) } label: {
                    // (as above: a Label's icon column here left no room for its words)
                    HStack(spacing: 6) {
                        Image(systemName: "bubble.left").accessibilityHidden(true)
                        Text(r.people.count == 1 ? "Open the chat" : "Open \(p.name)'s chat")
                    }
                }
                .buttonStyle(.kit)
                .accessibilityIdentifier("client-open-chat")
            }
            if let a = ask(r) {
                Button(a.onBoard) { go(.board(client: client, news: false)) }.buttonStyle(KitButtonStyle(kind: .plain))
                    .accessibilityIdentifier("client-request-board")
            }
        }
    }

    private func said(_ w: ClientRequest.Words) -> some View {
        var parts: [String] = []
        if let p = w.place { parts.append(p) }
        if let d = w.date { parts.append(ClientWords.when(d)) }
        if let v = w.version { parts.append("version \(lib.list?[client]?.versionName(v) ?? ClientVersions.short(v))") }
        return VStack(alignment: .leading, spacing: 8) {
            FlowRow(spacing: 8) {
                Text(w.name).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink)
                Text(parts.joined(separator: ", ")).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            }
            if !w.text.isEmpty { text(w.text) }
            ClientFiles(files: w.files, preview: $preview)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .kitSurface(Kit.page)
    }

    private func changed(_ f: ClientRequest.Fix) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            // (a Label in a list takes the wide icon column of a row)
            HStack(spacing: 8) {
                Image(systemName: "sparkles").accessibilityHidden(true)
                Text("What Claude changed")
            }
            .font(.nx(.subheadline, .semibold)).foregroundStyle(Theme.claude)
            text(f.summary.isEmpty ? f.title : f.summary)
            FlowRow(spacing: 12) {
                if !f.checks.isEmpty { Text(f.checks).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
                if !f.files.isEmpty {
                    Button { withAnimation(.snappy(duration: 0.2)) { files.toggle() } } label: {
                        HStack(spacing: 4) {
                            Text(f.files.count == 1 ? "1 file" : "\(f.files.count) files")
                            Image(systemName: "chevron.down").imageScale(.small).rotationEffect(.degrees(files ? 180 : 0))
                        }
                        .font(.nx(.footnote, .medium)).foregroundStyle(Kit.ink).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityValue(files ? "Open" : "Closed")
                    .accessibilityIdentifier("client-request-files")
                }
            }
            if files {
                ForEach(f.files, id: \.self) { p in
                    Text(p).font(.system(.footnote, design: .monospaced)).foregroundStyle(Kit.muted)
                }
            }
            if let last = f.asked.last {
                Text("You asked: \(last)").font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// who can try the change before it goes live, and what they said
    private func tried(_ t: ClientTryout) -> some View {
        let names: String = ClientWords.names(t.people.map(\.name))
        // one line says it for all of them when nobody has opened it for days
        let shown: [ClientTryout.Person] = t.state == .sent && t.untriedDays == nil ? t.people : t.heard
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "macwindow").accessibilityHidden(true)
                Text(tryoutHead(t, names))
            }
            .font(.nx(.subheadline, .semibold)).foregroundStyle(t.state == .failed ? Theme.soon : Kit.ink)
            if t.state == .failed, let why = t.why { text(why) }
            if let days = t.untriedDays {
                Text("Nobody has opened it in \(days) days").font(.nx(.subheadline)).foregroundStyle(Theme.soon)
                    .accessibilityIdentifier("client-tryout-untried")
            }
            ForEach(shown) { p in
                VStack(alignment: .leading, spacing: 2) {
                    FlowRow(spacing: 8) {
                        Text(p.words).font(.nx(.subheadline)).foregroundStyle(p.say == .good || p.say == .wrong ? Kit.ink : Kit.muted)
                        if let d = p.date { Text(ClientWords.when(d)).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
                    }
                    if !p.text.isEmpty { text(p.text) }
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("client-tryout-\(t.state.rawValue)")
    }

    private func tryoutHead(_ t: ClientTryout, _ names: String) -> String {
        let who: String = names.isEmpty ? "them" : names
        switch t.state {
        case .making: return "Getting it ready for \(who) to try"
        case .sent: return "Out for \(who) to try" + (t.date.map { ", " + ClientWords.short($0) } ?? "")
        case .ended: return "The try-out has ended"
        case .failed: return "It couldn't go out to try"
        case .other: return "A try-out for \(who)"
        }
    }

    private func text(_ t: String) -> some View {
        Text(t).font(.nx(.body)).foregroundStyle(Kit.ink).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
    }

    // MARK: his choices

    private struct Choice: Identifiable {
        var id: String
        var title: String
        var away = false
        var run: () -> Void
    }

    /// The laptop's choices for where a request stands: the next thing to do as the filled button, the rest behind one more.
    private func choices(_ r: ClientRequest, _ c: Client) -> (main: Choice?, more: [Choice]) {
        let tried = r.tryout?.state, said: [ClientTryout.Say] = r.tryout?.heard.compactMap(\.say) ?? []
        let bad: Bool = said.contains(.wrong), good: Bool = r.tryout?.liked == true, out: Bool = tried == .making || tried == .sent
        let made: Bool = r.fix?.made == true
        func step(_ s: ClientPress.Step, _ title: String, away: Bool = false) -> Choice {
            Choice(id: "client-do-\(s.rawValue)", title: title, away: away) { Task { await work(r, s, c) } }
        }
        let ship = step(.ship, good ? "Put it live" : "Ship it")
        let ask = Choice(id: "client-do-more", title: "Ask for a change") { write(r) }
        let give = Choice(id: "client-do-try", title: tried == nil ? "Let them try it" : "Send it to try again") { trying = r }
        let end = Choice(id: "client-do-end", title: "End the try-out", away: true) { Task { await endTry(r, c) } }
        let aside = step(.close, "Set aside", away: true)
        // made by hand or in Customize, so there is nothing of Claude's to ship: it waits for the next update like a shipped one
        let byHand: [Choice] = r.needsFix && !made ? [step(.done, "Mark done")] : []
        // (his own Nexus is changed in Customize, on the laptop)
        let claude: Bool = r.needsFix && c.id != "community"
        switch r.state {
        case .ready where made:
            let others: [Choice] = (r.canTry && !out ? [give] : []) + (out ? [end] : [])
            if bad { return (ask, [ship] + others + [aside]) }
            if r.canTry && tried == nil { return (give, [ship, ask, aside]) }
            return (ship, [ask] + others + [aside])
        case .ready: return (nil, [aside])
        case .stuck:
            let fix: [Choice] = made ? [ship, ask] + (r.canTry && !out ? [give] : []) + (out ? [end] : []) : []
            if good { return (ship, fix.filter { $0.id != ship.id } + [aside]) }
            return claude ? (step(.fix, "Try again"), fix + byHand + [aside]) : (nil, fix + byHand + [aside])
        case .asked: return (claude ? step(.fix, "Start") : nil, byHand + [aside])
        case .queued, .working: return (nil, [step(.stop, "Stop")])
        case .closed: return (nil, [step(.open, "Open again")])
        case .shipping, .shipped, .sent: return (nil, [])
        }
    }

    @ViewBuilder private func choose(_ r: ClientRequest, _ c: Client) -> some View {
        if let held = presses.holding([.work, .tryout, .tryoutEnd], r.id, c, request: r) {
            PressWaits(press: held)
        } else {
            if let n = next(r, c) { Text(n).font(.nx(.footnote)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("client-request-next") }
            if asking == r.id { box(r, c) } else {
                let all = choices(r, c)
                FlowRow(spacing: 10) {
                    if let m = all.main { PressButton(m.title, .main, id: m.id, action: m.run) }
                    if all.more.count == 1, let one = all.more.first {
                        PressButton(one.title, id: one.id, action: one.run)
                    } else if !all.more.isEmpty {
                        PressMore(title: all.main == nil ? "What to do" : "More", id: "client-request-more") {
                            ForEach(all.more) { o in Button(o.title, role: o.away ? .destructive : nil, action: o.run).accessibilityIdentifier(o.id) }
                        }
                    }
                }
                .disabled(presses.busy)
            }
        }
        if let held = presses.holding([.post], r.id, c) {
            PressWaits(press: held)
        } else if c.board != nil, ask(r) == nil, r.kind != .question, ![.shipped, .sent, .closed].contains(r.state) {
            PressButton("Put on the board", id: "client-request-put") { posting = r }
        }
    }

    /// What a press does, or what comes next, in a line over the buttons.
    private func next(_ r: ClientRequest, _ c: Client) -> String? {
        switch r.state {
        case .ready, .stuck:
            guard r.fix?.made == true else { return c.id == "community" && r.needsFix ? "Claude fixes Nexus itself in Customize, on your laptop." : nil }
            let live: String = r.tryout?.liked == true ? "Put it live" : "Ship it"
            return "\(live) puts the change in \(c.appName)'s code. Nothing goes to them until you send an update. To try it yourself, open it on your laptop."
        case .asked:
            if !r.needsFix { return "Nothing to change in the app. Answer in the chat." }
            return c.id == "community" ? "Claude fixes Nexus itself in Customize, on your laptop." : nil
        case .queued: return "Claude starts it when the one before is done."
        case .shipping: return "It lands by itself. Nothing goes to them until you send an update."
        case .shipped: return "Goes out with the next update you send."
        case .working, .sent, .closed: return nil
        }
    }

    private func box(_ r: ClientRequest, _ c: Client) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            WrittenField(text: $change, placeholder: "What should be different", oneLine: false, boxed: true, id: "client-change-text")
            FlowRow(spacing: 10) {
                PressButton("Ask Claude", .main, icon: PressKey.icon, id: "client-change-send") { Task { await work(r, .more, c) } }
                    .disabled(presses.busy || changeWords.isEmpty)
                PressButton("Cancel", .plain, id: "client-change-cancel") { asking = nil }
            }
        }
    }

    private var changeWords: String { change.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func write(_ r: ClientRequest) {
        // (what the laptop said no to is there again)
        change = presses.refused(.work, r.id, client)?.text ?? ""
        withAnimation(.snappy(duration: 0.2)) { asking = r.id }
    }

    private func work(_ r: ClientRequest, _ s: ClientPress.Step, _ c: Client) async {
        // he ships the one he looked at, never "whatever is there"
        if s == .ship && r.fix?.commit == nil { return }
        let does: String
        switch s {
        case .fix: does = "Have Claude start on"
        case .more: does = "Ask for a change to"
        case .stop: does = "Stop Claude on"
        case .ship: does = "Ship"
        case .close: does = "Set aside"
        case .done: does = "Mark as done"
        case .open: does = "Open again"
        }
        let act = ClientPress.Act.work(id: r.id, s, text: s == .more ? changeWords : nil, state: r.state, commit: r.fix?.commit)
        if await presses.ask(act, "\(does) “\(r.title)”", seen: ClientPressed.seen(.work, r.id, c, r), client: client, store), s == .more {
            asking = nil
            change = ""
        }
    }

    private func endTry(_ r: ClientRequest, _ c: Client) async {
        _ = await presses.ask(.tryoutEnd(id: r.id), "End the try-out of “\(r.title)”", seen: ClientPressed.seen(.tryoutEnd, r.id, c, r), client: client, store)
    }

    /// what the laptop does next with it, when that waits for him
    private func laptop(_ r: ClientRequest) -> String? {
        guard r.group == .look else { return nil }
        switch r.state {
        case .ready:
            guard r.canTry else { return "Try it and ship it on your laptop." }
            switch r.tryout?.state {
            case .making?: return nil
            case .sent?:
                if r.tryout?.liked == true { return "Put it live from your laptop." }
                let wrong: Bool = r.tryout?.heard.contains { $0.say == .wrong } ?? false
                return wrong ? "Ask for a change from your laptop." : "Ship it from your laptop when you are ready."
            default: return "Try it, send it to them to try, or ship it, from your laptop."
            }
        case .stuck: return "Pick it up on your laptop."
        case .asked: return r.needsFix ? "Start it on your laptop." : "Answer from your laptop."
        default: return nil
        }
    }
}

/// The name of a page beside the list, and the line under it.
struct PageHead: View {
    var title: String?
    var sub: String
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let title { Text(title).font(.nx(.title2, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader) }
            if !sub.isEmpty { Text(sub).font(.nx(.subheadline)).foregroundStyle(Kit.muted) }
        }
        // in line with the sections' names under it, and clear of the list's round corner, which cut the first letter
        .padding(.horizontal, 16).padding(.vertical, 4)
    }
}
