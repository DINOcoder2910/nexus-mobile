import SwiftUI
import NexusCore

/// What a unit's page asks the shared backend for: where to learn it from (a course's unit) and how much of its practice went right.
@Observable
final class StudyUnitReads {
    private(set) var links: [JSONValue] = []
    private(set) var right: Double?

    @MainActor
    func load(_ id: String, _ code: String, folder: URL) async {
        if case .success(let v) = await ChemP1.call("studyUnit", [("id", .string(id)), ("code", .string(code))], folder: folder) {
            links = v["learn"]?.array ?? []
        }
        if case .success(let v) = await ChemP1.call("studyMastery", [("id", .string(id))], folder: folder) {
            let u = MasteryMap(v).units.first { $0.code == code }
            right = (u?.papersTried ?? 0) > 0 ? u?.papersRight : nil
        }
    }
}

/// One of a unit's three cards (the laptop's `useWays`): what it says and where its button goes.
struct StudyWay: Identifiable {
    enum Goes { case lesson(String), link(URL), bank(BankFilter?), deck(String) }
    let id: StudyUnitPlan.Way
    /// there is something left to do in it
    let live: Bool
    let facts: String
    let button: String
    let goes: Goes
    /// Learn's lessons of the unit, all of them
    var lessons = 0

    var name: String { id == .learn ? "Learn it" : id == .practise ? "Practise" : "Remember" }
    var icon: String { id == .learn ? "lightbulb" : id == .practise ? "rectangle.stack" : "arrow.clockwise" }
    var testId: String { id == .learn ? "learn-unit" : id == .practise ? "unit-bank-go" : "study-review-all" }

    static func of(_ s: StudyLibrary.Study, _ u: StudyUnits.Unit?, _ reads: StudyUnitReads) -> [StudyWay] {
        [learn(s, u, reads), practise(s, u, reads), remember(s, u)].compactMap { $0 }
    }

    static func lit(_ ways: [StudyWay], _ u: StudyUnits.Unit?) -> StudyUnitPlan.Way? {
        StudyUnitPlan.lit(Set(ways.filter(\.live).map(\.id)), done: u?.status == "done")
    }

    private static func plural(_ n: Int, _ word: String) -> String { "\(n) \(word)\(n == 1 ? "" : "s")" }

    private static func learn(_ s: StudyLibrary.Study, _ u: StudyUnits.Unit?, _ reads: StudyUnitReads) -> StudyWay? {
        guard let u else { return nil }
        let map = LearnMap.shared.courses[s.id]
        if let mine = map?.unit(u.code) {
            let done = LearnUnitSection.done(mine), all = mine.lessons.count
            guard let next = mine.lessons.first(where: { !$0.done }) else {
                return StudyWay(id: .learn, live: false, facts: all == 1 ? "Its lesson is done" : "All \(all) lessons done", button: "Go over it",
                                goes: .lesson("unit:" + mine.code), lessons: all)
            }
            let begun = done > 0 || (map?.next?.id == next.id && map?.begun == true)
            let word = (begun ? "Carry on" : "Start") + (next.minutes > 0 ? ", \(next.minutes) min" : "")
            return StudyWay(id: .learn, live: true, facts: "\(next.title) is next. \(done) of \(plural(all, "lesson")) done", button: word,
                            goes: .lesson(next.id), lessons: all)
        }
        guard let l = reads.links.first, let url = l["url"]?.string.flatMap(URL.init(string:)) else { return nil }
        return StudyWay(id: .learn, live: true, facts: l["title"]?.string ?? "Its lectures", button: l["kind"]?.string == "watch" ? "Watch the lectures" : "Open it", goes: .link(url))
    }

    private static func practise(_ s: StudyLibrary.Study, _ u: StudyUnits.Unit?, _ reads: StudyUnitReads) -> StudyWay? {
        guard let u, let stand = StandLibrary.shared.stands[s.id] else { return nil }
        guard let b = stand.units[u.code], b.questions > 0 else {
            if s.sheets.sheets.isEmpty { return nil }
            return StudyWay(id: .practise, live: false, facts: "No past question is sorted under this unit yet", button: "Open the bank", goes: .bank(nil))
        }
        var parts = ["\(b.done) of \(plural(b.questions, "question")) done"]
        if b.hard > 0 { parts.append("\(b.hard) hard") }
        if b.review > 0 { parts.append("\(b.review) to review later") }
        var facts = parts.joined(separator: ", ")
        if let r = reads.right { facts += ". \(Int((r * 100).rounded()))% right so far" }
        var f = BankFilter()
        f.unit = u.code
        if b.left > 0 { f.mark = "none" }
        return StudyWay(id: .practise, live: b.left > 0, facts: facts, button: b.left > 0 ? "Practise the \(b.left) left" : "See them again", goes: .bank(f))
    }

    /// Its cards: a deck with cards due opens (one of this unit's first), on the page every review starts from.
    private static func remember(_ s: StudyLibrary.Study, _ u: StudyUnits.Unit?) -> StudyWay? {
        var rows: [(path: String, title: String, here: Bool, due: Int, new: Int)] = []
        for f in s.decks {
            guard let d = f.deck else { continue }
            let c = StudyLibrary.shared.counts(s, f)
            rows.append((f.path, d.title, u != nil && d.unit == u?.code, c?.due ?? 0, c?.new ?? 0))
        }
        guard let any = rows.first(where: \.here) ?? rows.first else { return nil }
        let due = rows.filter { $0.due > 0 }
        let total = due.reduce(0) { $0 + $1.due }
        if let first = due.first(where: \.here) ?? due.first {
            var facts = "\(plural(total, "card")) due today, about \(plural(max(1, Int((Double(total) / 4).rounded())), "minute"))"
            if due.count > 1 { facts += ". \(first.title) first" }
            return StudyWay(id: .remember, live: true, facts: facts, button: "Review \(first.due)", goes: .deck(first.path))
        }
        if let fresh = rows.first(where: { $0.here && $0.new > 0 }) ?? rows.first(where: { $0.new > 0 }) {
            return StudyWay(id: .remember, live: false, facts: "Nothing due today. \(fresh.title) has new cards", button: "Learn new cards", goes: .deck(fresh.path))
        }
        return StudyWay(id: .remember, live: false, facts: "Nothing due today", button: "Open its cards", goes: .deck(any.path))
    }
}

/// A card's button: the page's main one on the lit card, a soft one on the others.
struct StudyWayButton: View {
    let way: StudyWay
    let lit: Bool
    let workstreamId: String
    let openBank: (BankFilter?) -> Void
    @Environment(NexusStore.self) private var store
    @Environment(\.openURL) private var openURL
    @Environment(\.space) private var space

    var body: some View {
        if lit { press.mainButton() } else { press.softButton().tint(Kit.ink) }
    }

    @ViewBuilder private var press: some View {
        Group {
            switch way.goes {
            case .lesson(let at):
                if let w = store.workstream(workstreamId) { NavigationLink { LearnView(workstream: w, at: at) } label: { word } }
            case .link(let url): Button { openURL(url) } label: { word }
            case .bank(let f): Button { openBank(f) } label: { word }
            case .deck(let path): NavigationLink { DeckView(workstreamId: workstreamId, path: path) } label: { word }
            }
        }
        .accessibilityIdentifier(way.testId)
    }

    @ViewBuilder private var word: some View {
        Group {
            if lit { Label(way.button, systemImage: "play.fill") } else { Text(way.button) }
        }
        .font(.nx(.subheadline, .medium))
        .frame(minHeight: space.tap - 14)
    }
}

/// The unit's three cards, side by side where there is room; one is lit.
struct StudyWaysRow: View {
    let ways: [StudyWay]
    let lit: StudyUnitPlan.Way?
    let across: Bool
    let workstreamId: String
    let openBank: (BankFilter?) -> Void

    var body: some View {
        let l = across ? AnyLayout(HStackLayout(alignment: .top, spacing: 12)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
        l { ForEach(ways) { w in card(w) } }
            .fixedSize(horizontal: false, vertical: true)
    }

    private func card(_ w: StudyWay) -> some View {
        let on = w.id == lit
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: w.icon).foregroundStyle(Theme.accent).accessibilityHidden(true)
                Text(w.name).font(.nx(.headline)).foregroundStyle(Kit.ink)
                    .accessibilityAddTraits(on ? .isSelected : [])
                    .accessibilityIdentifier("way-" + w.id.rawValue)
            }
            Text(w.facts).font(.nx(.subheadline)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier(w.id == .practise ? "unit-bank" : "way-facts-" + w.id.rawValue)
            if across { Spacer(minLength: 4) }
            FlowRow(spacing: 4) {
                StudyWayButton(way: w, lit: on, workstreamId: workstreamId, openBank: openBank)
                if w.lessons > 1 { StudyAllLessons(workstreamId: workstreamId, at: w.goes, count: w.lessons) }
            }
            .padding(.top, 4)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: across ? .infinity : nil, alignment: .topLeading)
        .background(on ? Kit.accentWash : Kit.rests, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
    }
}

/// Every lesson of the unit, beside the next one's button.
private struct StudyAllLessons: View {
    let workstreamId: String
    let at: StudyWay.Goes
    let count: Int
    @Environment(NexusStore.self) private var store

    var body: some View {
        if case .lesson(let id) = at, !id.hasPrefix("unit:"), let w = store.workstream(workstreamId), let unit = unitOf(id) {
            NavigationLink { LearnView(workstream: w, at: "unit:" + unit) } label: { Text("All \(count)") }
                .buttonStyle(StudyChipStyle(plain: true))
                .accessibilityLabel("All \(count) lessons")
                .accessibilityIdentifier("learn-unit-all")
        }
    }

    private func unitOf(_ lesson: String) -> String? {
        LearnMap.shared.courses[workstreamId]?.units.first { $0.lessons.contains { $0.id == lesson } }?.code
    }
}
