import SwiftUI
import QuickLook
import UniformTypeIdentifiers
import NexusCore

/// A class's grades from Schoology on the iPad and iPhone (Dec 3 2026), the laptop's subject Grades tab: each course's grading
/// periods with their grade, then every graded item (score, grade, category, due day) opening to the teacher's comment, your notes
/// and copies of the test. The data is `<subject>/grades/grades.yaml`, read from Schoology on the laptop; the laptop's backend
/// (nexus `desktop/backend` grades.rs: `grades`, `gradeNote`, `gradeAttach`, `gradeOwn` for a fixed score or a hidden item) reads and writes it here too, through NexusCore
/// SharedBackend, so notes and copies keep the file's comments and order and a later read from Schoology never touches them.
/// A course of his own (`own: true`, made from its syllabus) has OwnCourseView instead.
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
    /// hidden by him (`hidden: true`): left out of the list until "Show"
    static func hidden(_ i: JSONValue) -> Bool { i["hidden"]?.bool == true || text(i["hidden"]) == "true" }
    /// the item as he says it is: his `fixed` score in place of Schoology's (the laptop's `ownItem`)
    static func own(_ i: JSONValue) -> JSONValue {
        guard isNum(i["fixed"]), case .object(var pairs) = i else { return i }
        let f = i["fixed"]!
        let ib = ibScale(i)
        pairs.removeAll { $0.0 == "score" || $0.0 == "grade" }
        pairs.append(("score", f))
        if ib { pairs.append(("grade", .string(text(f)))) }
        return .object(pairs)
    }
}

struct GradesView: View {
    @Environment(NexusStore.self) private var store
    let workstreamId: String
    @State private var data: JSONValue?
    @State private var problem: String?
    @State private var open: String?
    @State private var preview: URL?
    @State private var showHidden = false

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
        .quickLookPreview($preview)
    }

    private var list: some View {
        List {
            if let problem { ProblemNote(what: problem, id: "grades-problem").bareRow() }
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
                let all = p["items"]?.array ?? []
                let hid = all.filter(Grades.hidden).count
                ForEach(Array(all.filter { showHidden || !Grades.hidden($0) }.enumerated()), id: \.offset) { _, i in item(co, p, i) }
                if hid > 0 {
                    Button { withAnimation(Kit.snap) { showHidden.toggle() } } label: {
                        Text(showHidden ? "Leave the hidden ones out" : "\(hid) hidden · Show").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("gr-hidden")
                }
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
        let mine = Grades.own(i)
        let fixed = Grades.isNum(i["fixed"])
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
                if Grades.hidden(i) { Text("hidden").font(.nx(.caption)).foregroundStyle(Kit.faint) }
                if fixed {
                    Chip(text: "your fix", color: Theme.accent)
                        .accessibilityIdentifier("gr-fixed")
                }
                if !Grades.ibScale(mine) { Text(Grades.score(mine)).font(.nx(.callout)).foregroundStyle(Kit.muted).monospacedDigit() }
                Text(Grades.grade(mine)).font(.nx(.body, .semibold)).monospacedDigit().accessibilityIdentifier("grades-grade")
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
                wrong(co, p, i)
            }
            .padding(.vertical, 4)
            .onDrop(of: [.item], isTargeted: nil) { providers in
                let to = at(co, p, i)
                return FilePicker.dropped(providers) { urls in if !urls.isEmpty { Task { await attach(to, urls) } } }
            }
            .accessibilityElement(children: .contain) // its own id, the comment keeps "grades-teacher"
            .accessibilityIdentifier("grades-open")
        }
    }

    /// "If Schoology has it wrong": the real score (kept across reads, shown in place of Schoology's) and Hide / Show, each with Undo
    /// on the bar (the laptop's Grades `gradeOwn`).
    @ViewBuilder
    private func wrong(_ co: JSONValue, _ p: JSONValue, _ i: JSONValue) -> some View {
        let title = i["title"]?.string ?? "it"
        let fixed = Grades.isNum(i["fixed"])
        Text("If Schoology has it wrong").font(.nx(.caption, .medium)).foregroundStyle(Kit.muted).padding(.top, 4)
        HStack(spacing: 8) {
            FixScore(now: fixed ? Grades.text(i["fixed"]) : "", outOf: Grades.text(i["max"])) { v in
                Task { await own(at(co, p, i), [("fixed", .string(v))], v.isEmpty ? "Back to Schoology's score: \(title)" : "Score fixed to \(v): \(title)") }
            }
            if fixed {
                Button("Use Schoology's") { Task { await own(at(co, p, i), [("fixed", .string(""))], "Back to Schoology's score: \(title)") } }
                    .font(.nx(.callout)).buttonStyle(.borderless).accessibilityIdentifier("gr-unfix")
            }
        }
        if Grades.hidden(i) {
            Button { Task { await own(at(co, p, i), [("hidden", .bool(false))], "Shown again: \(title)") } } label: { Label("Show it again", systemImage: "eye") }
                .font(.nx(.callout)).buttonStyle(.borderless).accessibilityIdentifier("gr-show")
        } else {
            Button { Task { await own(at(co, p, i), [("hidden", .bool(true))], "Hidden: \(title)") } } label: { Label("Hide it", systemImage: "eye.slash") }
                .font(.nx(.callout)).buttonStyle(.borderless).accessibilityIdentifier("gr-hide")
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
