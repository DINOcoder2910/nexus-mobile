import NexusCore
import SwiftUI

/// Money › Ideas (nexus `desktop/src/income/Ideas.tsx`): what needs him, then every idea as pictures, as a list beside the open one (iPad)
/// or by how far each has got. Three views of the same ideas; Find looks through all of them, the ones set aside and finished too.
struct MoneyIdeasPart: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.accessibilityReduceMotion) private var still
    let model: MoneyModel
    @Binding var part: MoneyView.Part
    let width: CGFloat
    let wide: Bool
    let open: (String) -> Void
    let goThrough: () -> Void

    enum Look: String { case pictures, list, stages }
    @AppStorage("money-look") private var kept = Look.pictures.rawValue
    @AppStorage("money-list-pick") private var pick = ""
    @State private var find = ""
    @State private var small = false
    @State private var others = false
    @State private var aside = false
    @State private var gone = false
    @State private var weigh = false
    /// the stages shown whole
    @State private var whole: Set<String> = []

    private var page: MoneyIdeas.Page { model.page }
    /// (the iPhone and a narrow window have no list beside: there it would be the pictures again)
    private var look: Look { let l = Look(rawValue: kept) ?? .pictures; return l == .list && !wide ? .pictures : l }
    private var looks: [(Look, String)] { wide ? [(.pictures, "Pictures"), (.list, "List"), (.stages, "Stages")] : [(.pictures, "Pictures"), (.stages, "Stages")] }
    private var finding: Bool { !find.trimmingCharacters(in: .whitespaces).isEmpty }
    private func hits(_ l: [MoneyMap.Stream]) -> [MoneyMap.Stream] { finding ? l.filter { MoneyIdeas.finds($0, find) } : l }

    var body: some View {
        if look == .list { split } else { list }
    }

    private var list: some View {
        List {
            Section { top.bareRow() }
            if finding {
                found
            } else {
                needs
                Section { bar.bareRow() }
                if look == .stages { stages } else { pictures }
                after
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(wide ? 16 : 12)
        .accessibilityIdentifier("money-ideas")
        .refreshable { await model.load(store) }
    }

    private var top: some View {
        VStack(alignment: .leading, spacing: 12) {
            MoneyPartSwitch(part: $part)
            MoneyFacts(model: model)
            MoneyFind(prompt: "Find an idea", id: "money-find", text: $find)
        }
    }

    private var bar: some View {
        let title = HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("Ideas").font(.nx(.title2, .semibold)).foregroundStyle(Kit.ink)
            Text("\(page.streams.filter(\.open).count)").font(.nx(.callout)).foregroundStyle(Kit.muted).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("money-count")
        return ViewThatFits(in: .horizontal) {
            HStack { title; Spacer(minLength: 12); lookSwitch.fixedSize() }
            VStack(alignment: .leading, spacing: 8) { title; lookSwitch }
        }
        .padding(.top, 8)
    }

    private var lookSwitch: some View {
        KitSwitch(items: looks, selection: Binding(get: { look }, set: { kept = $0.rawValue }))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("money-look")
    }

    // MARK: what needs him

    @ViewBuilder private var needs: some View {
        let list = page.needs
        Section {
            if list.isEmpty {
                Text("Nothing waits on you right now.").font(.nx(.callout)).foregroundStyle(Kit.muted).frame(minHeight: 36)
            }
            ForEach(Array(list.prefix(3).enumerated()), id: \.element.id) { i, x in MoneyNeed(model: model, x: x, first: i == 0, wide: wide, open: open) }
            if list.count > 3 {
                MoneyFoldRow(title: MoneyIdeas.count(list.count - 3, "smaller thing"), id: "money-more-steps", open: $small)
                if small { ForEach(list.dropFirst(3)) { MoneyNeed(model: model, x: $0, first: false, wide: wide, open: open) } }
            }
        } header: { SectionTitle(title: "Needs you") }
    }

    // MARK: pictures

    @ViewBuilder private var pictures: some View {
        if page.streams.isEmpty {
            Section { EmptyNote(title: "No idea yet", detail: "Throw one into Capture, or tell Claude, and it shows here.", icon: "lightbulb").bareRow() }
        }
        if !page.cards.isEmpty {
            Section { cards(page.cards) } header: { SectionTitle(title: "Selling", count: page.cards.count) }
        }
        if !page.making.isEmpty {
            Section { cards(page.making) } header: { SectionTitle(title: "Being made", count: page.making.count) }
        }
        if !page.fresh.isEmpty {
            Section {
                ForEach(page.fresh) { line($0) }
                if page.look.count > 1 {
                    Button(action: goThrough) {
                        Label("Go through all \(page.look.count)", systemImage: "rectangle.stack").frame(maxWidth: .infinity, minHeight: 32)
                    }
                    .softButton()
                    .accessibilityIdentifier("money-go-through")
                }
            } header: { SectionTitle(title: "Worth a look") }
        }
        if !page.others.isEmpty {
            Section {
                MoneyFoldRow(title: page.cards.isEmpty ? "Every idea" : "Every other idea", says: MoneyIdeas.count(page.others.count, "idea"), id: "money-others", open: $others)
                if others { ForEach(page.others) { MoneyStreamRow(model: model, s: $0, wide: wide, press: { [id = $0.id] in open(id) }) } }
            }
        }
    }

    /// one under another on the iPhone, three beside each other on the iPad
    @ViewBuilder private func cards(_ l: [MoneyMap.Stream]) -> some View {
        if wide {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 20, alignment: .top), count: width >= 900 ? 3 : 2), alignment: .leading, spacing: 24) {
                ForEach(l) { card($0) }
            }
            .padding(.vertical, 4)
            .bareRow()
        } else {
            ForEach(l) { card($0).padding(.bottom, 18).bareRow() }
        }
    }

    private func card(_ x: MoneyMap.Stream) -> some View {
        MoneyCard(x: x, sell: page.selling[x.id], today: store.today, open: { open(x.id) })
    }

    /// an idea in one line: its name, and what it is
    private func line(_ x: MoneyMap.Stream, says: String? = nil) -> some View {
        Button { open(x.id) } label: {
            HStack(spacing: 12) {
                if let pic = page.selling[x.id]?.picture, !pic.isEmpty { MoneyPicture(path: pic, radius: Kit.chipRadius).frame(width: 64) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(x.title).font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink)
                    Text(says ?? MoneyIdeas.about(x)).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(2)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.faint).accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { MoneyStreamMenu(model: model, s: x) }
        .accessibilityIdentifier("money-idea-\(x.id)")
    }

    // MARK: stages

    @ViewBuilder private var stages: some View {
        ForEach(MoneyIdeas.Stage.allCases, id: \.self) { k in
            let l = page.stages[k] ?? []
            let all = whole.contains(k.rawValue)
            Section {
                if l.isEmpty { Text(k.none).font(.nx(.callout)).foregroundStyle(Kit.muted).frame(minHeight: 32) }
                ForEach(all ? l : Array(l.prefix(4))) { x in line(x, says: stageWords(x)) }
                if l.count > 4 {
                    Button(all ? "Show fewer" : "\(l.count - 4) more") {
                        withAnimation(still ? nil : Kit.snap) { if whole.remove(k.rawValue) == nil { whole.insert(k.rawValue) } }
                    }
                    .font(.nx(.subheadline, .medium)).foregroundStyle(Kit.muted).frame(minHeight: 32)
                    .accessibilityIdentifier("money-stage-more-\(k.rawValue)")
                }
            } header: {
                SectionTitle(title: k.name, count: l.count).accessibilityElement(children: .combine).accessibilityIdentifier("money-stage-\(k.rawValue)")
            }
        }
    }

    private func stageWords(_ x: MoneyMap.Stream) -> String {
        let s = page.selling[x.id]
        let ready = MoneyIdeas.readyWords(s)
        let note = MoneyIdeas.noteWords(x, s, today: store.today)
        if let note, note.soon || ready.isEmpty { return note.text }
        return ready.isEmpty ? MoneyIdeas.about(x) : ready
    }

    // MARK: under the ideas

    @ViewBuilder private var after: some View {
        if !page.aside.isEmpty {
            Section {
                MoneyFoldRow(title: "Set aside", says: MoneyIdeas.count(page.aside.count, "idea"), id: "money-aside", open: $aside)
                if aside { ForEach(page.aside, id: \.stream.id) { away($0.stream, $0.why) } }
            }
        }
        if !page.gone.isEmpty {
            Section {
                MoneyFoldRow(title: "Done and dropped", says: MoneyIdeas.count(page.gone.count, "idea"), id: "money-gone", open: $gone)
                if gone { ForEach(page.gone) { line($0, says: $0.stateWord) } }
            }
        }
        let list = model.lines("weigh")
        if !list.isEmpty {
            Section {
                MoneyFoldRow(title: "\(MoneyIdeas.count(list.count, "idea")) to weigh", says: "Claude checks each against your rules in the morning", id: "money-weigh-open", open: $weigh)
                if weigh { ForEach(Array(list.enumerated()), id: \.offset) { capture($1) } }
            }
        }
        if let list = model.brands?["brands"]?.array, !list.isEmpty { BrandsSection(brands: list) }
        if let day = model.v?["reviewed"]?.string {
            Section {
                Text(day.isEmpty ? "Claude hasn’t gone through these yet" : day == store.today ? "Claude went through these today" : "Claude went through these \(Days.label(day))")
                    .font(.nx(.footnote)).foregroundStyle(Kit.muted).padding(.horizontal, 16).bareRow().accessibilityIdentifier("money-reviewed")
            }
        }
    }

    private func away(_ x: MoneyMap.Stream, _ why: String) -> some View {
        HStack(spacing: 10) {
            line(x, says: why.isEmpty ? "Paused" : why)
            Button("Bring back") { Task { await model.back(x, why: why, store) } }
                .softButton().font(.nx(.subheadline))
                .accessibilityLabel("Bring back \(x.title)")
                .accessibilityIdentifier("money-back-\(x.id)")
        }
    }

    private func capture(_ w: JSONValue) -> some View {
        func s(_ k: String) -> String { w[k]?.string ?? "" }
        return VStack(alignment: .leading, spacing: 2) {
            Text(s("text").isEmpty ? s("title") : s("text")).font(.nx(.callout)).foregroundStyle(Kit.ink).lineLimit(4)
            Text(Days.label(s("date"))).font(.nx(.footnote)).foregroundStyle(Kit.muted)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("money-weigh-row")
    }

    // MARK: what was looked for

    @ViewBuilder private var found: some View {
        let l = hits(page.cards + page.making + page.others), put = page.aside.filter { MoneyIdeas.finds($0.stream, find) }, old = hits(page.gone)
        Section {
            if l.isEmpty && put.isEmpty && old.isEmpty { Text("No idea has these words.").font(.nx(.callout)).foregroundStyle(Kit.muted).frame(minHeight: 36).accessibilityIdentifier("money-find-none") }
            ForEach(l) { line($0) }
            ForEach(put, id: \.stream.id) { away($0.stream, $0.why) }
            ForEach(old) { line($0, says: $0.stateWord) }
        } header: { SectionTitle(title: "Found", count: l.count + put.count + old.count) }
    }

    // MARK: the list beside the open one (iPad)

    private var split: some View {
        let groups: [(String, [MoneyMap.Stream])] = [("Selling", hits(page.cards)), ("Being made", hits(page.making)), (page.cards.isEmpty ? "Every idea" : "Every other idea", hits(page.others)),
                                                     ("Set aside", hits(page.aside.map(\.stream))), ("Done and dropped", hits(page.gone))].filter { !$0.1.isEmpty }
        let all = groups.flatMap(\.1)
        let on = all.first { $0.id == pick } ?? all.first
        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 16) { MoneyPartSwitch(part: $part); MoneyFind(prompt: "Find an idea", id: "money-find", text: $find).frame(width: 260) }
                bar
            }
            .padding(.horizontal, 20)
            HStack(alignment: .top, spacing: 0) {
                List {
                    if all.isEmpty { Text(finding ? "No idea has these words." : "No idea yet.").font(.nx(.callout)).foregroundStyle(Kit.muted) }
                    ForEach(groups, id: \.0) { name, l in
                        Section { ForEach(l) { item($0, on: $0.id == on?.id) } } header: { SectionTitle(title: name, count: l.count) }
                    }
                }
                .listStyle(.insetGrouped)
                .frame(width: min(360, width * 0.38))
                .accessibilityIdentifier("money-list")
                Divider()
                if let on {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            Text(on.title).font(.nx(.title, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader)
                            MoneyIdeaBody(model: model, x: on)
                        }
                        .padding(20)
                    }
                    .id(on.id)
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("money-list-open")
                }
            }
        }
        .background(Color(.systemGroupedBackground))
    }

    private func item(_ x: MoneyMap.Stream, on: Bool) -> some View {
        let sell = page.selling[x.id]
        let note = MoneyIdeas.noteWords(x, sell, today: store.today)
        let words = note?.soon == true ? note?.text ?? "" : stageWords(x)
        return Button { pick = x.id } label: {
            HStack(spacing: 12) {
                if let pic = sell?.picture, !pic.isEmpty { MoneyPicture(path: pic, radius: Kit.chipRadius).frame(width: 60) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(x.title).font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink)
                    Text(words).font(.nx(.footnote)).foregroundStyle(note?.soon == true ? Theme.soon : Kit.muted).lineLimit(2)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(on ? Kit.accentWash : Kit.rests)
        .contextMenu { MoneyStreamMenu(model: model, s: x) }
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("money-item-\(x.id)")
    }
}

/// One step that is his: what it is, what doing it lets go ahead (else whose idea it is), when, and Done.
struct MoneyNeed: View {
    @Environment(NexusStore.self) private var store
    let model: MoneyModel
    let x: MoneyMap.Stream
    /// the first has the filled Done
    let first: Bool
    let wide: Bool
    let open: (String) -> Void

    var body: some View {
        Group {
            if wide {
                HStack(alignment: .center, spacing: 16) { words; Spacer(minLength: 8); acts }
            } else {
                VStack(alignment: .leading, spacing: 10) { words; acts }
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("money-now-\(x.id)")
    }

    private var words: some View {
        Button { open(x.id) } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(x.step).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink)
                Text(x.unlocks.isEmpty ? x.title : x.unlocks).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                if !x.due.isEmpty || (x.mins ?? 0) > 0 { when }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens \(x.title)")
    }

    private var when: some View { MoneyWhen(x: x) }

    private var acts: some View {
        HStack(spacing: 8) {
            if first { done.mainButton() } else { done.softButton() }
            Button { model.talk(x) } label: { Label("Help me", systemImage: "sparkles") }
                .softButton().tint(Theme.claude)
                .accessibilityIdentifier("money-talk-\(x.id)")
        }
        .font(.nx(.subheadline, .medium))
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
            if let w { Text(w.text).font(.nx(.subheadline, .medium)).foregroundStyle(w.soon ? Theme.soon : Kit.muted) }
            if let m = x.mins, m > 0 { Text("\(m) min").font(.nx(.subheadline)).foregroundStyle(Kit.muted) }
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
                MoneyPicture(path: sell?.picture ?? "", icon: "envelope").padding(.bottom, 6)
                Text(x.title).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink)
                Text(MoneyIdeas.readyWords(sell)).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                if let note { Text(note.text).font(.nx(.subheadline)).foregroundStyle(note.soon ? Theme.soon : Kit.muted).lineLimit(2) }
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
