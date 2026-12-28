import SwiftUI
import NexusCore

/// Beside the Roadmap while nothing is picked (the laptop's AsksAside.tsx), a sheet where there is no room: where his asks stand in one
/// bar, the questions waiting on him, and what shipped lately. A group goes to it in the list, anything else opens that ask.
struct RoadmapStands: View {
    let page: RoadmapPage
    let toGroup: (Roadmap.Stand) -> Void
    let toAsk: (String) -> Void
    @Environment(\.space) private var space

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: space.partGap + 6) {
                if !page.stands.isEmpty {
                    DetailPart("Where your asks stand") {
                        bar.padding(.vertical, 4)
                        VStack(spacing: 0) {
                            ForEach(page.stands) { s in
                                line(s.name, dot: Self.color(s.id), end: "\(s.count)") { toGroup(s) }.accessibilityIdentifier("roadmap.side.\(s.id)")
                            }
                        }
                    }
                }
                if !page.questions.isEmpty {
                    DetailPart("Questions for you") {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(page.questions.prefix(6)) { x in question(x) }
                            if page.questions.count > 6, let needs = page.stands.first(where: { $0.id == "needs" }) {
                                Button("\(page.questions.count - 6) more") { toGroup(needs) }.buttonStyle(KitButtonStyle(kind: .plain, small: true))
                            }
                        }
                    }
                }
                DetailPart("Shipped lately") {
                    if page.shipped.isEmpty { Text("Nothing in the last two weeks.").foregroundStyle(Kit.muted) }
                    VStack(spacing: 0) {
                        ForEach(page.shipped) { x in
                            line(x.shownTitle, end: Roadmap.dayName(x.done ?? "", today: page.today), quiet: true) { toAsk(x.id) }.accessibilityIdentifier("roadmap.side.shipped")
                        }
                    }
                }
                HStack(spacing: 8) {
                    Text("Claude runs on").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                    Spacer(minLength: 8)
                    ClaudeModeChip(small: true)
                }
            }
            .padding(.horizontal, space.colPad)
            .padding(.top, 16).padding(.bottom, Device.isPhone ? 16 : 72)
        }
    }

    static func color(_ stand: String) -> Color {
        switch stand {
        case "needs": return Theme.soon
        case "building": return Theme.claude
        case "ship": return Theme.accent
        case "asked": return Kit.muted
        case "later": return Kit.faint
        default: return Kit.faint.opacity(0.5)
        }
    }

    private var bar: some View {
        let all = max(1, page.stands.reduce(0) { $0 + $1.count })
        return GeometryReader { g in
            let room = max(0, g.size.width - 2 * CGFloat(page.stands.count - 1))
            HStack(spacing: 2) {
                ForEach(page.stands) { s in Self.color(s.id).frame(width: room * CGFloat(s.count) / CGFloat(all)) }
            }
        }
        .frame(height: 6)
        .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
        .accessibilityElement()
        .accessibilityLabel(page.stands.map { "\($0.name) \($0.count)" }.joined(separator: ", "))
        .accessibilityIdentifier("roadmap.side")
    }

    private func line(_ name: String, dot: Color? = nil, end: String, quiet: Bool = false, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            HStack(spacing: 10) {
                if let dot { Circle().fill(dot).frame(width: 8, height: 8) }
                Text(written: name, links: false).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                Text(end).foregroundStyle(quiet ? Kit.muted : Kit.ink).monospacedDigit().lineLimit(1).fixedSize()
            }
            .frame(minHeight: max(36, space.tap))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func question(_ x: Idea) -> some View {
        Button { toAsk(x.id) } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(written: x.shownTitle, links: false).fontWeight(.medium)
                Text(written: Roadmap.get(x, "waits") ?? "", links: false).foregroundStyle(Kit.muted)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("roadmap.side.wait")
    }
}

/// Everything the Roadmap draws out of its file, worked out once for each change of it: an ask's keys are YAML, too slow to read for
/// every row on every draw.
struct RoadmapPage {
    var today = ""
    var rows: [RoadmapRow] = []
    var columns: [DataColumn<RoadmapRow>] = []
    var said: [String: RoadmapSaid] = [:]
    var stands: [Roadmap.Stand] = []
    var questions: [Idea] = []
    var shipped: [Idea] = []
    /// "6 open asks: 1 waits on you, …"
    var line = ""
    /// the same in the few words an iPhone has room for: "21 open · 4 need you · 4 being built"
    var short = ""
    /// waiting to be sorted
    var new = 0
    var asks: Bool { !stands.isEmpty }

    init(_ items: [Idea], today: String) {
        self.today = today
        rows = Roadmap.rows(items, today: today)
        columns = Roadmap.columns(rows, today: today)
        said = Dictionary(rows.map { ($0.id, Roadmap.said($0.x, today: today)) }, uniquingKeysWith: { a, _ in a })
        stands = Roadmap.stand(rows)
        questions = rows.filter { $0.at == "needs" && Roadmap.status($0.x) == "waiting" && Roadmap.get($0.x, "waits") != nil }.map(\.x)
        shipped = Roadmap.shippedLately(items, today: today)
        line = Roadmap.countLine(items, today: today)
        short = Roadmap.shortLine(stands)
        new = rows.filter { $0.at == "new" }.count
    }
}

/// the page as last worked out, while the list and the day are the same
@MainActor
final class RoadmapPageMemo {
    private var items: [Idea] = []
    private var page: RoadmapPage?
    func page(_ items: [Idea]) -> RoadmapPage {
        let today = Days.today()
        if let page, page.today == today, self.items == items { return page }
        let p = RoadmapPage(items, today: today)
        (self.items, page) = (items, p)
        return p
    }
}
