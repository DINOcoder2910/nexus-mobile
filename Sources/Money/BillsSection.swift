import SwiftUI
import NexusCore

/// Money › In and out › Invoices: what is to come in, each quote and invoice with where it stands (NexusCore Bills has the order and the
/// words), who said yes and has no quote yet, the settled ones behind Show all, and Your details at the end. + starts a quote or an
/// invoice. MoneyView opens a bill's page over it (`desk.open`).
struct BillsSection: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.space) private var space
    @Binding var side: MoneyView.Side
    let desk: BillsDesk
    let slim: Bool
    @State private var all = false

    private var canWrite: Bool { store.snapshot.readOnlyReason == nil }

    var body: some View {
        List {
            Section { MoneySideSwitch(side: $side).bareRow() }
            if let problem = desk.problem { Section { ProblemNote(what: problem, action: { Task { await desk.load(store) } }).bareRow() } }
            if let p = desk.page {
                if p.broken == nil { sections(p) }
            } else if desk.problem == nil {
                Section { LoadingNote(what: "Reading your invoices", rows: 4).bareRow() }
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(space.partGap)
        .scrollContentBackground(.hidden)
        .background(Kit.page)
        .contentMargins(.bottom, slim ? PhonePlus.room : 0, for: .scrollContent)
        .accessibilityIdentifier("bills-list")
        .task(id: store.snapshot.loadedAt) { await desk.load(store) }
        .refreshable { await desk.load(store) }
        .toolbar {
            if canWrite && desk.page != nil && desk.page?.broken == nil {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        ForEach(Bills.Kind.allCases, id: \.self) { k in
                            Button { desk.start(k, store: store) } label: { Label(k.word, systemImage: icon(k)) }.accessibilityIdentifier("bill-new-\(k.rawValue)")
                        }
                    } label: { Image(systemName: "plus") }
                        .accessibilityLabel("New quote or invoice")
                        .accessibilityIdentifier("bill-new")
                }
            }
        }
        .modifier(BillsOver(desk: desk))
    }

    private func icon(_ k: Bills.Kind) -> String { k == .quote ? "doc.plaintext" : "doc.text" }

    @ViewBuilder private func sections(_ p: Bills.Page) -> some View {
        let list = Bills.rows(p.bills)
        if let h = Bills.headline(p) {
            Section {
                VStack(alignment: .leading, spacing: 2) {
                    Text(h.sum).font(.nx(.largeTitle, .semibold)).foregroundStyle(Kit.ink).monospacedDigit()
                    Text(h.says).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                }
                .padding(.horizontal, 16)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Bills.facts(p) ?? "")
                .accessibilityIdentifier("bills-facts")
                .bareRow()
            }
        }
        if p.bills.isEmpty { Section { empty } }
        if !list.open.isEmpty || !list.settled.isEmpty {
            Section {
                ForEach(list.open) { row($0) }
                if all { ForEach(list.settled) { row($0) } }
                if !list.settled.isEmpty {
                    Button(all ? "Show fewer" : "Show all \(p.bills.count)") { withAnimation(Kit.snap) { all.toggle() } }
                        .font(.nx(.subheadline, .medium)).foregroundStyle(Kit.muted)
                        .accessibilityIdentifier("bills-all")
                }
            }
        }
        if canWrite && !p.ready.isEmpty { Section { ForEach(p.ready) { ready($0) } } header: { SectionTitle(title: "Ready for a quote", count: p.ready.count) } }
        if canWrite { Section { details(p) } }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("When someone says yes, make their quote or invoice here and send the PDF yourself.").font(.nx(.callout)).foregroundStyle(Kit.muted)
                .fixedSize(horizontal: false, vertical: true)
            if canWrite {
                HStack(spacing: 10) {
                    ForEach(Bills.Kind.allCases, id: \.self) { k in
                        Button { desk.start(k, store: store) } label: { Label(k.word, systemImage: icon(k)).frame(minHeight: 28) }
                            .softButton()
                            .accessibilityIdentifier("bills-empty-\(k.rawValue)")
                    }
                }
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("bills-empty")
    }

    /// who is paid, as every bill prints it
    private func details(_ p: Bills.Page) -> some View {
        Button { desk.problem = nil; desk.sheet = .details(asked: false, then: nil) } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Your details").font(.nx(.callout)).foregroundStyle(Kit.ink)
                    Text(p.from.name.isEmpty ? "Who is paid isn't filled in yet" : "\(p.from.name), printed on every one").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                arrow
            }
            .frame(minHeight: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("bills-details")
    }

    private var arrow: some View { Image(systemName: "chevron.right").font(.nx(.caption, .medium)).foregroundStyle(Kit.faint).accessibilityHidden(true) }

    private func row(_ b: Bills.Bill) -> some View {
        let small = type.isAccessibilitySize
        let layout = small ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 10))
        return Button { desk.open = BillLink(id: b.id) } label: {
            HStack(spacing: 10) {
                layout {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(b.who.isEmpty ? "No name yet" : b.who).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink)
                        Text(Self.about(b)).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(2)
                    }
                    .multilineTextAlignment(.leading)
                    if !small { Spacer(minLength: 8) }
                    VStack(alignment: small ? .leading : .trailing, spacing: 2) {
                        Text(Bills.shown(b)).font(.nx(.callout, .semibold)).monospacedDigit().foregroundStyle(b.status == "void" ? Kit.muted : Kit.ink)
                        Text(Bills.status(b, today: store.today)).font(.nx(.footnote)).foregroundStyle(Self.tone(b)).multilineTextAlignment(small ? .leading : .trailing)
                    }
                }
                if small { Spacer(minLength: 0) }
                arrow
            }
            .frame(minHeight: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("bill-row")
    }

    /// "INV-004, Website": its number and what it is for
    static func about(_ b: Bills.Bill) -> String {
        let what = b.title.isEmpty ? b.items.first?.what ?? "" : b.title
        return [b.number, what].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    static func tone(_ b: Bills.Bill) -> Color { b.status == "overdue" ? Theme.late : Kit.muted }

    private func ready(_ r: Bills.Ready) -> some View {
        Button { Task { await desk.start(r, store: store) } } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(r.who).font(.nx(.callout)).foregroundStyle(Kit.ink)
                    if !r.said.isEmpty { Text(r.said).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(2) }
                }
                Spacer(minLength: 8)
                Text("Make a quote").font(.nx(.subheadline, .medium)).foregroundStyle(Theme.accent)
            }
            .frame(minHeight: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(desk.busy != nil)
        .accessibilityIdentifier("bill-ready")
    }
}
