import SwiftUI
import QuickLook
import UniformTypeIdentifiers
import NexusCore

/// A class's grades from Schoology on the iPad and iPhone (Dec 3 2026), the laptop's subject Grades tab: each course's grading
/// periods with their grade, then every graded item as the one table (DataTable, page "grades", its columns and views in NexusCore
/// GradesTable: by period, weakest first, by kind), each opening to the teacher's comment, your notes and copies of the test. The data is `<subject>/grades/grades.yaml`, read from Schoology on the laptop; the laptop's backend
/// (nexus `desktop/backend` grades.rs: `grades`, `gradeNote`, `gradeAttach`, `gradeOwn` for a fixed score or a hidden item) reads and writes it here too, through NexusCore
/// SharedBackend, so notes and copies keep the file's comments and order and a later read from Schoology never touches them.
/// A course of his own (`own: true`, made from its syllabus) has OwnCourseView instead.
enum Grades {
    static func has(_ store: NexusStore, _ w: Workstream) -> Bool {
        FileManager.default.fileExists(atPath: store.folder.appendingPathComponent(w.folder + "/grades/grades.yaml").path)
    }
}

struct GradesView: View {
    @Environment(NexusStore.self) private var store
    let workstreamId: String
    @State private var data: JSONValue?
    @State private var rows: [GradeRow] = []
    @State private var problem: String?
    @State private var open: String?
    @State private var preview: URL?
    @State private var table: TableState
    /// a row of the table look tapped: the item on a sheet
    @State private var boxed: Boxed?
    private struct Boxed: Identifiable { let id: String }

    init(workstreamId: String) {
        self.workstreamId = workstreamId
        _table = State(initialValue: TableState.of("grades", workstreamId))
    }

    private var courses: [JSONValue] { data?["courses"]?.array ?? [] }

    var body: some View {
        // (a ZStack keeps the reads below on one view while the page changes from the list to a course of his own)
        ZStack {
            if let d = data, let own = CourseMarks.course(d) {
                OwnCourseView(workstreamId: workstreamId, course: own, file: d["path"]?.string ?? "", changed: load)
            } else {
                list
            }
        }
        .task(id: store.snapshot.loadedAt) { await load() } // again after Undo on the bar
        .onAppear { Task { await load() } }
    }

    @ViewBuilder private var list: some View {
        let spec = spec
        let grouped: Bool = table.look(spec).group.contains { $0.col == "period" }
        // (with no grades at all the note says it)
        DataTable(spec, rows: rows, loaded: !rows.isEmpty) {
            if let problem { ProblemNote(what: problem, id: "grades-problem").bareRow() }
            said
            ForEach(Array(courses.enumerated()), id: \.offset) { _, co in course(co) }
        } lead: {
            if let problem { ProblemNote(what: problem, id: "grades-problem") }
            said
            ForEach(Array(courses.enumerated()), id: \.offset) { _, co in cards(co) }
        } menu: { r in
            hide(r)
        } row: { r in
            line(r, period: !grouped)
            if open == r.id { detail(r) }
        }
        .quickLookPreview(Binding(get: { boxed == nil ? preview : nil }, set: { preview = $0 }))
        .sheet(item: $boxed) { b in
            NavigationStack {
                List { if let r = rows.first(where: { $0.id == b.id }) { line(r, period: true); detail(r) } }
                    .navigationTitle("Graded item")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { boxed = nil }.accessibilityIdentifier("grades-box-done") } }
                    .quickLookPreview($preview)
            }
            .environment(store)
        }
    }

    private var spec: TableSpec<GradeRow> {
        let courses = courses
        return TableSpec(page: "grades", one: "grade", many: "grades",
                         columns: GradeRow.columns(rows, courses),
                         views: GradeRow.views(rows, courses: courses.count).map { TablePageView(id: $0.id, name: $0.name, look: $0.look, empty: $0.empty) },
                         of: workstreamId, findPrompt: "Find a grade", open: { boxed = Boxed(id: $0.id) })
    }

    /// None yet, or when they were read.
    @ViewBuilder private var said: some View {
        if data != nil, courses.isEmpty {
            Text("No grades yet. Read them from Schoology on the laptop (the subject's Grades).").foregroundStyle(Kit.muted)
        }
        let read = courses.compactMap { $0["read"]?.string }.filter { $0.count >= 10 }.sorted().last
        if let read { Text("Read from Schoology \(String(read.prefix(10))) on the laptop.").font(.nx(.caption)).foregroundStyle(Kit.faint) }
    }

    private func load() async {
        do {
            let got = try await Task.detached(priority: .userInitiated) { [folder = store.folder, workstreamId] in
                try SharedBackend.shared.call("grades", [("id", .string(workstreamId))], folder: folder)
            }.value
            data = got
            rows = GradeRow.rows(got["courses"]?.array ?? [])
            // the last hidden one shown again takes its view with it: hiding another later doesn't bring him back there
            if table.current == "hidden", !rows.contains(where: \.hidden) { table.go("period") }
            problem = nil
        } catch { problem = "\(error)" }
    }

    /// The course's and its periods' grades, side by side.
    private func cards(_ co: JSONValue) -> some View {
        let periods = co["periods"]?.array ?? []
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(Array(periods.enumerated()), id: \.offset) { _, p in
                    card(p["name"]?.string ?? "", GradeRow.text(p["grade"]), "\((p["items"]?.array ?? []).count) graded")
                }
                if !GradeRow.text(co["grade"]).isEmpty { card("Course", GradeRow.text(co["grade"]), "") }
            }
            .padding(.vertical, 4)
        }
    }

    private func course(_ co: JSONValue) -> some View {
        Section {
            cards(co).listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
            if let c = co["comment"]?.string, !c.isEmpty { Label(c, systemImage: "text.bubble").font(.nx(.callout)) }
            ForEach(Array((co["periods"]?.array ?? []).enumerated()), id: \.offset) { _, p in
                if let c = p["comment"]?.string, !c.isEmpty { Label("\(p["name"]?.string ?? ""): \(c)", systemImage: "text.bubble").font(.nx(.callout)) }
            }
            notes(co["notes"]?.string ?? "", "Your notes on this course", at: at(co, nil, nil))
        } header: {
            HStack {
                SectionTitle(title: co["name"]?.string ?? "Course")
                Spacer()
                if let link = co["link"]?.string, let u = URL(string: link) {
                    Link(destination: u) { Label("Schoology", systemImage: "arrow.up.right.square").font(.nx(.caption)) }
                }
            }
        }
    }

    private func card(_ eyebrow: String, _ big: String, _ small: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(eyebrow).font(.nx(.caption, .medium)).foregroundStyle(Kit.muted)
            Text(big.isEmpty ? "–" : big).font(.nx(size: 30, .semibold, display: true)).monospacedDigit()
            if !small.isEmpty { Text(small).font(.nx(.caption)).foregroundStyle(Kit.faint) }
        }
        .frame(minWidth: 120, alignment: .leading)
        .padding(12)
        .kitSurface()
        .accessibilityIdentifier("grades-period-card")
    }

    private func at(_ co: JSONValue, _ p: JSONValue?, _ i: JSONValue?) -> [(String, JSONValue)] {
        [("id", .string(workstreamId)), ("course", .string(GradeRow.text(co["id"]))), ("period", .string(p?["name"]?.string ?? "")), ("item", .string(i.map { GradeRow.text($0["id"]) } ?? ""))]
    }

    /// `period`: say its period too, where no heading does
    private func line(_ r: GradeRow, period: Bool) -> some View {
        let on = open == r.id
        let under: [String] = [r.category, String(r.due.prefix(10)), period ? r.periodName : ""].filter { !$0.isEmpty }
        return Button { withAnimation(Kit.snap) { open = on ? nil : r.id } } label: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(r.title).foregroundStyle(Kit.ink)
                    Text(under.joined(separator: " · ")).font(.nx(.caption)).foregroundStyle(Kit.faint)
                }
                Spacer()
                marks(r)
            }
            .contentShape(Rectangle()) // a plain button takes taps only on what it draws: the gap between title and grade too
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("grades-item")
    }
    @ViewBuilder private func marks(_ r: GradeRow) -> some View {
        if !r.comment.isEmpty { Image(systemName: "text.bubble").font(.caption).foregroundStyle(Kit.muted) }
        if !r.notes.isEmpty { Image(systemName: "pencil").font(.caption).foregroundStyle(Kit.muted) }
        if r.hidden { Text("hidden").font(.nx(.caption)).foregroundStyle(Kit.faint) }
        if r.fixed {
            Chip(text: "your fix", color: Theme.accent)
                .accessibilityIdentifier("gr-fixed")
        }
        if !GradeRow.ibScale(r.item) { Text(GradeRow.score(r.item)).font(.nx(.callout)).foregroundStyle(Kit.muted).monospacedDigit() }
        Text(GradeRow.grade(r.item)).font(.nx(.body, .semibold)).monospacedDigit().accessibilityIdentifier("grades-grade")
    }

    private func detail(_ r: GradeRow) -> some View {
        let co = r.course, p = r.period, i = r.given
        return VStack(alignment: .leading, spacing: 8) {
            Text("Teacher's comment").font(.nx(.caption, .medium)).foregroundStyle(Kit.muted)
            if let c = i["comment"]?.string, !c.isEmpty { Text(c).font(.nx(.callout)).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("grades-teacher") } else { Text("No comment on this one.").font(.nx(.callout)).foregroundStyle(Kit.faint) }
            notes(i["notes"]?.string ?? "", "Your notes: what to fix next time", at: at(co, p, i))
            Text("Copies of the test").font(.nx(.caption, .medium)).foregroundStyle(Kit.muted)
            ForEach((i["files"]?.array ?? []).compactMap(\.string), id: \.self) { f in
                Button {
                    if let folder = data?["folder"]?.string { preview = store.folder.appendingPathComponent(folder + "/grades/" + f) }
                } label: { Label((f as NSString).lastPathComponent, systemImage: f.lowercased().hasSuffix(".pdf") ? "doc.richtext" : "photo") }
                .accessibilityIdentifier("grades-file")
            }
            // UIKit's Files picker (FilePicker.swift): SwiftUI's `.fileImporter` opened empty on the iPad
            Button {
                let to = at(co, p, i)
                FilePicker.pick([.pdf, .image, .item]) { urls in if !urls.isEmpty { Task { await attach(to, urls) } } }
            } label: { Label("Add a copy", systemImage: "plus") }
                .font(.nx(.callout))
                .disabled(store.snapshot.readOnlyReason != nil)
                .accessibilityIdentifier("grades-attach")
            // a copy copied in the Files app (press and hold › Copy), or dragged here from Files: no picker needed (Dec 12)
            PasteButton(supportedContentTypes: [.pdf, .image, .data]) { providers in
                let to = at(co, p, i)
                Task { @MainActor in
                    let urls = await FilePicker.pasted(providers)
                    if !urls.isEmpty { await attach(to, urls) }
                }
            }
            .labelStyle(.titleAndIcon)
            .disabled(store.snapshot.readOnlyReason != nil)
            .accessibilityIdentifier("grades-paste")
            wrong(r)
        }
        .padding(.vertical, 4)
        .onDrop(of: [.item], isTargeted: nil) { providers in
            let to = at(co, p, i)
            return FilePicker.dropped(providers) { urls in if !urls.isEmpty { Task { await attach(to, urls) } } }
        }
        .accessibilityElement(children: .contain) // its own id, the comment keeps "grades-teacher"
        .accessibilityIdentifier("grades-open")
    }

    /// "If Schoology has it wrong": the real score (kept across reads, shown in place of Schoology's) and Hide / Show, each with Undo
    /// on the bar (the laptop's Grades `gradeOwn`).
    @ViewBuilder
    private func wrong(_ r: GradeRow) -> some View {
        let co = r.course, p = r.period, i = r.given
        let title = i["title"]?.string ?? "it"
        let fixed = GradeRow.isNum(i["fixed"])
        Text("If Schoology has it wrong").font(.nx(.caption, .medium)).foregroundStyle(Kit.muted).padding(.top, 4)
        HStack(spacing: 8) {
            FixScore(now: fixed ? GradeRow.text(i["fixed"]) : "", outOf: GradeRow.text(i["max"])) { v in
                Task { await own(at(co, p, i), [("fixed", .string(v))], v.isEmpty ? "Back to Schoology's score: \(title)" : "Score fixed to \(v): \(title)") }
            }
            if fixed {
                Button("Use Schoology's") { Task { await own(at(co, p, i), [("fixed", .string(""))], "Back to Schoology's score: \(title)") } }
                    .font(.nx(.callout)).buttonStyle(.borderless).accessibilityIdentifier("gr-unfix")
            }
        }
        hide(r).font(.nx(.callout)).buttonStyle(.borderless)
    }

    /// Hide it, or Show it again: on the item, and in a table row's hold menu.
    @ViewBuilder private func hide(_ r: GradeRow) -> some View {
        let to = at(r.course, r.period, r.given), title = r.title
        if r.hidden {
            Button { Task { await own(to, [("hidden", .bool(false))], "Shown again: \(title)") } } label: { Label("Show it again", systemImage: "eye") }
                .accessibilityIdentifier("gr-show")
        } else {
            Button { Task { await own(to, [("hidden", .bool(true))], "Hidden: \(title)") } } label: { Label("Hide it", systemImage: "eye.slash") }
                .accessibilityIdentifier("gr-hide")
        }
    }

    /// His say on one item; the grades file before and after go on the Undo bar.
    private func own(_ at: [(String, JSONValue)], _ what: [(String, JSONValue)], _ message: String) async {
        guard store.snapshot.readOnlyReason == nil, let rel = data?["path"]?.string else { return } // the grades file, from the read
        let url = store.folder.appendingPathComponent(rel)
        let before = (try? FolderAccess.read(url)) ?? ""
        do {
            _ = try await Task.detached { [folder = store.folder] in try SharedBackend.shared.call("gradeOwn", at + what, folder: folder) }.value
            let after = (try? FolderAccess.read(url)) ?? ""
            store.didWrite()
            await load()
            // the Undo bar once the fix shows: posted before the read it ran out while the grades were still loading (train 4
            // run 8 on CI: the fixed score came 14 s after Save, the bar's 12 s were gone)
            store.toast = NexusStore.Toast(message: message, change: Change(file: rel, before: before, after: after, message: message))
        } catch { problem = "That wasn't saved: \(error)" }
    }

    private func notes(_ value: String, _ place: String, at: [(String, JSONValue)]) -> some View {
        GradeNotes(value: value, place: place) { v in
            Task {
                do {
                    _ = try await Task.detached { [folder = store.folder] in try SharedBackend.shared.call("gradeNote", at + [("notes", .string(v))], folder: folder) }.value
                    store.didWrite()
                    await load()
                } catch { problem = "Your notes weren't saved: \(error)" }
            }
        }
    }

    private func attach(_ at: [(String, JSONValue)], _ urls: [URL]) async {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("grade-copies-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        var paths: [JSONValue] = []
        for u in urls {
            let ok = u.startAccessingSecurityScopedResource()
            defer { if ok { u.stopAccessingSecurityScopedResource() } }
            let to = tmp.appendingPathComponent(u.lastPathComponent)
            if (try? FileManager.default.copyItem(at: u, to: to)) != nil { paths.append(.string(to.path)) }
        }
        guard !paths.isEmpty else { return }
        do {
            _ = try await Task.detached { [folder = store.folder] in try SharedBackend.shared.call("gradeAttach", at + [("paths", .array(paths))], folder: folder) }.value
            store.didWrite()
            await load()
        } catch { problem = "The copy wasn't added: \(error)" }
    }
}

/// The real score: typed and saved on Done (empty is no change; "Use Schoology's" takes a fix off).
private struct FixScore: View {
    let now: String
    let outOf: String
    let save: (String) -> Void
    @State private var text = ""
    var body: some View {
        HStack(spacing: 4) {
            TextField(now.isEmpty ? "The real score, like 18" : now, text: $text)
                .font(.nx(.callout)).keyboardType(.decimalPad).submitLabel(.done)
                .frame(maxWidth: 190)
                .onSubmit { done() }
                .accessibilityIdentifier("gr-fix")
            if !outOf.isEmpty { Text("/ \(outOf)").font(.nx(.callout)).foregroundStyle(Kit.faint) }
            if !text.trimmingCharacters(in: .whitespaces).isEmpty {
                Button("Save") { done() }.font(.nx(.callout, .medium)).buttonStyle(.borderless).accessibilityIdentifier("gr-fix-save")
            }
        }
    }
    private func done() {
        let v = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard !v.isEmpty, Double(v) != nil, v != now else { return }
        text = ""
        save(v)
    }
}

/// A box for your notes: saved when you leave it, only when changed.
private struct GradeNotes: View {
    let value: String
    let place: String
    let save: (String) -> Void
    @State private var text = ""
    @State private var focused = false
    var body: some View {
        WrittenField(text: $text, placeholder: place, oneLine: false, minHeight: 24, id: "grades-notes", focus: $focused)
            .onAppear { text = value }
            .onChange(of: value) { _, v in if !focused { text = v } }
            .onChange(of: focused) { _, f in if !f, text.trimmingCharacters(in: .whitespacesAndNewlines) != value.trimmingCharacters(in: .whitespacesAndNewlines) { save(text) } }
    }
}
