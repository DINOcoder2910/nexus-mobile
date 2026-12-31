import SwiftUI
import NexusCore

/// Money › In and out › University on the iPad and iPhone (nexus desktop/src/income/University.tsx; backend unimoney.rs through SharedBackend,
/// docs/data-format.md "University money"): the monthly budget first, with one line for what he just spent ("12.50 lunch"), then what
/// each school costs and what pays for the picked one. The schools and their offers are Applications' own, read here and changed
/// there. Every change is one of the laptop's commands, with Undo on the bar. Nothing looks up a price or a rate.
struct UniversityView: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.space) private var space
    @Environment(\.horizontalSizeClass) private var across
    @Binding var side: MoneyView.Side
    /// opened to add spending: the iPhone's box has the cursor at once
    let adding: Bool
    @State private var page: UniMoney.Page?
    @State private var problem: String?
    @State private var width: CGFloat = 0

    private var wide: Bool { width >= 760 && !type.isAccessibilitySize }

    /// the iPhone's page (PhonePage): its parts fold and lie flat
    private var phone: Bool { Device.isPhonePage(across) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: phone ? 4 : space.partGap + 6) {
                MoneySideSwitch(side: $side)
                if let problem { ProblemNote(what: "Couldn’t read University money", details: problem, action: { Task { await load() } }) }
                if let page {
                    UniBudget(page: page, wide: wide, phone: phone, adding: adding, run: run)
                    if wide {
                        HStack(alignment: .top, spacing: 24) {
                            UniSchools(page: page, phone: phone, run: run).frame(maxWidth: .infinity, alignment: .topLeading)
                            UniPays(page: page, phone: phone, run: run).frame(maxWidth: .infinity, alignment: .topLeading)
                        }
                    } else {
                        UniSchools(page: page, phone: phone, run: run)
                        UniPays(page: page, phone: phone, run: run)
                    }
                } else if problem == nil {
                    LoadingNote(what: "Reading your budget", rows: 3)
                }
            }
            .padding(.horizontal, phone ? phoneEdge : space.colPad)
            .padding(.top, 8)
            .padding(.bottom, Device.isPhone ? 90 : 64)
            .frame(maxWidth: 1180, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(Kit.page)
        // reading on puts the keyboard away: left up, it hid half the page, and a menu picked lower down jumped back up to its box
        .scrollDismissesKeyboard(.immediately)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .task(id: store.snapshot.loadedAt) { await load() }
        .task { AppsData.shared.loadDB() }
        .refreshable { await load() }
    }

    private func load() async {
        let folder = store.folder
        do {
            let v = try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("uniMoney", [], folder: folder) }.value
            page = UniMoney.page(v)
            problem = page == nil ? "The answer had no months in it." : nil
        } catch { problem = NexusStore.words(error) }
    }

    /// One of the laptop's commands, with its Undo on the bar; false when it wasn't kept (the bar says why).
    private func run(_ cmd: String, _ args: [(String, JSONValue)]) async -> Bool {
        guard store.snapshot.readOnlyReason == nil else {
            store.toast = .init(message: "The folder is read-only here, so nothing was written.")
            return false
        }
        return await store.changeBuild(cmd, args, file: UniMoney.file)
    }
}

private typealias UniRun = (String, [(String, JSONValue)]) async -> Bool

/// A figure he types in its place: kept on Return or when he leaves it. A figure that can't be read stays, marked, and nothing is saved.
private struct UniFigure: View {
    let value: Double?
    let currency: String
    let hint: String
    let label: String
    let id: String
    let save: (Double?, String) -> Void
    @State private var text = ""
    @FocusState private var typing: Bool

    private var shown: String { value.map { UniMoney.money($0, currency) } ?? "" }
    private var bad: Bool { UniMoney.typed(text, currency) == .bad }

    var body: some View {
        TextField(hint, text: $text)
            .keyboardType(.numbersAndPunctuation)
            .submitLabel(.done)
            .autocorrectionDisabled()
            .multilineTextAlignment(.trailing)
            .monospacedDigit()
            .textFieldStyle(.kit)
            .foregroundStyle(bad ? Theme.late : Kit.ink)
            .focused($typing)
            .onSubmit { typing = false }
            .onChange(of: typing) { _, on in if on { pickAll() } else { keep() } }
            .onChange(of: shown, initial: true) { _, now in if !typing { text = now } }
            .accessibilityLabel(label)
            .accessibilityHint(bad ? "A number, with $ or ₹ in front if you like" : "")
            .accessibilityIdentifier(id)
    }

    /// the old figure is picked as he taps it, so typing puts the new one in its place: a tap at its front left "250" before "300"
    private func pickAll() {
        DispatchQueue.main.async { UIApplication.shared.sendAction(#selector(UIResponder.selectAll(_:)), to: nil, from: nil, for: nil) }
    }

    private func keep() {
        guard text.trimmingCharacters(in: .whitespaces) != shown else { return }
        switch UniMoney.typed(text, currency) {
        case .none: save(nil, currency)
        case .amount(let n, let c): save(n, c)
        case .bad: break
        }
    }
}

/// A dollar amount with its rupees under it, once he has set the rate.
private struct UniSum: View {
    let page: UniMoney.Page
    let usd: Double
    var strong = false
    var body: some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(UniMoney.money(usd)).font(.nx(strong ? .title3 : .callout, strong ? .semibold : .medium)).foregroundStyle(Kit.ink)
            if let r = page.rupees(usd) { Text(r).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
        }
        .monospacedDigit()
        .fixedSize()
    }
}

// MARK: - the month

private struct UniBudget: View {
    @Environment(NexusStore.self) private var store
    let page: UniMoney.Page
    let wide: Bool
    let phone: Bool
    let adding: Bool
    let run: UniRun
    /// the month shown; nil is this one
    @State private var at: String?
    @State private var line = ""
    @State private var yesterday = false
    @State private var saving = false
    @State private var all = false
    @State private var naming = false
    @State private var name = ""
    @State private var changing: UniMoney.Entry?
    @State private var began = false
    @FocusState private var typing: Bool

    private static let few = 8
    private var index: Int { page.months.firstIndex { $0.month == at } ?? 0 }
    private var writable: Bool { store.snapshot.readOnlyReason == nil }
    private var ready: Bool { !saving && !line.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        if page.months.indices.contains(index) {
            let m = page.months[index]
            VStack(alignment: .leading, spacing: 14) {
                head(m)
                if writable { box }
                figures(m)
                if wide {
                    HStack(alignment: .top, spacing: 24) {
                        categories(m).frame(maxWidth: .infinity, alignment: .topLeading)
                        spending(m).frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                } else if phone {
                    PartStack(phone: true, spacing: 0) {
                        PagePart("The budget", page: "university", id: "budget", count: m.lines.isEmpty ? nil : "\(m.lines.count)", startsOpen: true) { EmptyView() } content: { categories(m) }
                        PagePart("Spent", page: "university", id: "spent", count: m.list.isEmpty ? nil : "\(m.list.count)", startsOpen: true) { EmptyView() } content: { spending(m) }
                    }
                } else {
                    categories(m)
                    spending(m)
                }
            }
            .sheet(item: $changing) { e in UniEntrySheet(entry: e, page: page, run: run).environment(store) }
            .alert("A category of your own", isPresented: $naming) {
                TextField("Its name", text: $name)
                Button("Add") { add(category: name.trimmingCharacters(in: .whitespaces)) }
                Button("Cancel", role: .cancel) {}
            }
            .task {
                guard adding, Device.isPhone, !began, writable else { return }
                began = true
                // once the page has settled: a cursor asked for while it slides in is lost
                try? await Task.sleep(for: .milliseconds(450))
                typing = true
            }
        }
    }

    private func head(_ m: UniMoney.Month) -> some View {
        HStack(spacing: 4) {
            Text(m.name).font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink).accessibilityIdentifier("uni-month")
            if page.months.count > 1 {
                step("chevron.left", "The month before", "uni-month-back", index + 1)
                step("chevron.right", "The month after", "uni-month-next", index - 1)
            }
            Spacer(minLength: 8)
            Menu {
                ForEach(page.currency == "USD" || page.currency == "INR" ? ["USD", "INR"] : ["USD", "INR", page.currency], id: \.self) { c in
                    Button { change("uniPlan", [("currency", .string(c))]) } label: { if c == page.currency { Label(Self.word(c), systemImage: "checkmark") } else { Text(Self.word(c)) } }
                }
            } label: {
                Label("In \(Self.word(page.currency))", systemImage: "chevron.down").labelStyle(.titleAndIcon).font(.nx(.subheadline, .medium)).foregroundStyle(Kit.muted).frame(minHeight: 44)
            }
            .disabled(!writable)
            .accessibilityIdentifier("uni-currency")
        }
    }

    private static func word(_ c: String) -> String { c == "USD" ? "dollars" : c == "INR" ? "rupees" : c }

    private func step(_ icon: String, _ words: String, _ id: String, _ to: Int) -> some View {
        Button { if page.months.indices.contains(to) { at = page.months[to].month; all = false } } label: {
            Image(systemName: icon).font(.system(size: 14, weight: .semibold)).foregroundStyle(Kit.muted).frame(width: 40, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!page.months.indices.contains(to))
        .opacity(page.months.indices.contains(to) ? 1 : 0.35)
        .accessibilityLabel(words)
        .accessibilityIdentifier(id)
    }

    /// what he just spent, in one line: the amount and what it was; its category is found from the words
    private var box: some View {
        HStack(spacing: 8) {
            TextField(page.currency == "INR" ? "250 lunch" : "12.50 lunch", text: $line)
                .keyboardType(.numbersAndPunctuation)
                .submitLabel(.done)
                .textFieldStyle(.kit)
                .focused($typing)
                .onSubmit { spend() }
                .accessibilityLabel("What you spent")
                .accessibilityIdentifier("uni-line")
            Button { yesterday.toggle() } label: { Text(yesterday ? "Yesterday" : "Today").frame(minHeight: 28) }
                .softButton()
                .fixedSize()
                .accessibilityHint("Switches between today and yesterday")
                .accessibilityIdentifier("uni-line-day")
            Button { spend() } label: { Text("Add").frame(minHeight: 28) }
                .mainButton()
                .fixedSize()
                .disabled(!ready)
                .accessibilityIdentifier("uni-line-add")
        }
        .frame(maxWidth: 620)
    }

    private func spend() {
        guard ready else { return }
        var args: [(String, JSONValue)] = [("line", .string(line.trimmingCharacters(in: .whitespaces)))]
        if yesterday { args.append(("date", .string(Days.add(store.today, -1)))) }
        saving = true
        typing = false
        Task {
            // words it can't read stay in the box, and the bar says how to write them
            if await run("uniSpend", args) { line = ""; yesterday = false; at = nil }
            saving = false
        }
    }

    private func figures(_ m: UniMoney.Month) -> some View {
        let h = UniMoney.headline(m, page.currency), detail = UniMoney.detail(m, page.currency)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(h.figure).font(.nx(.largeTitle, .semibold)).monospacedDigit().foregroundStyle(h.over ? Theme.late : Kit.ink)
                    .lineLimit(1).minimumScaleFactor(0.6).layoutPriority(1)
                Text(h.words).font(.nx(.callout)).foregroundStyle(Kit.muted)
            }
            .fixedSize(horizontal: false, vertical: true)
            if !detail.isEmpty { Text(detail).font(.nx(.subheadline)).foregroundStyle(Kit.muted).monospacedDigit().fixedSize(horizontal: false, vertical: true) }
            if let un = UniMoney.uncounted(UniMoney.money(m.uncounted), rate: page.rate) {
                Text(un).font(.nx(.footnote)).foregroundStyle(Theme.soon).fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("uni-sums")
    }

    /// between a card's edge and its words: the iPhone's rows have no card
    private var edge: CGFloat { phone ? 0 : 14 }

    // MARK: categories

    private func categories(_ m: UniMoney.Month) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if m.lines.isEmpty { Text("Nothing was spent in \(m.name).").font(.nx(.callout)).foregroundStyle(Kit.muted).padding(.horizontal, edge).padding(.vertical, 14) }
            ForEach(Array(m.lines.enumerated()), id: \.element.id) { i, c in
                if i > 0 { Kit.line.frame(height: 1) }
                category(c, m)
            }
            if m.now && writable {
                Kit.line.frame(height: 1)
                Menu {
                    ForEach(page.suggest) { c in Button(c.name) { add(category: c.id) } }
                    Divider()
                    Button("Another name…") { name = ""; naming = true }
                } label: {
                    Label("Add a category", systemImage: "plus").font(.nx(.subheadline, .medium)).foregroundStyle(Kit.muted)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                }
                .padding(.horizontal, edge)
                .accessibilityIdentifier("uni-cat-add")
            }
        }
        .cardOffPhone(phone)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("uni-cats")
    }

    private func category(_ c: UniMoney.Line, _ m: UniMoney.Month) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(c.name).font(.nx(.callout, .medium)).foregroundStyle(Kit.ink).lineLimit(2).layoutPriority(1)
                Spacer(minLength: 4)
                Text(UniMoney.money(c.spent, page.currency) + (c.budgeted && writable ? " of" : "")).font(.nx(.callout)).monospacedDigit().foregroundStyle(Kit.muted).fixedSize()
                    .accessibilityIdentifier("uni-spent-\(c.id)")
                if c.budgeted && writable {
                    UniFigure(value: c.plan, currency: c.plan == nil ? page.currency : c.currency, hint: "a month", label: "Planned for \(c.name) a month", id: "uni-plan-\(c.id)") { n, cur in
                        change("uniBudget", [("category", .string(c.id)), ("amount", n.map { .number($0) } ?? .null)] + (n == nil ? [] : [("currency", .string(cur))]))
                    }
                    .frame(width: 104)
                    Menu {
                        Button("Take it off the budget", role: .destructive) { change("uniBudget", [("category", .string(c.id)), ("gone", .bool(true))]) }
                    } label: {
                        Image(systemName: "ellipsis").font(.system(size: 14, weight: .medium)).foregroundStyle(Kit.muted).frame(width: 32, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel("More for \(c.name)")
                } else if m.now {
                    Text("not planned").font(.nx(.footnote)).foregroundStyle(Kit.faint)
                }
            }
            if let share = c.share {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Kit.hover)
                        Capsule().fill(c.over ? Theme.late : Theme.accent).frame(width: max(share > 0 ? 4 : 0, g.size.width * share))
                    }
                }
                .frame(height: 4)
                .accessibilityElement()
                .accessibilityLabel("\(UniMoney.money(abs(c.left ?? 0), page.currency)) \(c.over ? "over" : "left")")
            }
        }
        .padding(.leading, edge).padding(.trailing, phone ? 0 : 8).padding(.vertical, 8)
        .frame(minHeight: 52)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("uni-cat-\(c.id)")
    }

    private func add(category: String) {
        guard !category.isEmpty else { return }
        change("uniBudget", [("category", .string(category))])
    }
    private func change(_ cmd: String, _ args: [(String, JSONValue)]) { Task { _ = await run(cmd, args) } }

    // MARK: the list

    private func spending(_ m: UniMoney.Month) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if m.list.isEmpty {
                Text("Type what you spend, like “12.50 lunch”. It finds the category, and what you earn from side income joins the list by itself.")
                    .font(.nx(.callout)).foregroundStyle(Kit.muted).padding(.horizontal, edge).padding(.vertical, 14)
            }
            ForEach(Array(m.list.prefix(all ? m.list.count : Self.few).enumerated()), id: \.offset) { i, e in
                if i > 0 { Kit.line.frame(height: 1) }
                entry(e)
            }
            if m.list.count > Self.few {
                Button(all ? "Show fewer" : "Show all \(m.list.count)") { withAnimation(Kit.snap) { all.toggle() } }
                    .font(.nx(.subheadline, .medium)).foregroundStyle(Kit.muted).padding(.horizontal, edge).frame(minHeight: 44)
                    .accessibilityIdentifier("uni-list-all")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardOffPhone(phone)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("uni-list")
    }

    @ViewBuilder private func entry(_ e: UniMoney.Entry) -> some View {
        if e.earned || !writable {
            entryRow(e).accessibilityElement(children: .combine).accessibilityIdentifier(e.earned ? "uni-earned" : "uni-entry")
        } else {
            Button { changing = e } label: { entryRow(e) }
                .buttonStyle(.plain)
                .contextMenu { Button("Take it away", systemImage: "trash", role: .destructive) { change("uniSpend", [("id", .string(e.id)), ("gone", .bool(true))]) } }
                .accessibilityElement(children: .combine)
                .accessibilityHint("Opens it to change or take away")
                .accessibilityIdentifier("uni-entry")
        }
    }

    private func entryRow(_ e: UniMoney.Entry) -> some View {
        let kind = e.earned ? "Earned" : page.name(of: e.category)
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(e.what.isEmpty ? (e.earned ? "Side income" : kind) : e.what).font(.nx(.callout)).foregroundStyle(Kit.ink).lineLimit(2)
                Text("\(UniMoney.day(e.date, today: store.today)), \(kind)").font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
            Spacer(minLength: 8)
            Text((e.earned ? "+" : "") + UniMoney.money(e.amount, e.currency)).font(.nx(.callout, .semibold)).foregroundStyle(e.earned ? Theme.accent : Kit.ink).monospacedDigit().fixedSize()
        }
        .padding(.horizontal, edge).padding(.vertical, 8)
        .frame(minHeight: 52)
        .contentShape(Rectangle())
    }
}

/// Something he spent, changed or taken away.
private struct UniEntrySheet: View {
    @Environment(\.dismiss) private var dismiss
    let entry: UniMoney.Entry
    let page: UniMoney.Page
    let run: UniRun
    @State private var what: String
    @State private var amount: String
    @State private var category: String
    @State private var day: Date
    @State private var saving = false

    init(entry: UniMoney.Entry, page: UniMoney.Page, run: @escaping UniRun) {
        self.entry = entry; self.page = page; self.run = run
        _what = State(initialValue: entry.what)
        _amount = State(initialValue: UniMoney.money(entry.amount, entry.currency))
        _category = State(initialValue: entry.category.isEmpty ? "other" : entry.category)
        _day = State(initialValue: Days.date(entry.date) ?? Date())
    }

    private var typed: (Double, String)? {
        if case .amount(let n, let c) = UniMoney.typed(amount, entry.currency), n > 0 { return (n, c) }
        return nil
    }
    /// the categories, with this entry's own even when it is on no list any more
    private var choices: [UniMoney.Category] {
        page.all.contains { $0.id == category } ? page.all : page.all + [UniMoney.Category(id: category, name: page.name(of: category))]
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("What") { TextField("Lunch", text: $what).multilineTextAlignment(.trailing).accessibilityIdentifier("uni-e-what") }
                    LabeledContent("Amount") { TextField("12.50", text: $amount).keyboardType(.numbersAndPunctuation).multilineTextAlignment(.trailing).accessibilityIdentifier("uni-e-amount") }
                    Picker("Category", selection: $category) { ForEach(choices) { Text($0.name).tag($0.id) } }.accessibilityIdentifier("uni-e-category")
                    DatePicker("Day", selection: $day, displayedComponents: .date)
                } footer: { if typed == nil { Text("The amount is a number above 0, with $ or ₹ in front if you like.") } }
                Section { Button("Take it away", role: .destructive) { send([("gone", .bool(true))]) }.accessibilityIdentifier("uni-e-gone") }
            }
            .navigationTitle("Change what you spent")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.disabled(typed == nil || saving).accessibilityIdentifier("uni-e-save") }
            }
        }
        .presentationDetents([.height(500), .large])   // (tall enough for Take it away, which .medium hid on the iPad)
    }

    private func save() {
        guard let (n, cur) = typed else { return }
        send([("what", .string(what)), ("amount", .number(n)), ("currency", .string(cur)), ("category", .string(category)), ("date", .string(Self.iso(day)))])
    }
    /// the day as the calendar shows it (Days.iso would put the small hours on the day before)
    private static func iso(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 2000, c.month ?? 1, c.day ?? 1)
    }
    private func send(_ args: [(String, JSONValue)]) {
        saving = true
        Task {
            if await run("uniSpend", [("id", .string(entry.id))] + args) { dismiss() }
            saving = false
        }
    }
}

// MARK: - the schools

private struct UniSchools: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.pushPage) private var pushPage
    @Environment(\.openURL) private var openURL
    let page: UniMoney.Page
    let phone: Bool
    let run: UniRun
    @State private var all = false

    var body: some View {
        // (read so the page draws again once the universities are in)
        let _ = AppsData.shared.dbVersion
        let db = AppsData.shared.db
        let (offers, waiting) = UniMoney.schools(AppsData.shared.model(store).schools)
        VStack(alignment: .leading, spacing: phone ? 0 : 12) {
            PagePart("What each school costs", page: "university", id: "schools", startsOpen: true, gap: 12) { CourseHead(title: "What each school costs") } content: {
            UniRate(page: page, run: run)
            if offers.isEmpty && waiting.isEmpty {
                Text("The schools you apply to show here with what they cost. Add them in Applications.").font(.nx(.callout)).foregroundStyle(Kit.muted)
            }
            if !offers.isEmpty {
                card(offers) { offer($0, cheapest: offers) }.accessibilityIdentifier("uni-offers")
                note("Loans and work-study are never taken off the cost: a loan is paid back, and work-study is earned.")
            }
            if !waiting.isEmpty {
                note((offers.isEmpty ? "No offers yet." : "Still to hear from.") + " The full cost and any grants come with each aid letter. Until then, this is the tuition each school publishes.")
                card(Array(waiting.prefix(all ? waiting.count : 6))) { school($0, db) }.accessibilityIdentifier("uni-waiting")
                if waiting.count > 6 {
                    Button(all ? "Show fewer" : "Show all \(waiting.count)") { withAnimation(Kit.snap) { all.toggle() } }
                        .font(.nx(.subheadline, .medium)).foregroundStyle(Kit.muted).frame(minHeight: 36)
                }
                note("Out-of-state tuition from the US College Scorecard, without housing or food. This year’s can be higher.")
            }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("uni-schools")
    }

    private func note(_ words: String) -> some View { Text(words).font(.nx(.footnote)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true) }

    private func card<Row: View>(_ list: [School], @ViewBuilder _ row: @escaping (School) -> Row) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(list.enumerated()), id: \.element.id) { i, s in
                if i > 0 { Kit.line.frame(height: 1) }
                row(s).padding(.horizontal, phone ? 0 : 14).padding(.vertical, 10)
            }
        }
        .cardOffPhone(phone)
        .accessibilityElement(children: .contain)
    }

    private func offer(_ s: School, cheapest among: [School]) -> some View {
        let o = AppsResults.offer(s.raw)
        let nets = among.compactMap { AppsResults.offer($0.raw)?.net }
        let best = nets.count > 1 && o?.net != nil && o?.net == nets.min()
        return Button { pushPage?(.school(s.id)) } label: {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(s.short).font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink)
                    if UniMoney.isGoing(s) { Text("You’re going here").font(.nx(.footnote, .medium)).foregroundStyle(Theme.accent) }
                    ForEach(facts(o), id: \.self) { note($0) }
                }
                Spacer(minLength: 8)
                if let net = o?.net {
                    VStack(alignment: .trailing, spacing: 2) {
                        UniSum(page: page, usd: net, strong: true)
                        Text(best ? "a year, the lowest" : "a year").font(.nx(.footnote)).foregroundStyle(best ? Theme.accent : Kit.muted)
                    }
                } else {
                    Text(o == nil ? "Add its offer" : "Add its cost").font(.nx(.subheadline, .medium)).foregroundStyle(Theme.accent)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the school")
        .accessibilityIdentifier("uni-offer-\(s.id)")
    }

    /// what is behind a net cost, a line each
    private func facts(_ o: AppsResults.Offer?) -> [String] {
        guard let o else { return [] }
        var out: [String] = []
        if let c = o.cost {
            out.append("Costs \(UniMoney.money(c))" + (o.grants.map { ", less \(UniMoney.money($0)) in grants and scholarships" } ?? ", no grants said"))
        } else if let g = o.grants {
            out.append("\(UniMoney.money(g)) in grants and scholarships")
        }
        if let n = o.net { out.append("\(UniMoney.money(n * Double(page.pays.years))) over \(page.pays.years) years") }
        let beside = [o.loans.map { "loans \(UniMoney.money($0))" }, o.work.map { "work-study \(UniMoney.money($0))" }].compactMap { $0 }
        if !beside.isEmpty { out.append("Also offered: " + beside.joined(separator: ", ")) }
        return out
    }

    private func school(_ s: School, _ db: UniDB?) -> some View {
        let u = Unis.link(s, db).u
        return HStack(alignment: .center, spacing: 10) {
            Button { pushPage?(.school(s.id)) } label: {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s.short).font(.nx(.callout, .medium)).foregroundStyle(Kit.ink)
                        Text(UniMoney.answer(s)).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                    }
                    Spacer(minLength: 8)
                    if let t = u?.tout { UniSum(page: page, usd: t) } else if db != nil { Text("not known").font(.nx(.footnote)).foregroundStyle(Kit.faint) }
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("uni-school-\(s.id)")
            if let link = u?.npcUrl.flatMap({ URL(string: $0.contains("://") ? $0 : "https://\($0)") }) {
                Button { openURL(link) } label: { Image(systemName: "arrow.up.right.square").font(.system(size: 16)).foregroundStyle(Theme.accent).frame(width: 36, height: 44).contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Work out the cost of \(s.short) on its own website")
            }
        }
    }
}

/// One rate, set by hand: dollars then show rupees under them.
private struct UniRate: View {
    let page: UniMoney.Page
    let run: UniRun
    var body: some View {
        HStack(spacing: 8) {
            Text("$1 is").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            UniFigure(value: page.rate, currency: "INR", hint: "₹", label: "Rupees to a dollar", id: "uni-rate") { n, _ in
                Task { _ = await run("uniPlan", [("rate", n.map { .number($0) } ?? .null)]) }
            }
            .frame(width: 104)
            Text(page.rate == nil ? "to see rupees too" : page.rateDay.map { "set \(Apps.short($0))" } ?? "").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
        }
        .accessibilityElement(children: .contain)
        .accessibilityHint("Set by hand. Nexus never looks it up.")
    }
}

// MARK: - what pays

private struct UniPays: View {
    @Environment(NexusStore.self) private var store
    let page: UniMoney.Page
    let phone: Bool
    let run: UniRun

    private var p: UniMoney.Pays { page.pays }
    private func change(_ args: [(String, JSONValue)]) { Task { _ = await run("uniPlan", args) } }

    var body: some View {
        let writable = store.snapshot.readOnlyReason == nil
        VStack(alignment: .leading, spacing: phone ? 0 : 12) {
            PagePart("What pays for it", page: "university", id: "pays", startsOpen: true, gap: 12) { CourseHead(title: "What pays for it") } content: {
            FlowRow(spacing: 8) { schoolMenu; yearsMenu }.disabled(!writable)
            VStack(alignment: .leading, spacing: 0) {
                if p.school != nil {
                    row("Cost", p.cost == nil ? "Comes with its offer" : "A year", p.cost, none: "not known yet").accessibilityIdentifier("uni-cost")
                    rule
                    if p.cost != nil {
                        row("Grants and scholarships", "In the offer", p.grants.map { -$0 }, none: "none said")
                        rule
                        row("Net cost", nil, p.net, none: "", strong: true)
                        rule
                    }
                }
                ForEach(p.sources) { s in
                    source(s, writable)
                    rule
                }
                total
            }
            .cardOffPhone(phone)
            if let l = p.loans, l > 0 {
                Text("Loans of \(UniMoney.money(l)) a year are in the offer. They aren’t counted here, because they are paid back.").font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
            if let un = UniMoney.uncounted(p.uncounted, rate: page.rate) {
                Text(un).font(.nx(.footnote)).foregroundStyle(Theme.soon).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("uni-uncounted")
            }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("uni-pays")
    }

    private var edge: CGFloat { phone ? 0 : 14 }
    private var rule: some View { Kit.line.frame(height: 1) }

    @ViewBuilder private var schoolMenu: some View {
        if p.going, let s = p.school {
            Text("For \(s.name), where you’re going").font(.nx(.subheadline)).foregroundStyle(Kit.muted).frame(minHeight: 36)
        } else {
            let (offers, waiting) = UniMoney.schools(AppsData.shared.model(store).schools)
            Menu {
                ForEach(offers + waiting) { s in Button(s.short) { change([("school", .string(s.id))]) } }
                if p.school != nil {
                    Divider()
                    Button("No school yet") { change([("school", .null)]) }
                }
            } label: { pick(p.school.map { "For \($0.name)" } ?? "Pick a school") }
                .accessibilityIdentifier("uni-school-pick")
        }
    }

    private var yearsMenu: some View {
        Menu {
            ForEach(Array(Set([3, 4, 5, p.years])).sorted(), id: \.self) { y in Button("\(y) years") { change([("years", .number(Double(y)))]) } }
        } label: { pick("Over \(p.years) years") }
            .accessibilityIdentifier("uni-years")
    }

    private func pick(_ words: String) -> some View {
        HStack(spacing: 6) {
            Text(words)
            Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold)).foregroundStyle(Kit.muted)
        }
        .font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink)
        .padding(.horizontal, 12).frame(minHeight: 36)
        .background(Kit.hover, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
    }

    private func words(_ title: String, _ hint: String?, strong: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.nx(.callout, strong ? .semibold : .medium)).foregroundStyle(Kit.ink)
            if let hint { Text(hint).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func row(_ title: String, _ hint: String?, _ year: Double?, none: String, strong: Bool = false) -> some View {
        HStack(spacing: 10) {
            words(title, hint, strong: strong)
            Spacer(minLength: 8)
            if let year { UniSum(page: page, usd: year, strong: strong) } else { Text(none).font(.nx(.footnote)).foregroundStyle(Kit.faint) }
        }
        .padding(.horizontal, edge).padding(.vertical, 10)
        .frame(minHeight: 48)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func source(_ s: UniMoney.Source, _ writable: Bool) -> some View {
        if s.own && writable {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    words(s.name, s.hint)
                    // only when a year isn't what he typed: savings shared out, or rupees turned
                    if let y = s.year, y != s.amount || s.currency != "USD" { Text("\(UniMoney.money(y)) a year").font(.nx(.footnote, .medium)).foregroundStyle(Kit.ink).monospacedDigit() }
                }
                Spacer(minLength: 8)
                UniFigure(value: s.amount, currency: s.currency, hint: "$ or ₹", label: "\(s.name), \(s.id == "savings" ? "in all" : "a year")", id: "uni-\(s.id)") { n, cur in
                    change([(s.id, n.map { .object([("amount", .number($0)), ("currency", .string(cur))]) } ?? .null)])
                }
                .frame(width: 124)
            }
            .padding(.horizontal, edge).padding(.vertical, 8)
        } else {
            row(s.name, s.hint, s.year.flatMap { $0 > 0 ? $0 : nil }, none: "").accessibilityIdentifier("uni-\(s.id)")
        }
    }

    private var total: some View {
        let left = p.left != nil
        let more = (p.over ?? 0) > 0
        let sum = left ? (more ? p.over ?? 0 : p.left ?? 0) : p.paid
        let hint: String? = left ? (more ? "A year" : "A year, \(UniMoney.money(sum * Double(p.years))) over \(p.years) years") : p.school.map { "What is left shows once \($0.name) says what it costs" } ?? "A year"
        return row(left ? (more ? "More than it costs, by" : "Left to find") : "Covered so far", hint, sum, none: "", strong: true)
            .accessibilityIdentifier("uni-left")
    }
}
