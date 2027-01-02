import SwiftUI
import NexusCore

/// The trip's passes from the Wallet, as they are there and only on this page: never written anywhere, nor told to Claude or search.
/// A locked Wallet still shows its travel passes, so opening a trip never asks for a face. Nothing to show: nothing here.
struct TripPasses: View {
    let trip: Spending.Trip
    let day: String
    /// only those not over yet
    let ahead: Bool
    let go: (Screen) -> Void

    var body: some View {
        let shown = rows
        if !shown.isEmpty {
            TripPart(name: "Passes", id: "passes", link: "Wallet", open: { go(.wallet) }) {
                ForEach(shown) { p in
                    if p.id != shown.first?.id { TripLine() }
                    row(p)
                }
            }
        }
    }

    private func last(_ p: WalletRow) -> String { String((p["end"].isEmpty ? p["start"] : p["end"]).prefix(10)) }

    private var rows: [WalletRow] {
        var out: [WalletRow] = []
        for p in WalletModel.shared.rows where p.kind == "pass" && p.shelf != .removed && TripRules.passIsFor(trip.rules, p.fields) {
            if ahead && !last(p).isEmpty && last(p) < day { continue }
            out.append(p)
        }
        out.sort { a, b in (a["start"].isEmpty ? "9" : a["start"]) < (b["start"].isEmpty ? "9" : b["start"]) }
        return out
    }

    private func row(_ p: WalletRow) -> some View {
        let over: Bool = !last(p).isEmpty && last(p) < day
        return Button { WalletAsk.shared.item = p.id; go(.wallet) } label: {
            HStack(spacing: 10) {
                Image(systemName: WalletLook.icon(p)).font(.system(size: 14)).foregroundStyle(Kit.muted).frame(width: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(p.title).font(.nx(.callout, .medium)).foregroundStyle(Kit.ink).lineLimit(1)
                    Text(fact(p)).font(.nx(.footnote)).foregroundStyle(Kit.muted).monospacedDigit().lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(over ? 0.6 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(p.title), \(fact(p))")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("trips-pass")
    }

    /// "Wed 30 Dec, 5:40am · seat 24A"
    private func fact(_ p: WalletRow) -> String {
        var out: [String] = []
        let start: String = p["start"]
        if !start.isEmpty {
            let time = String(start.dropFirst(11).prefix(5))
            out.append(Days.label(String(start.prefix(10))) + (time.isEmpty ? "" : ", " + TripsModel.clock(time)))
        }
        let seat: String = p["seat"]
        if !seat.isEmpty { out.append(seat.range(of: "^[0-9]+[A-Z]?$", options: .regularExpression) != nil ? "seat \(seat)" : seat) }
        return out.joined(separator: " · ")
    }
}

/// The packing list: a task of his with the subtasks it has everywhere, ticked and added to here in the task panel's own rows.
struct TripPacking: View {
    @Environment(NexusStore.self) private var store
    let trip: Spending.Trip
    let day: String
    @State private var busy = false

    var body: some View {
        let over: Bool = day > trip.end
        if let task = TripsModel.packing(trip, store) {
            let kids = store.snapshot.children(of: task)
            TripPart(name: "Packing", id: "packing", fact: kids.isEmpty ? nil : "\(kids.filter(\.done).count) of \(kids.count)",
                     link: "The task", open: { store.openTaskId = task.id }) {
                if !over { PanelChecklist(task: task).padding(.vertical, 6) }
            }
        } else if !over && store.snapshot.readOnlyReason == nil {
            TripPart(name: "Packing", id: "packing") {
                Button { start() } label: { Label("Start a packing list", systemImage: "plus").frame(minHeight: 30) }
                    .softButton()
                    .fixedSize()
                    .disabled(busy)
                    .padding(.vertical, 8)
                    .accessibilityIdentifier("trips-pack-start")
            }
        }
    }

    /// "Pack for Osaka", due the day before (today once that has passed), with the Packing checklist; its id is kept on the trip. One
    /// Undo takes back all three.
    private func start() {
        guard !busy else { return }
        busy = true
        let before = Days.add(trip.start, -1)
        let due = before < store.today ? store.today : before
        guard let id = store.add(title: "Pack for \(trip.name)", workstream: nil, due: due) else { busy = false; return }
        if let task = store.task(id), store.checklist("Packing") != nil { store.addChecklist("Packing", to: task) }
        let store = store, name = trip.name, mine = trip.id
        Task { @MainActor in
            let kept = await SpendIn.run("spendTrip", [("id", .string(mine)), ("packing", .string(id))], store)
            busy = false
            guard let kept else {
                // (the bar says why; a list its trip doesn't know would only be in the way)
                let why = store.toast
                if let t = store.task(id) { store.delete(t) }
                store.toast = why
                return
            }
            let link = kept["action"]?["id"]?.string
            store.toast = .init(message: "Started the packing list for \(name)", action: .init(label: "Undo", testId: "toast-undo-action") {
                Task { @MainActor in
                    if let link { await store.undoAction(link) }
                    if let t = store.task(id) { store.delete(t) }
                    store.toast = .init(message: "Took back the packing list")
                }
            })
        }
    }
}

/// Its booking mails: Mail's own search, newest first, six at most. One that isn't this trip's is hidden here, with Undo. Mail not
/// signed in: no part at all; offline: what the search last found.
struct TripBookings: View {
    @Environment(NexusStore.self) private var store
    let trip: Spending.Trip
    @State private var rows: [MailBox.Row]?
    private static let most = 6

    private var mail: MailService { .shared }
    private var search: String { TripRules.bookingSearch(trip.rules) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if mail.status.connected, !search.isEmpty, let rows { part(rows.filter { !trip.mailsHidden.contains($0.id) }) }
        }
        .task(id: "\(search)\n\(mail.version)") { await load() }
    }

    private func load() async {
        let q = search
        rows = TripsModel.shared.mails[q]
        guard !q.isEmpty else { return }
        if !mail.loaded { await mail.refresh() }
        guard mail.status.connected else { return }
        do {
            let found = MailBox.rows(try await mail.call("mailList", [("q", .string(q))])).sorted { $0.at > $1.at }
            TripsModel.shared.mails[q] = found
            if !Task.isCancelled { rows = found }
        } catch {
            if !Task.isCancelled && rows == nil { rows = [] }
        }
    }

    private func part(_ list: [MailBox.Row]) -> some View {
        let first = Array(list.prefix(Self.most))
        return TripPart(name: "Bookings", id: "mails", link: list.count > Self.most ? "All of them in Mail" : "In Mail", open: {
            mail.searchNext = search
            WindowRouter.shared.link = URL(string: "nexus://mail")
        }) {
            ForEach(first) { m in
                if m.id != first.first?.id { TripLine() }
                row(m)
            }
            if first.isEmpty {
                Text("No booking mails found. Add words they hold, like the hotel’s name, in Change the trip.")
                    .font(.nx(.subheadline)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true).padding(.vertical, 8)
            }
        }
    }

    private func row(_ m: MailBox.Row) -> some View {
        let subject: String = m.subject.isEmpty ? "(no subject)" : m.subject
        let fact = "\(m.from) · \(Days.label(Days.iso(Date(timeIntervalSince1970: m.at / 1000))))"
        return HStack(spacing: 0) {
            Button { MailLinks.open(id: m.id) } label: {
                VStack(alignment: .leading, spacing: 1) {
                    Text(subject).font(.nx(.callout, .medium)).foregroundStyle(Kit.ink).lineLimit(1)
                    Text(fact).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1)
                }
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(subject), \(fact)")
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("trips-mail")
            if store.snapshot.readOnlyReason == nil {
                Button { hide(m) } label: {
                    Image(systemName: "xmark").font(.system(size: 12, weight: .medium)).foregroundStyle(Kit.faint)
                        .frame(width: 44, height: 44, alignment: .trailing).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Not this trip’s: hide \(subject)")
                .accessibilityIdentifier("trips-mail-hide")
            }
        }
    }

    private func hide(_ m: MailBox.Row) {
        let ids: [JSONValue] = (trip.mailsHidden + [m.id]).map { .string($0) }
        Task { await SpendIn.run("spendTrip", [("id", .string(trip.id)), ("mails_hidden", .array(ids))], store) }
    }
}

/// What the trip has cost so far, and the line that logs more.
struct TripSpent: View {
    let trip: Spending.Trip
    let home: String
    let writable: Bool

    var body: some View {
        let top = Array(trip.sum.cats.filter { $0.total > 0 }.prefix(3))
        TripPart(name: "Spent", id: "spent", link: "All spending", open: {
            TripsModel.shared.spendingOn = trip.id
            SpendIn.show()
        }) {
            if trip.sum.count > 0 {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(Spending.money(trip.sum.total, home)).font(.nx(.title2, .semibold)).foregroundStyle(Kit.ink)
                        .accessibilityIdentifier("trips-total")
                    if let d = trip.day { Text("about \(Spending.money(d, home)) a day").font(.nx(.subheadline)).foregroundStyle(Kit.muted) }
                }
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.vertical, 8)
                ForEach(top) { c in
                    HStack {
                        Text(c.name)
                        Spacer(minLength: 8)
                        Text(Spending.money(c.total, home)).monospacedDigit()
                    }
                    .font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                    .padding(.vertical, 3)
                }
                if let un = Spending.uncounted(trip.sum) { Text(un).font(.nx(.footnote)).foregroundStyle(Kit.muted).padding(.top, 2) }
            }
            if writable {
                SpendLine(trip: trip.id, hint: trip.currency.isEmpty || trip.currency == "JPY" ? "lunch 1200 yen" : "lunch 25 \(trip.currency)")
                    .padding(.top, 8)
            }
        }
    }
}
