import SwiftUI
import NexusCore

/// Money › What I pay for (nexus desktop/backend/src/paying.rs, core/src/paying.rs; docs/data-format.md "What I pay for"): every
/// subscription and free trial read from his mail or added by hand. The total, the trials with their last free day, what charges in the
/// next 30 days, then the list. The file syncs and the rules are the shared backend's, so all of it works with no connection; only
/// reading the mail asks the computer that has it (PayingMail). Every change is `payingSet`, with Undo on the bar.
struct PayingView: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.openURL) private var openURL
    @Environment(\.space) private var space
    @Binding var side: MoneyView.Side
    @State private var page: Paying.Page?
    @State private var problem: String?
    @State private var sheet: PayingSheet.Which?
    @State private var width: CGFloat = 0
    private var mail: PayingMail { .shared }

    private var wide: Bool { width >= 720 && !type.isAccessibilitySize }
    private var canWrite: Bool { store.snapshot.readOnlyReason == nil }

    var body: some View {
        List {
            Section { MoneySideSwitch(side: $side).bareRow() }
            if let problem { Section { ProblemNote(what: "Couldn’t read what you pay for", details: problem, action: { Task { await load() } }).bareRow() } }
            if let page { sections(page) } else if problem == nil { Section { LoadingNote(what: "Reading what you pay for", rows: 4).bareRow() } }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(space.partGap)
        .accessibilityIdentifier("paying-list")
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .task(id: store.snapshot.loadedAt) { await load() }
        .task { await mail.read(force: false) }
        .refreshable {
            // the pull's own wheel goes once the list is read again; the line under the total says the mail is still being read
            Task { await mail.read(force: true) }
            await load()
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { sheet = .add } label: { Label("Add by hand", systemImage: "plus") }
                    .disabled(!canWrite)
                    .accessibilityIdentifier("paying-add")
            }
        }
        .sheet(item: $sheet) { which in
            PayingSheet(which: which, today: store.today, canWrite: canWrite, act: act)
        }
    }

    // MARK: the page

    @ViewBuilder private func sections(_ p: Paying.Page) -> some View {
        Section { head(p).bareRow() }
        if !p.notes.isEmpty { Section { ForEach(p.notes) { note($0, p) } } header: { SectionTitle(title: "Worth a look") } }
        if !p.trials.isEmpty { Section { ForEach(p.trials) { trial($0) } } header: { SectionTitle(title: "Free trials", count: p.trials.count) } }
        if !p.soon.isEmpty { soon(p) }
        if !p.on.isEmpty { list(p.on) }
        if p.isEmpty {
            Section { EmptyNote(title: "Nothing here yet", detail: "Subscriptions and free trials come from the receipts in your mail. Add one yourself with the plus at the top.", icon: "creditcard").bareRow() }
        }
        if !p.others.isEmpty { others(p.others) }
        if !p.quiet.isEmpty { quiet(p.quiet) }
        if !p.stopped.isEmpty { Section { Fold(title: "Stopped (\(p.stopped.count))", icon: "stop.circle", id: "paying-stopped") { ForEach(p.stopped) { stopped($0) } } } }
        if !p.hidden.isEmpty {
            Section {
                Fold(title: "Hidden (\(p.hidden.count))", icon: "eye.slash", id: "paying-hidden") {
                    ForEach(p.hidden) { h in
                        choice(h.name, "Not a subscription", id: h.id) { button("Put back", "paying-unhide-\(h.id)") { act(h.id, [("state", .null)]) } }
                    }
                }
            }
        }
    }

    private func head(_ p: Paying.Page) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if !p.on.isEmpty { Text(p.total).font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink).monospacedDigit().fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("paying-total") }
            if !p.notCounted.isEmpty { Text(p.notCounted).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            if mail.reading {
                LoadingNote(what: "Reading your mail").accessibilityIdentifier("paying-reading")
            } else if let line = mail.problem {
                Text(line).font(.nx(.footnote)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("paying-nomail")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
    }

    /// a failed payment, a receipt after he stopped it, the same service twice: a tap opens the one it is about
    private func note(_ n: Paying.Note, _ p: Paying.Page) -> some View {
        Button { if let r = p.row(n.row) { sheet = .edit(r) } } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: "exclamationmark.circle").foregroundStyle(Theme.soon)
                Text(n.words).foregroundStyle(Kit.ink).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .font(.nx(.callout)).frame(minHeight: 36).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("paying-note-\(n.kind)-\(n.row)")
    }

    // MARK: trials, and what charges next

    private func trial(_ r: Paying.Row) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Button { sheet = .edit(r) } label: {
                VStack(alignment: .leading, spacing: 3) {
                    title(r)
                    Text(Paying.trial(r)).font(.nx(.subheadline)).foregroundStyle((r.days ?? 99) <= 3 ? Theme.soon : Kit.muted).multilineTextAlignment(.leading)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("paying-row-\(r.id)")
            if let url = URL(string: r.manage), !r.manage.isEmpty {
                Button("Cancel") { openURL(url) }
                    .softButton()
                    .accessibilityLabel("Cancel \(r.name)")
                    .accessibilityHint("Opens its own page")
                    .accessibilityIdentifier("paying-cancel-\(r.id)")
            }
        }
        .padding(.vertical, 2)
        .modifier(swipes(r))
    }

    private func soon(_ p: Paying.Page) -> some View {
        Section {
            ForEach(p.soon) { c in
                HStack(spacing: 10) {
                    Text(Days.label(c.day)).foregroundStyle(Kit.muted).frame(width: type.isAccessibilitySize ? nil : 92, alignment: .leading)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(c.name).foregroundStyle(Kit.ink)
                        if c.trial { Text("Free trial ends").font(.nx(.footnote)).foregroundStyle(Theme.soon) }
                    }
                    Spacer(minLength: 8)
                    Text(c.amount.map { Paying.money($0, c.currency) } ?? "No price").foregroundStyle(c.amount == nil ? Kit.faint : Kit.ink)
                }
                .font(.nx(.callout)).monospacedDigit()
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("paying-soon")
            }
        } header: {
            HStack {
                SectionTitle(title: "Next 30 days")
                Spacer(minLength: 8)
                Text(p.soonSum).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink).monospacedDigit().textCase(nil).accessibilityIdentifier("paying-soon-sum")
            }
        }
    }

    // MARK: the list

    private static let priceWidth: CGFloat = 170, nextWidth: CGFloat = 120, yearWidth: CGFloat = 100

    private func list(_ rows: [Paying.Row]) -> some View {
        Section {
            if wide {
                HStack(spacing: 14) {
                    Text("Name").frame(maxWidth: .infinity, alignment: .leading)
                    Text("Price").frame(width: Self.priceWidth, alignment: .leading)
                    Text("Next charge").frame(width: Self.nextWidth, alignment: .leading)
                    Text("A year").frame(width: Self.yearWidth, alignment: .trailing)
                }
                .font(.nx(.footnote)).foregroundStyle(Kit.faint).accessibilityHidden(true)
            }
            ForEach(rows) { r in
                Button { sheet = .edit(r) } label: {
                    Group { if wide { columns(r) } else { lines(r) } }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Its email, reminder and changes")
                .accessibilityIdentifier("paying-row-\(r.id)")
                .modifier(swipes(r))
            }
        } header: { SectionTitle(title: "Subscriptions", count: rows.count) }
    }

    private func columns(_ r: Paying.Row) -> some View {
        HStack(spacing: 14) {
            title(r).frame(maxWidth: .infinity, alignment: .leading)
            price(r).frame(width: Self.priceWidth, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                Text(r.next.isEmpty ? "Not known" : Days.label(r.next)).font(.nx(.callout)).foregroundStyle(r.next.isEmpty ? Kit.faint : Kit.ink)
                if let d = r.days { Text(Paying.when(d)).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            }
            .frame(width: Self.nextWidth, alignment: .leading)
            Text(r.year.map { Paying.money($0, r.currency) } ?? "").font(.nx(.callout, .medium)).foregroundStyle(Kit.ink).frame(width: Self.yearWidth, alignment: .trailing)
        }
        .monospacedDigit()
    }

    private func lines(_ r: Paying.Row) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                title(r)
                Spacer(minLength: 6)
                if let y = r.year { Text("\(Paying.money(y, r.currency)) a year").font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            }
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                price(r)
                Spacer(minLength: 6)
                if !r.next.isEmpty { Text("Next \(Days.label(r.next))").font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            }
        }
        .monospacedDigit()
    }

    private func title(_ r: Paying.Row) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(r.name).font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink)
            if !r.plan.isEmpty { Text(r.plan).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
        }
        .multilineTextAlignment(.leading)
    }

    private func price(_ r: Paying.Row) -> some View {
        let missing = Paying.missing(r), said = Paying.price(r)
        return FlowRow(spacing: 8) {
            if !said.isEmpty { Text(said).font(.nx(.callout)).foregroundStyle(Kit.ink) }
            if let was = r.was, let now = r.amount, now > was { Text("was \(Paying.money(was, r.currency))").font(.nx(.footnote)).foregroundStyle(Theme.soon) }
            if !missing.isEmpty { Text(missing).font(.nx(.footnote, .medium)).foregroundStyle(Theme.accent) }
        }
    }

    // MARK: someone else's, quiet, stopped

    private func others(_ rows: [Paying.Row]) -> some View {
        Section {
            Fold(title: "On someone else’s account (\(rows.count))", icon: "person.2", id: "paying-others") {
                Text("These aren’t in the total. They were bought on another account whose email you get too.").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                ForEach(rows) { r in
                    choice(r.name, [r.to, Paying.price(r)].filter { !$0.isEmpty }.joined(separator: " · "), id: r.id) {
                        button("I pay for this", "paying-mine-\(r.id)") { act(r.id, [("mine", .bool(true))]) }
                    }
                }
            }
        }
    }

    private func quiet(_ rows: [Paying.Row]) -> some View {
        Section {
            ForEach(rows) { r in
                choice(r.name, r.heard.isEmpty ? Paying.price(r) : "Last email \(Days.label(r.heard))", id: r.id) {
                    HStack(spacing: 8) {
                        button("Still paying", "paying-still-\(r.id)") { act(r.id, [("state", .string("on"))]) }
                        button("Stopped", "paying-ended-\(r.id)") { act(r.id, [("state", .string("stopped"))]) }
                    }
                }
                .modifier(swipes(r))
            }
        } header: { SectionTitle(title: "Not heard from lately", count: rows.count) }
    }

    private func stopped(_ r: Paying.Row) -> some View {
        choice(r.name, r.ended.isEmpty ? Paying.price(r) : "Stopped \(Days.label(r.ended))", id: r.id) {
            button("Paying again", "paying-again-\(r.id)") { act(r.id, [("state", .string("on"))]) }
        }
    }

    /// a name with a line under it and its presses: beside it, or under it where there is no room
    private func choice(_ name: String, _ under: String, id: String, @ViewBuilder _ presses: () -> some View) -> some View {
        let presses = presses()
        let words = VStack(alignment: .leading, spacing: 1) {
            Text(name).font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink)
            if !under.isEmpty { Text(under).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
        }
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { words.fixedSize(horizontal: true, vertical: false); Spacer(minLength: 8); presses }
            VStack(alignment: .leading, spacing: 8) { words; presses }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("paying-row-\(id)")
    }

    private func button(_ title: String, _ id: String, _ run: @escaping () -> Void) -> some View {
        Button(title, action: run).softButton().fixedSize().disabled(!canWrite).accessibilityIdentifier(id)
    }

    private func swipes(_ r: Paying.Row) -> PayingSwipes { PayingSwipes(r: r, canWrite: canWrite, edit: { sheet = .edit(r) }, act: act) }

    // MARK: reading and saving

    private func load() async {
        let folder = store.folder
        do {
            let v = try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call("paying", [], folder: folder) }.value
            page = Paying.page(v)
            problem = page == nil ? "The answer had no list in it." : nil
        } catch { problem = NexusStore.words(error) }
    }

    /// `payingSet` on one (nil: a new one), with its Undo on the bar
    private func act(_ id: String?, _ fields: [(String, JSONValue)]) {
        guard canWrite else {
            store.toast = .init(message: "The folder is read-only here, so nothing was written.")
            return
        }
        Task {
            await store.changeBuild("payingSet", (id.map { [("id", .string($0))] } ?? []) + fields, file: Paying.file)
            await load()
        }
    }
}

/// A row's swipes: its email from the left, Edit and Stopped from the right (everything else is in its sheet).
private struct PayingSwipes: ViewModifier {
    let r: Paying.Row
    let canWrite: Bool
    let edit: () -> Void
    let act: (String?, [(String, JSONValue)]) -> Void

    func body(content: Content) -> some View {
        content
            .swipeActions(edge: .leading) {
                if !r.mail.isEmpty { Button { PayingSheet.openMail(r.mail) } label: { Label("Email", systemImage: "envelope") }.tint(Theme.accent) }
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                if canWrite {
                    Button { act(r.id, [("state", .string("stopped"))]) } label: { Label("Stopped", systemImage: "stop.circle") }.tint(Theme.soon)
                    Button(action: edit) { Label("Edit", systemImage: "pencil") }.tint(Theme.accent)
                }
            }
    }
}
