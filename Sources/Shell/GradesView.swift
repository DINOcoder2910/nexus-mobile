import SwiftUI
import QuickLook
import UniformTypeIdentifiers
import NexusCore

/// A class's grades from Schoology on the iPad and iPhone (Dec 3 2026), the laptop's subject Grades tab: each course's grading
/// periods with their grade, then every graded item (score, grade, category, due day) opening to the teacher's comment, your notes
/// and copies of the test. The data is `<subject>/grades/grades.yaml`, read from Schoology on the laptop; the laptop's backend
/// (nexus `desktop/backend` grades.rs: `grades`, `gradeNote`, `gradeAttach`) reads and writes it here too, through NexusCore
/// SharedBackend, so notes and copies keep the file's comments and order and a later read from Schoology never touches them.
enum Grades {
    static func has(_ store: NexusStore, _ w: Workstream) -> Bool {
        FileManager.default.fileExists(atPath: store.folder.appendingPathComponent(w.folder + "/grades/grades.yaml").path)
    }

    static func text(_ v: JSONValue?) -> String {
        switch v {
        case .string(let s)?: return s
        case .number(let n)?: return n == n.rounded() && abs(n) < 1e15 ? String(Int(n)) : String(n)
        default: return ""
        }
    }
    static func isNum(_ v: JSONValue?) -> Bool { Double(text(v)) != nil }
    /// "34 / 40" from a score and what it was out of
    static func score(_ i: JSONValue) -> String {
        guard isNum(i["score"]) else { return text(i["score"]) }
        return isNum(i["max"]) ? "\(text(i["score"])) / \(text(i["max"]))" : text(i["score"])
    }
    /// an IB-scale item: its grade is its score (6 of 7), shown once, as the grade
    static func ibScale(_ i: JSONValue) -> Bool { !text(i["grade"]).isEmpty && text(i["grade"]) == text(i["score"]) }
    /// the grade as Schoology gave it ("6 / 7" for an IB-scale item), else the percentage from the score
    static func grade(_ i: JSONValue) -> String {
        if ibScale(i) { return score(i) }
        if !text(i["grade"]).isEmpty { return text(i["grade"]) }
        if let s = Double(text(i["score"])), let m = Double(text(i["max"])), m > 0 { return "\((s / m * 1000).rounded() / 10)%" }
        return ""
    }
}

struct GradesView: View {
    @Environment(NexusStore.self) private var store
    let workstreamId: String
    @State private var data: JSONValue?
    @State private var problem: String?
    @State private var open: String?
    @State private var preview: URL?
    @State private var attachTo: [(String, JSONValue)]?
    @State private var picking = false

    var body: some View {
        List {
            if let problem { Text(problem).foregroundStyle(Theme.late).accessibilityIdentifier("grades-problem") }
            if let d = data {
                let courses = d["courses"]?.array ?? []
                if courses.isEmpty {
                    Text("No grades yet. Read them from Schoology on the laptop (the subject's Grades).").foregroundStyle(Kit.muted)
                }
                let read = courses.compactMap { $0["read"]?.string }.filter { $0.count >= 10 }.sorted().last
                if let read { Text("Read from Schoology \(String(read.prefix(10))) on the laptop.").font(.nx(.caption)).foregroundStyle(Kit.faint) }
                ForEach(Array(courses.enumerated()), id: \.offset) { _, co in course(co) }
            }
        }
        .accessibilityIdentifier("grades")
        .task { await load() }
        .onAppear { Task { await load() } }
        .quickLookPreview($preview)
        .fileImporter(isPresented: $picking, allowedContentTypes: [.pdf, .image, .item], allowsMultipleSelection: true) { r in
            if case .success(let urls) = r, let at = attachTo { Task { await attach(at, urls) } }
        }
    }

    private func load() async {
        do {
            data = try await Task.detached(priority: .userInitiated) { [folder = store.folder, workstreamId] in
                try SharedBackend.shared.call("grades", [("id", .string(workstreamId))], folder: folder)
            }.value
            problem = nil
        } catch { problem = "\(error)" }
    }

    @ViewBuilder
    private func course(_ co: JSONValue) -> some View {
        let periods = co["periods"]?.array ?? []
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(Array(periods.enumerated()), id: \.offset) { _, p in
                        card(p["name"]?.string ?? "", Grades.text(p["grade"]), "\((p["items"]?.array ?? []).count) graded")
                    }
                    if !Grades.text(co["grade"]).isEmpty { card("Course", Grades.text(co["grade"]), "") }
                }
                .padding(.vertical, 4)
            }
            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
            if let c = co["comment"]?.string, !c.isEmpty { Label(c, systemImage: "text.bubble").font(.nx(.callout)) }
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
        ForEach(Array(periods.enumerated()), id: \.offset) { _, p in
            Section {
                if let c = p["comment"]?.string, !c.isEmpty { Label(c, systemImage: "text.bubble").font(.nx(.callout)) }
                ForEach(Array((p["items"]?.array ?? []).enumerated()), id: \.offset) { _, i in item(co, p, i) }
            } header: {
                HStack {
                    SectionTitle(title: p["name"]?.string ?? "")
                    if !Grades.text(p["grade"]).isEmpty { Text(Grades.text(p["grade"])).font(.nx(.caption, .medium)).foregroundStyle(Theme.accent) }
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
        [("id", .string(workstreamId)), ("course", .string(Grades.text(co["id"]))), ("period", .string(p?["name"]?.string ?? "")), ("item", .string(i.map { Grades.text($0["id"]) } ?? ""))]
    }

    @ViewBuilder
    private func item(_ co: JSONValue, _ p: JSONValue, _ i: JSONValue) -> some View {
        let key = "\(Grades.text(co["id"]))|\(p["name"]?.string ?? "")|\(Grades.text(i["id"]))"
        let on = open == key
        Button { withAnimation(Kit.snap) { open = on ? nil : key } } label: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(i["title"]?.string ?? "").foregroundStyle(Kit.ink)
                    Text([i["category"]?.string, i["due"]?.string.map { String($0.prefix(10)) }].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.nx(.caption)).foregroundStyle(Kit.faint)
                }
                Spacer()
                if !(i["comment"]?.string ?? "").isEmpty { Image(systemName: "text.bubble").font(.caption).foregroundStyle(Kit.muted) }
                if !(i["notes"]?.string ?? "").isEmpty { Image(systemName: "pencil").font(.caption).foregroundStyle(Kit.muted) }
                if !Grades.ibScale(i) { Text(Grades.score(i)).font(.nx(.callout)).foregroundStyle(Kit.muted).monospacedDigit() }
                Text(Grades.grade(i)).font(.nx(.body, .semibold)).monospacedDigit().accessibilityIdentifier("grades-grade")
            }
            .contentShape(Rectangle()) // a plain button takes taps only on what it draws: the gap between title and grade too
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("grades-item")
        if on {
            VStack(alignment: .leading, spacing: 8) {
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
                Button { attachTo = at(co, p, i); picking = true } label: { Label("Add a copy", systemImage: "plus") }
                    .font(.nx(.callout))
                    .disabled(store.snapshot.readOnlyReason != nil)
                    .accessibilityIdentifier("grades-attach")
            }
            .padding(.vertical, 4)
            .accessibilityElement(children: .contain) // its own id, the comment keeps "grades-teacher"
            .accessibilityIdentifier("grades-open")
        }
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

/// A box for your notes: saved when you leave it, only when changed.
private struct GradeNotes: View {
    let value: String
    let place: String
    let save: (String) -> Void
    @State private var text = ""
    @FocusState private var focused: Bool
    var body: some View {
        TextField(place, text: $text, axis: .vertical)
            .font(.nx(.callout))
            .focused($focused)
            .onAppear { text = value }
            .onChange(of: value) { _, v in if !focused { text = v } }
            .onChange(of: focused) { _, f in if !f, text.trimmingCharacters(in: .whitespacesAndNewlines) != value.trimmingCharacters(in: .whitespacesAndNewlines) { save(text) } }
            .onSubmit { focused = false }
            .accessibilityIdentifier("grades-notes")
    }
}
