import SwiftUI
import NexusCore

/// Study › Courses beyond IB, as the laptop's `Courses.tsx` has it: first and second-year engineering courses from MIT
/// OpenCourseWare (nexus `desktop/backend/src/courses.rs`: `courses`, `courseStart`), run here through the shared library. Start one
/// and it becomes a subject in Classes with its units (the ones IB covered start partly done), its lectures and every study tool.
struct CoursesView: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.openURL) private var openURL
    @State private var data: JSONValue?
    @State private var failed: String?
    @State private var ib = true
    @State private var starting: String?
    @Environment(\.pushPage) private var pushPage
    @State private var open: String?

    var body: some View {
        List {
            Section {
                Text("Free first and second-year university courses for engineering. Start one and it becomes a subject with its units, decks, practice and question bank.")
                    .font(.nx(.callout)).foregroundStyle(.secondary)
                if StudyLibrary.shared.canWrite(store) {
                    Toggle("Units my IB subjects covered start partly done", isOn: $ib)
                        .font(.nx(.callout))
                        .accessibilityIdentifier("courses-ib")
                }
            }
            Section { SyllabusRow() }
            if let failed { Section { ProblemNote(what: failed).bareRow() } }
            if data == nil && failed == nil { Section { LoadingNote(what: "Reading your courses") } }
            ForEach(tracks, id: \.id) { t in
                Section {
                    ForEach(courses(in: t.id), id: \.id) { c in row(c) }
                } header: {
                    SectionTitle(title: t.name)
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Courses beyond IB")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
        .navigationDestination(item: $open) { id in StudyPage(workstreamId: id) }
    }

    private struct Track { let id: String; let name: String }
    private struct Course { let id, name, code, level, blurb: String; let units, fromIb: Int; let started: String?; let links: [JSONValue] }

    private var tracks: [Track] {
        var out: [Track] = []
        for t in data?["tracks"]?.array ?? [] {
            guard let id = t["id"]?.string else { continue }
            let name: String = t["name"]?.string ?? id
            out.append(Track(id: id, name: name))
        }
        return out
    }

    private func courses(in track: String) -> [Course] {
        var out: [Course] = []
        for c in data?["courses"]?.array ?? [] {
            guard c["track"]?.string == track, let id = c["id"]?.string else { continue }
            let units: Int = Int(c["units"]?.number ?? 0)
            let fromIb: Int = Int(c["fromIb"]?.number ?? 0)
            out.append(Course(id: id, name: c["name"]?.string ?? id, code: c["code"]?.string ?? "", level: c["level"]?.string ?? "",
                              blurb: c["blurb"]?.string ?? "", units: units, fromIb: fromIb, started: c["started"]?.string, links: c["links"]?.array ?? []))
        }
        return out
    }

    private func facts(_ c: Course) -> String {
        let ibPart: String = c.fromIb > 0 ? ", \(c.fromIb) from IB" : ""
        return "\(c.code) · \(c.level) · \(c.units) units" + ibPart
    }

    @ViewBuilder
    private func row(_ c: Course) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(c.name).font(.nx(.headline))
                    .accessibilityIdentifier("course-\(c.id)")
                Spacer()
                if let w = c.started {
                    Button("Open") { go(w) }
                        .softButton()
                        .accessibilityIdentifier("course-open-\(c.id)")
                } else if StudyLibrary.shared.canWrite(store) {
                    Button(starting == c.id ? "Starting…" : "Start") { Task { await start(c) } }
                        .mainButton()
                        .disabled(starting != nil)
                        .accessibilityIdentifier("course-start-\(c.id)")
                }
            }
            Text(facts(c))
                .font(.nx(.caption)).foregroundStyle(.secondary)
            Text(c.blurb).font(.nx(.callout))
            if LearnMap.isUniversity(c.name) {
                Label("Taught from scratch in Nexus: full lessons, problems and tests", systemImage: "graduationcap")
                    .font(.nx(.caption)).foregroundStyle(Theme.accent)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Taught from scratch in Nexus: full lessons, problems and tests")
                    .accessibilityIdentifier("course-lessons-\(c.id)")
            }
            if !c.links.isEmpty {
                DisclosureGroup("Lectures and notes") {
                    ForEach(Array(c.links.enumerated()), id: \.offset) { _, l in
                        if let u = l["url"]?.string.flatMap(URL.init(string:)) {
                            Button { openURL(u) } label: {
                                Label(l["title"]?.string ?? u.host() ?? "Link", systemImage: CourseLinks.icon(l["kind"]?.string))
                            }
                        }
                    }
                }
                .font(.nx(.callout))
            }
        }
        .padding(.vertical, 4)
        // the id is on the name: an id on this container would be taken by its Start button too (docs/ci-lessons.md, Dec 5)
        .accessibilityElement(children: .contain)
    }

    /// the subject's Study page: on the iPad a page of the stack's path (an item destination of a page pushed by a link was dropped
    /// by the path stack, so Start never got there: CoursesPadTests, Dec 5); on the iPhone pushed here
    private func go(_ w: String) {
        if let pushPage, !Device.isPhone { pushPage(.studyPage(w)) } else { open = w }
    }

    private func load() async {
        switch await ChemP1.call("courses", [], folder: store.folder) {
        case .success(let v): data = v; failed = nil
        case .failure(let e): failed = (e as? SharedBackend.Failure)?.description ?? e.localizedDescription
        }
    }

    private func start(_ c: Course) async {
        starting = c.id
        defer { starting = nil }
        switch await ChemP1.call("courseStart", [("course", .string(c.id)), ("ib", .bool(ib))], folder: store.folder) {
        case .success(let v):
            // the new subject is a new workstream: the folder is read again before Study looks for it (didWrite alone left the
            // snapshot without it, so its Study page had no subject: CoursesPadTests, Dec 5)
            store.didWrite(listChanged: true)
            store.reload()
            StudyLibrary.shared.load(store)
            store.toast = .init(message: "Started \(c.name)")
            await load()
            if let w = v["id"]?.string { go(w) }
        case .failure(let e):
            store.toast = .init(message: (e as? SharedBackend.Failure)?.description ?? e.localizedDescription)
        }
    }
}

/// A course subject's unit: what to learn it from (its lectures in `study/course.yaml`, the laptop's Learn it row). The unit
/// page loads the links (UnitPage.loadLearn): a `.task` on an empty Group never runs (docs/ci-lessons.md).
struct CourseLearnSection: View {
    @Environment(\.openURL) private var openURL
    let links: [JSONValue]

    var body: some View {
        if !links.isEmpty {
            Section {
                ForEach(Array(links.enumerated()), id: \.offset) { _, l in
                    if let u = l["url"]?.string.flatMap(URL.init(string:)) {
                        Button { openURL(u) } label: {
                            Label(l["title"]?.string ?? "Lectures", systemImage: CourseLinks.icon(l["kind"]?.string))
                        }
                        .accessibilityIdentifier("unit-learn")
                    }
                }
            } header: {
                SectionTitle(title: "Learn it")
            }
        }
    }
}

enum CourseLinks {
    static func icon(_ kind: String?) -> String {
        switch kind {
        case "watch": return "play.rectangle"
        case "course": return "building.columns"
        case "read": return "book"
        default: return "link"
        }
    }
}

/// Courses' way to a course from its own syllabus (SyllabusView).
struct SyllabusRow: View {
    @Environment(\.pushPage) private var pushPage
    var body: some View {
        Group {
            if pushPage != nil, !Device.isPhone { NavigationLink(value: Screen.syllabus) { words } } else { NavigationLink { SyllabusView() } label: { words } }
        }
        .accessibilityIdentifier("courses-syllabus")
    }

    private var words: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text("From a syllabus").font(.nx(.body))
                Text("Your own course, made from the PDF its teacher gave you").font(.nx(.caption)).foregroundStyle(.secondary)
            }
        } icon: { Image(systemName: "doc.badge.plus") }
    }
}

/// The way into Courses from Study.
struct CoursesRow: View {
    @Environment(\.pushPage) private var pushPage
    var body: some View {
        link {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Courses beyond IB").font(.nx(.body))
                    Text("University maths, physics, engineering and Python, free from MIT").font(.nx(.caption)).foregroundStyle(.secondary)
                }
            } icon: { Image(systemName: "graduationcap") }
        }
        .accessibilityIdentifier("study-courses")
    }

    /// on the iPad Courses is a page of the stack's path (Screen.courses), as the Study page is (StudyPageRow)
    @ViewBuilder
    private func link<L: View>(@ViewBuilder _ label: () -> L) -> some View {
        if pushPage != nil, !Device.isPhone {
            NavigationLink(value: Screen.courses, label: label)
        } else {
            NavigationLink(destination: { CoursesView() }, label: label)
        }
    }
}

/// Memorise's week ahead, as the laptop shows it: the cards coming due on each of the next seven days (today with what is overdue),
/// from the laptop's backend (`study`'s `week`). Nothing shows when the core is older than that or nothing comes due after today.
struct WeekAheadRow: View {
    @Environment(NexusStore.self) private var store
    let workstreamId: String
    @State private var week: [(day: String, n: Int)] = []

    var body: some View {
        Group {
            if week.count == 7 && week.dropFirst().contains(where: { $0.n > 0 }) {
                HStack(alignment: .bottom, spacing: 6) {
                    ForEach(Array(week.enumerated()), id: \.offset) { i, w in
                        VStack(spacing: 3) {
                            Text(w.n > 0 ? "\(w.n)" : "·").font(.nx(.caption, .semibold).monospacedDigit())
                                .foregroundStyle(w.n > 0 ? .primary : .tertiary)
                            RoundedRectangle(cornerRadius: 3)
                                .fill(store.color(workstream: workstreamId).opacity(i == 0 ? 1 : 0.45))
                                .frame(width: 16, height: WeekAheadRow.bar(w.n, of: max))
                            Text(i == 0 ? "Today" : WeekAheadRow.weekday(w.day)).font(.nx(.caption2)).foregroundStyle(i == 0 ? .primary : .secondary)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.vertical, 4)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Cards due this week")
                .accessibilityIdentifier("memo-week")
            }
        }
        .onAppear { Task { await load() } }
    }

    private var max: Int {
        var m: Int = 1
        for w in week where w.n > m { m = w.n }
        return m
    }

    static func bar(_ n: Int, of most: Int) -> CGFloat {
        let share: Double = Double(n) / Double(most)
        return CGFloat(3.0 + 22.0 * share)
    }

    /// "Mon" for a YYYY-MM-DD day (read as a calendar day, no time zone shift)
    static func weekday(_ iso: String) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        guard let d = f.date(from: iso) else { return "" }
        f.dateFormat = "EEE"
        return f.string(from: d)
    }

    private func load() async {
        guard case .success(let v) = await ChemP1.call("study", [("id", .string(workstreamId))], folder: store.folder) else { return }
        var out: [(day: String, n: Int)] = []
        for x in v["week"]?.array ?? [] {
            let n: Int = Int(x["n"]?.number ?? 0)
            out.append((day: x["day"]?.string ?? "", n: n))
        }
        week = out
    }
}
