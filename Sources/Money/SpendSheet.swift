import SwiftUI
import UIKit
import NexusCore

/// One thing he spent: a receipt just photographed, checked before it is logged, or an entry changed or taken away (Spending's and
/// University's: one form). Nothing is logged before Add.
struct SpendSheet: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let start: SpendDraft
    let categories: [UniMoney.Category]
    /// the trips to pick from; empty hides the row (University's form)
    let trips: [Spending.Trip]
    let currencies: [String]
    /// said when it was logged, to the sheet it was opened from
    var done: (() -> Void)?

    @State private var what: String
    @State private var amount: String
    @State private var currency: String
    @State private var category: String
    @State private var day: Date
    @State private var trip: String?
    @State private var photo: String?
    @State private var tripPicked = false
    @State private var photoOff = false
    /// a receipt's parts he should look at; each goes once he changes it
    @State private var unsure: Set<String> = []
    @State private var reading = false
    @State private var unread = false
    @State private var saving = false
    @State private var large = false
    @State private var worth: Spending.Worth?

    init(start: SpendDraft, categories: [UniMoney.Category], trips: [Spending.Trip], currencies: [String], done: (() -> Void)? = nil) {
        self.start = start; self.categories = categories; self.trips = trips; self.currencies = currencies; self.done = done
        _what = State(initialValue: start.what)
        _amount = State(initialValue: start.amount.map { Self.plain($0, start.currency) } ?? "")
        _currency = State(initialValue: start.currency.isEmpty ? currencies.first ?? "INR" : start.currency)
        _category = State(initialValue: start.category)
        _day = State(initialValue: Days.date(start.date) ?? Date())
        _trip = State(initialValue: start.trip)
        _photo = State(initialValue: start.photo)
        _reading = State(initialValue: start.picture != nil)
    }

    private var new: Bool { start.entry == nil }
    /// the amount as typed: a sign in front says its currency, else the one picked
    private var typed: (Double, String)? {
        if case .amount(let n, let c) = UniMoney.typed(amount, currency), n > 0 { return (n, c) }
        return nil
    }
    private var ready: Bool { typed != nil && !saving && !reading }
    private var hasPhoto: Bool { start.picture != nil || photo != nil }
    /// the categories, with this entry's own even when it is on no list any more
    private var choices: [UniMoney.Category] {
        categories.contains { $0.id == category } ? categories : categories + [UniMoney.Category(id: category, name: Spending.title(category))]
    }
    private var money: [String] { currencies.contains(currency) ? currencies : [currency] + currencies }

    var body: some View {
        NavigationStack {
            form
                .navigationTitle(new ? "Receipt" : "Change what you spent")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(new ? "Add" : "Save") { save() }.disabled(!ready).accessibilityIdentifier("uni-e-save")
                    }
                }
        }
        .presentationDetents(hasPhoto ? [.large] : [.height(540), .large])
        .fullScreenCover(isPresented: $large) { ReceiptPage(picture: start.picture, path: photo).environment(store) }
        .task { await readReceipt() }
        .task(id: "\(amount)|\(currency)") { await weigh() }
    }

    private var form: some View {
        Form {
            if hasPhoto { Section { receipt } footer: { if let said = photoWords { Text(said).accessibilityIdentifier("spend-receipt-note") } } }
            Section {
                row("What", "what") { TextField("Lunch", text: $what).multilineTextAlignment(.trailing).accessibilityIdentifier("uni-e-what") }
                row("Amount", "amount") { TextField("1200", text: $amount).keyboardType(.numbersAndPunctuation).multilineTextAlignment(.trailing).accessibilityIdentifier("uni-e-amount") }
                row("Currency", "currency") {
                    Picker("Currency", selection: $currency) { ForEach(money, id: \.self) { Text("\($0), \(TravelMoney.name($0))").tag($0) } }
                        .labelsHidden().accessibilityIdentifier("uni-e-currency")
                }
                row("Category", "category") {
                    Picker("Category", selection: $category) { ForEach(choices) { Text($0.name).tag($0.id) } }
                        .labelsHidden().accessibilityIdentifier("uni-e-category")
                }
                row("Day", "date") { DatePicker("Day", selection: $day, displayedComponents: .date).labelsHidden() }
                if !trips.isEmpty && !new {
                    Picker("Trip", selection: Binding(get: { trip }, set: { trip = $0; tripPicked = true })) {
                        Text("No trip").tag(String?.none)
                        ForEach(trips) { Text($0.name).tag(String?.some($0.id)) }
                    }
                    .accessibilityIdentifier("uni-e-trip")
                }
            } footer: { Text(foot).accessibilityIdentifier("spend-worth") }
            if !new {
                Section { Button("Take it away", role: .destructive) { send([("gone", .bool(true))]) }.accessibilityIdentifier("uni-e-gone") }
            }
        }
        .onChange(of: what) { seen("what") }
        .onChange(of: amount) { seen("amount") }
        .onChange(of: currency) { seen("currency") }
        .onChange(of: category) { seen("category") }
        .onChange(of: day) { seen("date") }
    }

    /// a part's name and its field; "Check this" under the name when the receipt didn't say it plainly
    private func row(_ name: String, _ part: String, @ViewBuilder field: () -> some View) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).foregroundStyle(Kit.ink)
                if unsure.contains(part) {
                    Label(part == "amount" && amount.isEmpty ? "Not found" : "Check this", systemImage: "exclamationmark.circle")
                        .font(.nx(.footnote)).foregroundStyle(Theme.soon)
                        .accessibilityIdentifier("spend-check-\(part)")
                }
            }
            .fixedSize()
            field().frame(maxWidth: .infinity, alignment: .trailing)
        }
        .frame(minHeight: 32)
    }

    private var receipt: some View {
        HStack(spacing: 14) {
            Button { large = true } label: {
                Group {
                    if let p = start.picture {
                        Image(uiImage: p).resizable().scaledToFill().frame(width: 84, height: 108)
                            .clipShape(RoundedRectangle(cornerRadius: Kit.chipRadius, style: .continuous))
                    } else if let photo {
                        TestLogPhoto(path: photo, side: 84)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("The receipt, larger")
            .accessibilityIdentifier("spend-receipt")
            if reading {
                LoadingNote(what: "Reading the receipt", now: true)
            } else if !new {
                Spacer(minLength: 0)
                Button("Take the photo off") { photo = nil; photoOff = true }.buttonStyle(.borderless).font(.nx(.subheadline)).frame(minHeight: 44)
                    .accessibilityIdentifier("spend-photo-off")
            } else {
                Text("Kept with the entry. Tap to read it.").font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
        }
    }

    private var photoWords: String? {
        if reading || !new { return nil }
        if unread { return "Nothing could be read from this photo. Type the amount, or take it again in better light." }
        return unsure.isEmpty ? nil : "The marked ones weren’t plain on the receipt. Nothing is logged before Add."
    }

    private var foot: String {
        guard let (n, c) = typed else { return reading ? "" : "The amount is a number above 0, with its sign in front if you like." }
        guard let worth, worth.currency != c else { return "" }
        return "\(Spending.money(n, c)) is \(Spending.money(worth.amount, worth.currency))."
    }

    // MARK: reading

    private func readReceipt() async {
        guard reading, let picture = start.picture else { return }
        let text = await SpendIn.words(of: picture)
        let r = text.isEmpty ? nil : await SpendIn.read(.receipt, text, store)
        if let r {
            what = r.what
            currency = r.currency
            amount = r.amount.map { Self.plain($0, r.currency) } ?? ""
            category = r.category
            if let d = Days.date(r.date) { day = d }
        } else { unread = true }
        // after what these set has been seen as a change
        try? await Task.sleep(for: .milliseconds(50))
        unsure = r?.unsure ?? ["amount", "currency", "what"]
        reading = false
    }

    private func seen(_ part: String) { if !reading { unsure.remove(part) } }

    /// what the amount is at home, by the backend's own reading of it
    private func weigh() async {
        guard let (n, c) = typed else { worth = nil; return }
        try? await Task.sleep(for: .milliseconds(200))
        if Task.isCancelled { return }
        let r = await SpendIn.read(.line, "\(Self.plain(n, c)) \(c) x", store)
        if !Task.isCancelled { worth = r?.currency == c ? r?.worth : nil }
    }

    // MARK: keeping

    private func save() {
        guard let (n, cur) = typed else { return }
        var args: [(String, JSONValue)] = [("what", .string(what.trimmingCharacters(in: .whitespacesAndNewlines))), ("amount", .number(n)), ("currency", .string(cur)),
                                           ("category", .string(category)), ("date", .string(Self.iso(day)))]
        if tripPicked { args.append(("trip", trip.map { .string($0) } ?? .null)) }
        if photoOff { args.append(("photo", .null)) }
        guard let picture = start.picture else { send(args); return }
        saving = true
        Task {
            let small = await Task.detached(priority: .userInitiated) { TestLogPhotos.jpeg(picture, most: 2000)?.base64EncodedString() }.value
            if let small { args.append(("photo", .object([("data", .string(small))]))) }
            send(args)
        }
    }

    private func send(_ args: [(String, JSONValue)]) {
        saving = true
        let mine: [(String, JSONValue)] = start.entry.map { [("id", .string($0))] } ?? []
        Task {
            if await SpendIn.run("uniSpend", mine + args + SpendIn.always(), store) != nil { dismiss(); done?() }
            saving = false
        }
    }

    /// "1200", "12.50": no sign, since the currency stands beside it
    private static func plain(_ n: Double, _ currency: String) -> String { TravelMoney.written(n, currency).replacingOccurrences(of: ",", with: "") }

    /// the day as the calendar shows it (Days.iso would put the small hours on the day before)
    static func iso(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 2000, c.month ?? 1, c.day ?? 1)
    }
}

/// A trip: added, changed or taken away. What was spent on its days joins it by itself, and the bar says how many.
struct TripSheet: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let trip: Spending.Trip?
    let currencies: [String]
    /// the trip to show after it
    let done: (String?) -> Void
    @State private var name: String
    @State private var start: Date
    @State private var end: Date
    @State private var currency: String
    @State private var zone: String
    @State private var words: String
    @State private var saving = false
    @State private var removing = false

    init(trip: Spending.Trip?, currencies: [String], done: @escaping (String?) -> Void) {
        self.trip = trip; self.currencies = currencies; self.done = done
        let now = Date()
        _name = State(initialValue: trip?.name ?? "")
        _start = State(initialValue: trip.flatMap { Days.date($0.start) } ?? now)
        _end = State(initialValue: trip.flatMap { Days.date($0.end) } ?? now.addingTimeInterval(6 * 86400))
        _currency = State(initialValue: trip?.currency ?? "")
        _zone = State(initialValue: trip?.zone ?? "")
        _words = State(initialValue: trip?.words ?? "")
    }

    private var ready: Bool { !saving && !name.trimmingCharacters(in: .whitespaces).isEmpty && SpendSheet.iso(start) <= SpendSheet.iso(end) }
    private var money: [String] { currency.isEmpty || currencies.contains(currency) ? currencies : [currency] + currencies }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Name") { TextField("Japan", text: $name).multilineTextAlignment(.trailing).accessibilityIdentifier("trip-name") }
                    DatePicker("First day", selection: $start, displayedComponents: .date)
                    DatePicker("Last day", selection: $end, in: start..., displayedComponents: .date)
                    Picker("Currency there", selection: $currency) {
                        Text("None").tag("")
                        ForEach(money, id: \.self) { Text("\($0), \(TravelMoney.name($0))").tag($0) }
                    }
                    .accessibilityIdentifier("trip-currency")
                    Picker("Its clock", selection: $zone) {
                        Text("Same as here").tag("")
                        ForEach(places, id: \.zone) { Text($0.name).tag($0.zone) }
                    }
                    .accessibilityIdentifier("trip-zone")
                } footer: { Text("What you spent on these days joins the trip. During it, a number with no currency is in this one.") }
                Section {
                    TextField("Kyoto, the hotel’s name", text: $words)
                        .autocorrectionDisabled()
                        .accessibilityLabel("Words in its booking mails")
                        .accessibilityIdentifier("trip-words")
                } header: { Text("Words in its booking mails") } footer: { Text("Its page finds them by its name and these, with commas between.") }
                if trip != nil {
                    Section { Button("Remove this trip", role: .destructive) { removing = true }.accessibilityIdentifier("trip-gone") }
                }
            }
            .navigationTitle(trip == nil ? "New trip" : "Trip")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(trip == nil ? "Add" : "Save") { save() }.disabled(!ready).accessibilityIdentifier("trip-save") }
            }
            .confirmationDialog("Remove \(trip?.name ?? "")? What you spent stays, without a trip.", isPresented: $removing, titleVisibility: .visible) {
                Button("Remove the trip", role: .destructive) { send([("gone", .bool(true))]) }
            }
        }
        .presentationDetents([.large])
    }

    /// every place the clocks know, and the trip's own when it is another
    private var places: [(zone: String, name: String)] {
        let known = Zones.places.map { (zone: $0.zone, name: $0.name) }
        guard !zone.isEmpty, !known.contains(where: { $0.zone == zone }) else { return known }
        return [(zone: zone, name: Zones.placeName(zone))] + known
    }

    private func save() {
        let said = words.trimmingCharacters(in: .whitespaces)
        var args: [(String, JSONValue)] = [("name", .string(name.trimmingCharacters(in: .whitespaces))), ("start", .string(SpendSheet.iso(start)))]
        args += [("end", .string(SpendSheet.iso(end))), ("currency", .string(currency))]
        args += [("zone", zone.isEmpty ? .null : .string(zone)), ("words", said.isEmpty ? .null : .string(said))]
        send(args)
    }
    private func send(_ args: [(String, JSONValue)]) {
        saving = true
        let mine: [(String, JSONValue)] = trip.map { [("id", .string($0.id))] } ?? []
        let gone = args.contains { $0.0 == "gone" }
        Task {
            if let r = await SpendIn.run("spendTrip", mine + args, store) {
                done(gone ? nil : r["trip"]?.string)
                dismiss()
            }
            saving = false
        }
    }
}
