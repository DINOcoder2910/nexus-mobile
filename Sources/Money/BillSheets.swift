import SwiftUI
import UIKit
import NexusCore

/// Money came in: how much (all that is left, filled in), what PayPal or Razorpay kept, and the day. It logs the earning too.
struct BillPaidSheet: View {
    let desk: BillsDesk
    let bill: Bills.Bill
    @State private var amount: String
    @State private var fee = ""
    @State private var day = ""
    @State private var problem: String?
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    init(desk: BillsDesk, bill: Bills.Bill) {
        self.desk = desk
        self.bill = bill
        _amount = State(initialValue: Bills.field(bill.left, point: BillsDesk.point))
    }

    var body: some View {
        NavigationStack {
            Form {
                if let problem { ProblemNote(what: problem, id: "bill-paid-problem").bareRow() }
                Section {
                    BillField(name: "How much, in \(bill.currency)", text: $amount, id: "bill-paid-amount", keys: .decimalPad)
                    BillField(name: "Fee kept by PayPal or Razorpay", text: $fee, id: "bill-paid-fee", hint: "None", keys: .decimalPad)
                    DatePicker("Day", selection: BillDay.of($day), displayedComponents: .date).accessibilityIdentifier("bill-paid-day")
                } footer: { Text("\(Bills.money(bill.left, bill.currency)) is left on \(bill.number). It goes into Money in too, less the fee.") }
            }
            .navigationTitle("Money came in")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { Task { await save() } }.disabled(desk.busy != nil).accessibilityIdentifier("bill-paid-save") }
            }
        }
        .presentationDetents([.height(500), .large])   // (.medium hid the foot on the iPad)
        .onAppear { if day.isEmpty { day = store.today } }
    }

    private func save() async {
        guard let n = Bills.typed(amount, point: BillsDesk.point), n > 0 else { problem = "Type how much came in, like 500."; return }
        let kept = fee.trimmingCharacters(in: .whitespaces).isEmpty ? 0 : Bills.typed(fee, point: BillsDesk.point)
        guard let kept else { problem = "The fee is an amount, like 20."; return }
        if n > bill.left { problem = "Only \(Bills.money(bill.left, bill.currency)) is left on it."; return }
        if kept > n { problem = "The fee is more than what came in."; return }
        var args: [(String, JSONValue)] = [("id", .string(bill.id)), ("amount", Bills.json(n)), ("day", .string(day))]
        if kept > 0 { args.append(("fee", Bills.json(kept))) }
        if await desk.run("billPaid", args, store: store) != nil { dismiss() } else { problem = desk.problem }
    }
}

/// Words for the email, to copy: he sends it himself. A fresh one, a reminder once it is late, thanks once it is paid.
struct BillWordsSheet: View {
    let desk: BillsDesk
    let bill: Bills.Bill
    @State private var mail: (to: String, subject: String, body: String)?
    @State private var problem: String?
    @State private var copied = ""
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if let problem { ProblemNote(what: problem, action: { Task { await read() } }).bareRow() }
                if let mail {
                    if !mail.to.isEmpty { part("To", mail.to, "to") }
                    part("Subject", mail.subject, "subject")
                    part("Email", mail.body, "body")
                } else if problem == nil {
                    LoadingNote(what: "Writing it", rows: 3).bareRow()
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Words for the email")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("bill-words-done") } }
        }
        .task { await read() }
    }

    private func part(_ name: String, _ words: String, _ id: String) -> some View {
        Section {
            Text(words).font(.nx(.body)).foregroundStyle(Kit.ink).textSelection(.enabled).accessibilityIdentifier("bill-words-\(id)")
            Button { UIPasteboard.general.string = words; copied = id } label: {
                Label(copied == id ? "Copied" : "Copy", systemImage: copied == id ? "checkmark" : "doc.on.doc").frame(minHeight: 32)
            }
            .accessibilityLabel(copied == id ? "Copied" : "Copy the \(name.lowercased())")
            .accessibilityIdentifier("bill-copy-\(id)")
        } header: { SectionTitle(title: name) }
    }

    private func read() async {
        let folder = store.folder, args: [(String, JSONValue)] = [("id", .string(bill.id)), ("what", .string(Bills.wordsFor(bill)))]
        do {
            let v = try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("billWords", args, folder: folder) }.value
            mail = (v["to"]?.string ?? "", v["subject"]?.string ?? "", v["body"]?.string ?? "")
            problem = nil
        } catch { problem = "Couldn't write it: \((error as? SharedBackend.Failure)?.description ?? error.localizedDescription)" }
    }
}

/// Who a bill is from and how he is paid. Typed only here and on the laptop: the connector refuses both, so no Claude can move where
/// money goes.
struct BillDetailsSheet: View {
    let desk: BillsDesk
    /// a PDF asked for it
    let asked: Bool
    let then: (() -> Void)?
    @State private var from: Bills.From
    @State private var pay: [Bills.Pay]
    @State private var problem: String?
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    init(desk: BillsDesk, asked: Bool, then: (() -> Void)?) {
        self.desk = desk
        self.asked = asked
        self.then = then
        _from = State(initialValue: desk.page?.from ?? Bills.From())
        _pay = State(initialValue: desk.page?.pay ?? [])
    }

    private var changed: Bool { from != desk.page?.from || pay != desk.page?.pay }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("These are printed on every invoice. Claude can't change them.").font(.nx(.callout)).foregroundStyle(Kit.muted)
                    if asked { Text("The PDF needs your name first.").font(.nx(.callout, .medium)).foregroundStyle(Kit.ink) }
                }
                you
                ways
            }
            .navigationTitle("Your details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { await save() } }.disabled(!changed || desk.busy != nil).accessibilityIdentifier("bill-details-save")
                }
            }
            .safeAreaInset(edge: .bottom) { if let problem { ProblemNote(what: problem, id: "bill-details-problem").padding(.horizontal, 16).padding(.bottom, 8) } }
        }
        .interactiveDismissDisabled(changed)
    }

    private var you: some View {
        Section("From") {
            BillField(name: "Name of who is paid", text: $from.name, id: "bill-from-name")
            BillField(name: "Studio name", text: $from.trading, id: "bill-from-trading", hint: "Printed above your name")
            BillField(name: "Address", text: $from.address, id: "bill-from-address", many: true)
            BillField(name: "Email", text: $from.email, id: "bill-from-email", keys: .emailAddress)
            BillField(name: "Phone", text: $from.phone, id: "bill-from-phone", keys: .phonePad)
            BillField(name: "Tax number", text: $from.taxId, id: "bill-from-tax", hint: "Only if you are registered")
        }
    }

    @ViewBuilder private var ways: some View {
        ForEach($pay) { $p in
            Section(Bills.Pay.word(p.kind)) {
                BillField(name: "What it is called", text: $p.label, id: "bill-pay-label", hint: Bills.Pay.word(p.kind))
                switch p.kind {
                case "upi":
                    BillField(name: "UPI id", text: $p.upi, id: "bill-pay-upi", hint: "name@bank", keys: .emailAddress)
                    BillField(name: "Name on the account", text: $p.payee, id: "bill-pay-payee")
                case "bank":
                    BillField(name: "The account's details", text: $p.lines, id: "bill-pay-lines", hint: "Name, account number, bank", many: true)
                default:
                    BillField(name: "Link", text: $p.link, id: "bill-pay-link", hint: "https://", keys: .URL)
                }
                if p.kind == "upi" {
                    Text("Printed as a code to scan, on invoices in INR.").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                } else {
                    BillField(name: "Only for one currency", text: $p.currency, id: "bill-pay-currency", hint: "Every currency")
                }
                Button(role: .destructive) { withAnimation(Kit.snap) { pay.removeAll { $0.id == p.id } } } label: { Label("Take it off", systemImage: "trash") }
                    .accessibilityIdentifier("bill-pay-remove")
            }
        }
        Section {
            Menu {
                ForEach(["upi", "bank", "link"], id: \.self) { k in
                    Button(Bills.Pay.word(k)) { withAnimation(Kit.snap) { pay.append(Bills.Pay(id: Bills.Pay.newId(k, beside: pay), kind: k)) } }
                }
            } label: { Label("Add a way to be paid", systemImage: "plus").frame(minHeight: 32) }
            .accessibilityIdentifier("bill-pay-add")
        }
    }

    private func save() async {
        if asked && from.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { problem = "Type your name first."; return }
        for p in pay {
            if let words = p.missing { problem = "\(Bills.Pay.word(p.kind)): \(words)"; return }
            if !p.currency.isEmpty && !Bills.isCode(p.currency.trimmingCharacters(in: .whitespaces)) { problem = "A currency is three letters, like USD."; return }
        }
        var args: [(String, JSONValue)] = []
        let own = from.changes(from: desk.page?.from ?? Bills.From())
        if !own.isEmpty { args.append(("from", .object(own))) }
        if pay != desk.page?.pay { args.append(("pay", .array(pay.map(\.json)))) }
        guard !args.isEmpty else { dismiss(); return }
        guard await desk.run("billSetup", args, store: store) != nil else { problem = desk.problem; return }
        desk.after = then
        dismiss()
    }
}
