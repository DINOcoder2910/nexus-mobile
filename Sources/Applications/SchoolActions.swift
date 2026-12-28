import NexusCore
import SwiftUI

// What can be done with a school, drawn by its page (SchoolPage.swift) and by the picked school beside the list (SchoolSide.swift):
// the one next step, Claude's menu, the ... menu, its result, its results day and its offer.

/// The one next step, by where it stands.
struct SchoolNextStep: View {
    @Environment(NexusStore.self) private var store
    let s: School
    let m: AppsModel
    let desk: SchoolDesk
    private var writable: Bool { store.snapshot.readOnlyReason == nil }

    var body: some View {
        if s.dropped {
            Button { AppsData.shared.edit(store) { e, _ in try e.restore(s) } } label: { Label("Put back on the list", systemImage: "arrow.uturn.backward") }
                .mainButton().tint(Theme.accent)
        } else {
            switch SchoolStretch.phase(s) {
            case .considering:
                Menu {
                    ForEach(Apps.roundKeys, id: \.self) { k in
                        Button { desk.start(s, k, m, store) } label: {
                            Text("\(SchoolStretch.roundLong[k] ?? k)\(s.research.rounds[k]?.dl.map { ", due \(Apps.short($0))" } ?? "")")
                        }
                    }
                } label: { Label("Start applying", systemImage: "flag.checkered") }
                .mainButton().tint(Theme.accent)
                .accessibilityIdentifier("school-start")
            case .before:
                Button { AppsData.shared.edit(store) { e, m in try e.setApplied(s, true, model: m, today: store.today) } } label: { Label("Mark as applied", systemImage: "paperplane").lineLimit(1).fixedSize() }
                    .mainButton().tint(Theme.accent)
                    .accessibilityIdentifier("school-applied")
            case .sent:
                if desk.canDecide && writable {
                    Menu { ResultChoices(school: s) } label: { Label("Add the result", systemImage: "envelope.open").lineLimit(1).fixedSize() }
                        .mainButton().tint(Theme.accent)
                        .accessibilityIdentifier("school-result")
                }
            case .answered:
                if AppsResults.decision(s.raw)?.result == "admitted", AppsResults.offer(s.raw) == nil, desk.canOffer, writable {
                    Button { desk.offering = true } label: { Label("Add the offer", systemImage: "dollarsign.circle") }
                        .mainButton().tint(Theme.accent)
                        .accessibilityIdentifier("school-offer")
                }
            }
        }
    }
}

/// The one Claude button: what it can do for this school. Each answer lands where it belongs on its page.
struct SchoolClaudeMenu: View {
    @Environment(NexusStore.self) private var store
    let s: School
    let m: AppsModel
    let desk: SchoolDesk
    private var writable: Bool { store.snapshot.readOnlyReason == nil }

    var body: some View {
        Menu { SchoolClaudeItems(s: s, m: m, desk: desk) } label: {
            HStack(spacing: 6) { Image(systemName: "sparkles"); Text("Ask Claude"); Image(systemName: "chevron.down").font(.nx(.caption2, .semibold)) }
        }
        .menuStyle(.button)
        .buttonStyle(KitButtonStyle(kind: .claude))
        .frame(minHeight: 44)
        .disabled(!writable)
        .accessibilityLabel("Ask Claude")
        .accessibilityIdentifier("school-claude")
    }
}

struct SchoolClaudeItems: View {
    @Environment(NexusStore.self) private var store
    let s: School
    let m: AppsModel
    let desk: SchoolDesk

    var body: some View {
        let done = s.rawResearch["profile"] != nil
        Button { AppsData.shared.research(s, store: store) } label: { Label(done ? "Research again" : "Research this school", systemImage: "magnifyingglass") }
            .disabled(AppsData.shared.researching[s.id] != nil)
        if !s.dropped { Button { desk.checking = true } label: { Label("Check the school's site", systemImage: "checkmark.seal") } }
        if AppsData.askHandler != nil {
            Button { AppsData.askHandler?("\(s.name)'s page", m.claudeContext(current: s, notesExist: { DataFolder.text(store.folder, $0.folder + "/notes.md") != nil })) } label: { Label("Ask about \(s.short)", systemImage: "bubble.left.and.text.bubble.right") }
        }
    }
}

/// Everything else, in the ⋯ menu.
struct SchoolMoreMenu: View {
    @Environment(NexusStore.self) private var store
    let s: School
    let m: AppsModel
    let r: UniRow?
    let desk: SchoolDesk
    var go: (Screen) -> Void
    private var writable: Bool { store.snapshot.readOnlyReason == nil }

    var body: some View {
        Menu { SchoolMoreItems(s: s, m: m, r: r, desk: desk, go: go) } label: { Label("More", systemImage: "ellipsis.circle") }
        .disabled(!writable)
        .accessibilityIdentifier("school-more")
    }
}

struct SchoolMoreItems: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.openURL) private var openURL
    let s: School
    let m: AppsModel
    let r: UniRow?
    let desk: SchoolDesk
    var go: (Screen) -> Void

    var body: some View {
        Section {
            if s.applying {
                if desk.canDecide {
                    Menu(AppsResults.decision(s.raw) == nil ? "Record a result" : "Change the result") { ResultChoices(school: s) }
                }
                Menu("Round") {
                    ForEach(Apps.roundKeys, id: \.self) { k in
                        Button { AppsData.shared.edit(store) { e, _ in try e.setRound(s, k) } } label: { if s.round == k { Label(Apps.roundLong[k] ?? k, systemImage: "checkmark") } else { Text(Apps.roundLong[k] ?? k) } }
                    }
                }
                Button { desk.dateText = s.internalDate ?? ""; desk.settingDate = true } label: { Label("Your own date", systemImage: "calendar") }
                if s.applied != nil {
                    Button { AppsData.shared.edit(store) { e, m in try e.setApplied(s, false, model: m, today: store.today) } } label: { Label("Not applied yet", systemImage: "arrow.uturn.backward") }
                }
                Button { AppsData.shared.edit(store) { e, m in try e.moveBack(s, model: m) } } label: { Label("Back to Considering", systemImage: "arrow.down.to.line") }
            }
            Button { go(.workstream(s.id)) } label: { Label("Its tasks and files", systemImage: "folder") }
            if let u = r?.u?.url, let url = URL(string: u) { Button { openURL(url) } label: { Label("Website", systemImage: "safari") } }
        }
        if let r, r.u == nil, AppsData.shared.db != nil {
            let cands = Unis.link(s, AppsData.shared.db).cands
            if !cands.isEmpty {
                Menu("Link to the database") {
                    ForEach(cands) { u in Button(u.full) { AppsData.shared.edit(store) { e, _ in try e.link(s, to: u) } } }
                }
            }
        }
        if !s.dropped {
            Section {
                Button(role: .destructive) { AppsData.shared.edit(store) { e, m in try e.remove(s, model: m) } } label: { Label("Remove from the list", systemImage: "minus.circle") }
            }
        }
    }
}

/// A result by hand, as the laptop's school page records it: the decision and its next steps as the school's tasks.
struct SchoolResultMenu: View {
    let s: School

    var body: some View {
        Menu {
            ResultChoices(school: s)
        } label: { Label("Change", systemImage: "envelope.open").frame(minHeight: 44).contentShape(Rectangle()) }
        .font(.nx(.subheadline))
        .accessibilityIdentifier("school-result")
    }
}

/// An admit's offer: what a year costs after grants, then what it is made of and the two days that follow from it.
struct SchoolOffer: View {
    @Environment(NexusStore.self) private var store
    let s: School
    let desk: SchoolDesk
    private var writable: Bool { store.snapshot.readOnlyReason == nil }

    var body: some View {
        let offer = AppsResults.offer(s.raw)
        if let o = offer {
            if let n = o.net {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Net cost a year").font(.nx(.caption)).foregroundStyle(.secondary)
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline, spacing: 10) { netCost(n); overFour(n) }
                        VStack(alignment: .leading, spacing: 2) { netCost(n); overFour(n) }
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("school-net")
            }
            ForEach(Self.lines(o, s, today: store.today), id: \.0) { line in
                HStack(alignment: .firstTextBaseline) {
                    Text(line.0).font(.nx(.subheadline)).foregroundStyle(.secondary)
                    Spacer()
                    Text(line.1).font(.nx(.subheadline).monospacedDigit())
                }
            }
            if !o.note.isEmpty { Text(written: o.note).font(.nx(.caption)).foregroundStyle(.secondary) }
            if desk.canOffer && writable {
                Button("Change the offer") { desk.offering = true }
                    .softButton()
                    .accessibilityIdentifier("school-offer")
            }
        } else {
            Text(desk.canOffer ? "The cost, grants and reply day come from the aid letter." : "Add the offer on the laptop: this \(Device.name)'s Nexus is older.")
                .font(.nx(.subheadline)).foregroundStyle(.secondary)
        }
    }

    private func netCost(_ n: Double) -> some View { Text(AppsResults.money(n)).font(.nx(.title2, .bold).monospacedDigit()).foregroundStyle(Kit.ink) }
    private func overFour(_ n: Double) -> some View { Text("\(AppsResults.money(n * 4)) over 4 years").font(.nx(.subheadline)).foregroundStyle(.secondary) }

    /// The days the offer doesn't name are the usual ones, and say so.
    static func lines(_ o: AppsResults.Offer, _ s: School, today: String) -> [(String, String)] {
        let reply = SchoolStretch.replyDay(s, today: today), left = Days.between(today, reply)
        let term = SchoolStretch.termDay(s, today: today)
        var out: [(String, String)] = []
        if let c = o.cost { out.append(("Cost a year", AppsResults.money(c))) }
        if let g = o.grants { out.append(("Grants a year", AppsResults.money(g))) }
        if let l = o.loans { out.append(("Loans a year", AppsResults.money(l))) }
        if let w = o.work { out.append(("Work-study a year", AppsResults.money(w))) }
        out.append(("Reply by", "\(Days.label(reply))\(o.reply == nil ? " (usual)" : ""), \(AppsSeason.inDays(left))"))
        if let p = o.deposit { out.append(("Deposit", AppsResults.money(p))) }
        out.append(("Term starts", "\(Days.label(term))\(o.start == nil ? " (usual)" : "")"))
        return out
    }
}

/// "Results come out Tue 15 Dec at 7pm · 8 days left" until the result is in (and after a deferral or a waitlist), as the
/// laptop's school page; Set the day / Change where this core keeps its key date.
struct SchoolResultsDay: View {
    @Environment(NexusStore.self) private var store
    let s: School
    let desk: SchoolDesk

    var body: some View {
        let r = AppsResults.resultsDay(s.raw)
        let editable = desk.canResultsDay && store.snapshot.readOnlyReason == nil
        return HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: "calendar.badge.clock").foregroundStyle(.secondary)
            if let r {
                Text(AppsResults.resultsLine(r, today: store.today)).font(.nx(.subheadline))
                    .accessibilityIdentifier("school-results-day")
            } else {
                Text("Results come out: the day, from the portal or email").font(.nx(.subheadline)).foregroundStyle(.secondary)
            }
            Spacer()
            if editable {
                Button(r == nil ? "Set the day" : "Change") {
                    desk.resultsDayText = r?.on ?? ""
                    desk.resultsAtText = r?.at ?? ""
                    desk.editingResultsDay = true
                }
                .font(.nx(.subheadline))
                .accessibilityIdentifier("school-results-set")
            }
        }
    }
}
