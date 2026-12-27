import SwiftUI
import NexusCore

/// Queries on a side project's page (ProjectPart), as the laptop's screens/Queries.tsx: the people who wrote to the project's own
/// mailbox, those who need him first, what they ask in a line and how it stands. Tap one for their words, how to reach them and the
/// follow-ups (QueryPersonView). It shows only for a project with a mailbox, which is connected on the laptop.
struct QueriesCard: View {
    let project: String
    @Environment(NexusStore.self) private var store
    @State private var model = QueriesModel.shared
    @State private var opened: Opened?
    @State private var closedToo = false
    @State private var looking = false

    struct Opened: Identifiable { let id: String }

    var body: some View {
        let page = model.pages[project]
        VStack(alignment: .leading, spacing: 10) {
            head(page)
            if let t = model.trouble[project] {
                notice("Can't reach the queries now. " + t, id: "queries-offline")
            } else if let t = page?.trouble, !t.isEmpty {
                notice(t, id: "queries-trouble")
            }
            if let page { list(page) }
        }
        .sheet(item: $opened) { o in QueryPersonView(project: project, id: o.id).environment(store) }
    }

    private func head(_ page: Queries.Page?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("Queries").font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("queries-title")
            if let page, page.waiting > 0 {
                Text(Queries.waitingWords(page.waiting)).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                    .accessibilityIdentifier("queries-waiting")
            }
            Spacer(minLength: 8)
            if let b = page?.mailbox, b.connected {
                Button { readNow() } label: {
                    HStack(spacing: 5) {
                        Text(looking ? "Looking…" : Queries.readWords(b, now: Date())).lineLimit(1)
                        Image(systemName: "arrow.clockwise").imageScale(.small)
                    }
                    .font(.nx(.caption)).foregroundStyle(Kit.muted)
                    .frame(minHeight: 32)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(looking)
                .accessibilityLabel("Look for new mail. " + Queries.readWords(b, now: Date()))
                .accessibilityIdentifier("queries-read-now")
            }
        }
    }

    private func notice(_ words: String, id: String) -> some View {
        Text(words)
            .font(.nx(.callout)).foregroundStyle(Kit.muted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .kitSurface()
            .accessibilityIdentifier(id)
    }

    @ViewBuilder
    private func list(_ page: Queries.Page) -> some View {
        let shown: [Queries.Person] = closedToo ? page.open + page.closed : page.open
        VStack(spacing: 0) {
            if shown.isEmpty {
                Text(page.emptyWords)
                    .font(.nx(.callout)).foregroundStyle(Kit.muted)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(16)
                    .accessibilityIdentifier("queries-empty")
            }
            ForEach(Array(shown.enumerated()), id: \.element.id) { i, p in
                if i > 0 { Kit.line.frame(height: 1) }
                QueryRow(person: p) { opened = Opened(id: p.id) }.padding(.horizontal, 14)
            }
            HStack(spacing: 4) {
                if !page.closed.isEmpty {
                    Button(closedToo ? "Hide closed" : "\(page.closed.count) closed") { withAnimation(Kit.spring) { closedToo.toggle() } }
                        .padding(12)
                        .accessibilityIdentifier("queries-closed")
                }
                // a handful is read here; more of them are looked through on their own page
                if page.people.count > 3 {
                    NavigationLink { QueriesView(project: project) } label: { Label("Sort and filter", systemImage: "tablecells").padding(12).contentShape(Rectangle()) }
                        .accessibilityIdentifier("queries-all")
                }
            }
            .font(.nx(.subheadline, .medium))
        }
        .kitSurface()
    }

    private func readNow() {
        looking = true
        Task { @MainActor in
            do { try await model.readNow(project) } catch { store.toast = .init(message: QueriesModel.words(error)) }
            looking = false
        }
    }
}

/// One of them in a list (the project's page and QueriesView): who, how it stands, when they wrote and what they ask.
struct QueryRow: View {
    let person: Queries.Person
    let open: () -> Void

    var body: some View {
        let status = Queries.statusWords(person, now: Date())
        let heard = Queries.day(person.heard, now: Date())
        Button(action: open) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(person.who).font(.nx(.body, .medium)).foregroundStyle(Kit.ink).lineLimit(1)
                    QueryStatusChip(person: person, words: status)
                    Spacer(minLength: 8)
                    Text(heard).font(.nx(.caption)).foregroundStyle(Kit.muted).lineLimit(1)
                }
                if !person.ask.isEmpty {
                    Text(person.ask).font(.nx(.callout)).foregroundStyle(Kit.muted).lineLimit(2).multilineTextAlignment(.leading)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel([person.who, status, person.ask, "wrote " + heard].filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityHint("Opens their words and the follow-ups")
        .accessibilityIdentifier("query-row-" + person.id)
    }
}

/// New and Replied in the accent (they need him), the rest quiet.
struct QueryStatusChip: View {
    let person: Queries.Person
    let words: String
    var body: some View {
        Chip(text: words, color: person.needsYou ? Theme.accent : .secondary, strong: person.needsYou)
            .lineLimit(1)
            .fixedSize()
    }
}
