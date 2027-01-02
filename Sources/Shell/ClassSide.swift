import SwiftUI
import NexusCore

/// Beside a class's Home: what is coming, what its teachers wrote, its recordings to go over, a few facts, then what only some
/// classes have (sources, decisions, sites, Spanish).
struct ClassSide<Extras: View>: View {
    let workstream: Workstream
    let wsActions: WorkstreamActions
    let mistakes: MistakeStack.Stack?
    let go: (Screen) -> Void
    @ViewBuilder let extras: Extras

    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    @Environment(\.horizontalSizeClass) private var size
    @State private var decided = false

    var body: some View {
        ClassStack(spacing: Device.isPhone && size == .compact ? 0 : space.partGap + 6) {
            ClassComingUp(workstream: workstream, go: go)
            TeachersFeed(workstream: workstream, calm: true)
            ClassToReview(workstream: workstream, go: go)
            ClassGlance(workstream: workstream, mistakes: mistakes)
            // (the first decision is added from the bar's ⋯)
            if decided { DecisionsCard(workstream: workstream, actions: wsActions) }
            extras
        }
        .task(id: "\(workstream.id)|\(store.snapshot.loadedAt.timeIntervalSince1970)") {
            let root = store.folder, file = workstream.folder + "/notes.md"
            decided = await Task.detached(priority: .utility) { !WorkstreamText.decisions(DataFolder.text(root, file) ?? "").isEmpty }.value
        }
    }
}

/// A line of the side: a word or a mark, what it is, and when.
private struct ClassSideLine: View {
    var day: String?
    let icon: String
    let title: String
    var end: String?
    @Environment(\.space) private var space
    @ScaledMetric(relativeTo: .subheadline) private var dayWidth: CGFloat = 78

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            if let day { Text(day).font(.nx(.subheadline)).foregroundStyle(Kit.muted).frame(width: dayWidth, alignment: .leading) }
            Image(systemName: icon).font(.nx(.footnote)).foregroundStyle(Kit.muted).frame(width: 18)
            Text(title).font(.nx(.callout)).foregroundStyle(Kit.ink).lineLimit(2).multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let end { Text(end).font(.nx(.subheadline)).foregroundStyle(Kit.muted).fixedSize() }
        }
        .frame(minHeight: max(44, space.row - 4))
        .contentShape(Rectangle())
    }
}

// MARK: - Coming up

/// Its lessons, deadlines and exams of the next two weeks; the last week behind a button (the laptop's SubjectTimeline.tsx).
private struct ClassComingUp: View {
    let workstream: Workstream
    let go: (Screen) -> Void
    @Environment(NexusStore.self) private var store
    @Environment(CalendarStore.self) private var calendar
    @Environment(\.horizontalSizeClass) private var size
    @State private var coming: ClassAhead?
    @State private var back = false
    @State private var all = false
    @State private var recording: Recorded?

    private struct Recorded: Hashable, Identifiable {
        let path: String
        var id: String { path }
    }
    private let few = 6

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let c = coming, !c.isEmpty {
                PagePart("Coming up", page: "class", id: "coming", count: c.ahead.isEmpty ? "nothing in two weeks" : "\(c.ahead.count)", startsOpen: true) { head(c) } content: {
                if back {
                    rows(c.gone)
                    if !c.ahead.isEmpty { todayLine }
                }
                rows(all ? c.ahead : Array(c.ahead.prefix(few)))
                if c.ahead.isEmpty && !back {
                    Text("Nothing in the next two weeks.").font(.nx(.callout)).foregroundStyle(Kit.muted)
                }
                if c.ahead.count > few {
                    ProjectQuietButton(title: all ? "Fewer" : "\(c.ahead.count - few) more", id: "coming-more") { all.toggle() }
                }
                if Device.isPhone && size == .compact && !c.gone.isEmpty { lastWeek }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("subject-timeline")
        .task(id: "\(workstream.id)|\(store.snapshot.loadedAt.timeIntervalSince1970)") { await load() }
        .sheet(item: $recording) { r in
            NavigationStack {
                RecordingPage(path: r.path)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { recording = nil } } }
            }
            .modifier(SheetUndoBar())
            .environment(store)
        }
    }

    private func head(_ c: ClassAhead) -> some View {
        HStack(spacing: 8) {
            ProjectHead(title: "Coming up")
            if !c.gone.isEmpty { lastWeek }
        }
        .frame(minHeight: 44)
    }

    private var lastWeek: some View {
        ProjectQuietButton(title: back ? "Hide last week" : "Last week", id: "coming-back") { back.toggle() }
    }

    private var todayLine: some View {
        HStack(spacing: 8) {
            Text("From today").font(.nx(.caption, .medium)).foregroundStyle(Kit.muted)
            Kit.line.frame(height: 1)
        }
        .padding(.vertical, 4)
    }

    private func rows(_ items: [ClassAhead.Item]) -> some View {
        ForEach(items.indices, id: \.self) { i in
            let x = items[i]
            let same = i > 0 && items[i - 1].day == x.day
            row(x, day: same ? "" : ClassAhead.day(x.day, today: store.today))
        }
    }

    private func row(_ x: ClassAhead.Item, day: String) -> some View {
        HStack(spacing: 4) {
            Button { press(x) } label: {
                ClassSideLine(day: day, icon: Self.icon(x.kind), title: x.title, end: x.time ?? (x.kind == .due || x.kind == .exam ? x.kind.word.lowercased() : nil))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(said(x))
            .accessibilityIdentifier("coming-row")
            if x.kind == .lesson, let r = x.recording {
                Button { recording = Recorded(path: r) } label: {
                    Image(systemName: "mic").font(.nx(.footnote)).foregroundStyle(Theme.accent).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("The recording made in this lesson")
                .accessibilityIdentifier("coming-recording")
            }
        }
    }

    private func said(_ x: ClassAhead.Item) -> String {
        let day = ClassAhead.day(x.day, today: store.today)
        return [day, x.kind.word, x.title, x.time].compactMap { $0 }.joined(separator: ", ")
    }

    private static func icon(_ k: ClassAhead.Kind) -> String {
        switch k {
        case .lesson: return "calendar"
        case .due: return "flag"
        case .exam: return "star"
        case .recording: return "mic"
        }
    }

    private func press(_ x: ClassAhead.Item) {
        switch x.kind {
        case .due, .exam: if let id = x.task { store.openTaskId = id }
        case .recording: if let r = x.recording { recording = Recorded(path: r) }
        case .lesson: go(.calendar)
        }
    }

    private func load() async {
        let root = store.folder, id = workstream.id, today = store.today
        let got = await Task.detached(priority: .userInitiated) { () -> ClassAhead? in
            guard let v = try? SharedBackend.shared.call("subjectTimeline", [("id", .string(id))], folder: root) else { return nil }
            return ClassAhead(v, today: today)
        }.value
        guard !Task.isCancelled else { return }
        coming = got ?? own()
    }

    /// a core that doesn't know the timeline: the class's deadlines and what the calendar has under its name, a week on
    private func own() -> ClassAhead {
        let today = store.today, last = Days.add(today, 7)
        var items: [ClassAhead.Item] = []
        for t in store.planning.open where t.shows(in: workstream.id) {
            guard let due = t.due, due >= today, due <= last else { continue }
            items.append(.init(day: due, kind: .due, title: t.title, task: t.id))
        }
        for e in calendar.events(from: today, through: last) where e.person == nil {
            guard !SubjectNotebooks.match(name: workstream.name, aliases: workstream.aliases, candidates: [e.title]).isEmpty else { continue }
            let time: String? = e.allDay ? nil : e.start.formatted(date: .omitted, time: .shortened)
            items.append(.init(day: Days.iso(e.start), time: time, kind: .lesson, title: e.title))
        }
        // (a day's lessons before what is due on it)
        items.sort { a, b in a.day == b.day ? (a.kind == .lesson && b.kind != .lesson) : a.day < b.day }
        return ClassAhead(items, today: today)
    }
}

// MARK: - To review

/// Its recordings turned into words and not gone over yet; nothing when there are none.
private struct ClassToReview: View {
    let workstream: Workstream
    let go: (Screen) -> Void
    @Environment(NexusStore.self) private var store
    @Environment(\.horizontalSizeClass) private var size
    @State private var waiting: [Line] = []

    private struct Line: Identifiable, Sendable {
        let id: String
        let title: String
        let day: String?
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if !waiting.isEmpty {
                let every = ProjectQuietButton(title: "All \(waiting.count)", icon: "chevron.right", id: "class-review-all") { go(.recordings) }
                PagePart("To review", page: "class", id: "review", count: "\(waiting.count)") {
                    HStack(spacing: 8) {
                        ProjectHead(title: "To review")
                        if waiting.count > 3 { every }
                    }
                    .frame(minHeight: 44)
                } content: {
                ForEach(waiting.prefix(3)) { r in
                    NavigationLink { RecordingPage(path: r.id) } label: {
                        ClassSideLine(icon: "mic", title: r.title, end: r.day.map { ClassAhead.day($0, today: store.today) })
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("class-review-row")
                }
                if Device.isPhone && size == .compact && waiting.count > 3 { every }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .task(id: "\(workstream.id)|\(store.snapshot.loadedAt.timeIntervalSince1970)|\(RecordingService.shared.version)") {
            let root = store.folder, id = workstream.id
            let got = await Task.detached(priority: .utility) { () -> [Line] in
                let mine = Recordings.list(root).filter { $0.status == .review && $0.meta.subject == id }
                return mine.map { e in
                    // ("recordings/2026-11-21 1430 Meeting")
                    let name = String((e.path as NSString).lastPathComponent.prefix(10))
                    return Line(id: e.path, title: e.meta.title, day: Days.isIso(name) ? name : nil)
                }
            }.value
            if !Task.isCancelled { waiting = got }
        }
    }
}

// MARK: - At a glance

/// The next key date, a paper within the week, and the mistakes to go back over; nothing when there is none of them.
private struct ClassGlance: View {
    let workstream: Workstream
    let mistakes: MistakeStack.Stack?
    @Environment(NexusStore.self) private var store
    @State private var paper: Int?

    private var key: NexusTask? {
        store.planning.keyDates.first { $0.workstream == workstream.id && ($0.due ?? "") >= store.today }
    }

    var body: some View {
        let wrong = mistakes.flatMap { $0.total > 0 ? $0 : nil }
        let next = key
        VStack(alignment: .leading, spacing: 2) {
            if wrong != nil || next != nil || paper != nil {
                PagePart("At a glance", page: "class", id: "glance", count: next?.due.map { Self.inDays(Days.between(store.today, $0)) }) {
                    ProjectHead(title: "At a glance").frame(minHeight: 44)
                } content: {
                if let next, let due = next.due {
                    Button { store.openTaskId = next.id } label: { ClassSideLine(icon: "star", title: next.title, end: Self.inDays(Days.between(store.today, due))) }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("facts-key")
                }
                if let paper {
                    ClassSideLine(icon: "graduationcap", title: "Next paper", end: Self.inDays(paper))
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("facts-paper")
                }
                if let wrong {
                    NavigationLink { MistakesView(workstreamId: workstream.id) } label: { ClassSideLine(icon: "arrow.uturn.backward.circle", title: MistakeStack.fact(wrong)) }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("facts-mistakes")
                }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .task(id: "\(workstream.id)|\(store.snapshot.loadedAt.timeIntervalSince1970)") {
            paper = await StudyShelfSections.examWeek(workstream.id, folder: store.folder)?.days
        }
    }

    private static func inDays(_ n: Int) -> String { n <= 0 ? "today" : n == 1 ? "tomorrow" : "in \(n) days" }
}
