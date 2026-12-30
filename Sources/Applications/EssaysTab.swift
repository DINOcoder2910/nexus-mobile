import NexusCore
import SwiftUI

/// Applications › Essays (the laptop's AppsEssays.tsx): the prompts of every school he applies to by what they ask, the longest first
/// and what is cut from it under it, with the order to write them in beside them (WriteOrder.swift). On top the sets he may pick from,
/// while there are any; at the foot what was submitted.
struct EssaysTab: View {
    let page: AppsPage
    let find: String
    /// the season scrolls with the board where it has little height
    let season: Bool
    @Binding var toSent: Bool
    let pick: (AppsPick) -> Void
    var go: (Screen) -> Void

    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    @State private var panes = PanesState()
    /// (nothing is picked here: the side is the write order's)
    @State private var none: String?
    @State private var wide = !Device.isPhone

    var body: some View {
        let m = page.model
        Panes(picked: $none, state: $panes) {
            ScrollViewReader { at in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        if season && !m.applying.isEmpty { SeasonView(season: page.season, today: m.today, picked: nil, pick: pick) }
                        VStack(alignment: .leading, spacing: space.partGap) {
                            if panes.restHidden && !m.ordered.isEmpty { orderLine }
                            YourPicks(model: m, sets: m.picks)
                            EssayBoard(model: m, find: find, wide: wide, go: go)
                            SubmittedEssays(model: m, go: go).id("submitted-essays")
                        }
                        .padding(.horizontal, space.colPad)
                        .padding(.top, space.partGap - 6).padding(.bottom, Device.isPhone ? PhonePlus.room : 72)
                    }
                }
                .refreshable { store.reload() }
                .onGeometryChange(for: Bool.self) { $0.size.width >= 700 } action: { wide = $0 }
                .task(id: toSent) {
                    guard toSent else { return }
                    // (the board isn't laid out yet when the tab just opened)
                    try? await Task.sleep(for: .milliseconds(300))
                    guard !Task.isCancelled else { return }
                    // (its own word: "sent" is also the season's first point, at the top of this page)
                    withAnimation(Kit.snap) { at.scrollTo("submitted-essays", anchor: .top) }
                    toSent = false
                }
            }
        } side: { (_: String) in
            EmptyView()
        } rest: {
            WriteOrder(model: m, task: task)
        }
    }

    /// the write order, in a line, while there is no side for it
    private var orderLine: some View {
        Button { panes.showRest = true } label: {
            HStack(spacing: 8) {
                Text("Write order").font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink)
                if let first = page.model.ordered.first { Text("next: \(first.title)").font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1) }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.nx(.caption2, .semibold)).foregroundStyle(Kit.muted)
            }
            .frame(minHeight: space.tap)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("apps-order-open")
    }

    /// a task from the order: out of its sheet first
    private func task(_ id: String) {
        guard panes.showRest else { store.openTaskId = id; return }
        panes.showRest = false
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(500))
            store.openTaskId = id
        }
    }
}

/// The board: a part for every kind of essay, its prompts under each other with their school and how long they may be.
struct EssayBoard: View {
    let model: AppsModel
    let find: String
    let wide: Bool
    var go: (Screen) -> Void
    @Environment(\.space) private var space
    @Environment(\.horizontalSizeClass) private var across
    private var phone: Bool { Device.isPhone && across == .compact }
    private let folds = PhoneFolds("apps")

    var body: some View {
        let rows = model.board.compactMap { r in r.narrowed(find) { id in model.school(id)?.short ?? id } }
        VStack(alignment: .leading, spacing: phone ? 8 : space.partGap + 4) {
            if model.board.isEmpty {
                EmptyNote(title: "No essays yet", detail: "A school's prompts become essays when it starts applying; add your own on its page.", icon: "square.and.pencil", tight: true)
                    .frame(maxWidth: .infinity)
            } else if rows.isEmpty {
                EmptyNote(title: "No school or prompt matches", icon: "magnifyingglass", tight: true).frame(maxWidth: .infinity)
                    .accessibilityIdentifier("apps-board-none")
            }
            ForEach(rows) { r in family(r) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("apps-board")
    }

    private func family(_ r: BoardRow) -> some View {
        // (what he looks for shows wherever it is)
        let held: Binding<Bool> = find.isEmpty ? folds("essays \(r.id)") : .constant(true)
        return VStack(alignment: .leading, spacing: 0) {
            PagePart(r.fam.name, page: "apps", id: "\(r.id)", count: written(r), gap: 0, held: held) { head(r).padding(.bottom, 4) } content: { prompts(r) }
        }
    }

    @ViewBuilder private func prompts(_ r: BoardRow) -> some View {
            if phone && !r.fam.tip.isEmpty { Text(r.fam.tip).font(.nx(.footnote)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true) }
            if let first = r.master { line(first, "", r.max) }
            ForEach(r.ladder, id: \.essay.id) { x in line(x.essay, x.cut, r.max) }
            ForEach(r.picks) { g in PickCard(group: g, model: model).frame(minHeight: space.row2) }
            ForEach(r.folds) { f in ShortAnswersLine(fold: f, model: model, go: go) }
    }

    private func written(_ r: BoardRow) -> String {
        let w = (model.board.first { $0.id == r.id } ?? r).written
        return w.got == w.of ? "all written" : w.got == 0 ? "\(w.of)" : "\(w.got) of \(w.of) written"
    }

    private func line(_ e: Essay, _ cut: String, _ most: Int) -> some View {
        EssayLine(essay: e, model: model, place: .board(max: most, wide: wide), cut: cut, go: go)
    }

    private func head(_ r: BoardRow) -> some View {
        // (what is looked for hides some: how many are written is of them all)
        let w = (model.board.first { $0.id == r.id } ?? r).written
        let said = w.got == w.of ? "all written" : w.got == 0 ? "\(w.of)" : "\(w.got) of \(w.of) written"
        return VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(r.fam.name).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink)
                Text(said).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                    .accessibilityLabel(w.got == 0 ? "\(w.of) essays" : said)
                    .accessibilityIdentifier("apps-fam-written")
            }
            if !r.fam.tip.isEmpty { Text(r.fam.tip).font(.nx(.footnote)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true) }
        }
    }
}
