import NexusCore
import SwiftUI

/// Home's Needs you (the laptop's NeedsYou.tsx, Dec 28 2026; its rows are NexusCore's HomeNeeds.swift): one calm row for each kind of
/// thing that waits, with one button. A row whose list can be dealt with here opens it right under itself, one at a time, with the same
/// views as everywhere else; the others open their place.
struct HomeNeedsYou: View {
    var go: (Screen) -> Void = { _ in }
    /// the column is wide enough to set the opened list in under the row's words
    var roomy = true
    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    @Environment(\.horizontalSizeClass) private var across
    /// the row left open, so coming back to Home finds it as it was (until Nexus closes)
    @State private var opened: String? = HomeNeedsYou.leftOpen
    @State private var all = false
    private static var leftOpen: String?

    var body: some View {
        // it comes in whole, with What changed: nothing is pushed down a moment later
        let ready: Bool = WhatChangedModel.shared.loaded
        let input = Self.input(store)
        let rows: [HomeNeeds.Row] = ready ? HomeNeeds.rows(input) : []
        let shown: [HomeNeeds.Row] = HomeNeeds.shown(rows, all: all, open: opened)
        VStack(alignment: .leading, spacing: 0) {
            if Device.isPhonePage(across) {
                PhoneFold("Needs you", page: "home", id: "needs", count: rows.isEmpty ? nil : "\(rows.count)") {
                    waiting(ready, rows, shown)
                }
            } else {
                SectionHead(title: "Needs you", note: rows.isEmpty ? nil : "\(rows.count)")
                    .frame(minHeight: space.tap)
                waiting(ready, rows, shown)
            }
            // the Inbox empty: its row is gone, and a task can still be added here (the iPhone has its floating +)
            if ready, input.inbox.isEmpty, !Device.isPhone { HomeAddField().padding(.leading, 7) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("needs-you")
        .task(id: store.snapshot.loadedAt) { await ClientsLibrary.shared.load(store.folder) }
    }

    @ViewBuilder
    private func waiting(_ ready: Bool, _ rows: [HomeNeeds.Row], _ shown: [HomeNeeds.Row]) -> some View {
        if ready, rows.isEmpty {
            Text("Nothing is waiting on you right now.").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                .frame(minHeight: space.row)
                .accessibilityIdentifier("needs-you-clear")
        }
        ForEach(shown) { r in row(r) }
        if rows.count > HomeNeeds.stand { more(rows.count - shown.count) }
    }

    /// What waits, from the places that each keep their own list.
    @MainActor static func input(_ store: NexusStore) -> HomeNeeds.Input {
        let lib = DayLibrary.shared, radar = RadarModel.shared
        var i = HomeNeeds.Input()
        i.home = lib.home
        i.side = lib.side
        i.school = lib.school
        i.morning = morning(lib)
        i.night = lib.shutdownDue
        i.slipped = store.planning.slipped.map(\.text)
        i.changed = WhatChangedModel.shared.groups
        i.replies = MailService.shared.needsReply.map { HomeNeeds.Reply(mail: $0.isMail, from: $0.from) }
        i.confirm = radar.items.map { HomeNeeds.Confirm(from: $0.from, title: $0.title, dated: !$0.due.isEmpty) }
        i.linked = radar.linked.count
        i.asks = ClaudeAsks.waiting(store.snapshot, subject: nil).map(\.question)
        i.clients = ClientsLibrary.shared.clients
        i.inbox = HomeInboxList.waiting(store.planning).map(\.text)
        i.paperToday = lib.paperToday
        return i
    }

    /// As MorningPlanCard decides what it shows.
    @MainActor private static func morning(_ lib: DayLibrary) -> HomeNeeds.Morning? {
        guard let d = lib.morning?["draft"], d["day"]?.string != nil, lib.morning?["off"]?.bool != true else { return lib.drafting ? .drafting : nil }
        let state: String = d["state"]?.string ?? "draft"
        return state == "draft" ? .draft : state == "kept" ? .kept(d["kept"]?["at"]?.string) : nil
    }

    // MARK: a row

    private func opens(_ id: String) -> Bool { ["class", "morning", "changed", "reply", "confirm", "projects", "inbox"].contains(id) }

    private func row(_ r: HomeNeeds.Row) -> some View {
        let on: Bool = opened == r.id && opens(r.id)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Button { press(r) } label: { words(r, on: on) }
                    .buttonStyle(.plain)
                    .accessibilityValue(opens(r.id) ? (on ? "Open" : "Closed") : "")
                    .accessibilityIdentifier("needs-you-\(r.id)")
                Button { act(r) } label: { Text(does(r, on: on)).lineLimit(1).fixedSize().frame(minHeight: space.tap) }
                    .buttonStyle(KitButtonStyle(kind: .tone, small: true))
                    .disabled(writes(r) && store.snapshot.readOnlyReason != nil)
                    .accessibilityIdentifier("needs-go-\(r.id)")
            }
            if on {
                list(r.id)
                    .environment(\.bareCard, true)
                    .padding(.leading, roomy ? 46 : 0)
                    .padding(.top, 2)
                    .padding(.bottom, space.colPad)
                    .transition(.opacity)
            }
        }
    }

    private func words(_ r: HomeNeeds.Row, on: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: r.icon).font(.system(size: 15, weight: .medium)).foregroundStyle(Kit.muted)
                .frame(width: 34, height: 34)
                .background(on ? Kit.hover : Kit.rests, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(r.title).font(.nx(.callout, .medium)).foregroundStyle(Kit.ink).lineLimit(roomy ? 1 : 2).multilineTextAlignment(.leading)
                if !r.sub.isEmpty { Text(r.sub.prefix(1).uppercased() + r.sub.dropFirst()).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1) }
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: space.row2)
        .contentShape(Rectangle())
    }

    /// The button folds an open list away, unless it does the thing itself.
    private func does(_ r: HomeNeeds.Row, on: Bool) -> String { on && opens(r.id) && !itself(r) ? "Close" : r.does }

    /// its button does the thing, or goes to a screen, though its list opens here too
    private func itself(_ r: HomeNeeds.Row) -> Bool { r.id == "inbox" || writes(r) }

    /// its button writes to the folder: the unit covered, the morning plan taken back
    private func writes(_ r: HomeNeeds.Row) -> Bool { r.does == "Mark covered" || (r.id == "morning" && r.does == "Undo") }

    private func press(_ r: HomeNeeds.Row) {
        guard opens(r.id) else { follow(r); return }
        let next: String? = opened == r.id ? nil : r.id
        withAnimation(Kit.spring) { opened = next }
        Self.leftOpen = next
    }

    private func act(_ r: HomeNeeds.Row) {
        if r.id == "class", writes(r) {
            ClassCard.markCovered(store)
        } else if r.id == "morning", writes(r) {
            Task { await DayLibrary.shared.write("morningUndo", store: store) }
        } else if opens(r.id), !itself(r) {
            press(r)
        } else {
            follow(r)
        }
    }

    /// Where it is dealt with.
    private func follow(_ r: HomeNeeds.Row) {
        if let c = r.client {
            // that client's requests, or what its co-developers built
            ClientsLibrary.shared.ask = r.id.hasPrefix("clients-builds-") ? .builds(client: c, person: nil, open: r.build) : .requests(client: c, open: nil)
            go(.clients)
            return
        }
        switch r.id {
        case "apps": go(.applications)
        case "inbox": go(.inbox)
        case "cards": if let id = HomeNeeds.mostCards(DayLibrary.shared.side) { go(.subject(id)) }
        case "recordings": go(.recordings)
        default: go(.today)
        }
    }

    // MARK: its list

    @ViewBuilder
    private func list(_ id: String) -> some View {
        switch id {
        case "class": ClassCard(whereShown: "home")
        case "morning": MorningPlanCard()
        case "changed": WhatChangedBlock(groups: WhatChangedModel.shared.groups, go: go)
        case "reply": MailNeedsReplyCard(go: go)
        case "confirm": RadarCard(go: go)
        case "projects": ClaudeAsksCard()
        case "inbox": HomeInboxList(go: go)
        default: EmptyView()
        }
    }

    private func more(_ rest: Int) -> some View {
        Button { withAnimation(Kit.spring) { all.toggle() } } label: {
            HStack(spacing: 5) {
                Text(all ? "Show fewer" : "\(rest) more")
                Image(systemName: all ? "chevron.up" : "chevron.down").font(.system(size: 11, weight: .semibold))
            }
            .font(.nx(.subheadline, .medium)).foregroundStyle(Kit.muted)
            .frame(minHeight: space.tap)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.leading, 46)
        .accessibilityIdentifier("needs-you-more")
    }
}

/// The Inbox under its row: each task with its tick and where it belongs, the first few, then Add a task and File my Inbox.
struct HomeInboxList: View {
    let go: (Screen) -> Void
    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    @State private var showAll = false
    private let few = 7

    static func waiting(_ p: Planning) -> [NexusTask] { p.top(of: nil).filter { !$0.done && !$0.someday } }

    var body: some View {
        let rows: [NexusTask] = Self.waiting(store.planning)
        let shown: [NexusTask] = showAll ? rows : Array(rows.prefix(few))
        VStack(alignment: .leading, spacing: 0) {
            ForEach(shown) { t in
                HStack(alignment: .top, spacing: 6) {
                    TaskRow(task: t, showWorkstream: false)
                    InboxFileControls(task: t, compact: true).padding(.top, 2)
                }
            }
            if rows.count > few {
                Button { withAnimation(Kit.spring) { showAll.toggle() } } label: {
                    Text(showAll ? "Show fewer" : "Show \(rows.count - few) more").font(.nx(.subheadline, .medium))
                        .frame(minHeight: space.tap).contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
            }
            HomeAddField()
            FileInboxButton().softButton().padding(.top, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home-inbox")
    }
}

/// "Add a task": read as the add sheet reads it (a #workstream sends it there), landed straight away.
struct HomeAddField: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    @State private var adding = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "plus").foregroundStyle(Kit.muted).frame(width: 22)
            TextField("Add a task", text: $adding)
                .focused($focused)
                .submitLabel(.done)
                .onSubmit(add)
                .accessibilityIdentifier("home-add")
        }
        .frame(minHeight: space.row)
        .disabled(store.snapshot.readOnlyReason != nil)
    }

    private func add() {
        let line = adding.trimmingCharacters(in: .whitespaces)
        guard !line.isEmpty else { return }
        // "add to wallet": to the Wallet and nowhere else
        if case .yes(let words) = WalletCatch.read(line), !words.isEmpty {
            Task {
                switch await WalletIn.keep(said: words) {
                case .failed(let why): store.problem = why
                case .kept(let added, let said):
                    adding = ""
                    store.toast = .wallet(said, added, store)
                }
            }
            return
        }
        // the add's own toast says where it went, with Undo
        if QuickAdd.add(line, store: store) != nil {
            adding = ""
            focused = true // ready for the next one
        }
    }
}
