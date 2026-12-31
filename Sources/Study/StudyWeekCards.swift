import SwiftUI
import NexusCore

/// Cards this week: what comes due on each of the next seven days (today with what is overdue), then the decks.
struct StudyWeekCards: View {
    let study: StudyLibrary.Study
    @Environment(NexusStore.self) private var store
    @State private var week: [Int] = []
    @State private var reviewing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            let due: Int = StudyLibrary.shared.due(study.id)
            PagePart("Cards this week", page: "study", id: "cards", count: due > 0 ? "\(due) due" : "none due", startsOpen: true, gap: 4) { StudyHead(title: "Cards this week") } content: {
            if study.decks.isEmpty {
                Text("No decks yet. Put a deck in study/decks/ (a YAML file of cards) and it shows here, with spaced review.")
                    .font(.nx(.subheadline)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
            } else {
                if week.count == 7 { StudyWeekBars(week: week) }
                if due > 0 {
                    Button("Review \(due)") { reviewing = true }
                        .softButton()
                        .disabled(!StudyLibrary.shared.canWrite(store))
                        .padding(.bottom, 6)
                        .accessibilityIdentifier("study-review")
                }
                VStack(alignment: .leading, spacing: 0) {
                    DeckRows(study: study)
                    PracticeRows(study: study)
                }
                .buttonStyle(StudyRowStyle())
            }
            }
        }
        .classReview(study.id, asked: $reviewing)
        .task(id: "\(study.id)|\(store.snapshot.loadedAt)|\(StudyLibrary.shared.due(study.id))|\(study.decks.count)") {
            week = CardStand.ahead(study.decks.compactMap(\.deck), study.book, days: 7, now: StudyLibrary.now)
        }
    }
}

struct StudyWeekBars: View {
    let week: [Int]

    var body: some View {
        let most: Int = max(1, week.max() ?? 1)
        HStack(alignment: .bottom, spacing: 6) {
            ForEach(Array(week.enumerated()), id: \.offset) { i, n in day(i, n, most) }
        }
        .padding(.bottom, 6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Cards due: " + week.enumerated().map { "\($0.element) \(Self.name($0.offset))" }.joined(separator: ", "))
        .accessibilityIdentifier("memo-week")
    }

    private func day(_ i: Int, _ n: Int, _ most: Int) -> some View {
        let tall: CGFloat = 3 + 37 * CGFloat(n) / CGFloat(most)
        return VStack(spacing: 4) {
            if n > 0 { Text("\(n)").font(.nx(.caption).monospacedDigit()).foregroundStyle(i == 0 ? Kit.ink : Kit.muted) }
            RoundedRectangle(cornerRadius: 3, style: .continuous).fill(i == 0 && n > 0 ? Theme.accent : Kit.selected).frame(height: tall)
            Text(Self.name(i)).font(.nx(.caption2)).foregroundStyle(i == 0 ? Kit.ink : Kit.muted).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
    }

    /// "Today", "Tom", then "Wed"
    static func name(_ i: Int) -> String {
        if i == 0 { return "Today" }
        if i == 1 { return "Tom" }
        let day = Calendar.current.date(byAdding: .day, value: i, to: Date()) ?? Date()
        return day.formatted(.dateTime.weekday(.abbreviated))
    }
}

/// A course from outside school: where it is from, its links, and Coursera's own outline when it has one.
struct StudyCourseCard: View {
    let workstream: Workstream
    @Environment(NexusStore.self) private var store
    @Environment(\.openURL) private var openURL
    @State private var from = ""
    @State private var links: [JSONValue] = []
    @State private var outline: CourseraOutline?

    var body: some View {
        // (one view that is always there: a .task on an empty Group never runs)
        VStack(alignment: .leading, spacing: 0) {
            if !from.isEmpty {
                StudyHead(title: "The course", note: from)
                VStack(alignment: .leading, spacing: 0) {
                    if let outline {
                        NavigationLink { StudyCoursePage(outline: outline, workstream: workstream) } label: {
                            Label("Its lectures and what is next", systemImage: "list.bullet")
                        }
                        .accessibilityIdentifier("study-course-outline")
                    }
                    ForEach(Array(links.enumerated()), id: \.offset) { _, l in link(l) }
                }
                .buttonStyle(StudyRowStyle())
            }
        }
        .task(id: "\(workstream.id)|\(store.snapshot.loadedAt)") { await load() }
    }

    @ViewBuilder private func link(_ l: JSONValue) -> some View {
        if let u = l["url"]?.string.flatMap(URL.init(string:)) {
            Button { openURL(u) } label: { Label(l["title"]?.string ?? "The course's page", systemImage: CourseLinks.icon(l["kind"]?.string)) }
        }
    }

    private func load() async {
        guard case .success(let v) = await ChemP1.call("study", [("id", .string(workstream.id))], folder: store.folder) else { return }
        let c = v["course"]
        from = c?["from"]?.string ?? ""
        links = c?["links"]?.array ?? []
        if !from.isEmpty { outline = await CourseraCalls.outline(workstream.id, folder: store.folder) }
    }
}

/// The course's outline on a page of its own, from Study (its Home shows the same).
private struct StudyCoursePage: View {
    let outline: CourseraOutline
    let workstream: Workstream
    @Environment(\.pushPage) private var pushPage
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            CourseraSection(outline: outline, workstream: workstream, go: { pushPage?($0) }, study: { dismiss() }).padding(20)
        }
        .background(Kit.page)
        .navigationTitle(workstream.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}
