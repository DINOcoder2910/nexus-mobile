import SwiftUI
import NexusCore

/// Money in (nexus Income.tsx Earnings): what came in, logged by hand when a sale or a client pays, and each entry with its x. The
/// laptop's own commands (`incomeEarn`, `incomeUnearn`) write income/earnings.yaml; Undo on the bar for both.
struct MoneyInSection: View {
    @Environment(NexusStore.self) private var store
    let income: JSONValue
    let wide: Bool
    /// opens the invoice a payment came from
    let bill: (String) -> Void
    @State private var venture = ""
    @State private var amount = ""
    @State private var currency = "USD"
    @State private var what = ""
    @State private var saving = false
    @State private var all = false
    @FocusState private var typing: Bool

    static let file = "income/earnings.yaml"
    private static let few = 6

    private var ventures: [(key: String, name: String)] {
        (income["ventures"]?.array ?? []).compactMap { v in
            let id = v["id"]?.string ?? "", key = v["key"]?.string ?? ""
            guard !(id + key).isEmpty else { return nil }
            return (key.isEmpty ? id : key, v["name"]?.string ?? id)
        }
    }
    private var entries: [JSONValue] { income["earnings"]?.array ?? [] }
    private var chosen: String { ventures.contains { $0.key == venture } ? venture : ventures.first?.key ?? "" }
    private var ready: Bool { MoneyMap.typedAmount(amount) != nil && !chosen.isEmpty && !saving }

    var body: some View {
        if !ventures.isEmpty || !entries.isEmpty {
            Section {
                // (the line under it runs the whole width, not from its last button's words)
                if !ventures.isEmpty && store.snapshot.readOnlyReason == nil { form.alignmentGuide(.listRowSeparatorLeading) { d in d[.leading] } }
                if entries.isEmpty { Text("Nothing yet. The first sale goes here.").font(.nx(.callout)).foregroundStyle(Kit.muted) }
                ForEach(Array(entries.prefix(all ? entries.count : Self.few).enumerated()), id: \.offset) { _, e in entry(e) }
                if entries.count > Self.few {
                    Button(all ? "Show fewer" : "Show all \(entries.count)") { withAnimation(Kit.snap) { all.toggle() } }
                        .font(.nx(.subheadline, .medium)).foregroundStyle(Kit.muted)
                }
            } header: { SectionTitle(title: "Money in") }
        }
    }

    @ViewBuilder private var form: some View {
        if wide {
            HStack(spacing: 10) {
                venturePicker
                amountField.frame(width: 110)
                currencyPicker
                whatField
                logIt
            }
            .padding(.vertical, 4)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) { amountField; currencyPicker }
                whatField
                HStack(spacing: 10) { venturePicker; Spacer(minLength: 4); logIt }
            }
            .padding(.vertical, 6)
        }
    }

    private var venturePicker: some View {
        Picker("What earned it", selection: Binding(get: { chosen }, set: { venture = $0 })) {
            ForEach(ventures, id: \.key) { Text($0.name).tag($0.key) }
        }
        .pickerStyle(.menu).labelsHidden()
        .accessibilityIdentifier("income-venture")
    }

    private var amountField: some View {
        TextField("Amount", text: $amount)
            .keyboardType(.decimalPad)
            .textFieldStyle(.kit)
            .monospacedDigit()
            .focused($typing)
            .accessibilityIdentifier("income-amount")
    }

    private var currencyPicker: some View {
        Picker("Currency", selection: $currency) { ForEach(["USD", "INR", "EUR", "GBP"], id: \.self) { Text($0).tag($0) } }
            .pickerStyle(.menu).labelsHidden().fixedSize()
            .accessibilityIdentifier("income-currency")
    }

    private var whatField: some View {
        TextField("What for (First pack sale)", text: $what)
            .textFieldStyle(.kit)
            .submitLabel(.done)
            .focused($typing)
            .onSubmit { if ready { log() } }
            .accessibilityIdentifier("income-what")
    }

    private var logIt: some View {
        Button(action: log) { Label("Log it", systemImage: "plus").frame(minHeight: 28) }
            .mainButton()
            .disabled(!ready)
            .accessibilityIdentifier("income-earn-add")
    }

    @ViewBuilder private func entry(_ e: JSONValue) -> some View {
        if let id = e["bill"]?.string, !id.isEmpty {
            // (one an invoice logged goes with its payment, on the invoice, which this opens)
            Button { bill(id) } label: {
                HStack(spacing: 10) {
                    said(e)
                    Image(systemName: "chevron.right").font(.nx(.caption, .medium)).foregroundStyle(Kit.faint).frame(width: 16, height: 40, alignment: .trailing).accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens its invoice")
            .accessibilityIdentifier("income-bill")
        } else {
            HStack(spacing: 10) {
                said(e)
                if store.snapshot.readOnlyReason == nil {
                    Button { takeOff(e) } label: {
                        Image(systemName: "xmark").font(.nx(.caption, .medium)).foregroundStyle(Kit.faint).frame(width: 36, height: 40).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Take off \(Self.words(e))")
                    .accessibilityIdentifier("income-remove")
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("income-entry")
        }
    }

    /// what it was for, its day and its idea, and the amount
    @ViewBuilder private func said(_ e: JSONValue) -> some View {
        let key = e["venture"]?.string ?? ""
        let name = ventures.first { $0.key == key }?.name ?? key
        let what = e["what"]?.string ?? ""
        // (one an invoice logged names no venture)
        let under = [Apps.short(e["date"]?.string), what.isEmpty ? "" : name].filter { !$0.isEmpty }.joined(separator: ", ")
        VStack(alignment: .leading, spacing: 2) {
            Text(what.isEmpty ? name : what).font(.nx(.callout)).foregroundStyle(Kit.ink)
            Text(under).font(.nx(.footnote)).foregroundStyle(Kit.muted)
        }
        .multilineTextAlignment(.leading)
        Spacer(minLength: 8)
        Text(Self.words(e)).font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink).monospacedDigit()
    }

    private static func words(_ e: JSONValue) -> String {
        guard let n = MoneyMap.number(e["amount"]) else { return e["amount"]?.string ?? "" }
        return MoneyMap.sums([(e["currency"]?.string ?? "USD", n)]) ?? "0"
    }

    // MARK: writing

    private func log() {
        guard let n = MoneyMap.typedAmount(amount) else { return }
        let args: [(String, JSONValue)] = [("venture", .string(chosen)), ("amount", .number(n)), ("currency", .string(currency)),
                                           ("what", .string(what.trimmingCharacters(in: .whitespacesAndNewlines)))]
        typing = false
        run("incomeEarn", args) { v in
            amount = ""
            what = ""
            let id = v["earning"]?.string ?? ""
            store.toast = .init(message: "Logged \(MoneyMap.sums([(currency, n)]) ?? "")", action: .init(label: "Undo", testId: "income-undo") {
                run("incomeUnearn", [("earning", .string(id))]) { _ in store.toast = .init(message: "Undone") }
            })
        }
    }

    private func takeOff(_ e: JSONValue) {
        guard let id = e["id"]?.string else { return }
        run("incomeUnearn", [("earning", .string(id))]) { _ in
            let back: [(String, JSONValue)] = ["venture", "amount", "currency", "what", "date"].compactMap { k in e[k].map { (k, $0) } }
            store.toast = .init(message: "Took off \(Self.words(e))", action: .init(label: "Undo", testId: "income-undo") {
                run("incomeEarn", back) { _ in store.toast = .init(message: "Undone") }
            })
        }
    }

    private func run(_ cmd: String, _ args: [(String, JSONValue)], done: @escaping (JSONValue) -> Void) {
        let folder = store.folder
        saving = true
        Task {
            do {
                let v = try await Task.detached(priority: .userInitiated) { () throws -> JSONValue in
                    SharedBackend.shared.changed([MoneyInSection.file])
                    return try SharedBackend.shared.call(cmd, args, folder: folder)
                }.value
                // the page reads itself again after it
                store.reload()
                store.didWrite(touched: [MoneyInSection.file])
                done(v)
            } catch {
                store.problem = (error as? SharedBackend.Failure)?.description ?? error.localizedDescription
            }
            saving = false
        }
    }
}
