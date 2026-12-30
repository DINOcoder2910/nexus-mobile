import SwiftUI
import NexusCore

/// One subscription, opened from its row: its email, its own page to manage or cancel it, what it costs and when, the reminder before it
/// charges, and that it stopped or isn't one. Also the form for one added by hand. Save sends only what he changed (Paying.Form).
struct PayingSheet: View {
    enum Which: Identifiable {
        case add, edit(Paying.Row)
        var id: String { if case .edit(let r) = self { return r.id }; return "" }
    }

    let which: Which
    let today: String
    let canWrite: Bool
    let act: (String?, [(String, JSONValue)]) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var form = Paying.Form()
    @State private var started = false
    @FocusState private var typing: Bool

    private var row: Paying.Row? { if case .edit(let r) = which { return r }; return nil }

    var body: some View {
        NavigationStack {
            Form {
                if let row { opens(row) }
                fields
                if let row, canWrite { ends(row) }
            }
            .navigationTitle(row?.name ?? "Add a subscription")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.accessibilityIdentifier("paying-sheet-cancel") }
                ToolbarItem(placement: .confirmationAction) {
                    Button(row == nil ? "Add" : "Save", action: save)
                        .disabled(!canWrite || form.problem != nil)
                        .accessibilityIdentifier("paying-save")
                }
            }
        }
        .onAppear {
            guard !started else { return }
            started = true
            if let row { form = Paying.Form(row, today: today) } else { typing = true }
        }
    }

    // MARK: its email and its own page

    @ViewBuilder private func opens(_ r: Paying.Row) -> some View {
        if !r.mail.isEmpty || !r.manage.isEmpty {
            Section {
                if !r.mail.isEmpty {
                    Button { dismiss(); Self.openMail(r.mail) } label: { Label("Open the email", systemImage: "envelope") }.accessibilityIdentifier("paying-email")
                }
                if let url = URL(string: r.manage), !r.manage.isEmpty {
                    Button { openURL(url) } label: { Label("Manage or cancel", systemImage: "arrow.up.right.square") }.accessibilityIdentifier("paying-manage")
                }
            }
        }
    }

    // MARK: what it is

    private var fields: some View {
        Section {
            LabeledContent("Name") {
                TextField("Its name", text: $form.name).multilineTextAlignment(.trailing).focused($typing).submitLabel(.done).accessibilityIdentifier("paying-name")
            }
            HStack(spacing: 8) {
                Text("Price")
                TextField("Not known", text: $form.amount).keyboardType(Device.isPhone ? .decimalPad : .numbersAndPunctuation)
                    // (the iPad's number pad is a bubble, and the first press outside it, on Save, only puts it away)
                    .multilineTextAlignment(.trailing).monospacedDigit().accessibilityIdentifier("paying-amount")
                Picker("Currency", selection: $form.currency) { ForEach(currencies, id: \.self) { Text($0).tag($0) } }
                    .pickerStyle(.menu).labelsHidden().fixedSize().accessibilityIdentifier("paying-currency")
            }
            Picker("How often", selection: $form.every) { ForEach(Paying.cycles(form.every), id: \.self) { Text(Paying.cycleWord($0)).tag($0) } }
                .accessibilityIdentifier("paying-every")
            Toggle("Free trial", isOn: $form.isTrial).accessibilityIdentifier("paying-trial")
            day
            Picker("Remind me", selection: $form.remind) { ForEach(Paying.reminds(form.remind), id: \.self) { Text(word($0)).tag($0) } }
                .accessibilityIdentifier("paying-remind")
        } footer: {
            if let p = form.problem, row != nil || !form.name.isEmpty { Text(p) }
        }
        .disabled(!canWrite)
    }

    private var currencies: [String] {
        let all = ["INR", "USD", "EUR", "GBP"]
        return all.contains(form.currency) ? all : all + [form.currency]
    }

    @ViewBuilder private var day: some View {
        let what = form.isTrial ? "Free until" : "Next charge"
        if let d = Days.date(form.day) {
            DatePicker(what, selection: Binding(get: { d }, set: { form.day = Days.iso($0) }), displayedComponents: .date).accessibilityIdentifier("paying-day")
        } else {
            LabeledContent(what) { Button("Set a day") { form.day = today }.accessibilityIdentifier("paying-day-set") }
        }
    }

    private func word(_ r: Paying.Remind) -> String {
        switch r {
        case .usual: return Paying.usual(trial: form.isTrial, every: form.every)
        case .off: return "Off"
        case .days(let n): return n == 0 ? "On the day" : n == 1 ? "1 day before" : "\(n) days before"
        }
    }

    // MARK: how it ends

    private func ends(_ r: Paying.Row) -> some View {
        Section {
            if r.ended.isEmpty {
                Button { done(r, [("state", .string("stopped"))]) } label: { Label("I stopped this", systemImage: "stop.circle") }.accessibilityIdentifier("paying-stop")
            } else {
                Button { done(r, [("state", .string("on"))]) } label: { Label("Paying again", systemImage: "arrow.uturn.backward") }.accessibilityIdentifier("paying-on")
            }
            // someone else's that he said he pays for: back to theirs
            if !r.to.isEmpty && r.mine == true {
                Button { done(r, [("mine", .null)]) } label: { Label("Someone else pays for this", systemImage: "person.2") }.accessibilityIdentifier("paying-notmine")
            }
            // one from the mail is hidden, or the next email would bring it back
            if r.fromMail {
                Button { done(r, [("state", .string("hidden"))]) } label: { Label("Not a subscription", systemImage: "eye.slash") }.accessibilityIdentifier("paying-hide")
            } else {
                Button { done(r, [("gone", .bool(true))]) } label: { Label("Take it off the list", systemImage: "trash") }.accessibilityIdentifier("paying-gone")
            }
        }
    }

    private func done(_ r: Paying.Row, _ fields: [(String, JSONValue)]) {
        // (the sheet goes first: Undo stands on the page's bar)
        dismiss()
        act(r.id, fields)
    }

    private func save() {
        guard form.problem == nil else { return }
        let fields = row.map { form.changes($0, today: today) } ?? form.adding
        dismiss()
        if !fields.isEmpty { act(row?.id, fields) }
    }

    /// the Gmail conversation, in Mail here
    static func openMail(_ id: String) {
        MailService.shared.openNext = id
        WindowRouter.shared.link = URL(string: "nexus://mail")
    }
}
