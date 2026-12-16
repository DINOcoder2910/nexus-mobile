import SwiftUI
import NexusCore

// The question bank's big filter on the iPad and iPhone (Dec 14 2026). Murtaza: "add back the like big filter menu. i wanna be
// able to like select the specific papers as sources instead of only broad catagories. and add that kind of stuff for all
// applicable filters", and "dont remove the current filter thing js add that as well". The Dec 6 Filters sheet comes back as
// All filters beside the pills: every filter in one sheet, each a list you open down (Source › folder or exam year › one paper or
// exam paper, Unit › theme › subtopic, Marks › span › one number, Command term › kind of term › one term, Paper › 1 › 1A), with
// Any / All inside a filter and And / Or for how it goes with the others. The laptop's Bank.tsx FilterMenu is the same.

/// A chip after the filter bar's pills: a single source or the marks picked in All filters, tapped to take it off.
struct BankBarChip: Identifiable {
    var id: String
    var label: String
    var remove: () -> Void
}

/// One choice of a filter, with the choices inside it; a `group` has no value of its own (ticking it ticks all inside).
struct BankTreeNode: Identifiable {
    var id: String
    var label: String
    var sub: String = ""
    var n: Int?
    var children: [BankTreeNode] = []
    var group = false

    /// the values it stands for when ticked: itself, or (a group) every value inside it
    var values: [String] { group ? children.flatMap(\.values) : [id] }
    /// every choice inside it
    var inside: [String] { children.flatMap { [$0.id] + $0.inside } }
    var leaves: [String] { children.isEmpty ? [id] : children.flatMap(\.leaves) }
    func hit(_ q: String) -> Bool { "\(label) \(sub)".lowercased().contains(q) || children.contains { $0.hit(q) } }
    var size: Int { 1 + children.reduce(0) { $0 + $1.size } }
}

/// The lists the big filter opens down, and Source's value (as the laptop's bankfilters.tsx).
enum BankTrees {
    /// a key in a "|" list, or out of it
    static func flip(_ list: String, _ k: String) -> String {
        var keys = list.split(separator: "|").map(String.init).filter { !$0.isEmpty }
        if let i = keys.firstIndex(of: k) { keys.remove(at: i) } else { keys.append(k) }
        return keys.joined(separator: "|")
    }

    /// a choice ticked: on, off, or (inside one ticked) the outer one swapped for every other choice inside it
    static func tick(_ n: BankTreeNode, under: BankTreeNode?, value: String) -> String {
        var v = value.split(separator: "|").map(String.init).filter { !$0.isEmpty }
        let vals = n.values
        if let under {
            let mine = Set([n.id] + n.inside)
            v = v.filter { $0 != under.id } + under.leaves.filter { !mine.contains($0) }
        } else if vals.allSatisfy(v.contains) {
            v = v.filter { !vals.contains($0) }
        } else {
            let drop = Set(n.group ? [] : n.inside)
            v = v.filter { !drop.contains($0) } + vals.filter { !v.contains($0) }
        }
        var seen = Set<String>()
        return v.filter { seen.insert($0).inserted }.joined(separator: "|")
    }

    static func flat(_ o: BankView.Options) -> [BankTreeNode] { o.map { BankTreeNode(id: $0.id, label: $0.label) } }

    /// Source: each place, open to its folders and exam years, open to each paper (p:) and exam paper (t:)
    static func source(_ b: BankLibrary.Bank) -> [BankTreeNode] {
        if b.sources.isEmpty {
            // a core from before Dec 14: the places alone
            return b.origins.map { BankTreeNode(id: "o:\($0.key)", label: $0.label, n: $0.n) }
        }
        return b.sources.map { o in
            let papers = { (g: BankLibrary.SourcePlace.Group) in g.items.map { BankTreeNode(id: $0.id, label: $0.label, sub: $0.sub, n: $0.n) } }
            let kids: [BankTreeNode] = o.groups.count == 1 && o.groups[0].label.isEmpty ? papers(o.groups[0])
                : o.groups.map { BankTreeNode(id: "g:\(o.key)/\($0.key)", label: $0.label.isEmpty ? "Other papers" : $0.label, children: papers($0), group: true) }
            return BankTreeNode(id: "o:\(o.key)", label: o.label, sub: b.origins.first { $0.key == o.key }?.hint ?? "", children: kids)
        }
    }

    /// the papers whose questions carry each exam paper (t:<tag>), for finding papers by one
    static func examPapers(_ b: BankLibrary.Bank) -> [String: [String]] {
        var out: [String: [String]] = [:]
        for o in b.sources { for g in o.groups where g.exam { for i in g.items { out[i.id] = i.papers } } }
        return out
    }

    /// Source's value: the places (the pill's `origin`) and the single ones (`src`) as one list, and back
    static func srcValue(_ origin: String, _ src: String) -> String {
        (origin.split(separator: "|").map { "o:\($0)" } + src.split(separator: "|").map(String.init)).joined(separator: "|")
    }
    static func fromSrc(_ v: String) -> (origin: String, src: String) {
        let all = v.split(separator: "|").map(String.init)
        return (all.filter { $0.hasPrefix("o:") }.map { String($0.dropFirst(2)) }.joined(separator: "|"), all.filter { !$0.hasPrefix("o:") }.joined(separator: "|"))
    }
    /// a single source's words: its paper's title (and what tells it apart), or the exam paper
    static func srcWords(_ b: BankLibrary.Bank, _ id: String) -> String {
        for o in b.sources { for g in o.groups { if let i = g.items.first(where: { $0.id == id }) { return i.sub.isEmpty || g.exam ? i.label : "\(i.label) (\(i.sub))" } } }
        return String(id.dropFirst(2).split(separator: "/").last ?? "")
    }

    /// Unit: each theme with its subtopics inside it
    static func units(_ b: BankLibrary.Bank) -> [BankTreeNode] {
        var out: [BankTreeNode] = []
        for u in b.units {
            let t = String(u.code.split(separator: ".").first ?? "")
            let node = BankTreeNode(id: u.code, label: "\(u.code) \(u.title)")
            if t.isEmpty || t == u.code { out.append(node); continue }
            if let i = out.firstIndex(where: { $0.id == t }) { out[i].children.append(node); continue }
            let title = b.themes.first { $0.code == t }?.title ?? ""
            out.append(BankTreeNode(id: t, label: title.isEmpty ? t : "\(t) \(title)", children: [node]))
        }
        return out
    }

    /// Marks: spans, each open to its numbers
    static let marks: [BankTreeNode] = ([("1-2", [1, 2]), ("3-4", [3, 4]), ("5-6", [5, 6]), ("7-9", [7, 8, 9]), ("10+", [])] as [(String, [Int])]).map { id, ns in
        BankTreeNode(id: id, label: "\(id.replacingOccurrences(of: "-", with: "–")) marks", children: ns.map { BankTreeNode(id: "\($0)", label: $0 == 1 ? "1 mark" : "\($0) marks") })
    }

    /// the IB's command terms by what they ask of you (the guide's objectives 1, 2 and 3)
    private static let ao: [(String, String, [String])] = [
        ("ao1", "Recall: say or show it", ["define", "state", "list", "identify", "label", "draw", "write", "name", "outline", "measure", "present"]),
        ("ao2", "Apply: work it out", ["calculate", "determine", "deduce", "describe", "estimate", "sketch", "annotate", "apply", "show", "solve", "find", "construct", "demonstrate", "distinguish", "classify", "formulate", "interpret", "predict", "use", "verify", "hence"]),
        ("ao3", "Explain and judge", ["explain", "discuss", "evaluate", "justify", "compare", "contrast", "analyse", "analyze", "comment", "suggest", "examine", "design", "to what extent", "derive", "prove", "investigate", "recommend"]),
    ]
    static func commands(_ cs: [String]) -> [BankTreeNode] {
        let word = { (c: String) in c.prefix(1).uppercased() + c.dropFirst() }
        var out = ao.map { id, label, ws in BankTreeNode(id: "g:\(id)", label: label, children: cs.filter { ws.contains($0.lowercased()) }.map { BankTreeNode(id: $0, label: word($0)) }, group: true) }
        let rest = cs.filter { c in !ao.contains { $0.2.contains(c.lowercased()) } }
        if !rest.isEmpty { out.append(BankTreeNode(id: "g:other", label: "Other terms", children: rest.map { BankTreeNode(id: $0, label: word($0)) }, group: true)) }
        return out.filter { !$0.children.isEmpty }
    }

    /// Paper: Paper 1 open to 1A and 1B where a subject splits it
    static func papers(_ nos: [String]) -> [BankTreeNode] {
        var out: [BankTreeNode] = []
        for p in nos {
            guard p.count >= 2, let last = p.last, last.isLetter, p.dropLast().allSatisfy(\.isNumber) else { out.append(BankTreeNode(id: p, label: "Paper \(p)")); continue }
            let g = "g:\(p.dropLast())"
            if let i = out.firstIndex(where: { $0.id == g }) { out[i].children.append(BankTreeNode(id: p, label: "Paper \(p)")); continue }
            out.append(BankTreeNode(id: g, label: "Paper \(p.dropLast())", children: [BankTreeNode(id: p, label: "Paper \(p)")], group: true))
        }
        return out
    }
}

/// One filter of the big sheet.
struct BankMenuSection: Identifiable {
    var key: String
    var title: String
    var nodes: [BankTreeNode]
    var value: Binding<String>
    /// Any / All inside it (a question has one paper and one mark, so most have none)
    var anyAll = false
    var hint = ""
    /// what's picked, in words
    var words: String = ""
    var id: String { key }
    var picked: [String] { value.wrappedValue.split(separator: "|").map(String.init) }
}

/// A filter's choices as a list you open down, a tick on each.
struct BankTreeList: View {
    var nodes: [BankTreeNode]
    @Binding var value: String
    var idPrefix: String
    var find = ""
    @State private var open: Set<String> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(nodes) { n in row(n, depth: 0, under: nil) }
        }
    }

    private func row(_ n: BankTreeNode, depth: Int, under: BankTreeNode?) -> AnyView {
        let q = find.trimmingCharacters(in: .whitespaces).lowercased()
        if !q.isEmpty && !n.hit(q) { return AnyView(EmptyView()) }
        let picked = value.split(separator: "|").map(String.init)
        let vals = n.values
        let some = vals.filter(picked.contains).count
        let on = under != nil || (!vals.isEmpty && some == vals.count)
        let part = !on && (some > 0 || n.inside.contains(where: picked.contains))
        let isOpen = open.contains(n.id) || (!q.isEmpty && n.children.contains { $0.hit(q) })
        let here = !n.group && picked.contains(n.id) ? n : under
        return AnyView(VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                if n.children.isEmpty {
                    Color.clear.frame(width: 26, height: 26)
                } else {
                    Button {
                        if open.contains(n.id) { open.remove(n.id) } else { open.insert(n.id) }
                    } label: {
                        Image(systemName: isOpen ? "chevron.down" : "chevron.right").font(.nx(.caption, .semibold)).foregroundStyle(.secondary).frame(width: 26, height: 26)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isOpen ? "Close \(n.label)" : "Open \(n.label)")
                    .accessibilityIdentifier("\(idPrefix)-open-\(n.id)")
                }
                Button { value = BankTrees.tick(n, under: under, value: value) } label: {
                    HStack(spacing: 10) {
                        Image(systemName: on ? "checkmark.square.fill" : part ? "minus.square.fill" : "square")
                            .foregroundStyle(on || part ? Theme.accent : .secondary)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(n.label).foregroundStyle(on ? Theme.accent : .primary).lineLimit(2)
                            if !n.sub.isEmpty { Text(n.sub).font(.nx(.caption)).foregroundStyle(.secondary).lineLimit(1) }
                        }
                        Spacer(minLength: 6)
                        if let c = n.n { Text("\(c)").font(.nx(.caption)).foregroundStyle(.secondary).monospacedDigit() }
                    }
                    .font(.nx(.callout))
                    .padding(.vertical, 7)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier("\(idPrefix)-\(n.id)")
            }
            .padding(.leading, CGFloat(depth) * 20)
            if isOpen { ForEach(n.children) { c in row(c, depth: depth + 1, under: here) } }
        })
    }
}

/// The big filter: every filter in a list (what's picked in each, And / Or), the one open beside it (the iPad) or under it (the
/// iPhone) as a list you open down; quick picks at the top, Show at the foot.
struct BankAllFilters: View {
    var title: String
    var countText: String
    /// "bank-fm" for the questions, "bank-pfm" for the papers
    var idPrefix: String
    var presets: [BankFilterPreset] = []
    var sections: [BankMenuSection]
    @Binding var all: String
    @Binding var or: String
    @Binding var match: String
    /// the filters on Except (everything but what's picked)
    @Binding var not: String
    /// Added: its words and taking it off (the bar's Added pill picks it)
    var addedWords: String = ""
    var clearAdded: (() -> Void)?
    var setKeys: [String]
    var clear: () -> Void

    @Environment(\.dismiss) private var dismiss
    /// one scroll on the iPhone, two panes on the iPad (by the device: a sheet on the iPad is compact too, so the size class
    /// never gave the iPad its panes; CI train run, Dec 14)
    private var narrow: Bool { Device.isPhone }
    @State private var at: String = ""
    @State private var find = ""

    private var ors: [String] { match == "any" ? setKeys : or.split(separator: "|").map(String.init) }
    private func isNot(_ k: String) -> Bool { not.split(separator: "|").contains { $0 == k } }

    var body: some View {
        NavigationStack {
            Group {
                if narrow {
                    ScrollView { VStack(alignment: .leading, spacing: 16) { quickPicks; ForEach(sections) { s in pane(s) }; addedPane }.padding(16) }
                } else {
                    HStack(alignment: .top, spacing: 0) {
                        ScrollView { VStack(alignment: .leading, spacing: 4) { quickPicks.padding(.bottom, 8); ForEach(sections) { s in navRow(s) }; addedNav; howWords }.padding(12) }
                            .frame(width: 300)
                        Divider()
                        ScrollView { if let s = sections.first(where: { $0.key == current }) { pane(s).padding(18) } else { addedPane.padding(18) } }
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Clear all", action: clear).disabled(setKeys.isEmpty).accessibilityIdentifier(idPrefix + "-clear")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.fontWeight(.semibold).accessibilityIdentifier(idPrefix + "-done")
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button { dismiss() } label: {
                    Text("Show \(countText)").font(.nx(.body, .semibold)).frame(maxWidth: .infinity).padding(.vertical, 4)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
                .padding(.horizontal, 18).padding(.vertical, 10)
                .background(.bar)
                .accessibilityIdentifier(idPrefix + "-show")
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .modifier(BankAllFiltersSize())
        .onChange(of: at) { _, _ in find = "" }
    }

    private var current: String { at.isEmpty ? sections.first?.key ?? "" : at }

    @ViewBuilder private var quickPicks: some View {
        if !presets.isEmpty {
            FlowRow(spacing: 8) {
                ForEach(presets) { p in
                    Button(action: p.toggle) {
                        HStack(spacing: 5) { Image(systemName: p.isOn ? "checkmark" : p.icon).imageScale(.small); Text(p.label).lineLimit(1) }
                            .modifier(BankChipLook(on: p.isOn, small: true))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier(idPrefix + "-quick-" + p.id)
                }
            }
        }
    }

    @ViewBuilder private var howWords: some View {
        if setKeys.count > 1 {
            Text("And: each one must pass it. Or: passing any one of the Or filters is enough.")
                .font(.nx(.caption)).foregroundStyle(.secondary).padding(.top, 8)
        }
    }

    /// And / Or for a filter that's set, once two are set
    @ViewBuilder private func join(_ k: String, _ title: String) -> some View {
        if setKeys.count > 1 && setKeys.contains(k) {
            let on = ors.contains(k)
            Button {
                or = BankTrees.flip(ors.joined(separator: "|"), k)
                match = ""
            } label: {
                Text(on ? "OR" : "AND").font(.nx(.caption2, .bold)).foregroundStyle(on ? Theme.accent : .secondary)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(on ? Theme.accent.opacity(0.2) : Color(uiColor: .tertiarySystemFill), in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(on ? "\(title): Or" : "\(title): And")
            .accessibilityIdentifier("\(idPrefix)-\(k)-join")
        }
    }

    private func navRow(_ s: BankMenuSection) -> some View {
        let isAt = s.key == current
        return HStack(spacing: 6) {
            Button { at = s.key } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.title).font(.nx(.callout, .semibold)).foregroundStyle(.primary)
                    Text(s.picked.isEmpty ? "Any" : (isNot(s.key) ? "All except " : "") + (s.words.isEmpty ? "\(s.picked.count) picked" : s.words))
                        .font(.nx(.caption)).foregroundStyle(s.picked.isEmpty ? .secondary : Theme.accent).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("\(idPrefix)-tab-\(s.key)")
            join(s.key, s.title)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(isAt ? Color(uiColor: .tertiarySystemFill) : .clear, in: RoundedRectangle(cornerRadius: 10))
    }

    @ViewBuilder private var addedNav: some View {
        if let clearAdded, !addedWords.isEmpty {
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Added").font(.nx(.callout, .semibold))
                    Text(addedWords).font(.nx(.caption)).foregroundStyle(Theme.accent).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                join("added", "Added")
                Button("Clear", action: clearAdded).font(.nx(.caption)).buttonStyle(.borderless)
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
        }
    }

    @ViewBuilder private var addedPane: some View {
        if narrow { addedNav }
    }

    private func pane(_ s: BankMenuSection) -> some View {
        let isAll = all.split(separator: "|").contains { $0 == s.key }
        let many = s.nodes.reduce(0) { $0 + $1.size } > 8
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(s.title).font(.nx(.headline))
                if !s.picked.isEmpty { Text("\(s.picked.count) picked").font(.nx(.caption, .medium)).foregroundStyle(Theme.accent) }
                if narrow { join(s.key, s.title) }
                Spacer(minLength: 8)
                if s.anyAll && s.picked.count > 1 {
                    Picker("Any or all", selection: Binding(get: { isAll ? "all" : "any" }, set: { v in if (v == "all") != isAll { all = BankTrees.flip(all, s.key) } })) {
                        Text("Any of these").tag("any")
                        Text("All of these").tag("all")
                    }
                    .pickerStyle(.segmented).fixedSize()
                    .accessibilityIdentifier("\(idPrefix)-\(s.key)-anyall")
                }
                if !s.picked.isEmpty {
                    Button("Any") { s.value.wrappedValue = ""; if isNot(s.key) { not = BankTrees.flip(not, s.key) } }.font(.nx(.callout)).buttonStyle(.borderless)
                        .accessibilityIdentifier("\(idPrefix)-\(s.key)-none")
                }
            }
            // Select all (then untick the ones you don't want), and Only these or All except these
            HStack(spacing: 10) {
                Button("Select all") { s.value.wrappedValue = s.nodes.flatMap(\.values).joined(separator: "|") }
                    .font(.nx(.callout)).buttonStyle(.bordered).tint(Theme.accent)
                    .accessibilityIdentifier("\(idPrefix)-\(s.key)-selectall")
                if !s.picked.isEmpty {
                    Picker("Only or except", selection: Binding(get: { isNot(s.key) ? "not" : "only" }, set: { v in if (v == "not") != isNot(s.key) { not = BankTrees.flip(not, s.key) } })) {
                        Text("Only these").tag("only")
                        Text("All except these").tag("not")
                    }
                    .pickerStyle(.segmented).fixedSize()
                    .accessibilityIdentifier("\(idPrefix)-\(s.key)-except")
                }
            }
            if !s.hint.isEmpty { Text(s.hint).font(.nx(.caption)).foregroundStyle(.secondary) }
            if many && !narrow {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary).imageScale(.small)
                    TextField("Find in \(s.title.lowercased())", text: $find).textFieldStyle(.plain).autocorrectionDisabled().textInputAutocapitalization(.never)
                        .accessibilityIdentifier(idPrefix + "-find")
                }
                .font(.nx(.callout))
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 9))
            }
            BankTreeList(nodes: s.nodes, value: s.value, idPrefix: "\(idPrefix)-\(s.key)", find: narrow ? "" : find)
                .id(s.key)
        }
    }
}

/// All filters on the iPad: a page-sized sheet (iPadOS 18), wide enough for its two panes; the iPhone's stays as it is.
private struct BankAllFiltersSize: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *), !Device.isPhone {
            content.presentationSizing(.page)
        } else {
            content
        }
    }
}
