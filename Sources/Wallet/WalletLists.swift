import NexusCore
import SwiftUI

/// One thing in a list: its sign, its name, its short words.
struct WalletLine: View {
    let row: WalletRow
    var picked = false
    /// the words searched for, marked where they stand
    var found = ""
    /// what to say instead of its usual words (a note's own, where the search found it)
    var words: String?
    let open: (WalletRow) -> Void
    @Environment(\.space) private var space

    var body: some View {
        Button { open(row) } label: {
            HStack(spacing: 14) {
                WalletTile(row)
                VStack(alignment: .leading, spacing: 3) {
                    marked(row.title).font(.nx(.body, .medium)).foregroundStyle(Kit.ink)
                    let sub = words ?? WalletLook.line(row)
                    if !sub.isEmpty { marked(sub).font(.nx(.subheadline)).foregroundStyle(Kit.muted) }
                }
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.faint).accessibilityHidden(true)
            }
            .padding(.vertical, space.compact ? 5 : 9)
            .frame(minHeight: max(space.row2, 44))
            .padding(.horizontal, 10)
            .background(picked ? Kit.selected : .clear, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverEffect()
        .contextMenu { WalletMenu(row: row) }
        .padding(.horizontal, -10)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(picked ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("wallet-row-\(row.id)")
    }

    private func marked(_ t: String) -> Text {
        guard !found.isEmpty else { return Text(t) }
        return WalletMarks.pieces(t, found).reduce(Text("")) { all, p in
            all + (p.found ? Text(p.text).foregroundColor(Theme.accent) : Text(p.text))
        }
    }
}

/// A part of the list under its name.
struct WalletPart<Content: View>: View {
    let name: String
    var id = ""
    @ViewBuilder var content: () -> Content

    var body: some View {
        let named: String = id.isEmpty ? "wallet-part-\(name)" : id
        VStack(alignment: .leading, spacing: 4) {
            PagePart(name, page: "wallet", id: named, startsOpen: true, named: named) {
                Text(name).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier(named)
            } content: { content() }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct WalletRows: View {
    let rows: [WalletRow]
    var picked: String?
    let open: (WalletRow) -> Void

    var body: some View {
        // (lazy: he has a hundred passwords)
        LazyVStack(spacing: 0) {
            ForEach(rows) { r in
                WalletLine(row: r, picked: r.id == picked, open: open)
                Rectangle().fill(Kit.line).frame(height: 0.5)
            }
        }
    }
}

/// A row that opens a list of its own: Passwords 5, Past trips.
struct WalletDoor: View {
    let listing: WalletListing
    let count: Int
    /// one quiet line, at the foot
    var quiet = false
    let open: (WalletListing) -> Void
    @Environment(\.space) private var space

    var body: some View {
        Button { open(listing) } label: {
            HStack(spacing: 14) {
                if quiet {
                    Text(listing.name).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                    Text("\(count)").font(.nx(.subheadline)).foregroundStyle(Kit.faint)
                } else {
                    WalletTile(icon: listing.icon)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(listing.name).font(.nx(.body, .medium)).foregroundStyle(Kit.ink)
                        Text("\(count)").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                    }
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.faint).accessibilityHidden(true)
            }
            .frame(minHeight: quiet ? 44 : max(space.row2, 44))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverEffect()
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("wallet-list-\(listing.rawValue)")
    }
}

/// The lists behind the front page.
enum WalletListing: String, Hashable, Identifiable {
    case passwords, keys, notes, past, old, removed
    /// changed on this device under older locks (WalletModel.before)
    case before
    var id: String { rawValue }
    var name: String {
        switch self {
        case .passwords: return "Passwords"
        case .keys: return "Keys"
        case .notes: return "Notes"
        case .past: return "Past trips"
        case .old: return "Old ones"
        case .removed: return "Recently removed"
        case .before: return "From before the new locks"
        }
    }
    var icon: String {
        switch self {
        case .passwords: return "lock"
        case .keys: return "key"
        case .notes: return "note.text"
        case .past: return "suitcase"
        case .old: return "archivebox"
        case .removed: return "trash"
        case .before: return "clock.arrow.circlepath"
        }
    }
    func rows(_ s: WalletShelves) -> [WalletRow] {
        switch self {
        case .passwords: return s.rest.filter { $0.kind == "login" }
        case .notes: return s.rest.filter { $0.kind == "note" }
        // (a kind this app doesn't know yet has to be somewhere)
        case .keys: return s.rest.filter { $0.kind != "login" && $0.kind != "note" && !WalletLook.isCard($0) }
        case .past: return s.pastTrips.flatMap(\.rows)
        case .old: return s.old
        case .removed: return s.removed
        // (they aren't on any shelf: WalletBeforeRows)
        case .before: return []
        }
    }
}

/// What a listing shows. The page round it (a pushed one, or the iPad's column) is WalletView's.
struct WalletListingRows: View {
    let listing: WalletListing
    var picked: String?
    let open: (WalletRow) -> Void
    private var model: WalletModel { .shared }

    var body: some View {
        let s = model.shelves()
        if listing == .before {
            WalletBeforeRows(picked: picked, open: open)
        } else if listing.rows(s).isEmpty {
            EmptyNote(title: listing == .removed ? "Nothing removed" : "Nothing here", icon: listing.icon)
        } else {
            switch listing {
            case .past:
                ForEach(s.pastTrips) { t in
                    WalletPart(name: t.name, id: "wallet-trip-\(t.name)") { WalletRows(rows: t.rows, picked: picked, open: open) }
                }
            case .removed:
                Text("These stay until you remove them for good.").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                VStack(spacing: 0) { ForEach(s.removed) { WalletRemovedLine(row: $0) } }
            default:
                WalletRows(rows: listing.rows(s), picked: picked, open: open)
            }
        }
    }
}

private struct WalletRemovedLine: View {
    let row: WalletRow
    @State private var asks = false
    @State private var asksAgain = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 14) {
                WalletTile(row)
                VStack(alignment: .leading, spacing: 3) {
                    Text(row.title).font(.nx(.body, .medium)).foregroundStyle(Kit.ink)
                    Text(WalletLook.line(row)).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                }
                .lineLimit(2)
            }
            HStack(spacing: 10) {
                Button("Put back") { Task { await WalletModel.shared.restore(row.id) } }.softButton()
                    .accessibilityIdentifier("wallet-restore-\(row.id)")
                Button("Remove for good") { asks = true }.softButton().tint(Theme.late)
                    .accessibilityIdentifier("wallet-forgood-\(row.id)")
            }
            .frame(minHeight: 44)
            Rectangle().fill(Kit.line).frame(height: 0.5)
        }
        .padding(.top, 10)
        .alert("Remove it for good?", isPresented: $asks) {
            Button("Remove for good", role: .destructive) {
                Task {
                    // (an alert that comes while the one before is going never shows)
                    try? await Task.sleep(for: .milliseconds(400))
                    asksAgain = true
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Its photos and files go too, on every device.") }
        .alert("Are you sure? Nothing can bring it back.", isPresented: $asksAgain) {
            Button("Yes, for good", role: .destructive) { Task { await WalletModel.shared.removeForGood(row.id) } }
            Button("Keep it", role: .cancel) {}
        }
    }
}

/// What can be done with a thing, in its page's ⋯ and its row's hold menu.
struct WalletMenu: View {
    let row: WalletRow
    /// its page follows it (a new id) or goes (nil)
    var moved: (String?) -> Void = { _ in }
    @Environment(NexusStore.self) private var store
    private var model: WalletModel { .shared }
    private var isAway: Bool { row.shelf == .old || row.shelf == .past }

    var body: some View {
        if model.isOpen, WalletBefore.split(row.id) == nil {
            if isAway {
                Button { bringBack() } label: { Label("Bring back", systemImage: "arrow.uturn.up") }.accessibilityIdentifier("wallet-do-back")
            } else {
                Button { putAway() } label: { Label("Put away", systemImage: "archivebox") }.accessibilityIdentifier("wallet-do-away")
            }
            Menu {
                ForEach(WalletKinds.all) { k in
                    Button { become(k.id) } label: {
                        if k.id == row.kind { Label(k.label, systemImage: "checkmark") } else { Text(k.label) }
                    }
                    .disabled(k.id == row.kind)
                }
            } label: { Label("What it is", systemImage: "tag") }
            Button(role: .destructive) { remove() } label: { Label("Remove", systemImage: "trash") }.accessibilityIdentifier("wallet-do-remove")
        }
    }

    // (the bar says what was done, never to what: its words can end up in a picture)
    private func say(_ words: String, _ undo: @escaping @MainActor () async -> Void) {
        store.toast = .init(message: words, action: .init(label: "Undo", testId: "wallet-undo") { Task { await undo() } })
    }
    private func putAway() {
        let id = row.id
        Task { if await model.putAway(id) { say("Put away") { await WalletModel.shared.bringBack(id) } } }
    }
    private func bringBack() {
        let id = row.id
        Task { if await model.bringBack(id) { say("Brought back") { await WalletModel.shared.putAway(id) } } }
    }
    private func remove() {
        let id = row.id
        Task {
            if await model.remove(id) {
                moved(nil)
                say("Removed. It is under Recently removed") { await WalletModel.shared.restore(id) }
            }
        }
    }
    private func become(_ kind: String) {
        let id = row.id
        Task { if let now = await model.setKind(id, kind) { moved(now) } }
    }
}

/// What was found, under its heads. All of it was open in memory already.
struct WalletFound: View {
    let query: String
    let groups: [WalletGroup]
    let notes: [String: String]
    var picked: String?
    let open: (WalletRow) -> Void
    private var model: WalletModel { .shared }

    var body: some View {
        if query.trimmingCharacters(in: .whitespaces).isEmpty {
            if model.isOpen { quiet("Names, places, sites, dates and note words. Not PINs, passwords or numbers.") }
        } else if groups.isEmpty {
            EmptyNote(title: model.isOpen ? "Nothing found" : "No travel pass found", icon: "magnifyingglass", tight: true)
                .accessibilityIdentifier("wallet-found-none")
        }
        ForEach(groups) { g in
            WalletPart(name: g.label, id: "wallet-found-\(g.id)") {
                ForEach(g.rows) { r in
                    WalletLine(row: r, picked: r.id == picked, found: query, words: words(r), open: open)
                    Rectangle().fill(Kit.line).frame(height: 0.5)
                }
            }
        }
        if !model.isOpen {
            quiet("Only travel passes are searched. The rest is locked.").accessibilityIdentifier("wallet-search-locked")
            Button { Task { await model.open() } } label: { Label(WalletFace.words, systemImage: WalletFace.icon) }.softButton()
                .accessibilityIdentifier("wallet-search-open")
        }
    }
    private func quiet(_ t: String) -> some View { Text(t).font(.nx(.subheadline)).foregroundStyle(Kit.muted) }
    private func words(_ r: WalletRow) -> String? {
        if let n = notes[r.id] { return n }
        return r.shelf == .past || r.shelf == .old ? "Past: " + WalletLook.line(r) : nil
    }
}
