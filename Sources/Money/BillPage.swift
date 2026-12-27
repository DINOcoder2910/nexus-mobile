import SwiftUI
import NexusCore

/// One quote or invoice: who it is for, what it comes to, where it stands and its next step as the one green button; the PDF to look
/// at and share; what was paid on it. Everything used less is in ⋯. A quote's invoice opens in its place, so Back is always Money.
struct BillPage: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var type
    @State private var id: String
    @State private var desk = BillsDesk()
    @State private var width: CGFloat = 0

    init(id: String) { _id = State(initialValue: id) }

    private var bill: Bills.Bill? { desk.bill(id) }
    private var canWrite: Bool { store.snapshot.readOnlyReason == nil }
    private func money(_ n: Decimal, _ b: Bills.Bill) -> String { Bills.money(n, b.currency) }

    var body: some View {
        page
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .navigationTitle(bill.map { "\($0.kind.word) \($0.number)" } ?? "Invoice")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { if let b = bill, canWrite { ToolBarItems(own: { EmptyView() }, claude: { EmptyView() }, main: { EmptyView() }, more: { menu(b) }) } }
            .task(id: store.snapshot.loadedAt) { await desk.load(store) }
            .modifier(BillsOver(desk: desk))
    }

    private var page: some View {
        List {
            if let problem = desk.problem { ProblemNote(what: problem, id: "bill-problem").bareRow() }
            if let b = bill {
                Section { top(b) }
                Section { sums(b) } header: { SectionTitle(title: "What it is for") }
                if b.pdf != nil || noPay(b) { Section { pdf(b) } header: { SectionTitle(title: "PDF") } }
                if !b.payments.isEmpty { Section { ForEach(b.payments) { payment($0, b) } } header: { SectionTitle(title: "What came in") } }
                about(b)
            } else if !desk.loaded {
                LoadingNote(what: "Opening it", rows: 3).bareRow()
            } else if desk.problem == nil {
                EmptyNote(title: "This one is gone", detail: "It was removed here or on another device.", icon: "doc.text").bareRow()
            }
        }
        .listStyle(.insetGrouped)
        .contentMargins(.horizontal, max(16, (width - 760) / 2), for: .scrollContent)
        .refreshable { await desk.load(store) }
    }

    // MARK: where it stands, and what is next

    private func top(_ b: Bills.Bill) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(b.who.isEmpty ? "No name yet" : b.who).font(.nx(.title2, .semibold)).foregroundStyle(Kit.ink)
                if !b.title.isEmpty { Text(b.title).font(.nx(.callout)).foregroundStyle(Kit.muted) }
                Text(Bills.shown(b)).font(.nx(.title, .bold)).monospacedDigit().foregroundStyle(b.status == "void" ? Kit.muted : Kit.ink)
                    .accessibilityIdentifier("bill-amount")
                FlowRow(spacing: 10) {
                    Text(Bills.status(b, today: store.today)).font(.nx(.subheadline, .medium)).foregroundStyle(b.status == "overdue" ? Theme.late : Kit.ink)
                        .accessibilityIdentifier("bill-status")
                    Text(days(b)).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                }
            }
            .accessibilityElement(children: .contain)
            if let busy = desk.busy { LoadingNote(what: busy) } else if canWrite { next(b) }
        }
        .padding(.vertical, 8)
    }

    private func days(_ b: Bills.Bill) -> String {
        var words = "Dated \(Bills.day(b.date, today: store.today))"
        if !b.due.isEmpty { words += b.kind == .quote ? ", stands until \(Bills.day(b.due, today: store.today))" : ", to pay by \(Bills.day(b.due, today: store.today))" }
        return words
    }

    @ViewBuilder private func next(_ b: Bills.Bill) -> some View {
        let stacked = type.isAccessibilitySize || width < 420
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        layout {
            if let step = Bills.step(b) {
                Button { Task { await go(step, b) } } label: { Label(step.word, systemImage: icon(step)).frame(minHeight: 30) }
                    .mainButton()
                    .accessibilityIdentifier("bill-main")
                if step == .answer {
                    Button { mark(b, "declined") } label: { Text("They said no").frame(minHeight: 30) }.softButton().accessibilityIdentifier("bill-no")
                }
            }
            if b.state == "draft" {
                Button { change(b) } label: { Label("Change", systemImage: "pencil").frame(minHeight: 30) }.softButton().accessibilityIdentifier("bill-change")
            }
            if b.status == "invoiced", let made = desk.page?.bills.first(where: { $0.quote == b.id && $0.state != "void" }) {
                Button { id = made.id } label: { Label("Open \(made.number)", systemImage: "doc.text").frame(minHeight: 30) }.softButton().accessibilityIdentifier("bill-made")
            }
        }
    }

    private func icon(_ s: Bills.Step) -> String {
        switch s {
        case .makePdf: return "doc.badge.plus"
        case .markSent: return "paperplane"
        case .answer: return "hand.thumbsup"
        case .invoice: return "doc.text"
        case .paid: return "tray.and.arrow.down"
        }
    }

    private func go(_ s: Bills.Step, _ b: Bills.Bill) async {
        desk.problem = nil
        switch s {
        case .makePdf: await desk.makePdf(b, store: store)
        case .markSent: await desk.run("billMark", [("id", .string(b.id)), ("state", .string("sent"))], store: store)
        case .answer: await desk.run("billMark", [("id", .string(b.id)), ("state", .string("accepted"))], store: store)
        case .invoice:
            if let made = await desk.run("billInvoice", [("id", .string(b.id))], store: store)?["bill"]?.string { id = made }
        case .paid: desk.sheet = .paid(b)
        }
    }

    private func mark(_ b: Bills.Bill, _ state: String) {
        desk.problem = nil
        Task { await desk.run("billMark", [("id", .string(b.id)), ("state", .string(state))], store: store) }
    }

    private func change(_ b: Bills.Bill) {
        desk.problem = nil
        desk.sheet = .edit(BillDraft(b, point: BillsDesk.point))
    }

    @ViewBuilder private func menu(_ b: Bills.Bill) -> some View {
        Button { desk.problem = nil; desk.sheet = .words(b) } label: { Label("Words for the email", systemImage: "envelope") }.accessibilityIdentifier("bill-words")
        if b.state == "draft" { Button { change(b) } label: { Label("Change", systemImage: "pencil") } }
        Button { desk.sheet = .details(asked: false, then: nil) } label: { Label("Your details", systemImage: "person.text.rectangle") }
        if Bills.canReopen(b) { Button { mark(b, "draft") } label: { Label("Put back to draft", systemImage: "arrow.uturn.backward") }.accessibilityIdentifier("bill-draft") }
        if Bills.canVoid(b) { Button { mark(b, "void") } label: { Label("Void", systemImage: "nosign") }.accessibilityIdentifier("bill-void") }
        if b.state == "draft" {
            Button(role: .destructive) {
                Task { if await desk.run("billRemove", [("id", .string(b.id))], store: store) != nil { dismiss() } }
            } label: { Label("Remove draft", systemImage: "trash") }
            .accessibilityIdentifier("bill-remove")
        }
    }

    // MARK: the bill

    @ViewBuilder private func sums(_ b: Bills.Bill) -> some View {
        if b.items.isEmpty { Text("Nothing on it yet.").font(.nx(.callout)).foregroundStyle(Kit.muted) }
        ForEach(Array(b.items.enumerated()), id: \.offset) { _, x in
            line(x.what.isEmpty ? "No name yet" : x.what, money(Bills.rounded(x.qty * x.price, b.currency), b),
                 under: x.qty == 1 ? nil : "\(Bills.field(x.qty, point: BillsDesk.point)) at \(money(x.price, b))")
        }
        if b.off > 0 { line("Discount", money(-b.off, b)) }
        if b.taxed > 0 { line("\(b.taxLabel.isEmpty ? "Tax" : b.taxLabel) \(Bills.field(b.taxPercent, point: BillsDesk.point))%", money(b.taxed, b)) }
        if b.items.count > 1 || b.off > 0 || b.taxed > 0 || b.paid > 0 { line("Total", money(b.total, b), strong: true) }
        if b.paid > 0 {
            line("Paid", money(b.paid, b))
            line("Left to pay", money(b.left, b), strong: true)
        }
    }

    private func line(_ what: String, _ amount: String, under: String? = nil, strong: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(what).font(.nx(.callout, strong ? .semibold : .regular)).foregroundStyle(Kit.ink)
                if let under { Text(under).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            }
            Spacer(minLength: 8)
            Text(amount).font(.nx(.callout, strong ? .semibold : .regular)).monospacedDigit().foregroundStyle(Kit.ink)
        }
        .accessibilityElement(children: .combine)
    }

    /// an invoice still to be paid with no way on it to pay
    private func noPay(_ b: Bills.Bill) -> Bool {
        canWrite && b.kind == .invoice && b.left > 0 && b.state != "void" && b.payLink.isEmpty && desk.page?.canBePaid(in: b.currency) == false
    }

    @ViewBuilder private func pdf(_ b: Bills.Bill) -> some View {
        if let words = desk.missing[b.id] { ProblemNote(what: words, id: "bill-missing").bareRow() }
        if b.pdf != nil {
            // (one that is older than the bill is made again on the way)
            action("Look at the PDF", b.pdfOld ? "It changed since, so it is made again" : nil, "doc.richtext", id: "bill-look") { await desk.lookAt(b, store: store) }
            action("Share the PDF", nil, "square.and.arrow.up", id: "bill-share") { await desk.share(b, store: store) }
        }
        if noPay(b) {
            action("Add a way to be paid", "Nothing on it says how to pay you yet", "creditcard", id: "bill-nopay") { desk.sheet = .details(asked: false, then: nil) }
        }
    }

    private func action(_ name: String, _ under: String?, _ icon: String, id: String, _ go: @escaping () async -> Void) -> some View {
        Button { desk.problem = nil; Task { await go() } } label: {
            HStack(spacing: 10) {
                Image(systemName: icon).foregroundStyle(Theme.accent).frame(width: 26).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(.nx(.callout, .medium)).foregroundStyle(Kit.ink)
                    if let under { Text(under).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: 36)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(desk.busy != nil)
        .accessibilityIdentifier(id)
    }

    private func payment(_ p: Bills.Payment, _ b: Bills.Bill) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(Bills.day(p.day, today: store.today)).font(.nx(.callout)).foregroundStyle(Kit.ink)
                if p.fee > 0 { Text("\(money(p.fee, b)) of it kept as a fee").font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            }
            Spacer(minLength: 8)
            Text(money(p.amount, b)).font(.nx(.callout, .semibold)).monospacedDigit().foregroundStyle(Kit.ink)
            if canWrite {
                Button { Task { await desk.run("billUnpaid", [("id", .string(b.id)), ("payment", .string(p.id))], store: store) } } label: {
                    Image(systemName: "xmark").font(.nx(.caption, .medium)).foregroundStyle(Kit.faint).frame(width: 36, height: 40).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Take off \(money(p.amount, b))")
                .accessibilityIdentifier("bill-unpaid")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("bill-payment")
    }

    @ViewBuilder private func about(_ b: Bills.Bill) -> some View {
        let to = [b.to.company, b.to.name, b.to.email, b.to.address].filter { !$0.isEmpty }
        if !to.isEmpty {
            Section { Text(to.joined(separator: "\n")).font(.nx(.callout)).foregroundStyle(Kit.ink).textSelection(.enabled) } header: { SectionTitle(title: "Who it is for") }
        }
        if !b.note.isEmpty || !b.payLink.isEmpty {
            Section {
                if !b.note.isEmpty { Text(b.note).font(.nx(.callout)).foregroundStyle(Kit.ink) }
                if !b.payLink.isEmpty { Text(b.payLink).font(.nx(.callout)).foregroundStyle(Kit.muted).textSelection(.enabled) }
            } header: { SectionTitle(title: "Also on it") }
        }
        if !b.quote.isEmpty, let q = desk.bill(b.quote) {
            Section { action("Made from \(q.number)", nil, "doc.plaintext", id: "bill-quote") { id = q.id } }
        }
    }
}
