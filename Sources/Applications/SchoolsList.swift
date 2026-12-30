import NexusCore
import SwiftUI

/// Applications › Schools: every school once, under what it waits for (NexusCore SchoolGroups), a row each with the one fact that
/// decides whether he opens it. A press picks it (SchoolSide.swift).
struct SchoolsList: View {
    let page: AppsPage
    /// the groups with what he looks for
    let find: String
    let picked: AppsPick?
    /// the season scrolls with the list where it has little height
    let season: Bool
    let pick: (AppsPick) -> Void
    let results: () -> Void
    let research: () -> Void
    var go: (Screen) -> Void

    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    @State private var wide = !Device.isPhone
    @Environment(\.horizontalSizeClass) private var across
    private var phone: Bool { Device.isPhone && across == .compact }
    private let folds = PhoneFolds("apps")

    var body: some View {
        let model = page.model
        let shown = SchoolGroups.find(page.groups, find) { id in model.school(id).map { "\($0.short) \($0.name)" } ?? "" }
        List(plain: true) {
            if season { SeasonView(season: page.season, today: model.today, picked: picked, pick: pick).framedRow(line: false) }
            if model.cap.over { over(model).framedRow(line: false) }
            if model.applying.isEmpty && find.isEmpty { none.framedRow(line: false) }
            ForEach(shown) { g in group(g) }
            if !find.isEmpty && shown.isEmpty {
                EmptyNote(title: "No school matches", detail: "None on your list has “\(find)” in its name.", icon: "magnifyingglass", tight: true)
                    .frame(maxWidth: .infinity).padding(.top, 40).framedRow(line: false)
                    .accessibilityIdentifier("apps-find-none")
            }
            if find.isEmpty && !model.applying.isEmpty {
                // what a school asks for in an email; nothing at all while there is none (AdmissionsMail.swift)
                AdmissionsMailCard(brief: true).padding(.horizontal, space.colPad).padding(.top, space.partGap).framedRow(line: false)
                Text("\(model.cap.text). \(page.season.sentence(applications: model.cap.n))")
                    .font(.nx(.footnote)).foregroundStyle(Kit.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, space.colPad).padding(.top, space.partGap).padding(.bottom, Device.isPhone ? PhonePlus.room : 72)
                    .framedRow(line: false)
                    .accessibilityIdentifier("apps-sum")
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, 1)
        .refreshable { store.reload() }
        .onGeometryChange(for: Bool.self) { $0.size.width >= 700 } action: { wide = $0 }
        .accessibilityIdentifier("apps-schools")
    }

    private func over(_ m: AppsModel) -> some View {
        Label("\(m.cap.text), over your limit", systemImage: "exclamationmark.triangle")
            .font(.nx(.footnote, .medium)).foregroundStyle(Theme.late)
            .lineLimit(phone ? 1 : nil).minimumScaleFactor(0.8)
            .padding(.horizontal, space.colPad).padding(.top, 12)
            .accessibilityIdentifier("apps-over")
    }

    private var none: some View {
        VStack(spacing: 0) {
            EmptyNote(title: "No applications yet", detail: "Choose Start applying on a school, and its deadline, essays and answer day show here.", icon: "graduationcap")
            Button("Find schools in Research", action: research).mainButton().accessibilityIdentifier("apps-empty-research")
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
    }

    @ViewBuilder private func group(_ g: SchoolGroups.Group) -> some View {
        if phone { foldHead(g).framedRow(line: false) } else { head(g).framedRow(line: false) }
        if isOpen(g) { lines(g) }
    }

    /// (what he looks for shows wherever it is)
    private func isOpen(_ g: SchoolGroups.Group) -> Bool { !phone || !find.isEmpty || folds("schools \(g.id)").wrappedValue }

    private func foldHead(_ g: SchoolGroups.Group) -> some View {
        PhoneFold(g.kind.name, page: "apps", id: g.id, count: "\(g.lines.count)", held: folds("schools \(g.id)"), named: "apps-group-\(g.id)") {
            if g.kind == .done { resultsButton }
        } content: { EmptyView() }
            .padding(.horizontal, space.colPad)
            .padding(.top, 6)
    }

    @ViewBuilder private func lines(_ g: SchoolGroups.Group) -> some View {
        ForEach(g.lines) { l in
            SchoolRow(line: l, wide: wide, picked: isPicked(l)) { pick(.school(l.school.id)) }
                .framedRow(from: SchoolRow.names(space), picked: isPicked(l) && !Device.isPhone)
                .contextMenu { Button { go(.school(l.school.id)) } label: { Label("Open its page", systemImage: "building.columns") } }
        }
        if g.kind == .send, find.isEmpty, let u = page.season.undated {
            undated(u).framedRow(from: SchoolRow.names(space), picked: picked == .day(AppsPick.noDate) && !Device.isPhone)
        }
    }

    private func isPicked(_ l: SchoolGroups.Line) -> Bool { l.ids.contains { picked == .school($0) } }

    private func head(_ g: SchoolGroups.Group) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(g.kind.name).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink)
            Text("\(g.lines.count)").font(.nx(.footnote)).foregroundStyle(Kit.muted).monospacedDigit()
            Spacer(minLength: 8)
            if g.kind == .done { resultsButton }
        }
        .padding(.horizontal, space.colPad)
        .padding(.top, space.partGap - 6)
        .frame(minHeight: space.row)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("apps-group-\(g.id)")
    }

    private var resultsButton: some View {
        Button(action: results) {
            HStack(spacing: 4) {
                Text(OfferTable.admits(page.model.applying).count > 1 ? "Compare offers" : "Results and offers").lineLimit(1)
                Image(systemName: "chevron.right").font(.nx(.caption2, .semibold))
            }
            .font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink)
            .frame(minHeight: space.tap)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .accessibilityIdentifier("apps-results-open")
    }

    private func undated(_ u: Gate) -> some View {
        let words = SchoolRowWords(name: "Work with no date", sub: "", said: "", color: Kit.muted, fact: SchoolGroups.work(u.items), day: "", dayColor: Kit.muted, quiet: true)
        return Button { pick(.day(AppsPick.noDate)) } label: {
            SchoolRowBody(words: words, wide: wide) { Circle().strokeBorder(Kit.muted, lineWidth: 1.5) }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("apps-undated")
    }
}

/// One school: its colour, its name and round, what is left (or how it went), and its day. Under 700 points the fact goes under the name.
struct SchoolRow: View {
    let line: SchoolGroups.Line
    let wide: Bool
    let picked: Bool
    let pick: () -> Void
    @Environment(NexusStore.self) private var store

    /// where the names start, and the hairlines with them
    static func names(_ space: LayoutSpace) -> CGFloat { space.colPad + 20 }

    var body: some View {
        let day: Color = line.tone == .late ? Theme.late : line.tone == .near ? Theme.soon : Kit.muted
        let words = SchoolRowWords(name: line.name, sub: line.sub, said: line.said, color: line.result.map { AppsOutcome.color($0) } ?? Kit.muted,
                                   fact: line.fact, day: line.day, dayColor: day, quiet: false)
        Button(action: pick) {
            SchoolRowBody(words: words, wide: wide) { Circle().fill(store.schoolColor(line.school.id)) }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(picked ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("apps-row-\(line.school.id)")
    }
}

struct SchoolRowWords {
    var name, sub, said: String
    var color: Color
    var fact, day: String
    var dayColor: Color
    var quiet: Bool
}

private struct SchoolRowBody<Dot: View>: View {
    let words: SchoolRowWords
    let wide: Bool
    @ViewBuilder let dot: Dot
    @Environment(\.space) private var space
    @Environment(\.dynamicTypeSize) private var type

    private var two: Bool { !wide || type.isAccessibilitySize }

    var body: some View {
        HStack(spacing: 12) {
            dot.frame(width: 8, height: 8)
            if two {
                VStack(alignment: .leading, spacing: 2) { name; fact.font(.nx(.footnote)) }
                    .frame(maxWidth: .infinity, alignment: .leading)
                day.fixedSize()
            } else {
                name.frame(maxWidth: .infinity, alignment: .leading)
                fact.font(.nx(.subheadline)).frame(maxWidth: .infinity, alignment: .leading)
                day.frame(width: 136, alignment: .trailing)
            }
        }
        .padding(.horizontal, space.colPad)
        .padding(.vertical, two ? 8 : 0)
        .frame(minHeight: two ? space.row2 : space.row)
        .contentShape(Rectangle())
    }

    private var name: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(words.name).font(.nx(.subheadline, .medium)).foregroundStyle(words.quiet ? Kit.muted : Kit.ink).layoutPriority(1)
            if !words.sub.isEmpty { Text(words.sub).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
        }
        .lineLimit(1)
    }

    private var fact: some View {
        let said = Text(words.said).foregroundStyle(words.color).fontWeight(.medium)
        let rest = Text(words.said.isEmpty || words.fact.isEmpty ? words.fact : ", " + words.fact).foregroundStyle(Kit.muted)
        return Text("\(said)\(rest)").lineLimit(1)
    }

    private var day: some View {
        Text(words.day).font(.nx(.footnote)).foregroundStyle(words.dayColor).monospacedDigit().lineLimit(1)
    }
}
