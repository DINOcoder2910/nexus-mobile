import NexusCore
import SwiftUI

/// Money › Ideas (nexus `desktop/src/income/Ideas.tsx`), the same ideas in three looks: pictures by where each stands, with what needs him
/// and how it goes so far at the side; a list with the open one filling the rest; or stages, by how far each has got. Where there is no
/// side, what needs him is one lit band over the ideas. Find looks through all of them, the ones set aside and finished too. (The fourth
/// look, the one table, is MoneyView's.)
struct MoneyIdeasPart: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.space) private var space
    @Environment(\.horizontalSizeClass) private var across
    private let pressed = PhoneFolds("money")
    let model: MoneyModel
    let look: MoneyLook
    let width: CGFloat
    let slim: Bool
    let open: (String) -> Void
    let goThrough: () -> Void
    /// opens an invoice
    let bill: (String) -> Void

    @AppStorage("money-list-pick") private var pick = ""
    @State private var panes = PanesState()
    @State private var find = ""
    @State private var seen = false
    @State private var others = false
    @State private var aside = false
    @State private var gone = false
    @State private var weigh = false
    @State private var brands = false
    /// the stages shown whole
    @State private var whole: Set<String> = []
    /// the email or bid open over the idea beside the list
    @State private var talk: MoneyTried.Row?

    private var page: MoneyIdeas.Page { model.page }
    private var beside: Bool { !slim && width >= PanesPlan.wide }
    private var wide: Bool { width >= 720 && !type.isAccessibilitySize }
    private var finding: Bool { !find.trimmingCharacters(in: .whitespaces).isEmpty }
    private func hits(_ l: [MoneyMap.Stream]) -> [MoneyMap.Stream] { finding ? l.filter { MoneyIdeas.finds($0, find) } : l }

    var body: some View {
        Group {
            switch look {
            case .list: if beside { split } else { rows { groups(on: nil); facts } }
            case .stages: rows { if finding { found } else { band; stages; folds(rest: true); facts } }
            default: pictures
            }
        }
        .searchable(text: $find, prompt: "Find an idea")
    }

    // MARK: how a page of ideas is made

    /// one column right across the page, on its own tone
    private func rows<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        SwiftUI.List { late; content() }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .environment(\.defaultMinListRowHeight, 1)
            .background(Kit.page)
            .accessibilityIdentifier("money-ideas")
            .contentMargins(.bottom, phone ? PhonePlus.room : 0, for: .scrollContent)
            .refreshable { await model.load(store) }
    }

    /// the invoices past their day, in a line that opens the one most late (the laptop's LateLine)
    @ViewBuilder private var late: some View {
        if !finding, let b = model.v?["bills"], let words = b["words"]?.string, let id = b["id"]?.string {
            bare(top: 12) {
                Button { bill(id) } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "clock").foregroundStyle(Theme.late).accessibilityHidden(true)
                        Text(words).font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink).multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.nx(.caption, .medium)).foregroundStyle(Kit.faint).accessibilityHidden(true)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 8).frame(minHeight: space.tap)
                    .kitSurface()
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("money-late")
            }
        }
    }

    private func bare<C: View>(top: CGFloat = 0, bottom: CGFloat = 0, @ViewBuilder _ content: () -> C) -> some View {
        content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, space.colPad).padding(.top, top).padding(.bottom, bottom)
            .framedRow(line: false)
    }

    /// A group's name; on the iPhone it folds what is under it (`isOpen` says whether that shows).
    @ViewBuilder private func heading(_ title: String, _ n: Int, named: String? = nil) -> some View {
        if phone {
            bare(top: 6) { PhoneFold(title, page: "money", id: title, count: "\(n)", held: pressed(title), named: named) { EmptyView() } }
        } else {
            bare(top: space.partGap, bottom: 8) {
                SectionTitle(title: title, count: n).accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier(named ?? "")
            }
        }
    }
    private var phone: Bool { Device.isPhone && across == .compact }
    private func isOpen(_ title: String) -> Bool { !phone || finding || pressed(title).wrappedValue }

    private var facts: some View { bare(top: space.partGap, bottom: space.partGap) { MoneyFacts(model: model) } }

    private func fold(_ title: String, _ says: String, id: String, _ on: Binding<Bool>) -> some View {
        MoneyFoldRow(title: title, says: says, id: id, open: on).padding(.horizontal, space.colPad).framedRow(from: space.colPad)
    }

    @ViewBuilder private var band: some View {
        if !page.needs.isEmpty { bare(top: 12) { MoneyBand(model: model, list: page.needs, wide: wide, open: open) } }
    }

    // MARK: pictures

    private var pictures: some View {
        Panes(picked: Binding<String?>.constant(nil), state: $panes) {
            rows {
                if finding { found } else {
                    if panes.restHidden { band }
                    cards("Selling", page.cards)
                    cards("Being made", page.making)
                    if page.streams.isEmpty { bare(top: space.partGap) { EmptyNote(title: "No idea yet", detail: "Throw one into Capture, or tell Claude, and it shows here.", icon: "lightbulb") } }
                    worth
                    folds(rest: false)
                    if panes.restHidden { facts }
                }
            }
        } side: { _ in
            EmptyView()
        } rest: {
            MoneySide(model: model, open: open)
        }
    }

    @ViewBuilder private func cards(_ title: String, _ l: [MoneyMap.Stream]) -> some View {
        if !l.isEmpty {
            heading(title, l.count)
            if isOpen(title) { bare(bottom: 4) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: slim ? 260 : 220, maximum: slim ? .infinity : 340), spacing: space.colPad, alignment: .top)], alignment: .leading, spacing: space.partGap) {
                    ForEach(l) { x in MoneyCard(x: x, sell: page.selling[x.id], today: store.today, open: { open(x.id) }).contextMenu { MoneyStreamMenu(model: model, s: x) } }
                }
            } }
        }
    }

    /// the few to look at today, and the way through every one not looked at
    @ViewBuilder private var worth: some View {
        if !page.fresh.isEmpty {
            bare(top: space.partGap, bottom: 8) {
                AdaptiveLine(across: wide) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(MoneyIdeas.count(page.fresh.count, "idea")) worth a look today").font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink)
                        Text("\(page.others.count) not started yet").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                    }
                    .accessibilityElement(children: .combine)
                    if wide { Spacer(minLength: 8) }
                    HStack(spacing: 8) {
                        Button(seen ? "Hide them" : "See them") { withAnimation(still ? nil : Kit.snap) { seen.toggle() } }
                            .buttonStyle(.plain).foregroundStyle(Kit.ink).frame(minHeight: space.tap).padding(.horizontal, wide ? 8 : 0).contentShape(Rectangle())
                            .accessibilityIdentifier("money-see")
                        if page.look.count > 1 {
                            Button("Go through all \(page.look.count)", action: goThrough).softButton().accessibilityIdentifier("money-go-through")
                        }
                    }
                    .font(.nx(.subheadline, .medium))
                }
                .padding(16)
                .kitSurface()
            }
            if seen { ForEach(page.fresh) { line($0) } }
        }
    }

    // MARK: a list

    private var listGroups: [(name: String, list: [MoneyMap.Stream])] {
        let rest = page.cards.isEmpty ? "Every idea" : "Every other idea"
        let all: [(name: String, list: [MoneyMap.Stream])] = [("Selling", page.cards), ("Being made", page.making), (rest, page.others), ("Set aside", page.aside.map(\.stream)), ("Done and dropped", page.gone)]
        return all.map { (name: $0.name, list: hits($0.list)) }.filter { !$0.list.isEmpty }
    }
    /// the long quiet ones stay closed until he opens them or looks for something
    private func shut(_ name: String) -> Bool { !finding && (name == "Set aside" ? !aside : name == "Done and dropped" ? !gone : false) }

    /// `on`: the one open beside it; nil: a line opens the idea's page
    @ViewBuilder private func groups(on: MoneyMap.Stream?) -> some View {
        let l = listGroups
        if l.isEmpty { none(finding ? "No idea has these words." : "No idea yet.") }
        ForEach(l, id: \.name) { g in
            if g.name == "Set aside" || g.name == "Done and dropped", !finding {
                fold(g.name, "\(g.list.count)", id: g.name == "Set aside" ? "money-aside" : "money-gone", g.name == "Set aside" ? $aside : $gone)
            } else { heading(g.name, g.list.count) }
            if !shut(g.name) && isOpen(g.name) { ForEach(g.list) { item($0, on: on?.id == $0.id, beside: on != nil) } }
        }
    }

    private var split: some View {
        let all = listGroups.flatMap(\.list)
        let on = all.first { $0.id == pick } ?? all.first
        return HStack(spacing: 0) {
            rows { groups(on: on); facts }
                .frame(width: min(380, max(300, width * 0.3)))
                .accessibilityIdentifier("money-list")
            Kit.line.frame(width: 1).ignoresSafeArea(edges: .bottom).accessibilityHidden(true)
            if let on {
                ScrollView {
                    VStack(alignment: .leading, spacing: space.partGap) {
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text(on.title).font(.nx(.title2, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader)
                            Spacer(minLength: 0)
                            Menu { MoneyStreamMenu(model: model, s: on) } label: { Image(systemName: "ellipsis").foregroundStyle(Kit.muted).frame(width: space.tap, height: space.tap).contentShape(Rectangle()) }
                                .accessibilityLabel("More for \(on.title)")
                                .accessibilityIdentifier("money-list-more")
                        }
                        MoneyIdeaBody(model: model, x: on, talk: $talk)
                    }
                    .padding(.horizontal, space.colPad).padding(.top, 14).padding(.bottom, 72)
                }
                .id(on.id)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("money-list-open")
                .modifier(MoneyTalkOver(model: model, row: $talk, stream: on.id))
            } else {
                Color.clear.frame(maxWidth: .infinity)
            }
        }
        .onChange(of: on?.id) { _, _ in talk = nil }
    }

    private func item(_ x: MoneyMap.Stream, on: Bool, beside: Bool) -> some View {
        let sell = page.selling[x.id]
        let note = MoneyIdeas.noteWords(x, sell, today: store.today)
        let soon = note?.soon == true
        return Button { if beside { pick = x.id } else { open(x.id) } } label: {
            HStack(spacing: 12) {
                if page.cards.contains(where: { $0.id == x.id }) || !(sell?.picture ?? "").isEmpty { MoneyPicture(path: sell?.picture ?? "", icon: "envelope", radius: Kit.chipRadius).frame(width: 68) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(x.title).font(.nx(.callout, .medium)).foregroundStyle(Kit.ink)
                    Text(soon ? note?.text ?? "" : stageWords(x)).font(.nx(.footnote)).foregroundStyle(soon ? Theme.soon : Kit.muted).lineLimit(2)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, space.colPad).padding(.vertical, 6)
            .frame(minHeight: space.row2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .framedRow(line: false, picked: on)
        .contextMenu { MoneyStreamMenu(model: model, s: x) }
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("money-item-\(x.id)")
    }

    /// an idea in one line: its name, and what it is
    private func line(_ x: MoneyMap.Stream, says: String? = nil) -> some View { lineBody(x, says: says).framedRow(from: space.colPad) }

    private func lineBody(_ x: MoneyMap.Stream, says: String? = nil) -> some View {
        Button { open(x.id) } label: {
            HStack(spacing: 12) {
                if let pic = page.selling[x.id]?.picture, !pic.isEmpty { MoneyPicture(path: pic, radius: Kit.chipRadius).frame(width: 64) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(x.title).font(.nx(.callout, .medium)).foregroundStyle(Kit.ink)
                    Text(says ?? MoneyIdeas.about(x)).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(2)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, space.colPad).padding(.vertical, 6)
            .frame(minHeight: space.row2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { MoneyStreamMenu(model: model, s: x) }
        .accessibilityIdentifier("money-idea-\(x.id)")
    }

    private func none(_ words: String) -> some View {
        bare(top: space.partGap) { Text(words).font(.nx(.callout)).foregroundStyle(Kit.muted).accessibilityIdentifier("money-find-none") }
    }

    // MARK: stages

    private static let across: [MoneyIdeas.Stage] = MoneyIdeas.Stage.allCases.filter { $0 != .rest }

    @ViewBuilder private var stages: some View {
        if slim || type.isAccessibilitySize {
            // (one under another: five columns on an iPhone would show one and hide four)
            ForEach(Self.across, id: \.self) { k in
                let l = page.stages[k] ?? []
                heading(k.name, l.count, named: "money-stage-\(k.rawValue)")
                if isOpen(k.name) {
                if l.isEmpty { bare(bottom: 4) { Text(k.none).font(.nx(.subheadline)).foregroundStyle(Kit.muted) } }
                ForEach(shownIn(k, l)) { line($0, says: stageWords($0)) }
                if l.count > 4 { bare { more(k, l.count) } }
                }
            }
        } else if beside {
            bare(top: space.partGap, bottom: space.partGap) { columns }
        } else {
            ScrollView(.horizontal, showsIndicators: false) { columns.padding(.horizontal, space.colPad) }
                .padding(.vertical, space.partGap)
                .framedRow(line: false)
        }
    }

    private var columns: some View {
        HStack(alignment: .top, spacing: 12) { ForEach(Self.across, id: \.self) { column($0) } }
            .fixedSize(horizontal: false, vertical: true)
    }

    private func column(_ k: MoneyIdeas.Stage) -> some View {
        let l = page.stages[k] ?? []
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(k.name).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink)
                Spacer(minLength: 4)
                Text("\(l.count)").font(.nx(.subheadline)).foregroundStyle(Kit.muted).monospacedDigit()
            }
            .padding(.horizontal, 4)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("money-stage-\(k.rawValue)")
            if l.isEmpty { Text(k.none).font(.nx(.footnote)).foregroundStyle(Kit.muted).padding(.horizontal, 4) }
            ForEach(shownIn(k, l)) { stageCard($0) }
            if l.count > 4 { more(k, l.count).padding(.horizontal, 4) }
        }
        .padding(10)
        .frame(width: beside ? nil : 196)
        .frame(maxWidth: beside ? .infinity : nil, minHeight: 220, maxHeight: .infinity, alignment: .top)
        .kitSurface()
    }

    private func shownIn(_ k: MoneyIdeas.Stage, _ l: [MoneyMap.Stream]) -> [MoneyMap.Stream] { whole.contains(k.rawValue) ? l : Array(l.prefix(4)) }

    private func more(_ k: MoneyIdeas.Stage, _ n: Int) -> some View {
        Button(whole.contains(k.rawValue) ? "Show fewer" : "\(n - 4) more") {
            withAnimation(still ? nil : Kit.snap) { if whole.remove(k.rawValue) == nil { whole.insert(k.rawValue) } }
        }
        .buttonStyle(.plain)
        .font(.nx(.subheadline, .medium)).foregroundStyle(Kit.muted).frame(minHeight: space.tap)
        .accessibilityIdentifier("money-stage-more-\(k.rawValue)")
    }

    private func stageCard(_ x: MoneyMap.Stream) -> some View {
        let sell = page.selling[x.id]
        let note = MoneyIdeas.noteWords(x, sell, today: store.today)
        let ready = MoneyIdeas.readyWords(sell)
        return Button { open(x.id) } label: {
            VStack(alignment: .leading, spacing: 3) {
                MoneyPicture(path: sell?.picture ?? "", icon: "envelope", radius: Kit.chipRadius).padding(.bottom, 4)
                Text(x.title).font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink)
                Text(ready.isEmpty ? MoneyIdeas.about(x) : ready).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(2)
                if let note, note.soon { Text(note.text).font(.nx(.footnote)).foregroundStyle(Theme.soon) }
            }
            .multilineTextAlignment(.leading)
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Kit.page, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { MoneyStreamMenu(model: model, s: x) }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("money-stage-card-\(x.id)")
    }

    private func stageWords(_ x: MoneyMap.Stream) -> String {
        let s = page.selling[x.id]
        let ready = MoneyIdeas.readyWords(s)
        let note = MoneyIdeas.noteWords(x, s, today: store.today)
        if let note, note.soon || ready.isEmpty { return note.text }
        return ready.isEmpty ? MoneyIdeas.about(x) : ready
    }

    // MARK: under the ideas, each a closed line

    @ViewBuilder private func folds(rest: Bool) -> some View {
        let list = rest ? page.stages[.rest] ?? [] : page.others
        bare(top: space.partGap) { Kit.line.frame(height: 1) }
        if !list.isEmpty {
            fold(rest ? "Not started yet" : page.cards.isEmpty ? "Every idea" : "Every other idea", MoneyIdeas.count(list.count, "idea"), id: "money-others", $others)
            if others { ForEach(list) { line($0) } }
        }
        if !page.aside.isEmpty {
            fold("Set aside", MoneyIdeas.count(page.aside.count, "idea"), id: "money-aside", $aside)
            if aside { ForEach(page.aside, id: \.stream.id) { away($0.stream, $0.why) } }
        }
        if !page.gone.isEmpty {
            fold("Done and dropped", MoneyIdeas.count(page.gone.count, "idea"), id: "money-gone", $gone)
            if gone { ForEach(page.gone) { line($0, says: $0.stateWord) } }
        }
        let captured = model.lines("weigh")
        if !captured.isEmpty {
            fold("\(MoneyIdeas.count(captured.count, "idea")) to weigh", "Claude checks each in the morning", id: "money-weigh-open", $weigh)
            if weigh { ForEach(Array(captured.enumerated()), id: \.offset) { capture($1) } }
        }
        if let l = model.brands?["brands"]?.array, !l.isEmpty {
            fold("Brands", "\(l.count)", id: "money-brands", $brands)
            if brands { BrandRows(brands: l).padding(.horizontal, space.colPad).padding(.vertical, 8).framedRow(from: space.colPad) }
        }
        if let day = model.v?["reviewed"]?.string {
            bare(top: 12) {
                Text(day.isEmpty ? "Claude hasn’t gone through these yet" : day == store.today ? "Claude went through these today" : "Claude went through these \(Days.label(day))")
                    .font(.nx(.footnote)).foregroundStyle(Kit.muted).accessibilityIdentifier("money-reviewed")
            }
        }
    }

    private func away(_ x: MoneyMap.Stream, _ why: String) -> some View {
        HStack(spacing: 10) {
            lineBody(x, says: why.isEmpty ? "Paused" : why)
            Button("Bring back") { Task { await model.back(x, why: why, store) } }
                .softButton().font(.nx(.subheadline))
                .padding(.trailing, space.colPad)
                .accessibilityLabel("Bring back \(x.title)")
                .accessibilityIdentifier("money-back-\(x.id)")
        }
        .framedRow(from: space.colPad)
    }

    private func capture(_ w: JSONValue) -> some View {
        func s(_ k: String) -> String { w[k]?.string ?? "" }
        return VStack(alignment: .leading, spacing: 2) {
            Text(s("text").isEmpty ? s("title") : s("text")).font(.nx(.callout)).foregroundStyle(Kit.ink).lineLimit(4)
            Text(Days.label(s("date"))).font(.nx(.footnote)).foregroundStyle(Kit.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, space.colPad).padding(.vertical, 8)
        .framedRow(from: space.colPad)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("money-weigh-row")
    }

    // MARK: what was looked for

    @ViewBuilder private var found: some View {
        let l = hits(page.cards + page.making + page.others), put = page.aside.filter { MoneyIdeas.finds($0.stream, find) }, old = hits(page.gone)
        if l.isEmpty && put.isEmpty && old.isEmpty { none("No idea has these words.") } else { heading("Found", l.count + put.count + old.count) }
        ForEach(l) { line($0) }
        ForEach(put, id: \.stream.id) { away($0.stream, $0.why) }
        ForEach(old) { line($0, says: $0.stateWord) }
    }
}

/// Beside each other, or one under the other.
struct AdaptiveLine<Content: View>: View {
    let across: Bool
    @ViewBuilder let content: Content

    var body: some View {
        let layout = across ? AnyLayout(HStackLayout(alignment: .center, spacing: 12)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
        layout { content }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: what needs him

/// The side of the pictures: what needs him, the first lit with its buttons, then how it goes so far.
struct MoneySide: View {
    @Environment(\.space) private var space
    @Environment(\.dynamicTypeSize) private var type
    let model: MoneyModel
    let open: (String) -> Void
    @State private var picked = ""
    @State private var small = false

    var body: some View {
        let list = model.page.needs
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                SectionTitle(title: "Needs you", count: list.isEmpty ? nil : list.count)
                    .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
                    .padding(.horizontal, space.colPad).padding(.bottom, 10)
                if let first = list.first {
                    MoneyNeed(model: model, x: first, first: true, across: false, open: open).padding(14).kitSurface(Kit.accentWash)
                        .padding(.horizontal, space.colPad - 8)
                    rest(Array(list.dropFirst().prefix(2)))
                    if list.count > 3 {
                        MoneyFoldRow(title: MoneyIdeas.count(list.count - 3, "smaller thing"), quiet: true, id: "money-more-steps", open: $small).padding(.horizontal, space.colPad)
                        if small { rest(Array(list.dropFirst(3))) }
                    }
                } else {
                    Text("Nothing waits on you right now.").font(.nx(.subheadline)).foregroundStyle(Kit.muted).padding(.horizontal, space.colPad)
                }
                soFar.padding(.horizontal, space.colPad).padding(.top, space.partGap + 8)
            }
            .padding(.top, space.partGap).padding(.bottom, 72)
        }
        .accessibilityIdentifier("money-side")
    }

    private func rest(_ l: [MoneyMap.Stream]) -> some View {
        ForEach(l) { x in
            MoneyNeedLine(model: model, x: x, picked: $picked, open: open).padding(.horizontal, space.colPad)
            if x.id != l.last?.id { Kit.line.frame(height: 1).padding(.horizontal, space.colPad) }
        }
    }

    private var soFar: some View {
        let p = model.page
        return VStack(alignment: .leading, spacing: 14) {
            SectionTitle(title: "So far").accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .topLeading), count: type.isAccessibilitySize ? 1 : 2), alignment: .leading, spacing: 16) {
                fact("\(p.written)", "emails and bids written")
                fact("\(p.sent)", "sent")
                fact("\(p.back)", p.back == 1 ? "reply" : "replies")
                fact(model.earned ?? "₹0", "in")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("money-facts")
    }

    private func fact(_ n: String, _ words: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(n).font(.nx(.title2, .semibold)).foregroundStyle(Kit.ink).monospacedDigit()
            Text(words).font(.nx(.footnote)).foregroundStyle(Kit.muted)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The same in one lit band over the ideas, where there is no side: the first step, and the others behind "3 more".
struct MoneyBand: View {
    @Environment(\.space) private var space
    @Environment(\.accessibilityReduceMotion) private var still
    let model: MoneyModel
    let list: [MoneyMap.Stream]
    let wide: Bool
    let open: (String) -> Void
    @State private var all = false
    @State private var picked = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let first = list.first {
                AdaptiveLine(across: wide) {
                    HStack {
                        Text("Needs you").font(.nx(.subheadline, .medium)).foregroundStyle(Theme.accent).fixedSize().accessibilityAddTraits(.isHeader)
                        if !wide { Spacer(minLength: 8); more }
                    }
                    .fixedSize(horizontal: wide, vertical: false)
                    MoneyNeed(model: model, x: first, first: true, across: wide, open: open)
                    if wide { more }
                }
            }
            if all {
                ForEach(list.dropFirst()) { x in
                    Kit.line.frame(height: 1)
                    MoneyNeedLine(model: model, x: x, picked: $picked, open: open)
                }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .kitSurface(Kit.accentWash)
    }

    @ViewBuilder private var more: some View {
        if list.count > 1 {
            Button { withAnimation(still ? nil : Kit.snap) { all.toggle() } } label: {
                HStack(spacing: 5) {
                    Image(systemName: "chevron.down").font(.nx(.caption, .semibold)).rotationEffect(.degrees(all ? 180 : 0))
                    Text(all ? "Fewer" : "\(list.count - 1) more").fixedSize()
                }
                .font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                .frame(minHeight: space.tap)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(all ? "Open" : "Closed")
            .accessibilityIdentifier("money-more-steps")
        }
    }
}

/// One step that is his: what it is, what doing it lets go ahead (else whose idea it is), when, Done and Help me.
struct MoneyNeed: View {
    @Environment(NexusStore.self) private var store
    let model: MoneyModel
    let x: MoneyMap.Stream
    /// the first has the filled Done
    let first: Bool
    let across: Bool
    let open: (String) -> Void

    var body: some View {
        AdaptiveLine(across: across) {
            Button { open(x.id) } label: { MoneyNeedWords(x: x).contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .accessibilityHint("Opens \(x.title)")
            if across { Spacer(minLength: 8) }
            MoneyNeedActs(model: model, x: x, first: first)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("money-now-\(x.id)")
    }
}

/// One of the others: its words, and its buttons once it is pressed.
struct MoneyNeedLine: View {
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.space) private var space
    let model: MoneyModel
    let x: MoneyMap.Stream
    @Binding var picked: String
    let open: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { withAnimation(still ? nil : Kit.snap) { picked = picked == x.id ? "" : x.id } } label: {
                MoneyNeedWords(x: x).frame(maxWidth: .infinity, minHeight: space.tap, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Shows what to do about it")
            .accessibilityIdentifier("money-need-\(x.id)")
            if picked == x.id {
                HStack(spacing: 8) {
                    MoneyNeedActs(model: model, x: x, first: false)
                    Button("Open") { open(x.id) }.softButton().font(.nx(.subheadline, .medium)).accessibilityLabel("Open \(x.title)")
                }
            }
        }
        .padding(.vertical, 10)
        .contextMenu { MoneyStreamMenu(model: model, s: x) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("money-now-\(x.id)")
    }
}

private struct MoneyNeedWords: View {
    let x: MoneyMap.Stream

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(x.step).font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink)
            Text(x.unlocks.isEmpty ? x.title : x.unlocks).font(.nx(.footnote)).foregroundStyle(Kit.muted)
            if !x.due.isEmpty || (x.mins ?? 0) > 0 { MoneyWhen(x: x) }
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct MoneyNeedActs: View {
    @Environment(NexusStore.self) private var store
    let model: MoneyModel
    let x: MoneyMap.Stream
    let first: Bool

    var body: some View {
        HStack(spacing: 8) {
            if first { done.mainButton() } else { done.softButton() }
            Button { model.talk(x) } label: { Label("Help me", systemImage: "sparkles") }
                .softButton().tint(Theme.claude)
                .accessibilityIdentifier("money-talk-\(x.id)")
        }
        .font(.nx(.subheadline, .medium))
        .fixedSize()
    }

    private var done: some View {
        Button { Task { await model.done(x, store) } } label: { Label("Done", systemImage: "checkmark") }
            .accessibilityLabel("Done: \(x.next)")
            .accessibilityIdentifier("money-did-\(x.id)")
    }
}

/// when a step has to be done and how long it takes
struct MoneyWhen: View {
    @Environment(NexusStore.self) private var store
    let x: MoneyMap.Stream

    var body: some View {
        let w = x.due.isEmpty ? nil : MoneyIdeas.when(x.due, today: store.today)
        FlowRow(spacing: 10) {
            if let w { Text(w.text).font(.nx(.footnote, .medium)).foregroundStyle(w.soon ? Theme.soon : Kit.muted) }
            if let m = x.mins, m > 0 { Text("\(m) min").font(.nx(.footnote)).foregroundStyle(Kit.muted) }
        }
    }
}

/// An idea being sold: its sample's picture, its name, what is ready, and the one thing to know.
struct MoneyCard: View {
    let x: MoneyMap.Stream
    let sell: MoneyIdeas.Selling?
    let today: String
    let open: () -> Void

    var body: some View {
        let note = MoneyIdeas.noteWords(x, sell, today: today)
        Button(action: open) {
            VStack(alignment: .leading, spacing: 4) {
                MoneyPicture(path: sell?.picture ?? "", icon: "envelope", shape: Device.isPhone ? 2.8 : 1.7).padding(.bottom, 6)
                Text(x.title).font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink)
                Text(MoneyIdeas.readyWords(sell)).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                if let note { Text(note.text).font(.nx(.footnote)).foregroundStyle(note.soon ? Theme.soon : Kit.muted).lineLimit(2) }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("money-card-\(x.id)")
    }
}
