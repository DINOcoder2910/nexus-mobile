import NexusCore
import SwiftUI

/// Something to open in the Wallet from outside it (Today's line): its id only, taken once.
@MainActor
@Observable
final class WalletAsk {
    static let shared = WalletAsk()
    var item: String?
}

/// The Wallet (nexus docs/wallet.md; drawings in the project's wallet folder): passes, cards, IDs, passwords and keys, sealed, on this
/// device, searched without a network. Closed, only travel passes show. The iPhone has cards lying over each other and rows under them;
/// the iPad its list, and what is picked at the side. What is over is in none of the lists on top: Past trips and Old ones, at the foot.
/// State and secrets are WalletModel's; no words from here go to Claude, the toast or a title.
struct WalletView: View {
    let go: (Screen) -> Void

    @Environment(\.space) private var space
    @Environment(\.horizontalSizeClass) private var size
    @State private var panes = PanesState()
    @State private var picked: String?
    /// a travel pass stays open as the Wallet closes: he may be at the gate
    @State private var pickedIsPass = false
    @State private var listing: WalletListing?
    @State private var filter = WalletFilter.everything
    @State private var searching = false
    @State private var query = ""
    @State private var groups: [WalletGroup] = []
    @State private var noteWords: [String: String] = [:]
    @State private var sheet: Over?
    /// from the locks' sheet on to the one that asks for another device's key
    @State private var othersChanged = false
    @FocusState private var finding: Bool

    private enum Over: Identifiable {
        case add, edit(String), join, locks, looked
        var id: String {
            switch self {
            case .add: return "add"
            case .edit(let i): return "edit " + i
            case .join: return "join"
            case .locks: return "locks"
            case .looked: return "looked"
            }
        }
    }

    private var model: WalletModel { .shared }
    private var slim: Bool { Device.isPhone || size == .compact }
    private var hasPlace: Bool { model.state == .locked || model.state == .locksChanged || model.state == .open }

    // in steps: one long chain can keep the Mac's compiler busy past its time (docs/ci-lessons.md)
    var body: some View {
        over
        .onChange(of: model.state) { was, now in changed(was, now) }
        .onChange(of: picked) { _, now in pickedIsPass = now.flatMap { id in model.rows.first { $0.id == id } }?.kind == "pass" }
        // gone from under his hand: removed on another device
        .onChange(of: model.rows.map(\.id)) { _, ids in if let p = picked, !ids.isEmpty, !ids.contains(p), model.row(p) == nil { picked = nil } }
        .onChange(of: WalletAsk.shared.item, initial: true) { _, _ in answer() }
        .onChange(of: model.rows.count) { _, _ in answer() }
        .task(id: Finding(words: query, state: model.state, rows: model.rows.map(\.changed))) { await find() }
        .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("-NexusTestDark") ? .dark : nil)
        .walletOnScreen()
    }

    private var page: some View {
        Group {
            if hasPlace {
                Panes(picked: $picked, state: $panes, shape: .reading) {
                    column
                } side: { id in
                    item(id, alone: panes.restHidden) { picked = $0 }
                } rest: {
                    rest
                } left: { EmptyView() }
            } else {
                ScrollView {
                    before.padding(24).frame(maxWidth: 560, alignment: .leading).frame(maxWidth: .infinity)
                        .padding(.top, Device.isPhone ? 8 : 40).padding(.bottom, 90)
                }
                .scrollDismissesKeyboard(.interactively)
            }
        }
        .background(Kit.page)
    }

    private var over: some View {
        page
        .navigationTitle("Wallet")
        .phoneName("Wallet")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { if hasPlace && slim { bar } }
        .sheet(item: $sheet, onDismiss: sheetWent) { over in
            switch over {
            case .add: WalletAddSheet(start: .new)
            case .edit(let id): WalletAddSheet(start: .edit(id))
            case .join: joinSheet
            case .locks: WalletLocksSheet { othersChanged = true; sheet = nil }
            case .looked: WalletLookedSheet()
            }
        }
        .sheet(isPresented: Binding(get: { model.recoveryShown != nil }, set: { if !$0 { model.hideRecoveryKey() } })) { WalletKeySheet() }
    }

    private func item(_ id: String, alone: Bool, _ moved: @escaping (String?) -> Void) -> some View {
        WalletItemPage(id: id, alone: alone, close: { moved(nil) }, moved: moved, edit: { sheet = .edit($0) })
    }

    private func changed(_ was: WalletModel.State, _ now: WalletModel.State) {
        guard was == .open, now != .open else { return }
        // nothing of what was open stays on a page
        if !pickedIsPass { picked = nil }
        if listing != .past { listing = nil }
        filter = .everything
        groups = []
        noteWords = [:]
        switch sheet {
        case .edit, .locks, .looked: sheet = nil
        default: break
        }
    }
    private func sheetWent() {
        model.closeLocks()
        guard othersChanged else { return }
        othersChanged = false
        model.othersLocks()
        sheet = .join
    }
    private func answer() {
        guard let id = WalletAsk.shared.item, model.rows.contains(where: { $0.id == id }) else { return }
        WalletAsk.shared.item = nil
        listing = nil
        picked = id
    }

    // MARK: before there is one

    @ViewBuilder private var before: some View {
        switch model.state {
        case .none: WalletSetUp()
        case .needsKey: WalletJoin()
        default:
            if model.problem == nil { LoadingNote(what: "Opening the Wallet", page: true) }
            WalletSays()
        }
    }
    private var joinSheet: some View {
        NavigationStack {
            ScrollView { WalletJoin(changed: true) { sheet = nil }.padding(20) }
                .background(Kit.page)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { sheet = nil }.accessibilityIdentifier("wallet-join-cancel") } }
        }
        .walletOnScreen()
    }

    // MARK: the heads

    @ToolbarContentBuilder private var bar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button { search() } label: { Label("Search", systemImage: "magnifyingglass") }.accessibilityIdentifier("wallet-search")
            Button { sheet = .add } label: { Label("Add", systemImage: "plus") }.accessibilityIdentifier("wallet-add")
            if model.isOpen {
                Menu { more } label: { Label("More", systemImage: "ellipsis") }.accessibilityIdentifier("wallet-more")
            }
        }
    }
    @ViewBuilder private var more: some View {
        Button { Task { await model.showRecoveryKey() } } label: { Label("Recovery key", systemImage: "key") }.accessibilityIdentifier("wallet-do-key")
        Button { model.openLocks(); sheet = .locks } label: { Label("Change the locks", systemImage: "lock.rotation") }.accessibilityIdentifier("wallet-do-locks")
        Button { sheet = .looked } label: { Label("What Claude looked at", systemImage: "eye") }.accessibilityIdentifier("wallet-do-looked")
        Button { listing = .removed } label: { Label("Recently removed", systemImage: "trash") }.accessibilityIdentifier("wallet-do-removed")
        Button { model.lock() } label: { Label("Lock", systemImage: "lock") }.accessibilityIdentifier("wallet-do-lock")
    }

    /// the iPad's, over its list
    private var head: some View {
        HStack(spacing: 8) {
            Text("Wallet").font(.nx(.title, .bold)).foregroundStyle(Kit.ink).lineLimit(1).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 4)
            WalletRound(name: "Search", icon: "magnifyingglass", id: "wallet-search") { search() }
            WalletRound(name: "Add", icon: "plus", id: "wallet-add") { sheet = .add }
            if model.isOpen {
                WalletRound(name: "Lock", icon: "lock", id: "wallet-lock") { model.lock() }
                Menu { more } label: { WalletRoundSign(icon: "ellipsis") }.accessibilityLabel("More").accessibilityIdentifier("wallet-more")
            }
        }
    }
    private func search() {
        listing = nil
        searching = true
        finding = true
    }
    private var searchBox: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(Kit.faint)
            TextField("Search the Wallet", text: $query)
                .font(.nx(.body)).focused($finding).submitLabel(.search)
                .autocorrectionDisabled().textInputAutocapitalization(.never)
                .accessibilityIdentifier("wallet-find")
            Button { query = ""; searching = false; finding = false } label: {
                Image(systemName: "xmark").font(.system(size: 14, weight: .medium)).foregroundStyle(Kit.muted).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)
            .accessibilityLabel("Close search")
            .accessibilityIdentifier("wallet-find-close")
        }
        .padding(.leading, 14)
        .frame(minHeight: 44)
        .background(Kit.hover, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onAppear { finding = true }
    }

    private struct Finding: Equatable { var words: String; var state: WalletModel.State; var rows: [Date] }
    private func find() async {
        let words = query.trimmingCharacters(in: .whitespaces)
        guard !words.isEmpty else { groups = []; noteWords = [:]; return }
        let hits = await model.search(words)
        if Task.isCancelled { return }
        var said: [String: String] = [:]
        for r in hits where r.kind == "note" && !WalletMarks.has(r.title, words) {
            if let t = await model.item(r.id), let w = WalletMarks.around(t["text"], words) { said[r.id] = w }
        }
        if Task.isCancelled { return }
        noteWords = said
        groups = WalletGroup.of(hits)
    }

    // MARK: the list

    private var column: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: space.partGap) {
                if searching {
                    searchBox
                    WalletSays()
                    WalletFound(query: query, groups: groups, notes: noteWords, picked: picked, open: open)
                } else if !slim, let l = listing {
                    listingHead(l)
                    WalletSays()
                    WalletListingRows(listing: l, picked: picked, open: open)
                } else {
                    if !slim { head }
                    WalletSays()
                    if let why = model.closedWhy { Text(why).font(.nx(.footnote)).foregroundStyle(Kit.muted).accessibilityIdentifier("wallet-why") }
                    if model.isOpen { WalletLocksLines(listing: $listing) { model.openLocks(); sheet = .locks } }
                    if model.isOpen { front } else { closed }
                }
            }
            .padding(.horizontal, space.colPad)
            .padding(.top, space.colPad - 4)
            .padding(.bottom, 90)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollDismissesKeyboard(.immediately)
        .accessibilityIdentifier("wallet-page")
        .onChange(of: model.before.map(\.epoch)) { _, now in
            if let p = picked, model.row(p) == nil { picked = nil }
            if now.isEmpty, listing == .before { listing = nil }
        }
        // the iPhone's lists are pages of their own; beside a picked thing the iPad's stand in the column
        .navigationDestination(item: Binding(get: { slim ? listing : nil }, set: { if slim { listing = $0 } })) { l in
            WalletListingPage(listing: l) { id, moved in item(id, alone: false, moved) }
        }
    }
    private func open(_ r: WalletRow) {
        finding = false
        picked = r.id
    }

    private func listingHead(_ l: WalletListing) -> some View {
        HStack(spacing: 10) {
            WalletRound(name: "Back to the Wallet", icon: "chevron.left", id: "wallet-list-back") { listing = nil }
            Text(l.name).font(.nx(.title2, .bold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader)
        }
    }

    /// Only what needs no face: passes, those that are over too.
    @ViewBuilder private var closed: some View {
        let s = model.shelves(.travel)
        if model.state == .locksChanged {
            ProblemNote(what: "The Wallet's locks were changed on another device.", safe: "What was here before still opens.", actionLabel: "Type the new key",
                        id: "wallet-locks") { sheet = .join }
        }
        if model.lockStep != nil {
            Text("New locks are being made. It goes on once you open the Wallet.").font(.nx(.callout)).foregroundStyle(Kit.muted)
                .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("wallet-locks-wait")
        }
        passes(s.now)
        VStack(spacing: 14) {
            Image(systemName: WalletFace.icon).font(.system(size: 44, weight: .light)).foregroundStyle(Theme.accent).accessibilityHidden(true)
            Text("The rest is locked").font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink)
            Text("Cards, IDs, passwords and keys").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            Button { Task { await model.open() } } label: { Text(model.opening ? "Opening" : WalletFace.words).frame(maxWidth: .infinity) }
                .mainButton().controlSize(.large)
                .disabled(model.opening)
                .accessibilityIdentifier("wallet-open")
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(Kit.rests, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Kit.line, lineWidth: 0.5).allowsHitTesting(false) }
        let more = s.justAdded + s.next + s.kept
        if !more.isEmpty { WalletPart(name: "Travel") { rows(more) } }
        if !s.undated.isEmpty { WalletPart(name: "Needs a date") { rows(s.undated) } }
        if !s.pastTrips.isEmpty { WalletDoor(listing: .past, count: s.pastTrips.count, quiet: true) { listing = $0 } }
    }

    @ViewBuilder private var front: some View {
        let s = model.shelves(slim ? .everything : filter)
        if !slim { chips }
        if s.isBare {
            VStack(spacing: 12) {
                EmptyNote(title: "Nothing here yet", detail: "A boarding pass, a card, your passport: add the first one.", icon: "wallet.pass")
                Button("Add something") { sheet = .add }.softButton().accessibilityIdentifier("wallet-add-first")
            }
        } else if slim { phone(s) } else { pad(s) }
        foot(s)
    }

    @ViewBuilder private func phone(_ s: WalletShelves) -> some View {
        let cards = s.now + s.next + s.kept + sorted(s.rest)
        if !cards.isEmpty { WalletStack(rows: cards, open: open) }
        if !s.justAdded.isEmpty { WalletPart(name: "Just added") { rows(s.justAdded) } }
        if !s.undated.isEmpty { WalletPart(name: "Needs a date") { rows(s.undated) } }
        VStack(spacing: 0) {
            ForEach([WalletListing.passwords, .keys, .notes]) { l in
                let n = l.rows(s).count
                if n > 0 {
                    WalletDoor(listing: l, count: n) { listing = $0 }
                    Rectangle().fill(Kit.line).frame(height: 0.5)
                }
            }
        }
    }

    @ViewBuilder private func pad(_ s: WalletShelves) -> some View {
        passes(s.now)
        part("Just added", s.justAdded)
        part("Travel", s.next + s.kept)
        part("Needs a date", s.undated)
        part("Cards and IDs", sorted(s.rest))
        part("Passwords", WalletListing.passwords.rows(s))
        part("Keys", WalletListing.keys.rows(s))
        part("Notes", WalletListing.notes.rows(s))
    }
    @ViewBuilder private func part(_ name: String, _ r: [WalletRow]) -> some View {
        if !r.isEmpty { WalletPart(name: name) { rows(r) } }
    }
    private func rows(_ r: [WalletRow]) -> some View { WalletRows(rows: r, picked: picked, open: open) }
    /// bank cards, then IDs, then papers
    private func sorted(_ r: [WalletRow]) -> [WalletRow] { ["card", "id", "document"].flatMap { k in r.filter { $0.kind == k } } }

    private func passes(_ r: [WalletRow]) -> some View {
        ForEach(r) { p in
            Button { open(p) } label: { WalletPassFace(row: p).contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .contextMenu { WalletMenu(row: p) }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("wallet-now")
        }
    }

    /// What is over, never among the cards: a quiet line each.
    @ViewBuilder private func foot(_ s: WalletShelves) -> some View {
        VStack(spacing: 0) {
            if !s.pastTrips.isEmpty { WalletDoor(listing: .past, count: s.pastTrips.count, quiet: true) { listing = $0 } }
            if !s.old.isEmpty { WalletDoor(listing: .old, count: s.old.count, quiet: true) { listing = $0 } }
        }
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(WalletFilter.allCases) { f in
                    let on = f == filter
                    Button { filter = f } label: {
                        Text(f.label).font(.nx(.subheadline, .medium)).foregroundStyle(on ? Kit.ink : Kit.muted)
                            .padding(.horizontal, 14).frame(minHeight: 36)
                            .background(on ? Kit.selected : Kit.hover, in: Capsule())
                            .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                    .accessibilityIdentifier("wallet-filter-\(f.rawValue)")
                }
            }
        }
    }

    /// the side while nothing is picked
    private var rest: some View {
        EmptyNote(title: model.isOpen ? "Pick something to see it here" : "Your travel passes open without your face",
                  detail: model.isOpen ? nil : "The rest shows here once the Wallet is open.", icon: "wallet.pass")
            .frame(maxHeight: .infinity)
    }
}

/// A list on a page of its own (the iPhone, a slim window), and what is picked in it a page further.
private struct WalletListingPage<Item: View>: View {
    let listing: WalletListing
    @ViewBuilder let item: (String, @escaping (String?) -> Void) -> Item
    @Environment(\.space) private var space
    @Environment(\.dismiss) private var dismiss
    @State private var picked: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: space.partGap) {
                WalletSays()
                WalletListingRows(listing: listing) { picked = $0.id }
            }
            .padding(.horizontal, space.colPad)
            .padding(.top, space.colPad - 4)
            .padding(.bottom, 90)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Kit.page)
        .accessibilityIdentifier("wallet-listing")
        // (the front page under this one may not hear of it)
        .onChange(of: WalletModel.shared.before.isEmpty) { _, none in if none, listing == .before { dismiss() } }
        .navigationTitle(listing.name)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $picked) { id in item(id) { picked = $0 }.background(Kit.page).detailPage() }
        .walletOnScreen()
    }
}

/// The Wallet in the Brain: one quiet row that opens it, the same words whatever is in it.
struct WalletBrainRow: View {
    @Environment(\.selectScreen) private var selectScreen
    @Environment(\.space) private var space

    var body: some View {
        Button { selectScreen?(.wallet) } label: {
            HStack(spacing: 14) {
                WalletTile(icon: "wallet.pass")
                VStack(alignment: .leading, spacing: 2) {
                    Text("Wallet").font(.nx(.body, .medium)).foregroundStyle(Kit.ink)
                    Text("Passes, cards, IDs, passwords and keys").font(.nx(.subheadline)).foregroundStyle(Kit.muted).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.faint).accessibilityHidden(true)
            }
            .frame(minHeight: max(space.row2, 44))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverEffect()
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("brain-wallet")
    }
}

/// Today's quiet line for the pass to have at hand. Travel passes need no face, so nothing locked shows here.
struct WalletTodayLine: View {
    let go: (Screen) -> Void

    var body: some View {
        if let p = WalletModel.shared.passNow {
            Button { WalletAsk.shared.item = p.id; go(.wallet) } label: {
                HStack(spacing: 10) {
                    Image(systemName: WalletLook.icon(p)).font(.system(size: 14)).foregroundStyle(Kit.muted).frame(width: 22).accessibilityHidden(true)
                    Text(p.title).font(.nx(.callout, .medium)).foregroundStyle(Kit.ink)
                    Text(WalletPages.boards(p) ?? WalletWords.corner(p)).font(.nx(.callout)).foregroundStyle(Kit.muted)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.faint).accessibilityHidden(true)
                }
                .lineLimit(1)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .hoverEffect()
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("today-wallet")
        }
    }
}
