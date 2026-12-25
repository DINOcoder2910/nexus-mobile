import SwiftUI
import NexusCore

/// One pick list of a filter sheet: its title, its choices (without an "any" line), and the value it sets: one choice, or
/// several joined by "|" as the laptop's bank takes them (any of them matches). `single` lists take one choice at a time.
struct BankFilterList: Identifiable {
    var key: String
    var title: String
    var options: BankView.Options
    var value: Binding<String>
    var single = false
    var id: String { key }

    var picked: [String] { value.wrappedValue.split(separator: "|").map(String.init) }

    /// how many choices are picked over all the lists (the Filters button's number)
    static func count(_ lists: [BankFilterList]) -> Int {
        var n: Int = 0
        for l in lists { n += l.picked.count }
        return n
    }

    func label(_ v: String) -> String { options.first { $0.id == v }?.label ?? v }

    /// a choice tapped: on, or off again
    func toggle(_ v: String) {
        if single {
            value.wrappedValue = value.wrappedValue == v ? "" : v
        } else {
            value.wrappedValue = BankView.toggled(value.wrappedValue, v)
        }
    }

    /// one choice taken off (the chips under the find field)
    func remove(_ v: String) {
        value.wrappedValue = picked.filter { $0 != v }.joined(separator: "|")
    }
}

/// A quick pick at the top of the sheet: a few filters at once in one tap (Not done yet, My hard ones, Ran over time, ...).
struct BankFilterPreset: Identifiable {
    var id: String
    var label: String
    var icon: String
    var isOn: Bool
    var toggle: () -> Void
}

/// Added's spans, as the laptop's (bankfilters.tsx ADDED): days back from today (today counts), or days you pick.
enum BankAdded {
    static let spans: BankView.Options = [(id: "1", label: "Today"), (id: "3", label: "Last 3 days"), (id: "7", label: "Last week"),
                                          (id: "14", label: "Last 2 weeks"), (id: "30", label: "Last month"), (id: "custom", label: "Pick the days…")]
    /// the first day a span keeps
    static func from(_ pick: String, today: String) -> String { Int(pick).map { Days.add(today, 1 - $0) } ?? "" }
    /// the filter in words: "Last week", "Dec 1 – Dec 7", "any"
    static func words(_ pick: String, from: String, to: String) -> String {
        if let s = spans.first(where: { $0.id == pick && $0.id != "custom" }) { return s.label }
        if from.isEmpty && to.isEmpty { return "any" }
        if to.isEmpty { return "since " + Days.label(from) }
        if from.isEmpty { return "by " + Days.label(to) }
        return Days.label(from) + " – " + Days.label(to)
    }
}

/// The question bank's filters right on the page (Dec 8 2026, his ask: "add it directly … make the ui nice", replacing the
/// Filters sheet): the quick picks in a row, then every filter as a pill you tap to pick from (several at once; the menu stays
/// open), Any / All beside a pill with two or more picked (OR / AND, bank.rs `keep`'s `all`), Added (a span, or two days),
/// and Match all / Match any once two filters are set. The papers use the same bar.
struct BankFilterBar: View {
    /// "bank-f" for the questions, "bank-pf" for the papers
    var idPrefix: String
    var presets: [BankFilterPreset] = []
    var lists: [BankFilterList]
    @Binding var all: String
    @Binding var match: String
    @Binding var added: String
    @Binding var addedFrom: String
    @Binding var addedTo: String
    /// the Or filters (Dec 14: And / Or chosen per filter, in place of one Match all / any), and the filters set by their keys
    @Binding var or: String
    /// the filters on Except (everything but what's picked)
    @Binding var not: String
    var setKeys: [String]
    /// single papers, exam papers and marks picked in All filters: a chip each after the pills
    var chips: [BankBarChip] = []
    /// opens All filters (the big sheet)
    var openAll: (() -> Void)?
    var clear: () -> Void
    private var setCount: Int { setKeys.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if Device.isPhone {
                // one line that slides (eight rows of pills stood over the first question): All filters first, then the quick picks and the rest
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        allButton
                        clearButton
                        picked
                        quick
                        pills
                    }
                }
                .scrollClipDisabled()
            } else {
                if !presets.isEmpty { ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 8) { quick } } }
                FlowRow(spacing: 8) {
                    pills
                    picked
                    allButton
                    clearButton
                }
            }
            if added == "custom" {
                // (one under the other on the iPhone: the two are as wide as its page)
                let pair = Device.isPhone ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
                pair {
                    DatePicker("From", selection: day($addedFrom), in: ...Date(), displayedComponents: .date)
                        .accessibilityIdentifier(idPrefix + "-added-from")
                    DatePicker("To", selection: day($addedTo), in: ...Date(), displayedComponents: .date)
                        .accessibilityIdentifier(idPrefix + "-added-to")
                }
                .font(.nx(.callout))
                .fixedSize()
            }
        }
    }

    /// the quick picks: Not done yet, My hard ones…
    private var quick: some View {
        ForEach(presets) { p in
            Button(action: p.toggle) {
                HStack(spacing: 5) {
                    Image(systemName: p.isOn ? "checkmark" : p.icon).imageScale(.small)
                    Text(p.label).lineLimit(1)
                }
                .modifier(BankChipLook(on: p.isOn, small: true))
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(p.isOn ? .isSelected : [])
            .accessibilityIdentifier(idPrefix + "-quick-" + p.id)
        }
    }

    /// a pick list each: Unit, Source, Marked…
    @ViewBuilder private var pills: some View {
        ForEach(lists) { l in pill(l) }
        HStack(spacing: 0) {
            if setCount > 1 && (!addedFrom.isEmpty || !addedTo.isEmpty) { joinButton("added", "Added") }
            addedPill
        }
    }

    /// what was picked in All filters, each with its x
    private var picked: some View {
        ForEach(chips) { c in
            Button(action: c.remove) {
                HStack(spacing: 4) {
                    Text(BankFilterSheetWords.short(c.label, 34)).lineLimit(1)
                    Image(systemName: "xmark").imageScale(.small)
                }
                .modifier(BankChipLook(on: true, small: true))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Take off \(c.label)")
            .accessibilityIdentifier("\(idPrefix)-chip-\(c.id)")
        }
    }

    @ViewBuilder private var allButton: some View {
        if let openAll {
            Button(action: openAll) {
                HStack(spacing: 5) {
                    Image(systemName: "line.3.horizontal.decrease.circle").imageScale(.small)
                    Text("All filters")
                    if setCount > 0 { Text("\(setCount)").font(.nx(.caption, .bold)).foregroundStyle(Kit.onAccent).padding(.horizontal, 6).padding(.vertical, 1).background(Theme.accent, in: Capsule()) }
                }
                .lineLimit(1)
                .modifier(BankChipLook(on: false, small: true))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(idPrefix + "-all")
        }
    }

    @ViewBuilder private var clearButton: some View {
        if setCount > 0 {
            Button("Clear", action: clear)
                .font(.nx(.callout, .medium))
                .buttonStyle(.borderless)
                .tint(Theme.accent)
                .padding(.vertical, 6)
                .accessibilityIdentifier(idPrefix + "-clear")
        }
    }

    /// a YYYY-MM-DD string as a date (today when empty)
    private func day(_ s: Binding<String>) -> Binding<Date> {
        Binding(get: { Days.date(s.wrappedValue) ?? Date() }, set: { s.wrappedValue = Days.iso($0) })
    }

    /// And / Or before a filter that's set, once two are set: Or puts it among the filters any one of which is enough
    private func joinButton(_ k: String, _ title: String) -> some View {
        let ors = match == "any" ? setKeys : or.split(separator: "|").map(String.init)
        let on = ors.contains(k)
        return Button {
            or = BankTrees.flip(ors.joined(separator: "|"), k)
            match = ""
        } label: {
            Text(on ? "OR" : "AND")
                .font(.nx(.caption2, .bold))
                .foregroundStyle(on ? Theme.accent : .secondary)
                .padding(.horizontal, 8).padding(.vertical, 9)
                .background(on ? Theme.accent.opacity(0.22) : Kit.hover, in: UnevenRoundedRectangle(topLeadingRadius: 16, bottomLeadingRadius: 16, bottomTrailingRadius: 0, topTrailingRadius: 0))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(on ? "\(title): Or, any one of the Or filters is enough" : "\(title): And, it must pass")
        .accessibilityValue(on ? "Or" : "And")
        .accessibilityIdentifier("\(idPrefix)-\(k)-join")
    }

    private func isAll(_ k: String) -> Bool { all.split(separator: "|").contains { $0 == k } }
    private func flipAll(_ k: String) {
        var keys = all.split(separator: "|").map(String.init).filter { !$0.isEmpty && $0 != k }
        if !isAll(k) { keys.append(k) }
        all = keys.joined(separator: "|")
    }

    /// one filter: a pill showing what's picked, its menu every choice (ticked when on), and Any / All beside it from two picks
    private func pill(_ l: BankFilterList) -> some View {
        let picked = l.picked
        let words = picked.isEmpty ? "any" : picked.count == 1 ? BankFilterSheetWords.short(l.label(picked[0]), 26) : "\(BankFilterSheetWords.short(l.label(picked[0]), 18)) + \(picked.count - 1)"
        let isNot = not.split(separator: "|").contains { $0 == l.key }
        return HStack(spacing: 0) {
            if setCount > 1 && !picked.isEmpty { joinButton(l.key, l.title) }
            Menu {
                if !l.single && l.options.count > 2 && picked.count < l.options.count {
                    Button { l.value.wrappedValue = l.options.map(\.id).joined(separator: "|") } label: { Label("Select all", systemImage: "checklist") }
                        .accessibilityIdentifier("\(idPrefix)-\(l.key)-selectall")
                }
                if !l.single && !picked.isEmpty {
                    Button { not = BankTrees.flip(not, l.key) } label: {
                        Label(isNot ? "Only these instead" : "All except these", systemImage: "arrow.left.arrow.right")
                    }
                    .accessibilityIdentifier("\(idPrefix)-\(l.key)-except")
                }
                if !l.single && (l.options.count > 2 || !picked.isEmpty) { Divider() }
                ForEach(l.options, id: \.id) { o in
                    Button { l.toggle(o.id) } label: {
                        if picked.contains(o.id) { Label(o.label, systemImage: "checkmark") } else { Text(o.label) }
                    }
                    .accessibilityIdentifier("\(idPrefix)-\(l.key)-\(o.id)")
                }
                if !picked.isEmpty {
                    Divider()
                    Button("Any \(l.title.lowercased())", role: .destructive) { l.value.wrappedValue = ""; if isNot { not = BankTrees.flip(not, l.key) } }
                        .accessibilityIdentifier("\(idPrefix)-\(l.key)-none")
                }
            } label: {
                HStack(spacing: 5) {
                    Text(isNot ? "\(l.title), all except: " : "\(l.title): ").foregroundStyle(picked.isEmpty ? .secondary : Theme.accent) + Text(words)
                    Image(systemName: "chevron.down").imageScale(.small).font(.nx(.caption2, .semibold))
                }
                .lineLimit(1)
                .modifier(BankChipLook(on: !picked.isEmpty, small: true, joined: picked.count > 1, joinedLeft: setCount > 1 && !picked.isEmpty))
            }
            .menuActionDismissBehavior(.disabled)
            .accessibilityLabel("\(l.title): \(picked.isEmpty ? "any" : picked.map(l.label).joined(separator: ", "))")
            .accessibilityIdentifier("\(idPrefix)-\(l.key)")
            if picked.count > 1 {
                let on = isAll(l.key)
                Button { flipAll(l.key) } label: {
                    Text(on ? "All" : "Any")
                        .font(.nx(.caption, .bold))
                        .foregroundStyle(on ? Color.white : Theme.accent)
                        .padding(.horizontal, 10).padding(.vertical, 8)
                        .background(on ? Theme.accent : Theme.accent.opacity(0.22), in: UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 0, bottomTrailingRadius: 16, topTrailingRadius: 16))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(on ? "All of them (AND)" : "Any of them (OR)")
                .accessibilityValue(on ? "All" : "Any")
                .accessibilityIdentifier("\(idPrefix)-\(l.key)-anyall")
            }
        }
    }

    /// Added: a span, or two days you pick
    private var addedPill: some View {
        let on = !addedFrom.isEmpty || !addedTo.isEmpty
        return Menu {
            ForEach(BankAdded.spans, id: \.id) { s in
                Button {
                    added = s.id
                    let today = Days.today()
                    if s.id == "custom" {
                        if addedFrom.isEmpty { addedFrom = Days.add(today, -6) }
                        if addedTo.isEmpty { addedTo = today }
                    } else { addedFrom = BankAdded.from(s.id, today: today); addedTo = "" }
                } label: {
                    if added == s.id { Label(s.label, systemImage: "checkmark") } else { Text(s.label) }
                }
                .accessibilityIdentifier("\(idPrefix)-added-\(s.id)")
            }
            if on {
                Divider()
                Button("Any time", role: .destructive) { added = ""; addedFrom = ""; addedTo = "" }
                    .accessibilityIdentifier(idPrefix + "-added-none")
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "calendar").imageScale(.small)
                Text("Added: ").foregroundStyle(on ? Theme.accent : .secondary) + Text(BankAdded.words(added, from: addedFrom, to: addedTo))
                Image(systemName: "chevron.down").imageScale(.small).font(.nx(.caption2, .semibold))
            }
            .lineLimit(1)
            .modifier(BankChipLook(on: on, small: true))
        }
        .accessibilityIdentifier(idPrefix + "-added")
    }
}

/// a long label cut so its chip fits
enum BankFilterSheetWords {
    static func short(_ s: String, _ n: Int = 40) -> String { s.count > n ? String(s.prefix(n - 1)) + "…" : s }
}

/// A filter chip's look: tinted with a check when on, plain when off.
struct BankChipLook: ViewModifier {
    var on: Bool
    /// the filter bar's size (a little tighter than a sheet's)
    var small = false
    /// joined on its right to an Any / All button
    var joined = false
    /// joined on its left to an And / Or button
    var joinedLeft = false
    func body(content: Content) -> some View {
        let l: CGFloat = joinedLeft ? 0 : 16, r: CGFloat = joined ? 0 : 16
        let shape = UnevenRoundedRectangle(topLeadingRadius: l, bottomLeadingRadius: l, bottomTrailingRadius: r, topTrailingRadius: r)
        return content
            .font(.nx(small ? .subheadline : .callout, on ? .semibold : .regular))
            .foregroundStyle(on ? Theme.accent : .primary)
            .padding(.horizontal, small ? 11 : 12).padding(.vertical, 7)
            .background(on ? Theme.accent.opacity(0.15) : Kit.hover, in: shape)
            .overlay(shape.strokeBorder(on ? Theme.accent.opacity(0.45) : .clear, lineWidth: 1))
            .contentShape(shape)
    }
}

/// What the filters keep, under the find field: a chip for each choice picked (tap to take it off), and Clear.
struct BankPickedChips: View {
    var lists: [BankFilterList]
    var idPrefix: String
    var clear: () -> Void

    var body: some View {
        FlowRow(spacing: 6) {
            ForEach(lists) { l in
                ForEach(l.picked, id: \.self) { v in
                    Button { l.remove(v) } label: {
                        HStack(spacing: 4) {
                            Text(BankFilterSheetWords.short(l.single ? "\(l.title): \(l.label(v))" : l.label(v))).lineLimit(1)
                            Image(systemName: "xmark").imageScale(.small)
                        }
                        .font(.nx(.caption, .semibold))
                        .foregroundStyle(Theme.accent)
                        .padding(.horizontal, 9).padding(.vertical, 5)
                        .background(Theme.accent.opacity(0.14), in: Capsule())
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Take off \(l.title): \(l.label(v))")
                    .accessibilityIdentifier("\(idPrefix)-on-\(l.key)-\(v)")
                }
            }
            Button("Clear all", action: clear)
                .font(.nx(.caption, .medium))
                .buttonStyle(.borderless)
                .padding(.vertical, 5)
                .accessibilityIdentifier(idPrefix + "-on-clear")
        }
    }
}

/// A paper's first page, small, on its row in the bank (Dec 8: "sheet preview"), drawn once and kept (BankClip's pictures).
struct PaperThumb: View {
    var root: URL
    var path: String
    var width: CGFloat = 44
    @State private var image: UIImage?

    var body: some View {
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 5).fill(Color.white)
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach([0.8, 0.6, 0.86, 0.52], id: \.self) { w in Capsule().fill(Color.gray.opacity(0.25)).frame(width: width * 0.8 * w, height: 2) }
                }
                .padding(.top, 8)
            }
        }
        .frame(width: width, height: width * 1.3, alignment: .top)
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .shadow(color: .black.opacity(0.12), radius: 2, y: 1)
        .accessibilityElement()
        .accessibilityLabel("First page")
        .accessibilityValue(image == nil ? "drawing" : "drawn")
        .accessibilityIdentifier("bank-paper-thumb")
        .task(id: path) {
            image = await BankClip.rememberedPDF("thumb|" + path, root: root, path: path, from: (0, 0), to: (0, 1), width: width * 2)
        }
    }
}

/// Peek: a paper's first two pages, big enough to read, without opening it.
struct PaperPeek: View {
    var root: URL
    var path: String
    var title: String
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        NavigationStack {
            ScrollView {
                if let image {
                    Image(uiImage: image).resizable().scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .shadow(color: .black.opacity(0.12), radius: 3, y: 1)
                        .padding(14)
                        .accessibilityIdentifier("bank-paper-peek-pages")
                } else if failed {
                    Text("Couldn't read this PDF.").foregroundStyle(.secondary).padding()
                } else {
                    ProgressView().padding(40)
                }
            }
            .background(Kit.rests)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
        }
        .frame(minWidth: 420, idealWidth: 560, minHeight: 520, idealHeight: 760)
        .task(id: path) {
            image = await BankClip.rememberedPDF("peek|" + path, root: root, path: path, from: (0, 0), to: (1, 1), width: 540)
            failed = image == nil
        }
    }
}
