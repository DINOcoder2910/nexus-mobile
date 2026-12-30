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
    @Environment(\.horizontalSizeClass) private var across
    /// the courses whose description is open (the iPhone's rows)
    @State private var told: Set<String> = []
    /// From Canvas as it stands; nil while it is read, and on a core from before it
    @State private var canvas: CanvasPage?

    var body: some View {
        page
            .navigationTitle("Courses beyond IB")
            .phoneName("Courses beyond IB", taken: 24)
            .navigationBarTitleDisplayMode(.inline)
            .task { await load() }
            .refreshable { await load() }
            .navigationDestination(item: $open) { id in StudyPage(workstreamId: id) }
    }

    @ViewBuilder private var page: some View {
        if Device.isPhone && across == .compact { phonePage } else { cards }
    }

    // MARK: the iPhone

    /// What they are as the one line, then a fold for each subject of plain rows: the name, its facts, Start. The rest opens with the row.
    private var phonePage: some View {
        SwiftUI.List {
            Group {
                PhoneLine(page: "courses", id: "about", openTitle: "Free university courses") {
                    Text("Free university courses for engineering").font(.nx(.subheadline)).foregroundStyle(Kit.muted).lineLimit(1)
                } content: {
                    VStack(alignment: .leading, spacing: 10) { about }.padding(.horizontal, 18).padding(.bottom, 12)
                }
                .padding(.horizontal, -phoneEdge)
                if let canvas, StudyLibrary.shared.canWrite(store) || canvas.on { CanvasFeedRow(page: canvas).frame(minHeight: 48) }
                SyllabusRow().frame(minHeight: 48)
                if let failed { ProblemNote(what: failed) }
                if data == nil && failed == nil { LoadingNote(what: "Reading your courses") }
                ForEach(tracks, id: \.id) { t in
                    let here: [Course] = courses(in: t.id)
                    PhoneFold(t.name, page: "courses", id: t.id, count: "\(here.count)") {
                        ForEach(here, id: \.id) { c in phoneRow(c) }
                    }
                }
            }
            .phoneRow()
        }
        .phoneList()
    }

    private func phoneRow(_ c: Course) -> some View {
        let isOpen: Bool = told.contains(c.id)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Button { withAnimation(.snappy(duration: 0.25)) { if isOpen { told.remove(c.id) } else { told.insert(c.id) } } } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(c.name).font(.nx(.body, .medium)).foregroundStyle(Kit.ink).multilineTextAlignment(.leading)
                        Text("\(c.level), \(c.units) units" + (c.fromIb > 0 ? ", \(c.fromIb) from IB" : "")).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(c.name), \(facts(c))")
                .accessibilityValue(isOpen ? "Open" : "Closed")
                .accessibilityIdentifier("course-\(c.id)")
                begin(c)
            }
            if isOpen { more(c).padding(.bottom, 8) }
        }
        .buttonStyle(.borderless)
        .accessibilityElement(children: .contain)
    }

    // MARK: the iPad

    private var cards: some View {
        List {
            if let canvas, StudyLibrary.shared.canWrite(store) || canvas.on { Section { CanvasFeedRow(page: canvas) } }
            Section {
                about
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
        .listTop()
    }

    @ViewBuilder private var about: some View {
        Text("Free first and second-year university courses for engineering. Start one and it becomes a subject with its units, decks, practice and question bank.")
            .font(.nx(.callout)).foregroundStyle(.secondary)
        if StudyLibrary.shared.canWrite(store) {
            Toggle("Units my IB subjects covered start partly done", isOn: $ib)
                .font(.nx(.callout))
                .accessibilityIdentifier("courses-ib")
        }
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

    @ViewBuilder private func begin(_ c: Course) -> some View {
        if let w = c.started {
            Button("Open") { go(w) }
                .softButton()
                .accessibilityIdentifier("course-open-\(c.id)")
        } else if StudyLibrary.shared.canWrite(store) {
            Button(starting == c.id ? "Starting…" : "Start") { Task { await start(c) } }
                .modifier(StartLook(quiet: Device.isPhone && across == .compact))
                .disabled(starting != nil)
                .accessibilityIdentifier("course-start-\(c.id)")
        }
    }

    @ViewBuilder
    private func row(_ c: Course) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(c.name).font(.nx(.headline))
                    .accessibilityIdentifier("course-\(c.id)")
                Spacer()
                begin(c)
            }
            Text(facts(c))
                .font(.nx(.caption)).foregroundStyle(.secondary)
            more(c)
        }
        .padding(.vertical, 4)
        // the id is on the name: an id on this container would be taken by its Start button too (docs/ci-lessons.md, Dec 5)
        .accessibilityElement(children: .contain)
    }

    /// what it teaches, whether Nexus teaches it itself, and its lectures
    @ViewBuilder private func more(_ c: Course) -> some View {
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
        if case .success(let v) = await ChemP1.call("canvasTasks", [], folder: store.folder) { canvas = CanvasPage(v) }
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

/// A course's Start: the main button, but quiet on the iPhone, where a column of them stands under one another.
private struct StartLook: ViewModifier {
    let quiet: Bool
    @ViewBuilder func body(content: Content) -> some View { if quiet { content.softButton() } else { content.mainButton() } }
}
