import SwiftUI
import NexusCore

/// Invoices on Money: what is to come in, each quote and invoice with where it stands (NexusCore Bills has the order and the words),
/// who said yes and has no quote yet, and the settled ones behind Show all.
struct BillsSection: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dynamicTypeSize) private var type
    let desk: BillsDesk
    @State private var all = false

    private var canWrite: Bool { store.snapshot.readOnlyReason == nil }

    var body: some View {
        if desk.lacks {
            // a UI test asks this, to tell an older core from a section that went missing
            if TestHooks.billsSample { Text("This core has no invoices").font(.nx(.footnote)).foregroundStyle(Kit.muted).accessibilityIdentifier("bills-not-here") }
        } else if desk.loaded {
            Section { rows } header: { head }
        }
    }

    private var head: some View {
        HStack(spacing: 4) {
            SectionTitle(title: "Invoices").accessibilityIdentifier("bills-section")
            Spacer(minLength: 8)
            if canWrite && desk.page?.broken == nil && desk.page != nil {
                Menu {
                    ForEach(Bills.Kind.allCases, id: \.self) { k in
                        Button { desk.start(k, store: store) } label: { Label(k.word, systemImage: icon(k)) }.accessibilityIdentifier("bill-new-\(k.rawValue)")
                    }
                } label: {
                    Label("New", systemImage: "plus").font(.nx(.subheadline, .medium)).frame(minHeight: 44).padding(.horizontal, 8).contentShape(Rectangle())
                }
                .textCase(nil)
                .accessibilityLabel("New quote or invoice")
                .accessibilityIdentifier("bill-new")
                Menu {
                    Button { desk.sheet = .details(asked: false, then: nil) } label: { Label("Your details", systemImage: "person.text.rectangle") }
                        .accessibilityIdentifier("bills-details")
                } label: {
                    Image(systemName: "ellipsis").font(.nx(.body, .medium)).foregroundStyle(Kit.muted).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("More for invoices")
                .accessibilityIdentifier("bills-more")
            }
        }
    }

    private func icon(_ k: Bills.Kind) -> String { k == .quote ? "doc.plaintext" : "doc.text" }

    @ViewBuilder private var rows: some View {
        if let problem = desk.problem {
            ProblemNote(what: problem, action: { Task { await desk.load(store) } }).bareRow()
        }
        if let p = desk.page, p.broken == nil {
            let list = Bills.rows(p.bills)
            if let facts = Bills.facts(p) { Text(facts).font(.nx(.subheadline)).foregroundStyle(p.overdue.isEmpty ? Kit.muted : Kit.ink).accessibilityIdentifier("bills-facts") }
            if p.bills.isEmpty { empty }
            ForEach(list.open) { row($0) }
            if canWrite { ForEach(p.ready) { ready($0) } }
            if all { ForEach(list.settled) { row($0) } }
            if !list.settled.isEmpty {
                Button(all ? "Show fewer" : "Show all \(p.bills.count)") { withAnimation(Kit.snap) { all.toggle() } }
                    .font(.nx(.subheadline, .medium)).foregroundStyle(Kit.muted)
                    .accessibilityIdentifier("bills-all")
            }
        }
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

    private func row(_ b: Bills.Bill) -> some View {
        let small = type.isAccessibilitySize
        let layout = small ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 10))
        return NavigationLink {
            BillPage(id: b.id)
        } label: {
            layout {
                VStack(alignment: .leading, spacing: 2) {
                    Text(b.who.isEmpty ? "No name yet" : b.who).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink)
                    Text(Self.about(b)).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(2)
                }
                if !small { Spacer(minLength: 8) }
                VStack(alignment: small ? .leading : .trailing, spacing: 2) {
                    Text(Bills.shown(b)).font(.nx(.callout, .semibold)).monospacedDigit().foregroundStyle(b.status == "void" ? Kit.muted : Kit.ink)
                    Text(Bills.status(b, today: store.today)).font(.nx(.footnote)).foregroundStyle(Self.tone(b)).multilineTextAlignment(small ? .leading : .trailing)
                }
            }
        }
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
