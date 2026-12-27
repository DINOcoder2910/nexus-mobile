import SwiftUI
import NexusCore

/// Roadmap's line over the table (how many asks, how many wait on him), what each update brought, and Status where there is no column
/// beside for it. The asks themselves are rows of the table under it (IdeasView, NexusCore RoadmapTable).
struct RoadmapHead: View {
    let asks: [Idea]
    /// Status (the iPhone and a narrow iPad): its row stands under Roadmap's line, in the same section, so the line stays on the
    /// first screen (train 12: a Status section above it pushed the line off the iPhone's first screen)
    var status: RoadmapStatus? = nil
    @State private var whatsNew = false

    var body: some View {
        if asks.contains(where: Roadmap.isAsk) {
            Section {
                Text(Roadmap.countLine(asks, today: Days.today())).font(.nx(.callout)).foregroundStyle(.secondary).accessibilityIdentifier("roadmap.line")
                // as the laptop's Roadmap › Ships: what each update brought (Screens/WhatsNewView.swift)
                Button { whatsNew = true } label: { Label("What's new in each update", systemImage: "sparkles").font(.nx(.callout)) }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("roadmap-whats-new")
                    .sheet(isPresented: $whatsNew, onDismiss: { WhatsNew.shared.seen() }) { NavigationStack { WhatsNewView(closes: true) } }
                if let status { status }
            } header: {
                Label("Roadmap: everything you asked for", systemImage: "map").font(.nx(.headline)).foregroundStyle(.primary)
            }
        } else if let status {
            // nothing open to head (only landed today, say): Status stands as a section of its own
            RoadmapStatus(items: status.items, show: status.show)
        }
    }
}

/// An ask as a row (ledger-66, the laptop's Roadmap): who is on it, the next step and the branch; one waiting on him has the question
/// and an answer box (the answer stays on the ask, where the thread on it reads it); the ⋯ menu changes where it stands (Later picks
/// the day it comes back; Shipped ticks it done), with Undo on the bar. The same keys the laptop, Claude Duet and every thread write
/// (NexusCore Roadmap), so the list is one list.
struct RoadmapAskRow: View {
    let model: IdeasModel
    let x: Idea
    @Binding var answer: String

    private var today: String { Days.today() }

    var body: some View {
        // (whose it is comes first, whatever its status says)
        row(x, Roadmap.unclear(x) ? "unclear" : Roadmap.standing(x, today: today))
    }

    @ViewBuilder
    private func row(_ x: Idea, _ stands: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: icon(stands)).foregroundStyle(stands == "waiting" ? Theme.late : stands == "built" ? Theme.accent : .secondary)
                    .frame(width: 22).padding(.top, 2)
                VStack(alignment: .leading, spacing: 3) {
                    Text(written: x.shownTitle, links: false)
                    if stands == "waiting", let q = Roadmap.get(x, "waits") {
                        Text(written: "Asks you: \(q)").font(.nx(.subheadline, .semibold)).foregroundStyle(Theme.late).accessibilityIdentifier("roadmap.waits")
                    }
                    let facts = factsOf(x, stands)
                    if !facts.isEmpty { Text(facts).font(.nx(.caption)).foregroundStyle(.secondary) }
                    if let a = Roadmap.get(x, "answer") {
                        let on: String = Roadmap.get(x, "answered").map { " " + $0 } ?? ""
                        Text(written: "You answered\(on): \(a)").font(.nx(.footnote)).foregroundStyle(Theme.claude).accessibilityIdentifier("roadmap.answered")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                menu(x)
            }
            if stands == "unclear" {
                // one tap: whose it is
                HStack(spacing: 8) {
                    Button { model.claude(x) } label: { Label("Claude", systemImage: "sparkles") }
                        .softButton().controlSize(.small).accessibilityIdentifier("roadmap.claude")
                    Button { model.me(x) } label: { Text("Me") }
                        .softButton().controlSize(.small).accessibilityIdentifier("roadmap.me")
                }
                .disabled(model.error != nil)
                .padding(.leading, 32)
            }
            if stands == "waiting" {
                HStack(spacing: 8) {
                    WrittenField(text: $answer, placeholder: "Your answer", boxed: true, id: "roadmap.answer", hint: "send") { send(x) }
                    Button("Answer") { send(x) }
                        .mainButton().controlSize(.small)
                        .disabled(answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.error != nil)
                        .accessibilityIdentifier("roadmap.answer.send")
                }
                .padding(.leading, 32)
            }
        }
        .padding(.vertical, 2)
        .id(x.id) // (the one box and nexus://idea links scroll to it)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("roadmap.ask." + x.id)
    }

    private func send(_ x: Idea) {
        if model.answer(x, answer) { answer = "" }
    }

    private func icon(_ s: String) -> String {
        switch s {
        case "unclear": return "person.crop.circle.badge.questionmark"
        case "waiting": return "questionmark.bubble"
        case "building": return "hammer"
        case "built": return "checkmark.seal"
        case "later": return "calendar"
        case "parked": return "pause.circle"
        default: return "tray"
        }
    }

    private func factsOf(_ x: Idea, _ stands: String) -> String {
        var f: [String] = []
        if let o = Roadmap.get(x, "owner"), !o.hasPrefix("http") { f.append(o) }
        if let n = Roadmap.get(x, "next") { f.append("Next: \(n)") }
        if stands == "later", let d = Roadmap.get(x, "due") { f.append("Back \(Days.label(d))") }
        if Roadmap.status(x) == "later", stands == "asked", let d = Roadmap.get(x, "due") { f.append("Was later, back since \(Days.label(d))") }
        if let b = Roadmap.get(x, "branch") { f.append(b) }
        f.append(Roadmap.addedLine(x)) // he or a Claude (the laptop's ask-who)
        return f.joined(separator: " · ")
    }

    private func menu(_ x: Idea) -> some View {
        Menu { RoadmapAskMenu(model: model, x: x) } label: {
            Image(systemName: "ellipsis.circle").font(.nx(.title3)).foregroundStyle(.secondary).frame(width: 36, height: 30)
        }
        .disabled(model.error != nil)
        .accessibilityLabel("Where it stands")
        .accessibilityIdentifier("roadmap.menu")
    }
}

/// Where an ask stands and who does it: its ⋯, and its hold menu in the table.
struct RoadmapAskMenu: View {
    let model: IdeasModel
    let x: Idea
    private var today: String { Days.today() }

    var body: some View {
        Group {
            SwiftUI.Section("Where it stands") {
                Button { model.setAsk(x, ["status": "asked"], message: "Nobody on it: \(x.shownTitle)") } label: { Label("Nobody on it", systemImage: "tray") }
                Button { model.setAsk(x, ["status": "building"], message: "Being built: \(x.shownTitle)") } label: { Label("Being built", systemImage: "hammer") }
                Button { model.setAsk(x, ["status": "built"], message: "Built, ships by itself: \(x.shownTitle)") } label: { Label("Built, ships by itself", systemImage: "checkmark.seal") }
                Menu {
                    ForEach(laterDays) { d in
                        Button(d.label) { model.setAsk(x, ["status": "later", "due": d.day], message: "Later, back \(Days.label(d.day)): \(x.shownTitle)") }
                    }
                } label: { Label("Later…", systemImage: "calendar") }
                Button { model.setAsk(x, ["status": "parked"], message: "Parked: \(x.shownTitle)") } label: { Label("Park", systemImage: "pause.circle") }
                Button { model.setAsk(x, ["status": "shipped"], message: "Shipped: \(x.shownTitle)") } label: { Label("Shipped", systemImage: "checkmark.circle") }
            }
            SwiftUI.Section("Who does it") {
                Button { model.claude(x) } label: { Label("Claude", systemImage: "sparkles") }
                Button { model.me(x) } label: { Label("Me", systemImage: "person") }
                Button { model.unclear(x) } label: { Label("Owner unclear", systemImage: "person.crop.circle.badge.questionmark") }
            }
        }
        .disabled(model.error != nil)
    }

    struct LaterDay: Identifiable { let label: String; let day: String; var id: String { day } }
    /// the days a later can come back on: next week, in two weeks, next month
    private var laterDays: [LaterDay] {
        [.init(label: "In a week", day: Days.add(today, 7)), .init(label: "In two weeks", day: Days.add(today, 14)), .init(label: "In a month", day: Days.add(today, 30))]
    }
}
