import SwiftUI
import NexusCore

/// Roadmap on the iPad and iPhone (ledger-66, the laptop's Roadmap at the top of Ideas): the user's asks by where they stand, most
/// pressing first (Owner unclear, Waits on you, Nobody on it, Being built, Built and waiting on his ship it, Later, Parked folded). Each says who is
/// on it, the next step and the branch; one waiting on him has the question and an answer box (the answer stays on the ask, where
/// the thread on it reads it); the ⋯ menu changes where it stands (Later picks the day it comes back; Shipped ticks it done), with
/// Undo on the bar. The same keys the laptop, Claude Duet and every thread write (NexusCore Roadmap), so the list is one list.
struct RoadmapSections: View {
    let model: IdeasModel
    let asks: [Idea]
    /// Status (the iPhone and a narrow iPad): its row stands under Roadmap's line, in the same section, so the line stays on the
    /// first screen (train 12: a Status section above it pushed the line off the iPhone's first screen)
    var status: RoadmapStatus? = nil
    @State private var answers: [String: String] = [:]
    @State private var parkedOpen = false
    @State private var whatsNew = false

    private var today: String { Days.today() }

    var body: some View {
        let secs = Roadmap.sections(asks, today: today)
        if !secs.isEmpty {
            Section {
                Text(Roadmap.countLine(asks, today: today)).font(.nx(.callout)).foregroundStyle(.secondary).accessibilityIdentifier("roadmap.line")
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
        ForEach(secs) { s in
            Section {
                if s.key != "parked" || parkedOpen { ForEach(s.asks) { x in row(x, s.key) } }
            } header: {
                HStack {
                    Text("\(s.title) · \(s.asks.count)").foregroundStyle(s.key == "unclear" ? .orange : s.key == "waiting" ? Theme.late : s.key == "built" ? Theme.accent : .secondary)
                    if s.key == "parked" {
                        Spacer()
                        Button(parkedOpen ? "Fold" : "Show") { withAnimation(Kit.snap) { parkedOpen.toggle() } }.font(.nx(.footnote)).buttonStyle(.borderless)
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("roadmap.sec.\(s.key)")
            } footer: {
                if s.key == "waiting" || s.key == "built" || s.key == "unclear" { Text(s.line) }
            }
        }
    }

    @ViewBuilder
    private func row(_ x: Idea, _ stands: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: icon(stands)).foregroundStyle(stands == "waiting" ? Theme.late : stands == "built" ? Theme.accent : .secondary)
                    .frame(width: 22).padding(.top, 2)
                VStack(alignment: .leading, spacing: 3) {
                    Text(x.shownTitle)
                    if stands == "waiting", let q = Roadmap.get(x, "waits") {
                        Text("Asks you: \(q)").font(.nx(.subheadline, .semibold)).foregroundStyle(Theme.late).accessibilityIdentifier("roadmap.waits")
                    }
                    let facts = factsOf(x, stands)
                    if !facts.isEmpty { Text(facts).font(.nx(.caption)).foregroundStyle(.secondary) }
                    if let a = Roadmap.get(x, "answer") {
                        let on: String = Roadmap.get(x, "answered").map { " " + $0 } ?? ""
                        Text("You answered\(on): \(a)").font(.nx(.footnote)).foregroundStyle(Theme.claude).accessibilityIdentifier("roadmap.answered")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                menu(x)
            }
            if stands == "unclear" {
                // one tap: whose it is
                HStack(spacing: 8) {
                    Button { model.claude(x) } label: { Label("Claude", systemImage: "sparkles") }
                        .buttonStyle(.bordered).controlSize(.small).accessibilityIdentifier("roadmap.claude")
                    Button { model.me(x) } label: { Text("Me") }
                        .buttonStyle(.bordered).controlSize(.small).accessibilityIdentifier("roadmap.me")
                }
                .disabled(model.error != nil)
                .padding(.leading, 32)
            }
            if stands == "waiting" {
                HStack(spacing: 8) {
                    TextField("Your answer", text: Binding(get: { answers[x.id] ?? "" }, set: { answers[x.id] = $0 }), axis: .vertical)
                        .lineLimit(1...4)
                        .textFieldStyle(.roundedBorder)
                        .submitLabel(.send)
                        .onSubmit { send(x) }
                        .accessibilityIdentifier("roadmap.answer")
                    Button("Answer") { send(x) }
                        .buttonStyle(.borderedProminent).controlSize(.small)
                        .disabled((answers[x.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.error != nil)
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
        let t = answers[x.id] ?? ""
        if model.answer(x, t) { answers[x.id] = nil }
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
        Menu {
            Section("Where it stands") {
                Button { model.setAsk(x, ["status": "asked"], message: "Nobody on it: \(x.shownTitle)") } label: { Label("Nobody on it", systemImage: "tray") }
                Button { model.setAsk(x, ["status": "building"], message: "Being built: \(x.shownTitle)") } label: { Label("Being built", systemImage: "hammer") }
                Button { model.setAsk(x, ["status": "built"], message: "Built, waits on ship it: \(x.shownTitle)") } label: { Label("Built, waits on ship it", systemImage: "checkmark.seal") }
                Menu {
                    ForEach(laterDays) { d in
                        Button(d.label) { model.setAsk(x, ["status": "later", "due": d.day], message: "Later, back \(Days.label(d.day)): \(x.shownTitle)") }
                    }
                } label: { Label("Later…", systemImage: "calendar") }
                Button { model.setAsk(x, ["status": "parked"], message: "Parked: \(x.shownTitle)") } label: { Label("Park", systemImage: "pause.circle") }
                Button { model.setAsk(x, ["status": "shipped"], message: "Shipped: \(x.shownTitle)") } label: { Label("Shipped", systemImage: "checkmark.circle") }
            }
            Section("Who does it") {
                Button { model.claude(x) } label: { Label("Claude", systemImage: "sparkles") }
                Button { model.me(x) } label: { Label("Me", systemImage: "person") }
                Button { model.unclear(x) } label: { Label("Owner unclear", systemImage: "person.crop.circle.badge.questionmark") }
            }
        } label: {
            Image(systemName: "ellipsis.circle").font(.nx(.title3)).foregroundStyle(.secondary).frame(width: 36, height: 30)
        }
        .disabled(model.error != nil)
        .accessibilityLabel("Where it stands")
        .accessibilityIdentifier("roadmap.menu")
    }

    struct LaterDay: Identifiable { let label: String; let day: String; var id: String { day } }
    /// the days a later can come back on: next week, in two weeks, next month
    private var laterDays: [LaterDay] {
        [.init(label: "In a week", day: Days.add(today, 7)), .init(label: "In two weeks", day: Days.add(today, 14)), .init(label: "In a month", day: Days.add(today, 30))]
    }
}
