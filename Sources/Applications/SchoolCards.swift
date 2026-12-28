import NexusCore
import SwiftUI

// MARK: - a card

/// A titled card, the school page's and the tracker's unit.
struct AppsCard<Content: View>: View {
    var title: String?
    var count: Int?
    var trailing: String?
    var action: (String, () -> Void)?
    @ViewBuilder var content: Content

    init(title: String? = nil, count: Int? = nil, trailing: String? = nil, action: (String, () -> Void)? = nil, @ViewBuilder content: () -> Content) {
        self.title = title; self.count = count; self.trailing = trailing; self.action = action; self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                HStack {
                    SectionTitle(title: title, count: count == 0 ? nil : count)
                    if let trailing { Text(trailing).font(.nx(.caption)).foregroundStyle(.secondary) }
                    Spacer()
                    if let a = action { Button(a.0, action: a.1).font(.nx(.subheadline)) }
                }
            }
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Kit.rests, in: RoundedRectangle(cornerRadius: 14))
    }
}

// MARK: - About: Claude's research

struct AboutCard: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.openURL) private var openURL
    let school: School
    @State private var more = false

    var body: some View {
        let data = AppsData.shared
        let p = SchoolProfile(school.rawResearch["profile"])
        let busy = data.researching[school.id]
        AppsCard(title: "About", count: nil, action: busy == nil && p == nil ? ("Research it", { data.research(school, store: store) }) : nil) {
            if let busy { LoadingNote(what: busy, claude: true, now: true) }
            if let n = data.researchNote[school.id] { Text(n).font(.nx(.caption)).foregroundStyle(.secondary) }
            if let p {
                if !p.brief.isEmpty { Text(p.brief).font(.nx(.subheadline)) }
                if !p.city.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(p.city.name.isEmpty ? "The city" : p.city.name).font(.nx(.subheadline, .semibold))
                        if !p.city.about.isEmpty { Text(p.city.about).font(.nx(.subheadline)) }
                        let bits = [p.city.metro, p.city.population.isEmpty ? "" : "population \(p.city.population)", p.city.weather, p.city.cost.isEmpty ? "" : "cost of living \(p.city.cost)"].filter { !$0.isEmpty }
                        if !bits.isEmpty { Text(bits.joined(separator: " · ")).font(.nx(.caption)).foregroundStyle(.secondary) }
                    }
                }
                if !p.concerns.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Concerns").font(.nx(.subheadline, .semibold)).foregroundStyle(Theme.soon)
                        ForEach(p.concerns, id: \.l) { c in
                            Text("**\(c.l)**\(c.v.isEmpty ? "" : ": \(c.v)")").font(.nx(.subheadline))
                        }
                    }
                }
                if more || UIDevice.current.userInterfaceIdiom == .pad {
                    list("Opportunities", p.opportunities)
                    list("Things to do", p.todo)
                    if let g = p.greek, let v = SchoolProfile.greekOf(g) {
                        let lv = SchoolProfile.greekLevel(v)
                        HStack {
                            Text("Greek life").font(.nx(.subheadline, .semibold))
                            Spacer()
                            Text(pct(v) + (g.of.isEmpty ? "" : " (\(g.of))")).font(.nx(.subheadline)).foregroundStyle(lv < 0 ? Theme.soon : lv > 0 ? Theme.planned : .primary)
                        }
                    }
                    ForEach(p.extras, id: \.l) { x in
                        VStack(alignment: .leading, spacing: 1) { Text(x.l).font(.nx(.caption, .semibold)).foregroundStyle(.secondary); Text(x.v).font(.nx(.subheadline)) }
                    }
                    if !p.sources.isEmpty {
                        Text("From " + p.sources.map { SiteFacts.hostOf($0) }.filter { !$0.isEmpty }.prefix(6).joined(separator: ", ")).font(.nx(.caption)).foregroundStyle(.secondary)
                    }
                } else {
                    Button("More about \(school.short)") { more = true }.font(.nx(.subheadline))
                }
                if let c = p.checked { Text("Researched \(SiteFacts.fmtDate(c))\(p.v < SchoolProfile.version ? ": research again for the concerns" : "")").font(.nx(.caption)).foregroundStyle(.secondary) }
            } else if busy == nil {
                Text("Claude can look up what the school is like for an engineering student: each round's admit rate, the city, opportunities, Greek life and the concerns, every figure with its page.")
                    .font(.nx(.subheadline)).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func list(_ title: String, _ items: [String]) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.nx(.subheadline, .semibold))
                ForEach(items, id: \.self) { Text("• " + $0).font(.nx(.subheadline)) }
            }
        }
    }
}
