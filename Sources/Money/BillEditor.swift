import SwiftUI
import NexusCore

/// Writing a quote or an invoice: who it is for, what, how much (each line and the total worked out as he types, NexusCore BillDraft),
/// its days and what else is printed. Save keeps it as a draft; what is still wrong is said at the foot.
struct BillEditor: View {
    let desk: BillsDesk
    let was: BillDraft
    @State private var draft: BillDraft
    @State private var ownCode: Bool
    @State private var tried = false
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    init(desk: BillsDesk, draft: BillDraft) {
        self.desk = desk
        was = draft
        _draft = State(initialValue: draft)
        _ownCode = State(initialValue: !Bills.currencies.contains(draft.currency))
    }

    private var quote: Bool { draft.kind == .quote }
    private var taxed: Bool { desk.page?.from.taxId.isEmpty == false || !draft.taxPercent.isEmpty }

    var body: some View {
        NavigationStack {
            Form {
                if draft.id == nil { kind }
                who
                items
                money
                days
                rest
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(draft.id == nil ? "New \(draft.kind.word.lowercased())" : "Change \(draft.kind.word.lowercased())")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { bar }
            .safeAreaInset(edge: .bottom) { foot }
        }
        .interactiveDismissDisabled(draft != was)
    }

    @ToolbarContentBuilder private var bar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.accessibilityIdentifier("bill-cancel") }
        ToolbarItem(placement: .confirmationAction) {
            Button("Save") { Task { await save() } }.disabled(desk.busy != nil || draft == was && draft.id != nil).accessibilityIdentifier("bill-save")
        }
    }

    @ViewBuilder private var foot: some View {
        if tried, let words = draft.problem ?? desk.problem {
            ProblemNote(what: words, id: "bill-edit-problem").padding(.horizontal, 16).padding(.bottom, 8)
        }
    }

    private func save() async {
        tried = true
        desk.problem = nil
        guard draft.problem == nil else { return }
        guard let id = await desk.run("billSave", draft.args(was: was), store: store)?["bill"]?.string else { return }
        // a new one opens once this sheet is gone
        if draft.id == nil { desk.after = { [desk] in desk.open = BillLink(id: id) } }
        dismiss()
    }

    private var kind: some View {
        Section {
            Picker("Kind", selection: Binding(get: { draft.kind }, set: turn)) { ForEach(Bills.Kind.allCases, id: \.self) { Text($0.word).tag($0) } }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("bill-kind")
        }
    }

    /// the other kind has its own usual days, unless he chose a day
    private func turn(_ k: Bills.Kind) {
        let usual = BillDraft(new: draft.kind, desk.page, today: draft.date, point: BillsDesk.point).due
        if draft.due == usual { draft.due = BillDraft(new: k, desk.page, today: draft.date, point: BillsDesk.point).due }
        draft.kind = k
    }

    private var who: some View {
        Section("Who it is for") {
            BillField(name: "Company", text: $draft.to.company, id: "bill-company")
            BillField(name: "Name", text: $draft.to.name, id: "bill-name")
            BillField(name: "Email", text: $draft.to.email, id: "bill-email", keys: .emailAddress)
            BillField(name: "Address", text: $draft.to.address, id: "bill-address", many: true)
        }
    }

    private var items: some View {
        Section {
            BillField(name: "Title", text: $draft.title, id: "bill-title", hint: "Website for the shop")
            ForEach($draft.lines) { $l in item($l) }
            Button { withAnimation(Kit.snap) { draft.addLine() } } label: { Label("Add a line", systemImage: "plus").frame(minHeight: 32) }
                .accessibilityIdentifier("bill-line-add")
        } header: { Text("What it is for") }
    }

    private func item(_ l: Binding<BillDraft.Line>) -> some View {
        let x = l.wrappedValue
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 6) {
                BillField(name: "What", text: l.what, id: "bill-item-what", many: true)
                if draft.lines.count > 1 {
                    Button { withAnimation(Kit.snap) { draft.removeLine(x.id) } } label: {
                        Image(systemName: "xmark").font(.nx(.caption, .medium)).foregroundStyle(Kit.faint).frame(width: 40, height: 40).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(x.what.isEmpty ? "Take this line off" : "Take off \(x.what)")
                    .accessibilityIdentifier("bill-item-remove")
                }
            }
            HStack(alignment: .bottom, spacing: 12) {
                BillField(name: "How many", text: l.qty, id: "bill-item-qty", keys: .decimalPad)
                BillField(name: "Price", text: l.price, id: "bill-item-price", hint: "0", keys: .decimalPad)
                if let worth = draft.worth(x) {
                    Text(Bills.money(worth, draft.currency)).font(.nx(.callout, .semibold)).monospacedDigit().foregroundStyle(Kit.ink).padding(.bottom, 5)
                        .accessibilityLabel("Comes to \(Bills.money(worth, draft.currency))")
                }
            }
        }
    }

    // MARK: money

    @ViewBuilder private var money: some View {
        Section {
            Picker("Currency", selection: Binding(get: { ownCode ? "other" : draft.currency }, set: pick)) {
                ForEach(Bills.currencies, id: \.self) { Text($0).tag($0) }
                Text("Another").tag("other")
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("bill-currency")
            if ownCode {
                BillField(name: "Its three letters", text: Binding(get: { draft.currency }, set: { draft.currency = String($0.uppercased().prefix(3)) }), id: "bill-code", hint: "CHF")
            }
            BillField(name: "Discount", text: $draft.discount, id: "bill-discount", hint: "None", keys: .decimalPad)
            if taxed {
                BillField(name: "Tax, percent", text: $draft.taxPercent, id: "bill-tax", hint: "None", keys: .decimalPad)
                if !draft.taxPercent.isEmpty { BillField(name: "What the tax is called", text: $draft.taxLabel, id: "bill-tax-label", hint: "GST") }
            }
        } header: { Text("Money") }
        Section { totals }
    }

    private func pick(_ code: String) {
        ownCode = code == "other"
        draft.currency = ownCode ? "" : code
    }

    @ViewBuilder private var totals: some View {
        let s = draft.sums
        if s.off > 0 || s.taxed > 0 {
            sum("Before that", s.sub)
            if s.off > 0 { sum("Discount", -s.off) }
            if s.taxed > 0 { sum(draft.taxLabel.isEmpty ? "Tax" : draft.taxLabel, s.taxed) }
        }
        sum("Total", s.total, strong: true).accessibilityIdentifier("bill-total")
    }

    private func sum(_ name: String, _ n: Decimal, strong: Bool = false) -> some View {
        HStack {
            Text(name)
            Spacer(minLength: 8)
            Text(Bills.money(n, draft.currency)).monospacedDigit()
        }
        .font(.nx(strong ? .headline : .callout, strong ? .semibold : .regular))
        .foregroundStyle(strong ? Kit.ink : Kit.muted)
        .accessibilityElement(children: .combine)
    }

    // MARK: days

    private static let presets = [7, 14, 30]
    /// days between the two, 0 for none, -1 for any other
    private var gap: Int {
        if draft.due.isEmpty { return 0 }
        let n = Days.between(draft.date, draft.due)
        return Self.presets.contains(n) ? n : -1
    }

    private var days: some View {
        Section {
            DatePicker("Date", selection: BillDay.of($draft.date) { was in
                // the day to pay by keeps its distance
                if !draft.due.isEmpty { draft.due = Days.add(draft.date, Days.between(was, draft.due)) }
            }, displayedComponents: .date)
            .accessibilityIdentifier("bill-date")
            Picker(quote ? "Stands for" : "To pay within", selection: Binding(get: { gap }, set: { n in
                if n == 0 { draft.due = "" } else if n > 0 { draft.due = Days.add(draft.date, n) } else if draft.due.isEmpty { draft.due = Days.add(draft.date, 14) }
            })) {
                ForEach(Self.presets, id: \.self) { Text("\($0) days").tag($0) }
                if gap == -1 { Text("Until the day below").tag(-1) }
                Text("No last day").tag(0)
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("bill-days")
            if !draft.due.isEmpty {
                DatePicker(quote ? "Stands until" : "To pay by", selection: BillDay.of($draft.due), displayedComponents: .date).accessibilityIdentifier("bill-due")
            }
        } header: { Text("Days") }
    }

    private var rest: some View {
        Section {
            BillField(name: "Note", text: $draft.note, id: "bill-note", hint: "Thank you", many: true)
            BillField(name: "Payment link for this one", text: $draft.payLink, id: "bill-link", hint: "https://", keys: .URL)
        } header: { Text("Also printed on it") }
    }
}

/// A day of the file ("2026-12-27") for a date picker.
@MainActor
enum BillDay {
    static func of(_ iso: Binding<String>, then: @escaping (String) -> Void = { _ in }) -> Binding<Date> {
        Binding(get: { Days.date(iso.wrappedValue) ?? Date() }, set: { d in
            let was = iso.wrappedValue
            iso.wrappedValue = Days.iso(d)
            then(was)
        })
    }
}
