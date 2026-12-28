import SwiftUI
import NexusCore

/// The bank's Practise tab, as the laptop's Practise.tsx: say what you want (how many, which ones, how hard, what kind, which units) and
/// start, with what fits counted as you pick; one press to the sets worth doing now; the syllabus as a map of how each unit stands,
/// ticked to narrow it or started on its own; beside it (under it on a narrow screen) the last two weeks and your sets. The numbers are
/// the backend's `bankPractise` (NexusCore PracticeSets); a set is worked through on its own page (BankSetView).
struct BankPractise: View {
    @Environment(NexusStore.self) private var store
    let workstreamId: String
    /// a set, made or picked, opens
    let open: (String) -> Void
    /// the Questions tab on one unit
    let browse: (String) -> Void
    /// the Papers tab (nothing sorted yet)
    let papers: () -> Void
    @Environment(\.space) private var space

    @State private var home: PracticeSets.Home?
    @State private var failed: String?
    @State private var busy = false
    @State private var units: [String] = []
    @State private var kinds: [String] = []
    // what he last asked for stays, on this device
    @AppStorage("bank.practise.n") private var n = 10
    @AppStorage("bank.practise.pick") private var pickKept = PracticeSets.Pick.fresh.rawValue
    @AppStorage("bank.practise.level") private var levelKept = ""

    private var lib: BankLibrary { .shared }
    private var pick: PracticeSets.Pick { PracticeSets.Pick(rawValue: pickKept) ?? .fresh }
    private var level: PracticeSets.Level { PracticeSets.Level(rawValue: levelKept) ?? .any }
    private var ask: PracticeSets.Ask { PracticeSets.Ask(n: n, pick: pick, level: level, units: units, kinds: kinds) }

    var body: some View {
        Group {
            if let h = home, !h.pool.isEmpty {
                page(h)
            } else if home != nil {
                VStack(spacing: 0) {
                    EmptyNote(title: "Nothing to practise yet", detail: "Sort a paper's questions first, and you can practise them here by unit.", icon: "rectangle.stack")
                    Button("Go to Papers", action: papers).buttonStyle(.kitPrimary).accessibilityIdentifier("practise-to-papers")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let failed {
                ProblemNote(what: "Practise did not open.", safe: "Your papers and marks are as they were.", details: failed) { Task { await load() } }
                    .padding(space.colPad)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            } else {
                LoadingNote(what: "Reading your questions", page: true)
            }
        }
        .background(Kit.page)
        .task(id: lib.version) { await load() }
    }

    private func load() async {
        let id = workstreamId, folder = store.folder
        let got = await Task.detached(priority: .userInitiated) {
            Result { try SharedBackend.shared.call("bankPractise", [("id", .string(id))], folder: folder) }
        }.value
        guard !Task.isCancelled else { return }
        switch got {
        case .success(let v): home = PracticeSets.Home(v); failed = nil
        case .failure(let e): if home == nil { failed = "\(e)" }
        }
    }

    // MARK: the page

    private func page(_ h: PracticeSets.Home) -> some View {
        GeometryReader { g in
            let wide = g.size.width >= 900
            ScrollView {
                Group {
                    if wide {
                        HStack(alignment: .top, spacing: space.partGap) {
                            main(h).frame(maxWidth: .infinity)
                            side(h).frame(width: 290)
                        }
                        .frame(maxWidth: 1180)
                    } else {
                        VStack(alignment: .leading, spacing: space.partGap) {
                            main(h)
                            side(h)
                        }
                        .frame(maxWidth: 760)
                    }
                }
                .padding(.horizontal, space.colPad)
                .padding(.top, 10).padding(.bottom, 32)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.immediately)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("practise")
    }

    private func main(_ h: PracticeSets.Home) -> some View {
        VStack(alignment: .leading, spacing: space.partGap) {
            if !h.going.isEmpty {
                VStack(spacing: 8) { ForEach(h.going) { s in carryOn(s) } }
            }
            PractiseMaker(home: h, ask: ask, busy: busy, n: $n, pick: $pickKept, level: $levelKept, units: $units, kinds: $kinds) { start(ask) }
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(title: "Start one now")
                quick(h)
            }
            PractiseMap(home: h, units: $units, busy: busy, start: startUnit, browse: browse)
        }
    }

    private func carryOn(_ s: PracticeSets.Line) -> some View {
        Button { open(s.id) } label: {
            HStack(spacing: 12) {
                Image(systemName: "play.fill").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.accent)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Carry on with \(s.title)").font(.nx(.callout, .medium)).foregroundStyle(Kit.ink).lineLimit(1)
                    PractiseBar(parts: [(Theme.accent, Double(s.marked))], of: Double(max(1, s.count))).frame(height: 4)
                }
                Text("\(s.marked) of \(s.count)").font(.nx(.footnote)).foregroundStyle(Kit.muted).monospacedDigit()
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            .kitSurface(Kit.accentWash)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { removeButton(s) }
        .accessibilityIdentifier("practise-carry-on")
    }

    private func quick(_ h: PracticeSets.Home) -> some View {
        let all = PracticeSets.quick(h)
        let columns = Device.isPhone ? 2 : max(2, all.count)
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: columns), spacing: 10) {
            ForEach(all) { q in
                Button { start(q.ask) } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Image(systemName: q.icon).font(.system(size: 17, weight: .medium)).foregroundStyle(Theme.accent).frame(height: 24)
                        Text(q.title).font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink).lineLimit(1).minimumScaleFactor(0.8)
                        Text(q.sub).font(.nx(.caption)).foregroundStyle(Kit.muted).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .kitSurface()
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .hoverEffect(.lift)
                .disabled(busy)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("practise-quick-" + q.id)
            }
        }
    }

    // MARK: beside it

    private func side(_ h: PracticeSets.Home) -> some View {
        VStack(alignment: .leading, spacing: space.partGap - 6) {
            PractiseDays(days: h.days)
            VStack(alignment: .leading, spacing: 4) {
                Text("Your sets").font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink).padding(.bottom, 4)
                if h.past.isEmpty {
                    Text("Each set you finish shows here, with what you got.").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                }
                ForEach(h.past) { s in past(s) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .kitSurface()
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("practise-past")
        }
    }

    private func past(_ s: PracticeSets.Line) -> some View {
        Button { open(s.id) } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(s.title).font(.nx(.callout)).foregroundStyle(Kit.ink).lineLimit(1)
                    Text("\(BankView.when(s.made).capitalizedFirst) · \(BankView.plural(s.marked, "question"))").font(.nx(.caption)).foregroundStyle(Kit.faint).lineLimit(1)
                }
                Spacer(minLength: 6)
                Text("\(PracticeSets.percent(s.got, s.of))%").font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink).monospacedDigit()
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { removeButton(s) }
        .accessibilityIdentifier("practise-set")
    }

    @ViewBuilder private func removeButton(_ s: PracticeSets.Line) -> some View {
        Button(role: .destructive) { remove(s) } label: { Label("Remove this set", systemImage: "trash") }
            .accessibilityIdentifier("set-remove")
    }

    // MARK: what it does

    private func startUnit(_ u: PracticeSets.UnitRow) {
        start(PracticeSets.Ask(n: n, pick: u.count(.fresh) > 0 ? .fresh : .any, units: [u.code]))
    }

    private func start(_ a: PracticeSets.Ask) {
        guard !busy else { return }
        busy = true
        Task { @MainActor in
            if let made = await PracticeRun.make(store, workstreamId, a) { open(made) }
            busy = false
        }
    }

    /// Gone from the list, its marks still in the bank; Undo puts it back.
    private func remove(_ s: PracticeSets.Line) {
        let id = workstreamId, store = store
        Task { @MainActor in
            do {
                let r = try await BankLibrary.shared.practice(store, id, "bankSetRemove", [("set", .string(s.id))])
                let was: JSONValue = r["was"] ?? .null
                store.toast = .init(message: "Removed “\(s.title)”. Its marks stay in the bank.", action: NexusStore.ToastAction(label: "Undo", testId: "set-remove-undo", run: {
                    Task { @MainActor in
                        _ = try? await BankLibrary.shared.practice(store, id, "bankSetRestore", [("set", .string(s.id)), ("was", was)])
                    }
                }))
            } catch {
                store.toast = .init(message: "Couldn't remove it: \(error)")
            }
        }
    }
}

/// What to practise, and Start.
private struct PractiseMaker: View {
    let home: PracticeSets.Home
    let ask: PracticeSets.Ask
    let busy: Bool
    @Binding var n: Int
    @Binding var pick: String
    @Binding var level: String
    @Binding var units: [String]
    @Binding var kinds: [String]
    let start: () -> Void

    var body: some View {
        let fit = PracticeSets.fit(home, ask)
        let count = min(ask.n, fit.count)
        VStack(alignment: .leading, spacing: 16) {
            let rows = Device.isPhone ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14)) : AnyLayout(FlowRow(spacing: 20))
            rows {
                option("How many") {
                    PractiseSwitch(items: [(5, "5"), (10, "10"), (20, "20"), (30, "30")], selection: $n, id: { "practise-n-\($0)" })
                }
                option("Which ones") {
                    PractiseSwitch(items: [("new", "New to me"), ("mistakes", "My mistakes"), ("any", "Any")], selection: $pick, id: { "practise-pick-\($0)" })
                }
                option("How hard") {
                    PractiseSwitch(items: [("", "Any"), ("easy", "Easier"), ("medium", "Medium"), ("hard", "Harder")], selection: $level,
                                   id: { "practise-level-" + ($0.isEmpty ? "any" : $0) })
                }
            }
            if home.kinds.count > 1 {
                option("Kind") {
                    FlowRow(spacing: 6) { ForEach(home.kinds, id: \.key) { k in kind(k) } }
                }
            }
            if !units.isEmpty { picked }
            go(fit: fit, count: count)
        }
        .padding(16)
        .kitSurface()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("practise-make")
    }

    private func option<V: View>(_ title: String, @ViewBuilder _ control: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.nx(.footnote)).foregroundStyle(Kit.muted)
            control()
        }
    }

    private func kind(_ k: PracticeSets.Kind) -> some View {
        let on = kinds.contains(k.key)
        return Button {
            withAnimation(Kit.snap) { if on { kinds.removeAll { $0 == k.key } } else { kinds.append(k.key) } }
        } label: {
            Text(k.label).font(.nx(.footnote, .medium)).lineLimit(1)
                .padding(.horizontal, 12).frame(height: 32)
                .foregroundStyle(on ? Theme.accent : Kit.ink)
                .background(on ? Kit.accentWash : Kit.hover, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("practise-kind-" + k.key)
    }

    /// the units ticked in the map below, each one tap to take off
    private var picked: some View {
        FlowRow(spacing: 6) {
            ForEach(units, id: \.self) { c in
                Button { withAnimation(Kit.snap) { units.removeAll { $0 == c } } } label: {
                    HStack(spacing: 5) {
                        Text(c).monospacedDigit()
                        Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                    }
                    .font(.nx(.footnote, .medium)).foregroundStyle(Theme.accent)
                    .padding(.horizontal, 10).frame(height: 30)
                    .background(Kit.accentWash, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Take \(c) off")
                .accessibilityIdentifier("practise-picked-" + c)
            }
            if units.count > 1 {
                Button("Clear") { withAnimation(Kit.snap) { units = [] } }.buttonStyle(KitButtonStyle(kind: .plain, small: true))
                    .accessibilityIdentifier("practise-units-clear")
            }
        }
    }

    private func go(fit: [PracticeSets.Lite], count: Int) -> some View {
        let line = Device.isPhone ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 14))
        return line {
            Button(action: start) {
                Label(count > 0 ? "Start \(BankView.plural(count, "question"))" : "Start", systemImage: "play.fill")
                    .font(.nx(.body, .semibold))
                    .frame(maxWidth: Device.isPhone ? .infinity : nil).frame(minHeight: 30)
            }
            .mainButton().tint(Theme.accent)
            .disabled(count == 0 || busy)
            .accessibilityIdentifier("practise-start")
            Text(words(fit: fit, count: count)).font(.nx(.footnote)).foregroundStyle(Kit.muted).monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("practise-fit")
        }
    }

    private func words(fit: [PracticeSets.Lite], count: Int) -> String {
        if count > 0 { return "About \(PracticeSets.minutes(fit, count)) min at exam pace · \(fit.count) fit" }
        switch ask.pick {
        case .mistakes: return "No mistakes here: nothing to go back over."
        case .fresh: return "You have tried every one of these. Pick Any to do them again."
        case .any: return "Nothing fits: pick more units or kinds."
        }
    }
}

/// The kit's switch with an id on each choice, and room for four choices on the iPhone's width.
private struct PractiseSwitch<T: Hashable>: View {
    let items: [(T, String)]
    @Binding var selection: T
    let id: (T) -> String
    @Namespace private var lift

    var body: some View {
        HStack(spacing: 2) {
            ForEach(items.indices, id: \.self) { i in
                let value = items[i].0
                let on = value == selection
                Button { withAnimation(Kit.spring) { selection = value } } label: {
                    Text(items[i].1)
                        .font(.nx(.subheadline, on ? .semibold : .regular)).foregroundStyle(on ? Kit.ink : Kit.muted)
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .padding(.horizontal, Device.isPhone ? 6 : 14)
                        .frame(maxWidth: Device.isPhone ? .infinity : nil).frame(height: 32)
                        .background {
                            if on {
                                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Kit.page)
                                    .shadow(color: .black.opacity(0.08), radius: 2, y: 1)
                                    .matchedGeometryEffect(id: "lift", in: lift)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier(id(value))
            }
        }
        .padding(3)
        .background(Kit.hover, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
    }
}

/// How each unit stands, by theme: a tick takes it into the set above, play starts it on its own, a long press has both and Browse.
private struct PractiseMap: View {
    let home: PracticeSets.Home
    @Binding var units: [String]
    let busy: Bool
    let start: (PracticeSets.UnitRow) -> Void
    let browse: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            let line = Device.isPhone ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
            line {
                SectionTitle(title: "By unit")
                Text("\(home.tried) of \(BankView.plural(home.pool.count, "question")) done").font(.nx(.footnote)).foregroundStyle(Kit.muted).monospacedDigit()
                if !Device.isPhone { Spacer(minLength: 0) }
                key
            }
            ForEach(PracticeSets.themes(home)) { t in theme(t) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("practise-map")
    }

    static func colour(_ s: PracticeSets.Standing) -> Color {
        switch s {
        case .right: return Theme.accent
        case .wrong: return Theme.late
        case .later: return Theme.soon
        case .started: return Kit.faint
        case .fresh: return .clear
        }
    }

    private var key: some View {
        HStack(spacing: 12) {
            ForEach([PracticeSets.Standing.right, .wrong, .later], id: \.self) { s in
                HStack(spacing: 5) {
                    Circle().fill(Self.colour(s)).frame(width: 7, height: 7)
                    Text(s.words).font(.nx(.caption)).foregroundStyle(Kit.muted)
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func theme(_ t: PracticeSets.Theme) -> some View {
        let codes = t.units.map(\.code)
        let all = codes.allSatisfy { units.contains($0) }
        return VStack(spacing: 0) {
            Button {
                withAnimation(Kit.snap) {
                    if all { units.removeAll { codes.contains($0) } } else { units += codes.filter { !units.contains($0) } }
                }
            } label: {
                HStack(spacing: 8) {
                    Text(t.name).font(.nx(.footnote, .semibold)).foregroundStyle(Kit.ink).lineLimit(1)
                    Text("\(t.n)").font(.nx(.footnote)).foregroundStyle(Kit.faint).monospacedDigit()
                    Spacer(minLength: 8)
                    Text(all ? "Take off" : "Pick all").font(.nx(.footnote, .medium)).foregroundStyle(Theme.accent)
                }
                .padding(.horizontal, 14).frame(minHeight: 40)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("practise-theme-" + (t.code.isEmpty ? "all" : t.code))
            ForEach(t.units) { u in
                Rectangle().fill(Kit.line).frame(height: 1).padding(.leading, 14)
                row(u)
            }
        }
        .kitSurface()
    }

    private func row(_ u: PracticeSets.UnitRow) -> some View {
        let on = units.contains(u.code)
        return HStack(spacing: 4) {
            Button {
                withAnimation(Kit.snap) { if on { units.removeAll { $0 == u.code } } else { units.append(u.code) } }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: on ? "checkmark.square.fill" : "square")
                        .font(.system(size: 18, weight: .regular)).foregroundStyle(on ? Theme.accent : Kit.faint)
                    if Device.isPhone { narrow(u) } else { wide(u) }
                }
                .padding(.leading, 14).padding(.vertical, 9)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(u.code) \(u.title)")
            .accessibilityValue(u.words)
            .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
            .accessibilityIdentifier("practise-unit-" + u.code)
            Button { start(u) } label: {
                Image(systemName: "play.fill").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.accent)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .hoverEffect(.highlight)
            .disabled(busy)
            .accessibilityLabel("Practise \(u.code)")
            .accessibilityIdentifier("practise-unit-go-" + u.code)
        }
        .padding(.trailing, 4)
        .background(on ? Kit.accentWash.opacity(0.6) : Color.clear)
        .contextMenu {
            Button { start(u) } label: { Label("Practise \(u.code)", systemImage: "play") }
            Button { browse(u.code) } label: { Label("See its questions", systemImage: "list.bullet") }
                .accessibilityIdentifier("practise-browse")
        }
    }

    private func bar(_ u: PracticeSets.UnitRow) -> some View {
        var parts: [(Color, Double)] = []
        for s in [PracticeSets.Standing.right, .wrong, .later, .started] { parts.append((Self.colour(s), Double(u.count(s)))) }
        return PractiseBar(parts: parts, of: Double(max(1, u.n))).frame(height: 6)
    }

    private func count(_ u: PracticeSets.UnitRow) -> some View {
        Text("\(u.tried) / \(u.n)").font(.nx(.footnote)).foregroundStyle(Kit.muted).monospacedDigit()
    }

    private func wide(_ u: PracticeSets.UnitRow) -> some View {
        HStack(spacing: 10) {
            Text(u.code).font(.nx(.footnote, .semibold)).foregroundStyle(Kit.muted).monospacedDigit().frame(width: 48, alignment: .leading)
            Text(u.title).font(.nx(.callout)).foregroundStyle(Kit.ink).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            bar(u).frame(width: 130)
            count(u).frame(width: 62, alignment: .trailing)
        }
    }

    private func narrow(_ u: PracticeSets.UnitRow) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text("\(u.code) \(u.title)").font(.nx(.callout)).foregroundStyle(Kit.ink).lineLimit(1)
                Spacer(minLength: 6)
                count(u)
            }
            bar(u)
        }
    }
}

/// Shares of a whole on one line.
struct PractiseBar: View {
    let parts: [(Color, Double)]
    let of: Double

    var body: some View {
        GeometryReader { g in
            HStack(spacing: 0) {
                ForEach(parts.indices, id: \.self) { i in
                    let share: Double = of > 0 ? min(1, parts[i].1 / of) : 0
                    if share > 0 { Rectangle().fill(parts[i].0).frame(width: g.size.width * CGFloat(share)) }
                }
                Spacer(minLength: 0)
            }
        }
        .background(Kit.selected)
        .clipShape(Capsule())
        .accessibilityHidden(true)
    }
}

/// The last two weeks: how many questions, how much of the marks, and which days.
private struct PractiseDays: View {
    let days: [PracticeSets.Day]

    var body: some View {
        let n = days.reduce(0) { $0 + $1.n }
        let got = days.reduce(0.0) { $0 + $1.got }
        let of = days.reduce(0.0) { $0 + $1.of }
        let top = max(4, days.map(\.n).max() ?? 0)
        VStack(alignment: .leading, spacing: 10) {
            Text("Last two weeks").font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                figure("\(n)", n == 1 ? "question" : "questions")
                if of > 0 { figure("\(PracticeSets.percent(got, of))%", "of the marks").padding(.leading, 8) }
            }
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(days, id: \.day) { d in
                    let share: CGFloat = CGFloat(d.n) / CGFloat(top)
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(d.n > 0 ? Theme.accent : Kit.selected)
                        .frame(maxWidth: .infinity).frame(height: d.n > 0 ? max(6, share * 56) : 3)
                }
            }
            .frame(height: 56, alignment: .bottom)
            if let first = days.first {
                HStack {
                    Text(BankView.when(first.day).capitalizedFirst)
                    Spacer()
                    Text("Today")
                }
                .font(.nx(.caption)).foregroundStyle(Kit.faint)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .kitSurface()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("practise-days")
    }

    private func figure(_ n: String, _ words: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(n).font(.nx(size: 26, .semibold, display: true)).foregroundStyle(Kit.ink).monospacedDigit()
            Text(words).font(.nx(.footnote)).foregroundStyle(Kit.muted)
        }
    }
}
