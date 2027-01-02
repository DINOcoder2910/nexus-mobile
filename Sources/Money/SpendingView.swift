import SwiftUI
import UIKit
import NexusCore

/// Money › In and out › Spending on the iPad and iPhone (nexus desktop/src/income/Spending.tsx; backend spending.rs and unimoney.rs,
/// docs/data-format.md "Spending and trips"): a line or a receipt's photo logs what he spent, and a month or a trip shows where it
/// went, in the home currency. It is University's one list of spending, all of it. A receipt is read on this device (TravelReader), and
/// nothing of it is logged before he presses Add. All counting is the backend's.
struct SpendingView: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.space) private var space
    @Environment(\.horizontalSizeClass) private var across
    @Binding var side: MoneyView.Side
    /// the month shown, which University's page has too; nil is this one
    @Binding var month: String?

    enum By: Hashable { case month, trip }
    @State private var by: By = .month
    @State private var trip: String?
    @State private var page: Spending.Page?
    @State private var problem: String?
    @State private var width: CGFloat = 0
    @State private var all = false
    // the line
    @State private var line = ""
    @State private var read: Spending.Reading?
    @State private var readFor = ""
    @State private var saving = false
    @FocusState private var typing: Bool
    // what is open over it
    @State private var draft: SpendDraft?
    @State private var tripOpen: TripOpen?
    @State private var photo: PhotoOpen?

    private struct TripOpen: Identifiable { let id = UUID(); var trip: Spending.Trip? }
    private struct PhotoOpen: Identifiable { let id: String }

    private static let few = 12
    private var wide: Bool { width >= 760 && !type.isAccessibilitySize }
    private var phone: Bool { Device.isPhonePage(across) }
    private var edge: CGFloat { phone ? 0 : 14 }
    private var writable: Bool { store.snapshot.readOnlyReason == nil }
    private var words: String { line.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var ready: Bool { !saving && !words.isEmpty }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: phone ? 14 : space.partGap) {
                MoneySideSwitch(side: $side)
                if let problem { ProblemNote(what: "Couldn’t read your spending", details: problem, action: { Task { await load() } }) }
                if let page {
                    if writable { box }
                    shown(page)
                    links
                } else if problem == nil {
                    LoadingNote(what: "Reading your spending", rows: 4)
                }
            }
            .padding(.horizontal, phone ? phoneEdge : space.colPad)
            .padding(.top, 8)
            .padding(.bottom, Device.isPhone ? 90 : 64)
            .frame(maxWidth: 1180, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(Kit.page)
        .scrollDismissesKeyboard(.immediately)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .task(id: "\(store.snapshot.loadedAt)|\(by == .month ? month ?? "" : "trip " + (trip ?? ""))") { await load() }
        .task(id: line) { await readLine() }
        .refreshable { await load() }
        .modifier(SpendOver(draft: $draft, page: page))
        .sheet(item: $tripOpen) { t in
            TripSheet(trip: t.trip, currencies: Spending.currencies(t.trip?.currency ?? "", page)) { id in
                trip = id
                by = .trip
            }
            .environment(store)
        }
        .fullScreenCover(item: $photo) { p in ReceiptPage(picture: nil, path: p.id).environment(store) }
    }

    private func load() async {
        let folder = store.folder
        var args: [(String, JSONValue)] = []
        if by == .trip, let t = trip ?? firstTrip { args = [("trip", .string(t))] } else if let month { args = [("month", .string(month))] }
        do {
            let asked = args
            let v = try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("spending", asked, folder: folder) }.value
            if Task.isCancelled { return }
            page = Spending.page(v)
            problem = page == nil ? "The answer had no months in it." : nil
        } catch {
            // a trip taken away (here with Undo, or on another device): the first one instead
            if by == .trip, trip != nil { trip = nil } else { problem = NexusStore.words(error) }
        }
    }

    /// the trip he is on, else the newest
    private var firstTrip: String? { page.flatMap { p in (p.trips.first { $0.now } ?? p.trips.first)?.id } }

    // MARK: the line

    private var box: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                TextField("lunch 1200 yen", text: $line)
                    .submitLabel(.done)
                    .textFieldStyle(.kit)
                    .autocorrectionDisabled()
                    .focused($typing)
                    .onSubmit { spend() }
                    .accessibilityLabel("What you spent")
                    .accessibilityIdentifier("spend-line")
                Button { spend() } label: { Text("Add").frame(minHeight: 30) }
                    .mainButton()
                    .fixedSize()
                    .disabled(!ready)
                    .accessibilityIdentifier("spend-add")
            }
            if let read, readFor == words, !words.isEmpty {
                Text(Spending.words(read)).font(.nx(.callout, .medium)).foregroundStyle(Kit.ink).monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("spend-reading")
            } else if readFor == words, !words.isEmpty {
                Text("Add what it cost, like “lunch 1200 yen”.").font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
            ReceiptButtons { draft = SpendDraft(picture: $0, today: store.today) }
        }
        .frame(maxWidth: 620, alignment: .leading)
    }

    private func readLine() async {
        let asked = words
        guard !asked.isEmpty else { read = nil; readFor = ""; return }
        try? await Task.sleep(for: .milliseconds(120))
        if Task.isCancelled { return }
        let r = await SpendIn.read(.line, asked, store)
        if Task.isCancelled { return }
        read = r
        readFor = asked
    }

    private func spend() {
        guard ready else { return }
        saving = true
        typing = false
        let asked = words
        Task {
            // words it can't read stay in the box, and the bar says how to write them
            if await SpendIn.run("uniSpend", [("line", .string(asked))] + SpendIn.always(), store) != nil {
                line = ""
                if by == .month { month = nil }
            }
            saving = false
        }
    }

    // MARK: a month or a trip

    @ViewBuilder private func shown(_ p: Spending.Page) -> some View {
        KitSwitch(items: [(By.month, "Month"), (By.trip, "Trip")], selection: Binding(get: { by }, set: { by = $0; all = false }), tight: false)
            .fixedSize()
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("spend-by")
        if by == .month {
            if let m = p.months.first(where: { $0.month == (p.month ?? month) }) ?? p.months.first {
                monthHead(m, p)
                sums(m.sum, detail: Spending.detail(m.sum, home: p.home), p)
                parts(m.sum, p, empty: "Nothing was spent in \(m.name).")
            }
        } else if let t = p.trips.first(where: { $0.id == (p.trip ?? trip) }) ?? p.trips.first {
            tripHead(t, p)
            sums(t.sum, detail: Spending.detail(t.sum, day: t.day, home: p.home), p)
            // (until this trip's own list has come, the month's isn't shown as the trip's)
            if p.trip == t.id { parts(t.sum, p, empty: "Nothing was spent on \(t.name) yet.") } else { LoadingNote(what: "Reading the trip", rows: 3) }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                Text("Give a trip its days, and what you spend on them is added up here by itself.").font(.nx(.callout)).foregroundStyle(Kit.muted)
                if writable { newTrip }
            }
        }
    }

    private var newTrip: some View {
        Button { tripOpen = TripOpen() } label: { Label("Add a trip", systemImage: "plus").frame(minHeight: 30) }
            .softButton()
            .accessibilityIdentifier("trip-add")
    }

    private func monthHead(_ m: Spending.Month, _ p: Spending.Page) -> some View {
        let at: Int = p.months.firstIndex { $0.month == m.month } ?? 0
        return HStack(spacing: 4) {
            Text(m.name).font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink).accessibilityIdentifier("spend-month")
            if p.months.count > 1 {
                step("chevron.left", "The month before", "spend-month-back", at + 1, p)
                step("chevron.right", "The month after", "spend-month-next", at - 1, p)
            }
            Spacer(minLength: 0)
        }
    }

    private func step(_ icon: String, _ words: String, _ id: String, _ to: Int, _ p: Spending.Page) -> some View {
        let there = p.months.indices.contains(to)
        return Button { if there { month = p.months[to].month; all = false } } label: {
            Image(systemName: icon).font(.system(size: 14, weight: .semibold)).foregroundStyle(Kit.muted).frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!there)
        .opacity(there ? 1 : 0.35)
        .accessibilityLabel(words)
        .accessibilityIdentifier(id)
    }

    private func tripHead(_ t: Spending.Trip, _ p: Spending.Page) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Menu {
                    Picker("Trip", selection: Binding(get: { t.id }, set: { trip = $0; all = false })) { ForEach(p.trips) { Text($0.name).tag($0.id) } }
                    if writable {
                        Divider()
                        Button("Add a trip", systemImage: "plus") { tripOpen = TripOpen() }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(t.name).font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink).lineLimit(1)
                        Image(systemName: "chevron.down").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.muted)
                    }
                    .frame(minHeight: 44).contentShape(Rectangle())
                }
                .accessibilityIdentifier("spend-trip")
                Spacer(minLength: 0)
                if writable {
                    Button("Edit") { tripOpen = TripOpen(trip: t) }
                        .font(.nx(.subheadline, .medium)).foregroundStyle(Kit.muted).frame(minWidth: 44, minHeight: 44)
                        .accessibilityLabel("Edit the trip")
                        .accessibilityIdentifier("trip-edit")
                }
            }
            Text(Spending.when(t)).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
        }
    }

    private func sums(_ s: Spending.Sum, detail: String, _ p: Spending.Page) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(Spending.money(s.total, p.home)).font(.nx(.largeTitle, .semibold)).monospacedDigit().foregroundStyle(Kit.ink).lineLimit(1).minimumScaleFactor(0.6)
            Text(detail).font(.nx(.subheadline)).foregroundStyle(Kit.muted).monospacedDigit()
            if let un = Spending.uncounted(s) {
                Text(un).font(.nx(.footnote)).foregroundStyle(Theme.soon).fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("spend-sums")
    }

    @ViewBuilder private func parts(_ s: Spending.Sum, _ p: Spending.Page, empty: String) -> some View {
        if p.list.isEmpty {
            Text(empty).font(.nx(.callout)).foregroundStyle(Kit.muted)
        } else if wide {
            HStack(alignment: .top, spacing: 24) {
                bars(s, p).frame(maxWidth: 420, alignment: .topLeading)
                list(p).frame(maxWidth: .infinity, alignment: .topLeading)
            }
        } else if phone {
            PartStack(phone: true, spacing: 0) {
                PagePart("Where it went", page: "spending", id: "cats", count: s.cats.isEmpty ? nil : "\(s.cats.count)", startsOpen: true) { EmptyView() } content: { bars(s, p) }
                PagePart("Spent", page: "spending", id: "list", count: "\(p.list.count)", startsOpen: true) { EmptyView() } content: { list(p) }
            }
        } else {
            bars(s, p)
            list(p)
        }
    }

    private func bars(_ s: Spending.Sum, _ p: Spending.Page) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(s.cats) { c in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text(c.name).font(.nx(.callout)).foregroundStyle(Kit.ink).lineLimit(2)
                        Spacer(minLength: 8)
                        Text(Spending.money(c.total, p.home)).font(.nx(.callout)).monospacedDigit().foregroundStyle(Kit.muted).fixedSize()
                    }
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Kit.hover)
                            Capsule().fill(Theme.accent).frame(width: max(c.share > 0 ? 4 : 0, g.size.width * c.share))
                        }
                    }
                    .frame(height: 6)
                }
                .padding(.horizontal, edge).padding(.vertical, 9)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("spend-cat-\(c.id)")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardOffPhone(phone)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("spend-cats")
    }

    // MARK: the list

    private func list(_ p: Spending.Page) -> some View {
        let some: [Spending.Entry] = all ? p.list : Array(p.list.prefix(Self.few))
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Spending.days(some)) { d in
                Text(UniMoney.day(d.date, today: store.today)).font(.nx(.footnote, .semibold)).foregroundStyle(Kit.muted)
                    .padding(.horizontal, edge).padding(.top, 14).padding(.bottom, 2)
                    .accessibilityAddTraits(.isHeader)
                ForEach(d.entries) { e in
                    if e.id != d.entries.first?.id { Kit.line.frame(height: 1) }
                    row(e, p)
                }
            }
            if p.list.count > Self.few {
                Button(all ? "Show fewer" : "Show all \(p.list.count)") { withAnimation(Kit.snap) { all.toggle() } }
                    .font(.nx(.subheadline, .medium)).foregroundStyle(Kit.muted).padding(.horizontal, edge).frame(minHeight: 44)
                    .accessibilityIdentifier("spend-list-all")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardOffPhone(phone)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("spend-list")
    }

    private func row(_ e: Spending.Entry, _ p: Spending.Page) -> some View {
        HStack(spacing: 12) {
            if let path = e.photo {
                Button { photo = PhotoOpen(id: path) } label: { TestLogPhoto(path: path, side: 44).contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("The receipt")
                    .accessibilityIdentifier("spend-thumb")
            }
            Button { if writable { draft = SpendDraft(e) } } label: { entryWords(e, p) }
                .buttonStyle(.plain)
                .contextMenu {
                    if writable {
                        Button("Take it away", systemImage: "trash", role: .destructive) {
                            Task { await SpendIn.run("uniSpend", [("id", .string(e.id)), ("gone", .bool(true))], store) }
                        }
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityHint(writable ? "Opens it to change or take away" : "")
                .accessibilityIdentifier("spend-entry")
        }
        .padding(.horizontal, edge)
        .frame(minHeight: 56)
    }

    private func entryWords(_ e: Spending.Entry, _ p: Spending.Page) -> some View {
        let under: String = by == .month && e.tripName != nil ? "\(e.categoryName), \(e.tripName ?? "")" : e.categoryName
        let away = e.currency != p.home
        let worth: String? = !away ? nil : e.worth.map { Spending.money($0.amount, $0.currency) } ?? (e.counted ? nil : "not counted")
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(e.what.isEmpty ? e.categoryName : Spending.title(e.what)).font(.nx(.callout)).foregroundStyle(Kit.ink).lineLimit(2)
                Text(under).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(Spending.money(e.amount, e.currency)).font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink)
                if let worth { Text(worth).font(.nx(.footnote)).foregroundStyle(e.worth == nil ? Theme.soon : Kit.muted) }
            }
            .monospacedDigit()
            .fixedSize()
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }

    /// the two pages that belong with it
    private var links: some View {
        VStack(alignment: .leading, spacing: 0) {
            link("Subscriptions are in What I pay for", "spend-to-paying") { side = .paying }
            link("The month’s budget is in University", "spend-to-university") {
                if by == .trip { month = nil }
                side = .university
            }
        }
    }
    private func link(_ words: String, _ id: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            HStack(spacing: 6) {
                Text(words)
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
            }
            .font(.nx(.subheadline)).foregroundStyle(Kit.muted).frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }
}

/// The form over Spending (apart from the body, whose chain is long enough).
private struct SpendOver: ViewModifier {
    @Environment(NexusStore.self) private var store
    @Binding var draft: SpendDraft?
    let page: Spending.Page?

    func body(content: Content) -> some View {
        content.sheet(item: $draft) { d in
            SpendSheet(start: d, categories: page?.categories ?? [], trips: page?.trips ?? [], currencies: Spending.currencies(d.currency, page)).environment(store)
        }
    }
}
