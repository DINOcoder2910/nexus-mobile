import SwiftUI
import QuickLook
import PhotosUI
import UniformTypeIdentifiers
import NexusCore

/// Mail (the laptop's Mail place, docs/areas.md "Mail" in nexus; redrawn Dec 28 2026): your Gmail through the hub, on Panes. The lists at
/// the left (MailLists; where there is no room, the menu over the mail), the conversations, and the open one with the most room
/// (MailReader), or Needs you while none is open (MailNeedsView). The iPhone has them one after the other, where one line opens Needs
/// you. The bar has the Inbox's tabs, search, Write and ⋯. Duet's drafts wait in the conversation to Finish and send. Nothing is sent
/// but by Send.
struct MailView: View {
    @State private var mail = MailService.shared
    @Environment(NexusStore.self) private var store
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.space) private var space
    @State private var panes = PanesState()
    @State private var width: CGFloat = 0
    @State private var view = "inbox"
    @State private var rows: [MailBox.Row] = []
    /// Mail's People, while that view is on, and whose card is up
    @State private var people: [MailBox.Person] = []
    @State private var who: MailWho?
    /// what Claude read in each conversation: its line shows in the row in place of the first words
    @State private var reads: [String: MailBox.Read] = [:]
    @State private var loading = false
    @State private var listError: String?
    /// Gmail's minute is used up: the list as it was kept, and when to ask again
    @State private var wait: MailBox.Wait?
    @State private var query = ""
    @State private var searched = ""
    @State private var open: String?
    @State private var compose: MailCompose?
    @State private var searching = false
    @State private var saved: [MailSearches.Saved] = []
    @State private var naming = false
    @State private var name = ""
    /// the row whose Snooze choices show
    @State private var snoozing: MailBox.Row?
    /// the Inbox's tab (MailBox.tabs): Important first and where Mail opens (Dec 21 2026); "-2": everyone starts on Important once
    @AppStorage("nexus-mail-tab-2") private var tab = "important"
    /// what waits on him, and (where the page has no side: `panes.restHidden`) whether it stands in the list's place
    @State private var needs = MailNeedsLook()
    @State private var needing = false
    /// the list's next page (Gmail's), for a tab that reads further back
    @State private var next: String?

    /// an iPhone, or an iPad in a slim split
    private var slim: Bool { Device.isPhone || sizeClass == .compact }
    private var phone: Bool { Device.isPhonePage(sizeClass) }
    /// the iPhone's days, kept as he left them
    private let folds = PhoneFolds("mail")
    /// the tabs show in the Inbox, not in a search, once the G14's Nexus sorts
    private var tabbed: Bool { view == "inbox" && searched.isEmpty && MailBox.sorted(rows) }
    /// the rows the list shows: the tab's, in the Inbox
    private var shown: [MailBox.Row] { tabbed ? rows.filter { MailBox.inTab($0, tab) } : rows }
    private func unread(in t: String) -> Int { rows.filter { $0.unread && MailBox.inTab($0, t) }.count }

    /// the row whose "Always move mail from …" asks for a label (Mail's rules, nexus mailrules.rs)
    @State private var ruling: MailBox.Row?
    @State private var ruleLabel = ""

    // three steps, or the compiler gives up on one long chain (Dec 23)
    var body: some View {
        asking
        // (the compose box's page loads while the list is looked at, so the first new email takes the first tap)
        .task { readSaved(); await mail.refresh(); await load(); openPending(); RichEditor.prewarm() }
        .onChange(of: mail.asked) { _, _ in openPending() }
        .onChange(of: mail.version) { _, _ in readSaved(); Task { await load(quiet: true) } }
        .onChange(of: view) { _, _ in open = nil; Task { await load() } }
        .task(id: wait) {
            guard let w = wait else { return }
            try? await Task.sleep(for: .milliseconds(max(1000, w.ms) + 500))
            guard !Task.isCancelled, wait == w else { return }
            wait = nil
            Task { if w.page.isEmpty { await load(quiet: true) } else { await fill() } }
        }
        .task(id: needsKey) {
            // the list settles first (a page more, Claude's lines): one look for all of it
            guard !loading, mail.status.connected else { return }
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            await needs.look(reads: reads, inbox: view == "inbox" && searched.isEmpty ? rows : nil)
        }
    }

    /// the page with what it asks over it: the composer, Snooze, a rule, a search's name
    private var asking: some View {
        page
        // an email link: a new email filled in from it (one being written stays; the link's comes once that is closed)
        .sheet(item: $compose, onDismiss: openPending) { c in MailComposer(draft: c.draft) }
        .sheet(item: $who) { w in MailPersonSheet(who: w, write: { compose = MailCompose(draft: $0) }) }
        .confirmationDialog("Snooze until…", isPresented: Binding(get: { snoozing != nil }, set: { if !$0 { snoozing = nil } }), titleVisibility: .visible, presenting: snoozing) { r in
            ForEach(MailTimes.snooze(now: Date())) { c in
                Button(c.label + " · " + MailTimes.label(c.ms, now: Date())) { Task { await snooze(r.id, until: c.ms) } }
                    .accessibilityIdentifier("mail-snooze-\(c.id)")
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in Text("It leaves the Inbox and comes back unread at the top then. The G14 keeps the time.") }
        .safeAreaInset(edge: .bottom) { MailPendingBar { compose = MailCompose(draft: $0) } }
        .alert("Always move mail from \(ruling?.from ?? "")", isPresented: Binding(get: { ruling != nil }, set: { if !$0 { ruling = nil } })) {
            TextField("The Gmail label", text: $ruleLabel).accessibilityIdentifier("mail-rule-label")
            Button("Move them") { if let r = ruling { Task { await alwaysMove(r, label: ruleLabel) } } }.accessibilityIdentifier("mail-rule-ok")
            Button("Cancel", role: .cancel) {}
        } message: { Text("Mail from \(ruling?.addr ?? "") gets this label and leaves the Inbox: what is here now, and new mail at every sync on your computers. The laptop's Settings › Mail › Rules lists it.") }
        .alert("Save this search", isPresented: $naming) {
            TextField("Its name in the list", text: $name).accessibilityIdentifier("mail-save-name")
            Button("Save") { saveSearch() }.accessibilityIdentifier("mail-save-ok")
            Button("Cancel", role: .cancel) {}
        } message: { Text("It shows under your mail lists here, on the laptop and on your other devices.") }
    }

    private var page: some View {
        Group {
            if mail.loaded && !mail.status.connected {
                MailNotReady(problem: mail.problem) { Task { await mail.refresh(); await load() } }
            } else {
                columns
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .navigationTitle("Mail")
        .phoneName("Mail")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, isPresented: $searching, prompt: onPeople ? "A name, address or role" : "Search mail")
        .onSubmit(of: .search) { if !onPeople { run(query) } }
        .onChange(of: query) { _, q in if q.isEmpty && !searched.isEmpty { searched = ""; Task { await load() } } }
        .toolbar { bar }
    }

    private var columns: some View {
        Panes(picked: $open, state: $panes, shape: .reading) {
            // (the side is back: Needs you stands there, and the list here)
            if needing && panes.restHidden { needsPage(backTo: listName) } else { list }
        } side: { id in
            MailReader(id: id, subject: rows.first { $0.id == id }?.subject ?? "", alone: panes.restHidden, close: { open = nil },
                       compose: { compose = MailCompose(draft: $0) })
        } rest: {
            needsPage(backTo: nil)
        } left: {
            MailLists(views: views, view: searched.isEmpty ? view : "", saved: saved, searched: searched, go: go, run: run)
        }
        .onChange(of: panes.restHidden) { _, hidden in if !hidden { needing = false } }
        .onChange(of: tab) { _, _ in Task { await fill() } }
    }

    // MARK: the bar

    @ToolbarContentBuilder private var bar: some ToolbarContent {
        if !slim { ToolbarItem(placement: .principal) { barHead } }
        ToolbarItem(placement: .topBarTrailing) { write }
        ToolbarItem(placement: .topBarTrailing) { more }
    }

    /// the page's name where there is room for it, then the Inbox's tabs, or which list this is
    private var barHead: some View {
        HStack(spacing: 12) {
            if width >= 1000 || !tabbed { Text("Mail").font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink) }
            if tabbed {
                MailTabs(tab: $tab, unread: unread(in:))
            } else {
                Text(listName).font(.nx(.subheadline)).foregroundStyle(Kit.muted).lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        // (search, Write and ⋯ need the rest of it)
        .frame(width: min(500, max(230, width - 500)))
    }

    @ViewBuilder private var write: some View {
        let button = Button { compose = MailCompose(draft: MailBox.Draft(kind: .new)) } label: { Label("Write", systemImage: "square.and.pencil") }
            .accessibilityIdentifier("mail-new")
        if slim { button } else { button.mainButton().controlSize(.small) }
    }

    private var more: some View {
        Menu {
            MailFilterItems(searched: searched, run: run) {
                query = (searched.isEmpty ? "" : searched + " ") + "from:"
                searching = true
            }
        } label: { Image(systemName: "ellipsis") }
            .accessibilityLabel("More")
            .accessibilityIdentifier("mail-bar-more")
    }

    // MARK: Needs you

    /// what Needs you is worked out from: it looks again when any of it changes
    private var needsKey: String {
        if loading { return "loading" }
        let s = mail.status
        let labels = s.duetLabels.map { "\($0.id):\($0.count)" }.joined(separator: ",")
        return "\(s.connected) \(s.flagged) \(s.snoozed) \(labels) \(mail.version) \(rows.map(\.id).hashValue) \(reads.count) \(Days.today())"
    }
    private var listName: String { searched.isEmpty ? (views.first { $0.id == view }?.label ?? "Mail") : "Search" }

    private func needsPage(backTo: String?) -> some View {
        MailNeedsView(look: needs, reads: reads, backTo: backTo, back: { withAnimation(Kit.snap) { needing = false } },
                      open: openNeed, reply: { n in Task { await reply(to: n) } }, more: go)
    }

    /// from the lists' menu or the line over the Inbox: the reading side, or the list's place where there is none
    private func showNeeds() { withAnimation(Kit.snap) { open = nil; needing = panes.restHidden } }

    private func openNeed(_ n: MailNeeds.Need) {
        if let d = n.row.draft { openDraft(d); return }
        if let i = rows.firstIndex(where: { $0.id == n.row.id }) { rows[i].unread = false }
        open = n.row.id
    }

    /// Reply and Follow up: the composer over Needs you, answering what they last wrote (or his own last words, when he waits on them)
    private func reply(to n: MailNeeds.Need) async {
        do {
            let v = try await mail.call("mailThread", [("id", .string(n.row.id)), ("markRead", .bool(false))])
            guard let c = MailBox.conversation(v) else { return }
            let said = c.messages.filter { !$0.draft }
            guard let m = said.last(where: { $0.mine == (n.kind == .wait) }) ?? said.last else { return }
            compose = MailCompose(draft: MailBox.reply(to: c, message: m, kind: .reply, me: mail.status.email, when: MailBox.when(m.at, now: Date())))
        } catch { store.toast = .init(message: (error as? MailError)?.words ?? error.localizedDescription) }
    }

    private func go(_ v: String) {
        // the same list picked while a search shows: onChange(of: view) doesn't fire, so it is read again here
        let same = view == v && !searched.isEmpty
        withAnimation(Kit.snap) { searched = ""; query = ""; needing = false; view = v }
        if same { Task { await load() } }
    }

    /// Inbox, Duet's Needs reply and its other lists, Starred, Drafts, Sent, your labels (NexusCore MailBox.views)
    private var views: [MailBox.ViewItem] { MailBox.views(mail.status) }
    /// People is the list, not a search's results
    private var onPeople: Bool { view == "people" && searched.isEmpty }

    /// Home's Needs reply asked for one conversation
    private func openPending() {
        // the one box's "Search mail for …": the search runs as if typed here
        if let q = mail.searchNext {
            mail.searchNext = nil
            run(q)
        }
        // an email link: a new email filled in from it (one being written stays; the link's comes once that is closed)
        if let u = mail.writeNext, mail.loaded, compose == nil {
            mail.writeNext = nil
            if !mail.status.connected { MailLinks.outside(u) } else if let d = EmailLink.draft(u.absoluteString) { compose = MailCompose(draft: d) }
        }
        guard let t = mail.openNext else { return }
        mail.openNext = nil
        open = t
    }

    private var list: some View {
        List(plain: true) {
            Section {
                if panes.leftFolded { head.modifier(MailListRow(top: 4, bottom: 4)) }
                if !searched.isEmpty {
                    let isSaved = saved.contains { $0.q == searched }
                    MailSearchLine(searched: searched, isSaved: isSaved, run: run) {
                        if isSaved { writeSaved(MailSearches.removing(saved, q: searched)) } else { name = ""; naming = true }
                    }
                    .modifier(MailListRow(top: panes.leftFolded ? 0 : 6, bottom: 4))
                } else if panes.restHidden && view == "inbox", let n = needs.needs, !n.isEmpty {
                    MailNeedsRow(words: MailNeeds.brief(n, today: Days.today())) { showNeeds() }
                        .modifier(MailListRow(top: 0, bottom: 4))
                }
            }
            if let e = listError {
                Text(e).font(.nx(.subheadline)).foregroundStyle(Theme.soon)
                    .padding(12).frame(maxWidth: .infinity, alignment: .leading).kitSurface(Kit.warnWash)
                    .listRowSeparator(.hidden).listRowBackground(Color.clear)
                    .accessibilityIdentifier("mail-error")
            }
            if wait?.slow == true && !onPeople {
                Text(MailBox.slowWords).font(.nx(.footnote)).foregroundStyle(Kit.muted).padding(.vertical, 6)
                    .listRowSeparator(.hidden).listRowBackground(Color.clear)
                    .accessibilityIdentifier("mail-slow")
            }
            if onPeople {
                let shown: [MailBox.Person] = MailBox.matching(people, query)
                if shown.isEmpty && !loading && listError == nil {
                    Text(people.isEmpty ? "Nobody yet. People you write to show here." : "Nobody matches.")
                        .font(.nx(.subheadline)).foregroundStyle(Kit.muted).padding(.vertical, 24)
                        .listRowSeparator(.hidden).listRowBackground(Color.clear)
                }
                ForEach(shown) { p in
                    Button { who = MailWho(name: p.name.isEmpty ? p.addr : p.name, addr: p.addr) } label: { MailPersonRow(person: p) }
                        .buttonStyle(.plain)
                        .listRowInsets(EdgeInsets(top: 1, leading: 8, bottom: 1, trailing: 8))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                        .accessibilityIdentifier("mail-people-row")
                }
            }
            if !onPeople && !loading && rows.isEmpty && listError == nil && wait == nil {
                Text(searched.isEmpty ? (view == "inbox" ? "Your Inbox is empty." : view == "flagged" ? "Nothing needs a reply. When Claude Duet labels mail \(mail.status.flagLabel) in Gmail, it shows here." : "Nothing here.") : "Nothing matches.")
                    .font(.nx(.subheadline)).foregroundStyle(Kit.muted).padding(.vertical, 24)
                    .listRowSeparator(.hidden).listRowBackground(Color.clear)
            }
            if !onPeople && !loading && tabbed && shown.isEmpty && !rows.isEmpty && listError == nil && wait == nil {
                Text("Nothing in \(MailBox.tabs.first { $0.id == tab }?.label ?? tab) among these.")
                    .font(.nx(.subheadline)).foregroundStyle(Kit.muted).padding(.vertical, 24)
                    .listRowSeparator(.hidden).listRowBackground(Color.clear)
                    .accessibilityIdentifier("mail-tab-empty")
            }
            let days = MailBox.bands(onPeople ? [] : shown, in: searched.isEmpty ? view : "", today: Days.today())
            let under: [String: String] = phone && !days.isEmpty ? Self.under(days, shown) : [:]
            ForEach(onPeople ? [] : shown) { r in
                if let day = days[r.id] {
                    if phone {
                        FoldHead(day, count: "\(under.values.filter { $0 == day }.count)", id: "mail-band", held: folds(day))
                            .modifier(MailListRow(top: 0, bottom: 0))
                    } else {
                        MailBand(day: day, first: r.id == shown.first?.id)
                    }
                }
                if under[r.id].map({ folds($0).wrappedValue }) ?? true { row(r) }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .overlay { if loading && (onPeople ? people.isEmpty : rows.isEmpty) { LoadingNote(what: onPeople ? "Reading your people" : "Reading your mail", page: true) } }
        .refreshable { _ = try? await mail.call("mailSync"); await mail.refresh(); await load(quiet: true) }
        .contentMargins(.bottom, Device.isPhone ? 84 : 0, for: .scrollContent)
    }

    /// the day each row stands under
    private static func under(_ days: [String: String], _ rows: [MailBox.Row]) -> [String: String] {
        var out: [String: String] = [:], day = ""
        for r in rows {
            day = days[r.id] ?? day
            if !day.isEmpty { out[r.id] = day }
        }
        return out
    }

    private func row(_ r: MailBox.Row) -> some View {
        let mark = MailBox.mark(r, mail.status, here: searched.isEmpty ? view : "", today: Days.today(), read: reads[r.id])
        return Button { pick(r) } label: { MailRowView(row: r, read: reads[r.id], mark: mark, on: open == r.id && !slim) }
            .buttonStyle(.plain)
            .listRowInsets(EdgeInsets(top: 1, leading: 8, bottom: 1, trailing: 8))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .swipeActions(edge: .trailing) {
                if view == "outbox" && searched.isEmpty {
                    Button { Task { await outbox("mailSendNow", r.id) } } label: { Label("Send now", systemImage: "paperplane") }.tint(Theme.accent)
                    Button(role: .destructive) { Task { await outbox("mailUnsend", r.id) } } label: { Label("Don't send", systemImage: "trash") }
                } else if r.until != nil {
                    Button { Task { await unsnooze(r.id) } } label: { Label(r.nudge ? "Stop reminding" : "Unsnooze", systemImage: r.nudge ? "bell.slash" : "tray") }.tint(Theme.accent)
                } else if r.draft == nil {
                    Button { Task { await act(r.id, add: [], remove: ["INBOX"]) } } label: { Label("Archive", systemImage: "archivebox") }.tint(Theme.accent)
                    Button { snoozing = r } label: { Label("Snooze", systemImage: "clock") }.tint(Theme.key)
                }
            }
            .swipeActions(edge: .leading) {
                if r.draft == nil {
                    Button { Task { await act(r.id, add: r.starred ? [] : ["STARRED"], remove: r.starred ? ["STARRED"] : []) } } label: {
                        Label(r.starred ? "Unstar" : "Star", systemImage: r.starred ? "star.slash" : "star")
                    }.tint(Theme.key)
                }
            }
            .contextMenu {
                if view == "inbox" && searched.isEmpty && r.draft == nil && !r.addr.isEmpty {
                    Button { ruleLabel = r.from; ruling = r } label: { Label("Always move mail from \(r.from)…", systemImage: "archivebox") }
                        .accessibilityIdentifier("mail-row-rule")
                }
            }
            .accessibilityIdentifier("mail-row-\(r.id)")
    }

    /// over the mail where the left column has no room: the lists' menu, and beside it (the iPhone, whose bar has no room) the tabs
    private var head: some View {
        Group {
            if slim && tabbed {
                HStack(spacing: 4) {
                    lists(short: true)
                    MailTabs(tab: $tab, unread: unread(in:))
                }
            } else {
                // (alone in its row it takes the row's width: a press beside the words did nothing)
                lists(short: false)
            }
        }
        .padding(.leading, -8)
    }

    private func lists(short: Bool) -> some View {
        MailListsMenu(views: views, view: searched.isEmpty ? view : "", saved: saved, searched: searched, short: short,
                      needsYou: showNeeds, go: go, run: run)
    }

    /// a tab with few rows reads further back by itself, as the laptop's does: up to 12 pages, until it shows 20
    private func fill() async {
        var pages = 0
        while tabbed, tab != "all", shown.count < 20, pages < 12, let n = next {
            pages += 1
            guard let v = try? await mail.call("mailList", [("view", .string(view)), ("page", .string(n))]) else { return }
            let more = MailBox.rows(v).filter { m in !rows.contains { $0.id == m.id } }
            rows.append(contentsOf: more)
            next = MailBox.next(v)
            // this page came in part: it comes again once Gmail has room (`wait`), and the tab reads on from there
            if let w = MailBox.wait(v) { next = w.page.isEmpty ? nil : w.page; wait = w; return }
        }
    }

    private func run(_ q: String) {
        let q = q.trimmingCharacters(in: .whitespaces)
        query = q; searched = q; open = nil; needing = false
        Task { await load() }
    }

    private var searchesFile: URL { store.folder.appendingPathComponent(MailSearches.file) }
    private func readSaved() {
        let next = MailSearches.parse(try? FolderAccess.read(searchesFile))
        if next != saved { saved = next }
    }
    private func writeSaved(_ next: [MailSearches.Saved]) {
        guard store.snapshot.isDataFolder, store.snapshot.readOnlyReason == nil else { listError = "Your data folder can't be written here, so the search wasn't saved."; return }
        do {
            try FolderAccess.write(searchesFile, MailSearches.serialize(next))
            withAnimation(Kit.snap) { saved = next }
            store.didWrite(touched: [MailSearches.file])
        } catch { listError = "Couldn't save the search: \(error.localizedDescription)" }
    }
    private func saveSearch() { writeSaved(MailSearches.saving(saved, name: name, q: searched)) }

    private func pick(_ r: MailBox.Row) {
        // Scheduled: a tap takes the message back to change it
        if view == "outbox" && searched.isEmpty { Task { await outbox("mailUnsend", r.id, edit: true) }; return }
        if let d = r.draft { openDraft(d); return }
        if let i = rows.firstIndex(where: { $0.id == r.id }) { rows[i].unread = false }
        open = r.id
    }

    private func openDraft(_ d: String) {
        Task {
            do { compose = MailCompose(draft: MailBox.draft(try await mail.call("mailDraft", [("id", .string(d))]))) }
            catch { store.toast = .init(message: (error as? MailError)?.words ?? error.localizedDescription) }
        }
    }

    private func load(quiet: Bool = false) async {
        if !quiet { loading = true; wait = nil }
        defer { loading = false }
        do {
            if onPeople {
                let v: JSONValue
                // (a G14 from before People answers an error)
                do { v = try await mail.call("mailPeople") } catch let e as MailError where e.words.contains("may ask") || e.words.contains("unknown command") {
                    throw MailError(words: "People needs the newest Nexus on the G14.")
                }
                people = MailBox.people(v)
                listError = nil
                return
            }
            // Snoozed and Scheduled are the G14's own lists
            if searched.isEmpty && (view == "snoozed" || view == "outbox") {
                let v = try await mail.call(view == "snoozed" ? "mailSnoozed" : "mailOutbox")
                withAnimation(Kit.snap) { rows = view == "snoozed" ? MailBox.rows(v) : MailBox.outboxRows(v) }
                next = nil
                listError = nil
                return
            }
            var args: [(String, JSONValue)] = [("view", .string(view))]
            if !searched.isEmpty { args.append(("q", .string(searched))) }
            let v = try await mail.call("mailList", args)
            wait = MailBox.wait(v)
            withAnimation(Kit.snap) { rows = MailBox.rows(v) }
            next = MailBox.next(v)
            listError = nil
            if wait == nil { await fill() }
            // Claude's lines (a hub without round 2's commands answers an error: the rows keep their first words)
            if let r = try? await mail.call("mailSuggested") { reads = MailBox.reads(r) }
        } catch {
            let said: String = (error as? MailError)?.words ?? error.localizedDescription
            // (Google's own words for it from an older G14: not a failure he can do anything about)
            if MailBox.isSlow(said) { listError = nil; wait = .init(ms: 60_000, slow: true, page: "") } else { listError = said }
        }
    }

    private func snooze(_ id: String, until: Double) async {
        do {
            _ = try await mail.call("mailSnooze", [("id", .string(id)), ("until", .number(until))])
            withAnimation(Kit.spring) { rows.removeAll { $0.id == id } }
            if open == id { open = nil }
            store.toast = .init(message: "Snoozed until " + MailTimes.label(until, now: Date()))
            await mail.refresh()
        } catch { listError = (error as? MailError)?.words ?? error.localizedDescription }
    }

    private func unsnooze(_ id: String) async {
        do {
            let v = try await mail.call("mailUnsnooze", [("id", .string(id))])
            withAnimation(Kit.spring) { rows.removeAll { $0.id == id } }
            store.toast = .init(message: v["nudge"]?.bool == true ? "No reminder now" : "Back in the Inbox")
            await mail.refresh()
        } catch { listError = (error as? MailError)?.words ?? error.localizedDescription }
    }

    /// Scheduled: Send now, Don't send, or take it back to change it (`edit`)
    private func outbox(_ cmd: String, _ id: String, edit: Bool = false) async {
        do {
            let v = try await mail.call(cmd, [("id", .string(id))])
            if edit { compose = MailCompose(draft: MailBox.unsent(v)) }
            else { store.toast = .init(message: cmd == "mailSendNow" ? "Sent" : "Not sent") }
            await mail.refresh()
            await load(quiet: true)
        } catch { listError = (error as? MailError)?.words ?? error.localizedDescription }
    }

    /// "Always move mail from …": a rule in `mail/rules.yaml` (the laptop's file), run at once on the Inbox by the G14; Undo puts
    /// the mail back and takes the rule away (one already there stays)
    private func alwaysMove(_ r: MailBox.Row, label: String) async {
        let label = label.trimmingCharacters(in: .whitespaces), addr = r.addr.lowercased()
        guard !label.isEmpty else { return }
        guard store.snapshot.isDataFolder, store.snapshot.readOnlyReason == nil else { listError = "Your data folder can't be written here, so the rule wasn't saved."; return }
        let url = store.folder.appendingPathComponent(MailRules.file)
        let before = MailRules.parse(try? FolderAccess.read(url))
        let rule = MailRules.Rule(from: addr, label: label, skipInbox: true)
        let had = before.contains { $0.key == rule.key }
        do {
            try FolderAccess.write(url, MailRules.serialize(MailRules.saving(before, rule)))
            store.didWrite(touched: [MailRules.file])
        } catch { listError = "Couldn't save the rule: \(error.localizedDescription)"; return }
        let ran = try? await mail.call("mailRulesRun", [("from", .string(addr))])
        let gone = Set((ran?["items"]?.array ?? []).compactMap { $0["id"]?.string })
        withAnimation(Kit.spring) { rows.removeAll { gone.contains($0.id) } }
        if let o = open, gone.contains(o) { open = nil }
        let n = gone.count, batch = ran?["batch"] ?? .null
        let words = ran == nil ? "Rule saved: your computers move mail from \(r.from) to \(label) at their next sync"
            : n > 0 ? "Moved \(n) to \(label). Later mail from \(r.from) goes there too." : "Rule saved: mail from \(r.from) goes to \(label)"
        store.toast = .init(message: words, action: .init(label: "Undo", testId: "mail-rule-undo") {
            Task { @MainActor in
                if n > 0 { _ = try? await mail.call("mailRulesUndo", [("batch", batch)]) }
                if !had {
                    let now = MailRules.parse(try? FolderAccess.read(url))
                    try? FolderAccess.write(url, MailRules.serialize(MailRules.removing(now, key: rule.key)))
                    store.didWrite(touched: [MailRules.file])
                }
                await load(quiet: true)
            }
        })
        await mail.refresh()
        await load(quiet: true)
    }

    private func act(_ id: String, add: [String], remove: [String]) async {
        do {
            _ = try await mail.call("mailModify", [("id", .string(id)), ("add", .array(add.map { JSONValue.string($0) })), ("remove", .array(remove.map { JSONValue.string($0) }))])
            if remove.contains("INBOX") { withAnimation(Kit.spring) { rows.removeAll { $0.id == id } }; if open == id { open = nil } }
            await mail.refresh()
            await load(quiet: true)
        } catch {
            listError = (error as? MailError)?.words ?? error.localizedDescription
        }
    }
}

/// Mail's Make a task, from a conversation or from Needs you: the line through the laptop's own `capture`, with a link back to the email.
@MainActor
enum MailTask {
    static func add(_ store: NexusStore, line text: String, link: String, subject: String) {
        let line = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty else { return }
        do {
            let made = try SharedBackend.shared.call("capture", [("text", .string(line))], folder: store.folder)
            if let tid = made["id"]?.string, !link.isEmpty {
                let src: JSONValue = .object([("url", .string(link)), ("label", .string("Email: " + subject))])
                _ = try? SharedBackend.shared.call("taskEdit", [("id", .string(tid)), ("set", .object([("source", src)]))], folder: store.folder)
            }
            store.didWrite(listChanged: true)
            // where it went, Open, Undo (Added.swift), as every add
            Added.task(store, id: made["id"]?.string, title: made["title"]?.string ?? line, place: made["label"]?.string ?? "the Inbox")
        } catch {
            store.toast = .init(message: (error as? SharedBackend.Failure)?.description ?? error.localizedDescription)
        }
    }
}

struct MailCompose: Identifiable { let id = UUID(); var draft: MailBox.Draft }

/// A person's round mark: their first letter on their own colour (the subjects' colours, so both themes suit it).
struct MailAvatar: View {
    let name: String
    var size: CGFloat = 34
    var body: some View {
        let c = Theme.workstream(nil, key: name.lowercased())
        Text(MailBox.initial(name))
            .font(.nx(size: size * 0.44, .semibold, display: true))
            .foregroundStyle(c)
            .frame(width: size, height: size)
            .background(c.opacity(0.16), in: Circle())
            .accessibilityHidden(true)
    }
}

/// After Send: "Sending…" with Undo while the message waits on the G14 (Send later: its time, Undo for a few seconds). Undo takes it
/// back and hands its words to `reopen` for the composer.
struct MailPendingBar: View {
    var reopen: (MailBox.Draft) -> Void
    /// room under it; the iPhone's tab bar unless said (a sheet has none)
    var foot: CGFloat? = nil
    @State private var mail = MailService.shared
    @Environment(NexusStore.self) private var store
    var body: some View {
        if let p = mail.pending {
            HStack(spacing: 12) {
                Text(p.later ? "Scheduled: sends " + MailTimes.label(p.at, now: Date()) : "Sending…").font(.nx(.subheadline, .medium)).foregroundStyle(.white)
                Spacer(minLength: 8)
                Button("Undo") { Task { await undo(p) } }
                    .font(.nx(.subheadline, .semibold)).foregroundStyle(.white).accessibilityIdentifier("mail-undo-send")
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .background(Color.black.opacity(0.85), in: Capsule())
            .padding(.horizontal, 24).padding(.bottom, foot ?? (Device.isPhone ? 90 : 12))
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    private func undo(_ p: MailPending) async {
        withAnimation(Kit.snap) { mail.pending = nil }
        do {
            reopen(try await mail.takeBack(p))
            store.toast = .init(message: p.later ? "Not scheduled: back in the composer" : "Not sent: back in the composer")
        } catch { store.toast = .init(message: (error as? MailError)?.words ?? error.localizedDescription) }
    }
}

/// A line over the mail in its list: no separator, the column's own air at its sides.
private struct MailListRow: ViewModifier {
    let top: CGFloat
    let bottom: CGFloat
    @Environment(\.space) private var space

    func body(content: Content) -> some View {
        content
            .listRowInsets(EdgeInsets(top: top, leading: space.colPad, bottom: bottom, trailing: space.colPad))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }
}

/// A day over the conversations that came in it.
private struct MailBand: View {
    let day: String
    let first: Bool
    @Environment(\.space) private var space

    var body: some View {
        Text(day).font(.nx(.footnote, .medium)).foregroundStyle(Kit.muted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("mail-band")
            .modifier(MailListRow(top: first ? 6 : space.partGap, bottom: 4))
    }
}

/// Before Mail is set up: what to do on the laptop, or why the hub couldn't be reached.
private struct MailNotReady: View {
    let problem: String?
    let again: () -> Void
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Your Gmail, beside your tasks").font(.nx(.title, .bold)).foregroundStyle(Kit.ink)
                Text("Read and answer your mail here. Claude Duet keeps doing the thinking: what it labels Needs reply shows at the top, and its drafts wait for you to finish and send. Nothing is ever sent unless you press Send.")
                    .font(.nx(.callout)).foregroundStyle(Kit.muted)
                VStack(alignment: .leading, spacing: 8) {
                    Text("Set up once, on the laptop").font(.nx(.headline))
                    Text("Nexus › Settings › Mail › Use this Gmail on the iPad and iPhone. The G14 keeps the sign-in and this \(Device.name) reads through the hub.")
                        .font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                    if let p = problem { Text(p).font(.nx(.subheadline)).foregroundStyle(Theme.soon).accessibilityIdentifier("mail-problem") }
                    Button("Look again", action: again).buttonStyle(.kit)
                }
                .padding(16)
                .kitSurface()
            }
            .padding(24)
            .frame(maxWidth: 620, alignment: .leading)
        }
        .accessibilityIdentifier("mail-not-ready")
    }
}

/// One conversation (Kit's Detail): archive, snooze, star and Make a task as small signs at its top, Suggest and ⋯ beside them; its
/// subject, what Claude read, each message at a width that reads well; and the answer box always in view at the foot (MailAnswer),
/// where a waiting draft stands with Finish and send. Pushed from elsewhere it is a `detailPage()`.
struct MailReader: View {
    /// the conversation last sent to Gmail on the web, so coming back to it doesn't open it there again
    @MainActor static var webbed = ""
    let id: String
    /// what its row said, until it is here
    var subject = ""
    /// nothing stands beside it (a pushed page, a narrow window): it goes once its mail left the list
    var alone = true
    /// nil: a page pushed from elsewhere
    var close: (() -> Void)?
    let compose: (MailBox.Draft) -> Void
    @State private var mail = MailService.shared
    @State private var convo: MailBox.Conversation?
    @State private var error: String?
    @State private var preview: URL?
    @State private var solid: ModelOpen?
    /// an attachment on its way to a class's Upload a sheet (File as a sheet)
    @State private var sheetIn: SheetHandoff?
    /// what Claude read in it: its line, the sender's class, the suggestions (mailSuggested)
    @State private var read: MailBox.Read?
    @State private var busy = false
    /// Make a task: the line in the box (a deadline the email names already in it), while the box is up
    @State private var taskLine = ""
    @State private var makingTask = false
    /// Catch me up: Claude's reading of the whole conversation (nil: not asked), and while it reads
    @State private var catchUp: String?
    @State private var catchingUp = false
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.space) private var space
    @Environment(\.detailPushed) private var pushed
    @Environment(\.horizontalSizeClass) private var across
    /// he asked Claude for it just now, so what it says stands open
    @State private var asked = false
    /// the iPhone's own way: what can be done is in the bar, and what Claude says is one line that opens
    private var phone: Bool { Device.isPhone && across == .compact && pushed }

    private func leave() { if let close { close() } else { dismiss() } }
    /// the draft the answer box holds: the last one waiting
    private var waiting: MailBox.Message? { convo?.messages.last { $0.draft } }
    private var flagged: Bool { mail.status.flagId.map { convo?.labels.contains($0) ?? false } ?? false }

    // (in steps: the page, what it asks over it, its tasks)
    var body: some View {
        asking
            .task(id: id) { await load(); await loadRead() }
            .onChange(of: mail.version) { _, _ in Task { await load() } }
    }

    private var asking: some View {
        page
            // (a page of its own lies over the list's bar; beside the list that one is enough)
            .safeAreaInset(edge: .bottom) { if pushed { MailPendingBar(reopen: compose, foot: 8) } }
            .quickLookPreview($preview)
            .modelPage($solid)
            .sheet(item: $sheetIn) { h in FileAsSheetView(handoff: h) }
            .alert("Make a task from this email", isPresented: $makingTask) {
                TextField("The task", text: $taskLine).accessibilityIdentifier("mail-task-line")
                Button("Cancel", role: .cancel) {}
                Button("Add the task") { makeTask() }.accessibilityIdentifier("mail-task-add")
            } message: { Text("Type it as you would in capture: \"by fri\" gives it a deadline. It keeps a link back to this email.") }
    }

    private var title: String {
        let said = convo?.subject ?? subject
        return said.isEmpty ? (convo == nil ? "Mail" : "(no subject)") : said
    }

    private var page: some View {
        Detail(title, id: id, onClose: leave, maxWidth: 760, titleID: convo == nil ? "detail-title" : "mail-subject", boxFoot: true, headInBar: phone) {
            if let c = convo { said(c) } else { notYet }
        } head: {
            if let c = convo, !phone { acts(c) }
        } foot: {
            if let c = convo {
                MailAnswer(convo: c, draft: waiting, reading: read?.reading == true, start: { start($0, c) },
                           finish: { m in Task { await finish(m) } }, suggest: { Task { await suggest() } },
                           catchUp: long(c) && catchUp == nil && !catchingUp ? { Task { await catchMeUp(c) } } : nil)
            }
        }
        .toolbar {
            if phone, let c = convo {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { Task { await modify(add: [], remove: ["INBOX"], leave: true) } } label: { Image(systemName: "archivebox") }
                        .accessibilityLabel("Archive").accessibilityIdentifier("mail-archive")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu { snoozeRows } label: { Image(systemName: "clock") }.accessibilityLabel("Snooze").accessibilityIdentifier("mail-snooze")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu { phoneRows(c); moreRows(c) } label: { Image(systemName: "ellipsis") }.accessibilityLabel("More").accessibilityIdentifier("mail-more")
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("mail-thread")
    }

    /// The iPhone's ⋯, over what every ⋯ has: what the iPad has as signs of their own.
    @ViewBuilder private func phoneRows(_ c: MailBox.Conversation) -> some View {
        Button { Task { await modify(add: c.starred ? [] : ["STARRED"], remove: c.starred ? ["STARRED"] : [], leave: false) } } label: {
            Label(c.starred ? "Unstar" : "Star", systemImage: c.starred ? "star.slash" : "star")
        }
        .accessibilityIdentifier("mail-star")
        Button { startTask(c) } label: { Label("Make a task", systemImage: "checklist") }.accessibilityIdentifier("mail-task")
        Button { Task { await suggest() } } label: { Label("Suggest what to do", systemImage: "sparkles") }
            .disabled(read?.reading == true)
            .accessibilityIdentifier("mail-suggest")
        Divider()
    }

    private func long(_ c: MailBox.Conversation) -> Bool { c.messages.filter { !$0.draft }.count >= MailCatchUp.least }

    // MARK: what is in it

    @ViewBuilder private func said(_ c: MailBox.Conversation) -> some View {
        if let words = quiet {
            PhoneLine(page: "mail", id: "claude", openTitle: "Claude") {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.claude)
                    Text(words).font(.nx(.subheadline)).foregroundStyle(Kit.ink).lineLimit(1)
                }
            } content: {
                VStack(alignment: .leading, spacing: 12) { claudeSays(c) }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 18).padding(.vertical, 8)
            }
            .padding(.horizontal, -space.colPad)
        } else {
            claudeSays(c)
        }
        let messages = c.messages.filter { $0.id != waiting?.id }
        ForEach(messages) { m in
            if m.id != messages.first?.id { Kit.line.frame(height: 1).accessibilityHidden(true) }
            card(m, open: m.id == messages.last?.id || messages.count <= 2)
        }
    }

    /// What the iPhone's one line says of all Claude has on this mail; nil: it stands open (asked for just now, or for today or tomorrow).
    private var quiet: String? {
        guard phone, !asked, catchUp == nil, !catchingUp, read?.reading != true else { return nil }
        let soon: String = Days.add(store.today, 1)
        if read?.suggestions.contains(where: { ($0.due ?? "9") >= store.today && ($0.due ?? "9") <= soon }) == true { return nil }
        let summary: String = read?.summary ?? ""
        if let r = read, !r.isEmpty {
            if !summary.isEmpty { return summary }
            return r.suggestions.isEmpty ? "Claude couldn't read it" : r.suggestions.count == 1 ? "1 suggestion" : "\(r.suggestions.count) suggestions"
        }
        return flagged ? mail.status.flagLabel : nil
    }

    @ViewBuilder private func claudeSays(_ c: MailBox.Conversation) -> some View {
        if flagged { labelled }
        if long(c) && catchUp == nil {
            Button { Task { await catchMeUp(c) } } label: {
                Label(catchingUp ? "Reading…" : "Catch me up", systemImage: "sparkles").font(.nx(.subheadline, .medium))
            }
            .softButton().controlSize(.small).tint(Theme.claude)
            .disabled(catchingUp)
            .accessibilityIdentifier("mail-catchup-btn")
        }
        if let text = catchUp { MailCatchUpCard(text: text) { catchUp = nil } }
        if let r = read, !r.isEmpty {
            MailClaudeCard(read: r, busy: busy, add: { ids in Task { await accept(ids) } }, dismiss: { Task { await dismissAll() } })
        }
    }

    private func card(_ m: MailBox.Message, open: Bool) -> some View {
        MailMessageCard(message: m, open: open, thread: convo?.id ?? id, link: convo?.link ?? "",
                        finish: m.draft ? { Task { await finish(m) } } : nil,
                        attachment: { a in Task { await openAttachment(m, a) } },
                        fileSheet: { a in Task { await fileAsSheet(m, a) } },
                        write: compose)
    }

    private var labelled: some View {
        HStack(spacing: 10) {
            Label { Text("Claude labelled this ") + Text(mail.status.flagLabel).bold() } icon: { Image(systemName: "sparkles") }
                .font(.nx(.footnote)).foregroundStyle(Theme.claude)
                .accessibilityIdentifier("mail-flagged")
            Button { Task { await modify(add: [], remove: ["flag"], leave: false) } } label: {
                Text("Done").font(.nx(.footnote, .medium)).foregroundStyle(Theme.accent)
                    .frame(minWidth: space.tap, minHeight: space.tap).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Takes the label off")
            .accessibilityIdentifier("mail-unflag")
        }
        // (the button's room to press isn't air round the line)
        .padding(.vertical, -8)
    }

    @ViewBuilder private var notYet: some View {
        if let e = error {
            VStack(alignment: .leading, spacing: 8) {
                Text(e).font(.nx(.subheadline)).foregroundStyle(Theme.soon)
                if let u = MailLinks.web(id) {
                    Button { MailLinks.outside(u) } label: { Label("Open in Gmail", systemImage: "safari") }
                        .buttonStyle(KitButtonStyle(kind: .tone, small: true))
                        .accessibilityIdentifier("mail-thread-web")
                }
            }
            .padding(12).kitSurface(Kit.warnWash)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("mail-thread-error")
        } else {
            LoadingNote(what: "Opening the message", page: true).padding(40)
        }
    }

    /// Catch me up: Claude reads the whole conversation (MailCatchUp); a toast says when it couldn't
    private func catchMeUp(_ c: MailBox.Conversation) async {
        guard !catchingUp else { return }
        catchingUp = true
        defer { catchingUp = false }
        do { catchUp = try await MailCatchUp.ask(c, folder: store.folder) }
        catch { store.toast = .init(message: "Claude couldn't read it: \(error)") }
    }

    // MARK: what can be done with it

    @ViewBuilder private func acts(_ c: MailBox.Conversation) -> some View {
        HStack(spacing: 4) {
            sign("archivebox", "Archive") { Task { await modify(add: [], remove: ["INBOX"], leave: true) } }
                .accessibilityIdentifier("mail-archive")
            snoozeMenu
            sign(c.starred ? "star.fill" : "star", c.starred ? "Unstar" : "Star", tint: c.starred ? Theme.key : Kit.muted) {
                Task { await modify(add: c.starred ? [] : ["STARRED"], remove: c.starred ? ["STARRED"] : [], leave: false) }
            }
            .accessibilityIdentifier("mail-star")
            sign("checklist", "Make a task") { startTask(c) }.accessibilityIdentifier("mail-task")
        }
        // (the first sign itself, not its room to press, starts where the words do)
        .padding(.leading, -8)
        Spacer(minLength: 4)
        suggestButton
        moreMenu(c)
    }

    private var snoozeRows: some View {
        Section("Snooze until…") {
            ForEach(MailTimes.snooze(now: Date())) { ch in
                Button(ch.label + " · " + MailTimes.label(ch.ms, now: Date())) { Task { await snoozeIt(ch.ms) } }
                    .accessibilityIdentifier("mail-snooze-\(ch.id)")
            }
        }
    }

    private var snoozeMenu: some View {
        Menu { snoozeRows } label: { signFace("clock", Kit.muted) }
        .buttonStyle(.plain)
        .accessibilityLabel("Snooze")
        .accessibilityIdentifier("mail-snooze")
    }

    /// Claude reads it now: a line on it and what to add
    private var suggestButton: some View {
        Button { Task { await suggest() } } label: {
            HStack(spacing: 6) {
                Image(systemName: "sparkles").font(.nx(.subheadline, .medium))
                if !pushed { Text("Suggest").font(.nx(.subheadline)).lineLimit(1).fixedSize() }
            }
            .foregroundStyle(Theme.claude)
            .padding(.horizontal, pushed ? 0 : 6)
            .frame(minWidth: space.tap, minHeight: space.tap)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverEffect()
        .disabled(read?.reading == true)
        .accessibilityLabel("Suggest")
        .accessibilityIdentifier("mail-suggest")
    }

    @ViewBuilder private func moreRows(_ c: MailBox.Conversation) -> some View {
        Button { Task { await modify(add: ["UNREAD"], remove: [], leave: true) } } label: { Label("Mark as unread", systemImage: "envelope.badge") }
            if let u = URL(string: c.link), !c.link.isEmpty { Button { MailLinks.outside(u) } label: { Label("Open in Gmail", systemImage: "safari") } }
            Divider()
            Button(role: .destructive) { Task { await trash() } } label: { Label("Move to the Bin", systemImage: "trash") }
    }

    private func moreMenu(_ c: MailBox.Conversation) -> some View {
        Menu { moreRows(c) } label: { signFace("ellipsis", Kit.muted) }
        .buttonStyle(.plain)
        .accessibilityLabel("More")
        .accessibilityIdentifier("mail-more")
    }

    private func sign(_ icon: String, _ label: String, tint: Color = Kit.muted, action: @escaping () -> Void) -> some View {
        Button(action: action) { signFace(icon, tint) }
            .buttonStyle(.plain)
            .hoverEffect()
            .accessibilityLabel(label)
    }

    private func signFace(_ icon: String, _ tint: Color) -> some View {
        Image(systemName: icon).font(.nx(.subheadline, .medium)).foregroundStyle(tint)
            .frame(minWidth: space.tap, minHeight: space.tap)
            .contentShape(Rectangle())
    }

    private func start(_ kind: MailBox.Draft.Kind, _ c: MailBox.Conversation) {
        guard let m = c.messages.last(where: { !$0.mine && !$0.draft }) ?? c.messages.last(where: { !$0.draft }) else { return }
        compose(MailBox.reply(to: c, message: m, kind: kind, me: mail.status.email, when: MailBox.when(m.at, now: Date())))
    }

    private func load() async {
        do { convo = MailBox.conversation(try await mail.call("mailThread", [("id", .string(id))])); error = nil }
        catch {
            let words = (error as? MailError)?.words ?? error.localizedDescription
            // not in this Gmail (another account's, an id Gmail's page made): Gmail on the web opens it, once (laptop Mail.tsx notHere)
            if GmailLink.isNotHere(words) {
                self.error = "Nexus Mail doesn\u{2019}t have this email, so it opened in Gmail on the web."
                if MailReader.webbed != id, let u = MailLinks.web(id) { MailReader.webbed = id; MailLinks.outside(u) }
            } else { self.error = words }
        }
    }

    /// mailSuggested for this conversation; while Claude reads it, again every second and a half
    private func loadRead() async {
        var looks = 0
        while !Task.isCancelled {
            // a hub without round 2's commands answers an error: nothing is shown
            guard let v = try? await mail.call("mailSuggested", [("ids", .array([.string(id)]))]) else { return }
            let r = MailBox.reads(v)[id]
            withAnimation(Kit.snap) { read = r }
            looks += 1
            guard r?.reading == true, looks < 80 else { return }
            try? await Task.sleep(for: .milliseconds(1500))
        }
    }

    private func suggest() async {
        asked = true
        do {
            _ = try await mail.call("mailSuggest", [("id", .string(id))])
            withAnimation(Kit.snap) { read = MailBox.Read(key: id, summary: read?.summary ?? "", subjectName: read?.subjectName ?? "", reading: true, suggestions: read?.suggestions ?? []) }
            await loadRead()
        } catch {
            self.error = (error as? MailError)?.words ?? error.localizedDescription
        }
    }

    /// Add: the ticked suggestions go in on the G14 (Claude Duet's change log, with Undo on the laptop); they come here with sync
    private func accept(_ ids: [String]) async {
        guard let key = read?.key, !ids.isEmpty else { return }
        busy = true
        defer { busy = false }
        do {
            let v = try await mail.call("suggestAccept", [("kind", .string("mail")), ("key", .string(key)), ("ids", .array(ids.map { JSONValue.string($0) }))])
            let n = Int(v["added"]?.number ?? Double(ids.count))
            store.toast = .init(message: "Added \(n). It reaches this \(Device.name) with the next sync.")
        } catch {
            store.toast = .init(message: (error as? MailError)?.words ?? error.localizedDescription)
        }
        await loadRead()
    }

    private func dismissAll() async {
        guard let r = read else { return }
        busy = true
        defer { busy = false }
        let ids = r.suggestions.map { JSONValue.string($0.id) }
        do { _ = try await mail.call("suggestDismiss", [("kind", .string("mail")), ("key", .string(r.key)), ("ids", .array(ids))]) }
        catch { store.toast = .init(message: (error as? MailError)?.words ?? error.localizedDescription) }
        await loadRead()
    }

    private func modify(add: [String], remove: [String], leave: Bool) async {
        do {
            _ = try await mail.call("mailModify", [("id", .string(id)), ("add", .array(add.map { JSONValue.string($0) })), ("remove", .array(remove.map { JSONValue.string($0) }))])
            await mail.refresh()
            mail.changed()
            if leave && alone { self.leave() }
        } catch {
            self.error = (error as? MailError)?.words ?? error.localizedDescription
        }
    }

    /// the laptop's Make a task (Mail.tsx `makeTask`): "Reply to <who>: <subject>", with the deadline the email names
    private func startTask(_ c: MailBox.Conversation) {
        let lastIn = c.messages.last { !$0.mine } ?? c.messages.last
        let who = lastIn.map { MailBox.name($0.from.isEmpty ? $0.fromAddr : $0.from) } ?? ""
        let by = MailBox.deadlineHint(c.subject + " " + (lastIn?.text ?? ""))
        taskLine = "Reply to \(who): \(c.subject)" + (by.map { " by \($0)" } ?? "")
        makingTask = true
    }

    /// through the laptop's backend (`capture`, then `taskEdit` for the link back), as the laptop does
    private func makeTask() {
        guard let c = convo else { return }
        MailTask.add(store, line: taskLine, link: c.link, subject: c.subject)
    }

    /// Snooze: out of the Inbox until then; the G14 brings it back unread at the top
    private func snoozeIt(_ until: Double) async {
        do {
            _ = try await mail.call("mailSnooze", [("id", .string(id)), ("until", .number(until))])
            store.toast = .init(message: "Snoozed until " + MailTimes.label(until, now: Date()))
            await mail.refresh()
            mail.changed()
            if alone { leave() }
        } catch { self.error = (error as? MailError)?.words ?? error.localizedDescription }
    }

    private func trash() async {
        do { _ = try await mail.call("mailTrash", [("id", .string(id))]); await mail.refresh(); mail.changed(); if alone { leave() } }
        catch { self.error = (error as? MailError)?.words ?? error.localizedDescription }
    }

    private func finish(_ m: MailBox.Message) async {
        do { compose(MailBox.draft(try await mail.call("mailDraft", [("message", .string(m.id))]))) }
        catch { self.error = (error as? MailError)?.words ?? error.localizedDescription }
    }

    /// File as a sheet (FileAsSheet.swift): the attachment to a class's Upload a sheet, the class the sender's sheets go to first
    private func fileAsSheet(_ m: MailBox.Message, _ a: MailBox.Attachment) async {
        do {
            let v = try await mail.call("mailAttachment", [("message", .string(m.id)), ("id", .string(a.id)), ("name", .string(a.name))])
            if v["program"]?.bool == true { self.error = "Nexus doesn't open programs or scripts that come by email."; return }
            guard let b64 = v["data"]?.string, let data = Data(base64Encoded: b64) else { self.error = "The attachment didn't come."; return }
            let who: String = m.fromAddr.isEmpty ? m.from : m.fromAddr
            let byPeople: String? = await FileAsSheetView.suggested(who, folder: store.folder)
            // else the class Claude read the mail as being about
            let named: String = read?.subjectName ?? ""
            let byRead: String? = named.isEmpty ? nil : StudyLibrary.shared.studies.first { $0.workstream.name == named }?.workstream.id
            sheetIn = SheetHandoff(name: v["name"]?.string ?? a.name, data: data, who: who, from: "Mail", suggested: byPeople ?? byRead)
        } catch {
            self.error = (error as? MailError)?.words ?? error.localizedDescription
        }
    }

    private func openAttachment(_ m: MailBox.Message, _ a: MailBox.Attachment) async {
        do {
            let v = try await mail.call("mailAttachment", [("message", .string(m.id)), ("id", .string(a.id)), ("name", .string(a.name))])
            if v["program"]?.bool == true { self.error = "Nexus doesn't open programs or scripts that come by email."; return }
            guard let b64 = v["data"]?.string, let data = Data(base64Encoded: b64) else { self.error = "The attachment didn't come."; return }
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("mail-" + UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let url = dir.appendingPathComponent(v["name"]?.string ?? a.name)
            try data.write(to: url)
            if ModelOpen.opens(url) { solid = ModelOpen(url: url) } else { preview = url }
        } catch {
            self.error = (error as? MailError)?.words ?? error.localizedDescription
        }
    }
}

private struct MailMessageCard: View {
    /// what Upload a sheet takes (the laptop's SHEETY)
    static func sheety(_ name: String) -> Bool {
        let ext = (name as NSString).pathExtension.lowercased()
        return ["pdf", "png", "jpg", "jpeg", "webp", "doc", "docx", "txt", "heic"].contains(ext)
    }

    let message: MailBox.Message
    let open: Bool
    /// the conversation it is in, for its invitation
    let thread: String
    let link: String
    let finish: (() -> Void)?
    let attachment: (MailBox.Attachment) -> Void
    /// File as a sheet… (the attachment's long-press menu)
    var fileSheet: (MailBox.Attachment) -> Void = { _ in }
    /// Write on someone's card
    var write: ((MailBox.Draft) -> Void)?
    @State private var expanded: Bool?
    @State private var who: MailWho?
    @Environment(\.space) private var space
    @Environment(\.detailPushed) private var pushed

    var body: some View {
        let m = message
        let shown = expanded ?? open
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                // their face opens their card; the rest of the line folds the message
                Button { who = MailWho(name: m.from, addr: m.fromAddr.lowercased()) } label: { MailAvatar(name: m.mine ? "Me" : m.from, size: 38) }
                    .buttonStyle(.plain).disabled(m.mine || m.fromAddr.isEmpty)
                    .accessibilityLabel("Who \(m.from) is").accessibilityIdentifier("mail-from-card")
                Button { withAnimation(Kit.snap) { expanded = !shown } } label: {
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(m.mine ? "Me" : m.from).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink).lineLimit(1)
                                if m.draft {
                                    Chip(text: "Draft", color: Theme.soon, strong: true)
                                }
                            }
                            Text(shown ? m.fromAddr : m.text.replacingOccurrences(of: "\n", with: " "))
                                .font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        Text(MailBox.when(m.at, now: Date())).font(.nx(.caption)).foregroundStyle(Kit.faint)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .sheet(item: $who) { w in MailPersonSheet(who: w, write: write) }
            if shown {
                // (under their name where there is room for it)
                VStack(alignment: .leading, spacing: 10) { words(m) }.padding(.leading, pushed ? 0 : 50)
            }
        }
        // (a draft but the one in the answer box)
        .padding(m.draft ? 14 : 0)
        .overlay {
            if m.draft { RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous).stroke(Theme.soon.opacity(0.55), lineWidth: 1) }
        }
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private func words(_ m: MailBox.Message) -> some View {
        if !recipients.isEmpty {
            FlowRow(spacing: 10) {
                ForEach(recipients) { r in
                    Button { who = MailWho(r.text) } label: {
                        (Text(r.line + " ").foregroundStyle(Kit.faint) + Text(MailBox.name(r.text)).foregroundStyle(Kit.muted))
                            .font(.nx(.footnote)).lineLimit(1)
                            .frame(minHeight: space.tap).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).disabled(!MailBox.isAddress(r.text))
                    .accessibilityIdentifier("mail-recipient")
                }
            }
        }
        if let i = m.invite, !m.mine { MailInviteCard(inv: i, link: link, from: m.from, thread: thread) }
        SelectableText(m.text)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("mail-text")
        // (an email's words aren't links here: a shared design in them gets its own way in)
        if let l = StudioRooms.found(in: m.text) {
                    Button { StudioDesignBox.open(.link(l)) } label: { Label(StudioDesignBox.words(l), systemImage: "rectangle.on.rectangle.angled") }
                .buttonStyle(KitButtonStyle(kind: .tone, small: true))
                .accessibilityIdentifier("mail-design")
        }
        if !m.attachments.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(m.attachments) { a in
                        Button { attachment(a) } label: {
                            HStack(spacing: 8) {
                                Image(systemName: a.mime.contains("pdf") ? "doc.richtext" : a.mime.hasPrefix("image") ? "photo" : "doc")
                                Text(a.name).lineLimit(1)
                                Text(MailBox.size(a.size)).foregroundStyle(Kit.faint)
                            }
                            .font(.nx(.footnote)).foregroundStyle(Kit.ink)
                            .padding(.horizontal, 12).frame(minHeight: max(36, space.tap))
                            .background(Kit.rests, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button { attachment(a) } label: { Label("Open", systemImage: "doc") }
                            if MailMessageCard.sheety(a.name) {
                                Button { fileSheet(a) } label: { Label("File as a sheet…", systemImage: "tray.and.arrow.down") }
                            }
                        }
                        .accessibilityIdentifier("mail-attachment")
                    }
                }
            }
        }
        if let f = finish {
            Divider().overlay(Theme.soon.opacity(0.35))
            HStack(spacing: 8) {
                Image(systemName: "sparkles").foregroundStyle(Theme.claude)
                Text("A draft waiting in Gmail, maybe from Claude Duet.").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                Spacer(minLength: 4)
                Button(action: f) { Label("Finish and send", systemImage: "square.and.pencil").lineLimit(1).fixedSize() }
                    .buttonStyle(KitButtonStyle(kind: .primary, small: true))
                    .accessibilityIdentifier("mail-finish-draft")
            }
        }
    }

    private struct Recipient: Identifiable { let id: Int; let line: String; let text: String }
    /// who it went to, each a press away from their card
    private var recipients: [Recipient] {
        var out: [Recipient] = []
        for a in MailBox.addresses(message.to) { out.append(Recipient(id: out.count, line: "to", text: a)) }
        for a in MailBox.addresses(message.cc) { out.append(Recipient(id: out.count, line: "cc", text: a)) }
        return out
    }
}

/// The composer's small actions: a sign alone on the iPhone, where four with their words took three lines each.
private struct ExtraLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        if Device.isPhone {
            Label(configuration).labelStyle(.iconOnly).font(.nx(.body)).frame(width: 34, height: 34).contentShape(Rectangle())
        } else {
            Label(configuration).labelStyle(.titleAndIcon)
        }
    }
}

/// Writing: To, Cc and Bcc (people as chips, MailPeople.swift), Subject and the words; Send (the only way anything is sent), Save draft, or throw it away.
struct MailComposer: View {
    @State var draft: MailBox.Draft
    /// he pressed Send and it went (or waits its few seconds): Nexus PDF opens the next email then
    var sent: (() -> Void)? = nil
    @State private var mail = MailService.shared
    @State private var busy = false
    @State private var error: String?
    @State private var showCc = false
    @State private var discarding = false
    @State private var choosingLater = false
    /// before Send: a file mentioned but none attached, or no subject (MailBox.sendWorry); Send anyway goes on with `worryAt`
    @State private var worry: String? = nil
    @State private var worryAt: Double? = nil
    @State private var photo: PhotosPickerItem?
    /// the templates the laptop handed the G14
    @State private var templates: [MailBox.Template] = []
    @Environment(\.dismiss) private var dismiss
    @Environment(NexusStore.self) private var store

    private var title: String {
        switch draft.kind {
        case .new: return "New email"
        case .reply: return "Reply"
        case .replyAll: return "Reply to all"
        case .forward: return "Forward"
        case .draft: return "Draft"
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if !draft.from.isEmpty {
                        Text("From " + draft.from).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                            .padding(.vertical, 8).accessibilityIdentifier("mail-from")
                    }
                    MailPeopleLine(label: "To", line: $draft.to, id: "mail-to", move: put, more: showCc ? nil : { withAnimation(Kit.snap) { showCc = true } })
                    if showCc || !draft.cc.isEmpty { MailPeopleLine(label: "Cc", line: $draft.cc, id: "mail-cc", move: put) }
                    if showCc || !draft.bcc.isEmpty { MailPeopleLine(label: "Bcc", line: $draft.bcc, id: "mail-bcc", move: put) }
                    field("Subject", $draft.subject, id: "mail-subject-field")
                    // the one text part (RichTextField): the board's typing, / menu and tables; it goes as plain text and, with marks, HTML
                    RichTextField(text: $draft.body, placeholder: "Write your email", minHeight: 260, size: 17, id: "mail-body")
                        .padding(.top, 8)
                    if !Device.isPhone { extras }
                    if let e = error {
                        Text(e).font(.nx(.subheadline)).foregroundStyle(Theme.late).padding(.top, 8).accessibilityIdentifier("mail-send-error")
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
            }
            .background(Kit.page)
            // on the iPhone Attach, Photo, Templates and the reminder stand over the keyboard (under the words it covered them)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if Device.isPhone {
                    extras.padding(.horizontal, 20).padding(.bottom, 10).background(Kit.page)
                        .overlay(alignment: .top) { Rectangle().fill(Kit.line).frame(height: 1) }
                }
            }
            .onChange(of: photo) { _, item in Task { await addPhoto(item) } }
            .task { if !draft.bcc.isEmpty { showCc = true }; if let v = try? await mail.call("mailTemplates", boxArgs) { templates = MailBox.templates(v) } }
            // files dragged in from the Files app (the picker sometimes opens empty on iPadOS 26)
            .onDrop(of: [.item], isTargeted: nil) { FilePicker.dropped($0) { add($0) } }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if draft.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { dismiss() } else { discarding = true } }
                        .accessibilityIdentifier("mail-cancel")
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button { choosingLater = true } label: { Label("Send later", systemImage: "clock") }
                        .disabled(busy).accessibilityIdentifier("mail-send-later")
                    Button("Save draft") { Task { await save() } }.disabled(busy).accessibilityIdentifier("mail-save")
                    Button { Task { await send() } } label: {
                        if busy { ProgressView() } else { Label("Send", systemImage: "paperplane.fill") }
                    }
                    .buttonStyle(KitButtonStyle(kind: .primary, small: true))
                    .disabled(busy)
                    .accessibilityIdentifier("mail-send")
                }
            }
            .confirmationDialog(worry ?? "", isPresented: Binding(get: { worry != nil }, set: { if !$0 { worry = nil } }), titleVisibility: .visible) {
                Button("Send anyway") { let a: Double? = worryAt; worry = nil; Task { await send(at: a, sure: true) } }
                    .accessibilityIdentifier("mail-send-anyway")
                Button("Go back", role: .cancel) { worry = nil }
            }
            .confirmationDialog("Send later…", isPresented: $choosingLater, titleVisibility: .visible) {
                ForEach(MailTimes.sendLater(now: Date())) { c in
                    Button(c.label + " · " + MailTimes.label(c.ms, now: Date())) { Task { await send(at: c.ms) } }
                        .accessibilityIdentifier("mail-later-\(c.id)")
                }
                Button("Cancel", role: .cancel) {}
            } message: { Text("It waits on the G14 until then (Scheduled in Mail).") }
            .confirmationDialog("Throw this away?", isPresented: $discarding, titleVisibility: .visible) {
                Button("Throw away", role: .destructive) { dismiss() }
                Button("Keep writing", role: .cancel) {}
            } message: {
                Text(draft.draftId.isEmpty ? "What you wrote is not kept." : "The draft stays in Drafts as it was last saved.")
            }
        }
    }

    /// under the words: the files, Attach (Files, Photos) and Remind me if no reply
    private var extras: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !draft.files.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(draft.files) { f in
                            HStack(spacing: 6) {
                                Image(systemName: "doc").font(.system(size: 11))
                                Text(f.name).font(.nx(.caption, .medium)).lineLimit(1)
                                Text(ByteCountFormatter.string(fromByteCount: Int64(f.size), countStyle: .file)).font(.nx(.caption)).foregroundStyle(Kit.faint)
                                Button { draft.files.removeAll { $0.id == f.id } } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)) }
                                    .buttonStyle(.plain).accessibilityIdentifier("mail-file-remove")
                            }
                            .padding(.horizontal, 9).padding(.vertical, 5)
                            .background(Kit.hover, in: RoundedRectangle(cornerRadius: 8))
                            .accessibilityIdentifier("mail-file-chip")
                        }
                    }
                }
            }
            HStack(spacing: 14) {
                Button { FilePicker.pick([.item]) { add($0) } } label: { Label("Attach", systemImage: "paperclip").labelStyle(ExtraLabel()) }
                    .accessibilityIdentifier("mail-attach")
                PhotosPicker(selection: $photo, matching: .images) { Label("Photo", systemImage: "photo").labelStyle(ExtraLabel()) }
                    .accessibilityIdentifier("mail-attach-photo")
                if !templates.isEmpty {
                    Menu {
                        ForEach(templates) { t in
                            Button(t.name) { use(t) }.accessibilityIdentifier("mail-tpl-\(t.name)")
                        }
                    } label: { Label("Templates", systemImage: "rectangle.on.rectangle").labelStyle(ExtraLabel()) }
                    .accessibilityIdentifier("mail-templates")
                }
                Spacer()
                if let r = draft.remind {
                    Button { draft.remind = nil } label: { Label("If no reply, " + MailTimes.label(r, now: Date()), systemImage: "bell.fill").lineLimit(1) }
                        .accessibilityIdentifier("mail-remind-chip")
                } else {
                    Menu {
                        ForEach(MailTimes.remind(now: Date())) { c in
                            Button(c.label + " · " + MailTimes.label(c.ms, now: Date())) { draft.remind = c.ms }
                                .accessibilityIdentifier("mail-remind-\(c.id)")
                        }
                    } label: { Label("Remind me if no reply", systemImage: "bell").lineLimit(1) }
                    .accessibilityIdentifier("mail-remind")
                }
            }
            .font(.nx(.subheadline))
            .tint(Theme.accent)
        }
        .padding(.top, 10)
    }

    /// a template's words at the top ({name}: the first name in To), its subject when there is none yet
    private func use(_ t: MailBox.Template) {
        draft.body = MailBox.useTemplate(t, body: draft.body, to: draft.to)
        if draft.subject.trimmingCharacters(in: .whitespaces).isEmpty && !t.subject.isEmpty { draft.subject = t.subject }
    }

    /// someone moved from one line to another (a chip's menu)
    private func put(_ who: String, _ on: String) {
        switch on {
        case "Cc": showCc = true; draft.cc = MailBox.joinLine(MailBox.splitLine(draft.cc, typing: false).chips + [who], "")
        case "Bcc": showCc = true; draft.bcc = MailBox.joinLine(MailBox.splitLine(draft.bcc, typing: false).chips + [who], "")
        default: draft.to = MailBox.joinLine(MailBox.splitLine(draft.to, typing: false).chips + [who], "")
        }
    }

    /// picked or dropped files, read into the message (25 MB in all, as Gmail takes)
    private func filesSize() -> Int {
        var total: Int = 0
        for f in draft.files { total += f.size }
        return total
    }
    private func add(_ urls: [URL]) {
        var total: Int = filesSize()
        for u in urls {
            guard let data = try? Data(contentsOf: u) else { continue }
            if total + data.count > MailBox.filesMax { error = "\(u.lastPathComponent) would take this over 25 MB, more than Gmail takes."; continue }
            total += data.count
            let type = UTType(filenameExtension: u.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
            draft.files.append(MailBox.File(name: u.lastPathComponent, type: type, data: data))
        }
    }
    private func addPhoto(_ item: PhotosPickerItem?) async {
        guard let item, let data = try? await item.loadTransferable(type: Data.self) else { return }
        let ext = item.supportedContentTypes.first?.preferredFilenameExtension ?? "jpg"
        let type = item.supportedContentTypes.first?.preferredMIMEType ?? "image/jpeg"
        let total: Int = filesSize() + data.count
        if total > MailBox.filesMax { error = "That photo would take this over 25 MB."; photo = nil; return }
        draft.files.append(MailBox.File(name: "Photo \(draft.files.count + 1).\(ext)", type: type, data: data))
        photo = nil
    }

    private func field(_ label: String, _ text: Binding<String>, id: String) -> some View {
        HStack(spacing: 12) {
            Text(label).font(.nx(.subheadline)).foregroundStyle(Kit.faint).lineLimit(1).minimumScaleFactor(0.7).frame(width: 62, alignment: .leading)
            TextField("", text: text).font(.nx(.body)).textInputAutocapitalization(label == "Subject" ? .sentences : .never)
                .keyboardType(label == "Subject" ? .default : .emailAddress).autocorrectionDisabled(label != "Subject")
                .accessibilityIdentifier(id)
        }
        .frame(minHeight: 46)
        .overlay(alignment: .bottom) { Rectangle().fill(Kit.line).frame(height: 1) }
    }

    /// Send: it waits a few seconds on the G14 for Undo (or until `at`, Send later), then goes
    private func send(at: Double? = nil, sure: Bool = false) async {
        let everyone: [String] = MailBox.addresses(draft.to) + MailBox.addresses(draft.cc) + MailBox.addresses(draft.bcc)
        if everyone.isEmpty { error = "Add who it goes to first."; return }
        if let bad = everyone.first(where: { !MailBox.isAddress($0) }) { error = "\(bad) isn't an email address."; return }
        if !sure, !draft.box.isEmpty, Queries.stillAddressed(draft.body) {
            worryAt = at
            worry = "The first line still says who it is for. Send with that line in it?"
            return
        }
        if !sure, let w = MailBox.sendWorry(kind: draft.kind, subject: draft.subject, body: draft.body, files: draft.files.count) { worryAt = at; worry = w; return }
        busy = true
        defer { busy = false }
        do {
            let thread = draft.threadId
            var args = MailService.withHtml(draft)
            if let t = at { args.append(("at", .number(t))) } else { args.append(("undo", .bool(true))) }
            let v = try await mail.call("mailSend", args)
            if let q = v["queued"]?.string {
                let when = v["at"]?.number ?? 0
                let later = v["later"]?.bool ?? (at != nil)
                withAnimation(Kit.snap) { mail.queued(MailPending(id: q, at: when, later: later, thread: thread, box: draft.box)) }
                await mail.refresh()
                mail.changed()
                sent?()
                dismiss()
                return
            }
            await mail.answered(draft.box.isEmpty ? thread : "")
            sent?()
            store.toast = .init(message: "Sent")
            dismiss()
        } catch {
            self.error = "Not sent: " + ((error as? MailError)?.words ?? error.localizedDescription)
        }
    }

    private func save() async {
        busy = true
        defer { busy = false }
        do {
            let v = try await mail.call("mailSaveDraft", MailService.withHtml(draft))
            if let d = v["draftId"]?.string { draft.draftId = d }
            mail.changed()
            store.toast = .init(message: "Saved in Drafts")
        } catch {
            self.error = (error as? MailError)?.words ?? error.localizedDescription
        }
    }

    /// a project's own mailbox (Queries), for the asks that aren't the message itself
    private var boxArgs: [(String, JSONValue)] { draft.box.isEmpty ? [] : [("box", .string(draft.box))] }
}
