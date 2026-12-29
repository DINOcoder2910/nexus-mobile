import NexusCore
import SwiftUI

/// One thing in the Wallet. A pass is drawn as it is held out, its barcode on white and the screen at its brightest; a card with dots;
/// secrets as rows with an eye and a copy. Its values are read from WalletModel each time and kept nowhere here but `full`, which goes
/// with the Wallet.
struct WalletItemPage: View {
    let id: String
    /// it covers the list (an upright iPad): it needs its own way back
    var alone = false
    var close: () -> Void = {}
    /// its page follows it to a new id, or goes (nil)
    var moved: (String?) -> Void = { _ in }
    let edit: (String) -> Void

    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    @Environment(\.detailPushed) private var pushed
    @Environment(\.browserTab) private var browserTab
    @Environment(\.selectScreen) private var selectScreen
    @Environment(\.openURL) private var openURL
    /// with its long texts: note, words, barcode
    @State private var full: WalletRow?
    /// "<field>" -> when it hides again
    @State private var hides: [String: Date] = [:]
    private var model: WalletModel { .shared }
    private var row: WalletRow? { model.row(id) }
    /// as older locks have it: to read and copy from, not to change
    private var isBefore: Bool { WalletBefore.split(id) != nil }
    private var changes: Bool { model.isOpen && !isBefore }

    private struct Looking: Equatable { var changed: Date?; var open: Bool }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: space.partGap) {
                if let row {
                    if !pushed { head(row) }
                    WalletSays()
                    page(row)
                } else {
                    LoadingNote(what: "Opening it", page: true)
                }
            }
            .padding(.horizontal, space.colPad)
            .padding(.top, space.colPad - 4)
            .padding(.bottom, 90)
            .frame(maxWidth: 680, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .accessibilityIdentifier("wallet-item")
        .navigationTitle(pushed && row?.kind != "pass" ? row?.title ?? "" : "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if pushed, let row, changes {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { edit(row.id) } label: { Label("Edit", systemImage: "pencil") }.accessibilityIdentifier("wallet-edit")
                    Menu { WalletMenu(row: row, moved: moved) } label: { Label("More", systemImage: "ellipsis") }
                        .accessibilityIdentifier("wallet-item-more")
                }
            }
        }
        .task(id: Looking(changed: row?.changed, open: model.isOpen)) {
            guard let row else { return }
            full = await model.item(row.id)
            if changes, row.new { await model.seen(row.id) }
        }
        .onChange(of: model.state) { _, now in
            guard now != .open else { return }
            hides = [:]
            if full?.kind != "pass" { full = nil }
        }
        .walletOnScreen()
    }

    private func head(_ r: WalletRow) -> some View {
        HStack(spacing: 10) {
            if alone { WalletRound(name: "Back to the Wallet", icon: "chevron.left", id: "wallet-item-back", action: close) }
            Text(r.title).font(.nx(.title2, .bold)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("wallet-item-title")
            Spacer(minLength: 8)
            if changes {
                WalletRound(name: "Edit", icon: "pencil", id: "wallet-edit") { edit(r.id) }
                Menu { WalletMenu(row: r, moved: moved) } label: { WalletRoundSign(icon: "ellipsis") }
                    .accessibilityLabel("More")
                    .accessibilityIdentifier("wallet-item-more")
            }
        }
    }

    @ViewBuilder private func page(_ r: WalletRow) -> some View {
        if isBefore {
            Text("This is how it was under the old locks. Copy what you need into the Wallet by hand.")
                .font(.nx(.callout)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("wallet-item-before")
        }
        switch r.kind {
        case "pass": WalletPassFace(row: r) { barcode(r) }.accessibilityElement(children: .contain).accessibilityIdentifier("wallet-pass-face")
        case "card", "id", "document": WalletCardFace(row: r)
        default: EmptyView()
        }
        if let n = WalletPages.notice(r) {
            Label(n, systemImage: "calendar").font(.nx(.callout)).foregroundStyle(Theme.soon).accessibilityIdentifier("wallet-notice")
        }
        if r.shelf == .undated {
            VStack(alignment: .leading, spacing: 8) {
                Text("It has no date, so it can't step aside once it is over.").font(.nx(.callout)).foregroundStyle(Kit.muted)
                if changes { Button("Add the date") { edit(r.id) }.softButton().accessibilityIdentifier("wallet-add-date") }
            }
        }
        WalletFileRows(row: r)
        let lines = WalletPages.lines(r)
        if !lines.isEmpty {
            VStack(spacing: 0) {
                ForEach(lines) { l in
                    line(r, l)
                    Rectangle().fill(Kit.line).frame(height: 0.5)
                }
            }
        }
        words(r)
        if changes || r.photos.contains(where: { !$0.isFile }) {
            WalletPhotoTiles(row: r, add: changes ? { edit(r.id) } : nil)
        }
        foot(r)
    }

    @ViewBuilder private func barcode(_ r: WalletRow) -> some View {
        if let f = full, !f["barcode"].isEmpty {
            VStack(spacing: 14) {
                WalletBarcodeView(text: f["barcode"], format: f["barcode_format"])
                    .frame(maxWidth: 280)
                    .frame(height: ["pdf417", "code128"].contains(f["barcode_format"]) ? 130 : 280)
                    .padding(16)
                    .background(.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Barcode")
                    .accessibilityIdentifier("wallet-barcode")
                    .walletBright(WalletPages.isForNow(r))
                if !r["name"].isEmpty { Text(r["name"]).font(.nx(.subheadline)).foregroundStyle(.white.opacity(0.85)) }
            }
            .frame(maxWidth: .infinity)
        } else if !r["name"].isEmpty {
            Text(r["name"]).font(.nx(.subheadline)).foregroundStyle(.white.opacity(0.85))
        }
    }

    // MARK: its lines

    private func line(_ r: WalletRow, _ l: WalletPages.Line) -> some View {
        HStack(spacing: 8) {
            // (one under the other where there is no room, or the words are large)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    label(l).frame(width: 130, alignment: .leading)
                    value(r, l).fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: 0)
                }
                VStack(alignment: .leading, spacing: 3) { label(l); value(r, l) }.frame(maxWidth: .infinity, alignment: .leading)
            }
            buttons(r, l)
        }
        .padding(.vertical, 4)
        .frame(minHeight: max(space.row, 52))
    }
    private func label(_ l: WalletPages.Line) -> some View {
        Text(l.label).font(.nx(.callout)).foregroundStyle(Kit.muted)
    }

    @ViewBuilder private func value(_ r: WalletRow, _ l: WalletPages.Line) -> some View {
        if l.kind == .secret {
            let v = model.shownValue(r.id, l.id)
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(v ?? WalletPages.dots(r, l.id))
                    .font(v == nil ? .nx(.body) : .body.monospaced()).foregroundStyle(v == nil ? Kit.muted : Kit.ink)
                    .accessibilityLabel(l.label)
                    .accessibilityValue(v ?? "hidden")
                    .accessibilityIdentifier("wallet-value-\(l.id)")
                if v != nil, let until = hides[l.id] { WalletHides(until: until) }
            }
        } else {
            Text(l.value).font(.nx(.body)).foregroundStyle(Kit.ink)
                .accessibilityLabel(l.label)
                .accessibilityValue(l.value)
                .accessibilityIdentifier("wallet-value-\(l.id)")
        }
    }

    @ViewBuilder private func buttons(_ r: WalletRow, _ l: WalletPages.Line) -> some View {
        HStack(spacing: 0) {
            if l.kind == .secret {
                let on = model.shownValue(r.id, l.id) != nil
                sign(on ? "eye.slash" : "eye", on ? "Hide \(l.label)" : "Show \(l.label)", "wallet-eye-\(l.id)") {
                    if on { model.hide(r.id, l.id); hides[l.id] = nil } else {
                        Task {
                            await model.show(r.id, l.id)
                            hides[l.id] = Date().addingTimeInterval(WalletClock.shown)
                        }
                    }
                }
            }
            if l.copies {
                sign("doc.on.doc", "Copy \(l.label)", "wallet-copy-\(l.id)") {
                    Task { if await model.copy(r.id, l.id) { store.toast = .init(message: "Copied. It clears in a minute") } }
                }
            }
            if l.kind == .phone, let u = WalletLook.phone(l.value) { sign("phone", "Call", "wallet-call") { openURL(u) } }
            if l.kind == .site, let u = site(l.value) {
                sign("arrow.up.right", "Open the site", "wallet-site") {
                    BrowserModel.page(browserTab).open(u)
                    selectScreen?(.browser)
                }
            }
        }
    }
    private func sign(_ icon: String, _ name: String, _ id: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 16)).foregroundStyle(Kit.muted).frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverEffect()
        .accessibilityLabel(name)
        .accessibilityIdentifier(id)
    }
    private func site(_ t: String) -> URL? {
        guard let u = URL(string: t.contains("://") ? t : "https://\(t)"), ["http", "https"].contains(u.scheme?.lowercased() ?? ""), u.host != nil else { return nil }
        return u
    }

    /// A note's words, and a note on anything else.
    @ViewBuilder private func words(_ r: WalletRow) -> some View {
        if let f = full {
            ForEach(["text", "note"], id: \.self) { n in
                if !f[n].isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        if n == "note" { Text("Note").font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink) }
                        Text(f[n]).font(.nx(.body)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("wallet-words-\(n)")
                    }
                }
            }
        }
    }

    private static let day: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        f.doesRelativeDateFormatting = true
        return f
    }()
    private func foot(_ r: WalletRow) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let a = r.added { Text("Added " + Self.day.string(from: a).prefix(1).lowercased() + Self.day.string(from: a).dropFirst()) }
            if r.kind == "pass" { Text("This is your copy, not the airline's live pass: look at the boards for a changed gate or time.") }
        }
        .font(.nx(.footnote)).foregroundStyle(Kit.muted)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("wallet-item-foot")
    }
}

/// "hides in 21 s"
private struct WalletHides: View {
    let until: Date
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { t in
            Text("hides in \(max(0, Int(until.timeIntervalSince(t.date).rounded(.up)))) s")
                .font(.nx(.footnote)).monospacedDigit().foregroundStyle(Kit.faint)
                .accessibilityIdentifier("wallet-hides")
        }
    }
}

/// What the Wallet has to say on whichever page is up: something that didn't work, or a screenshot just taken.
struct WalletSays: View {
    private var model: WalletModel { .shared }
    var body: some View {
        if let p = model.problem {
            ProblemNote(what: p, actionLabel: "OK", id: "wallet-problem") { model.problem = nil }
        }
        if WalletCover.shared.screenshotTaken {
            ProblemNote(what: "That screenshot of the Wallet is in your photos.", safe: "Delete it there if you don't need it: photos go to iCloud.",
                        actionLabel: "OK", id: "wallet-screenshot") { WalletCover.shared.screenshotTaken = false }
        }
    }
}
