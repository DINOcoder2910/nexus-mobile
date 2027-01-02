import SwiftUI
import NexusCore

/// A course of his own on its Grades page (`own: true` in grades.yaml, made from its syllabus; nexus desktop
/// src/screens/study/OwnCourse.tsx, backend coursemarks.rs through SharedBackend): the grade so far with its letter, how it is graded,
/// what each letter still needs, the marks (each one line: added, changed and taken off in place, with Undo), a what-if that is never
/// saved, and the GPA over all such courses (CourseGpa.swift). A Schoology class keeps GradesView's list.
struct OwnCourseView: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.horizontalSizeClass) private var across
    @Environment(\.space) private var space
    let workstreamId: String
    let course: CourseMarks.Course
    /// grades.yaml, from the data folder
    let file: String
    /// reads the grades again
    let changed: () async -> Void
    @State private var width: CGFloat = 0
    /// the mark being changed (its id), or the waiting work being marked ("t:" and its task)
    @State private var open: String?
    @State private var ifs: [String: String] = [:]
    @State private var then: String?
    /// goes up with every change, so the GPA is read again
    @State private var version = 0

    private var wide: Bool { width >= 760 && !type.isAccessibilitySize }
    private var writable: Bool { store.snapshot.readOnlyReason == nil }
    /// the iPhone's page (PhonePage): its parts fold and lie flat
    private var phone: Bool { Device.isPhonePage(across) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: phone ? 4 : space.partGap + 6) {
                figures
                if course.parts.isEmpty {
                    Text("The syllabus didn't say how it is graded, so there is no grade to work out.").font(.nx(.callout)).foregroundStyle(Kit.muted)
                        .accessibilityIdentifier("own-no-parts")
                } else if wide {
                    HStack(alignment: .top, spacing: 24) {
                        graded.frame(maxWidth: .infinity, alignment: .topLeading)
                        needs.frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                } else {
                    graded
                    needs
                }
                marks
                if !course.parts.isEmpty { whatIf }
                CourseGpa(here: workstreamId, wide: wide, version: version, run: run)
            }
            .padding(.horizontal, phone ? phoneEdge : space.colPad)
            .padding(.top, 8)
            .padding(.bottom, Device.isPhone ? 90 : 64)
            .frame(maxWidth: 1180, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Kit.page)
        .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("-NexusTestDark") ? .dark : nil)
        .scrollDismissesKeyboard(.interactively)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .refreshable { await changed(); version += 1 }
        .task(id: "\(ifs.sorted { $0.key < $1.key })|\(course.marks)") { await tryIt() }
    }

    // MARK: what a change does

    /// One of the laptop's commands: what it answered, or nil when it wasn't kept (the bar says why).
    private func run(_ cmd: String, _ args: [(String, JSONValue)], _ touched: String) async -> JSONValue? {
        guard writable else {
            store.toast = .init(message: "The folder is read-only here, so nothing was written.")
            return nil
        }
        do {
            let r = try await Task.detached(priority: .userInitiated) { [folder = store.folder] in try SharedBackend.shared.call(cmd, args, folder: folder) }.value
            store.didWrite(touched: [touched])
            await changed()
            version += 1
            return r
        } catch {
            store.toast = .init(message: NexusStore.words(error))
            return nil
        }
    }

    private var at: [(String, JSONValue)] { [("id", .string(workstreamId)), ("course", .string(course.id))] }

    private func undo(_ said: String, _ back: @escaping @MainActor () async -> Void) {
        store.toast = .init(message: said, action: .init(label: "Undo", testId: "toast-undo-action", run: { Task { @MainActor in await back() } }))
    }

    /// A mark added, changed (`item`) or taken off (`mark` nil), with the Undo that puts it back in its place.
    private func save(_ mark: JSONValue?, item: String?, said: String) async -> Bool {
        var args = at + [("mark", mark ?? .null)]
        if let item { args.append(("item", .string(item))) }
        guard let r = await run("gradeMark", args, file) else { return false }
        open = nil
        let was = r["was"] ?? .null
        let back: [(String, JSONValue)] = at + [("item", r["item"] ?? .null), ("mark", was["mark"] ?? .null), ("at", was["at"] ?? .null), ("period", was["period"] ?? .null)]
        undo(said) { _ = await run("gradeMark", back, file) }
        return true
    }

    private func useUsual() {
        Task {
            guard let r = await run("gradeScale", at + [("scale", CourseMarks.usualScale)], file) else { return }
            undo("Added the usual letters") { _ = await run("gradeScale", at + [("scale", r["was"] ?? .array([]))], file) }
        }
    }

    private var tried: [(String, String)] {
        ifs.map { ($0.key, $0.value.trimmingCharacters(in: .whitespaces)) }.filter { Double($0.1) != nil }.sorted { $0.0 < $1.0 }
    }

    private func tryIt() async {
        let marks: [JSONValue] = tried.map { .object([("category", .string($0.0)), ("score", .string($0.1))]) }
        guard !marks.isEmpty else { then = nil; return }
        let args = at + [("marks", .array(marks))]
        let v = try? await Task.detached(priority: .userInitiated) { [folder = store.folder] in try SharedBackend.shared.call("gradeWhatIf", args, folder: folder) }.value
        if !Task.isCancelled { then = v.map(CourseMarks.whatIf) }
    }

    // MARK: the page

    private var figures: some View {
        HStack(alignment: .top, spacing: 12) {
            figure("Grade so far", course.letter ?? CourseMarks.percent(course.soFar), course.soFar == nil ? "No marks yet" : course.letter == nil ? "So far" : CourseMarks.percent(course.soFar), "own-so-far")
            figure("Marked", "\(Int(course.markedShare.rounded()))%", "of the course", "own-marked")
            if wide { Spacer(minLength: 0) }
        }
    }

    private func figure(_ title: String, _ big: String, _ small: String, _ id: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.nx(.caption, .medium)).foregroundStyle(Kit.muted)
            Text(big).font(.nx(size: 34, .semibold, display: true)).monospacedDigit().foregroundStyle(store.color(workstream: workstreamId))
            Text(small).font(.nx(.footnote)).foregroundStyle(Kit.muted).monospacedDigit()
        }
        .padding(phone ? 0 : 14).padding(.vertical, phone ? 6 : 0)
        .frame(minWidth: 140, maxWidth: wide ? 190 : .infinity, alignment: .leading)
        .cardOffPhone(phone)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(id)
    }

    private var graded: some View {
        VStack(alignment: .leading, spacing: phone ? 0 : 10) {
            PagePart("How it is graded", page: "own", id: "graded", count: course.weights == 100 ? nil : "adds up to \(CourseMarks.percent(course.weights))", startsOpen: true, gap: 10) {
                CourseHead(title: "How it is graded", note: course.weights == 100 ? nil : "weights add up to \(CourseMarks.percent(course.weights)), used as shares")
            } content: {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Text("Part")
                    Spacer(minLength: 8)
                    Text("Weight").frame(width: 64, alignment: .trailing)
                    Text("Average").frame(width: 72, alignment: .trailing)
                }
                .font(.nx(.footnote)).foregroundStyle(Kit.muted).padding(.vertical, 8)
                .accessibilityHidden(true)
                ForEach(course.parts) { p in
                    Kit.line.frame(height: 1)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(p.name).font(.nx(.callout, .medium)).foregroundStyle(Kit.ink)
                            if !p.detail.isEmpty { Text(p.detail).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
                        }
                        Spacer(minLength: 8)
                        Text(CourseMarks.percent(p.weight)).font(.nx(.callout)).foregroundStyle(Kit.muted).frame(width: 64, alignment: .trailing)
                        Text(CourseMarks.percent(p.average)).font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink).frame(width: 72, alignment: .trailing)
                    }
                    .monospacedDigit()
                    .padding(.vertical, 10)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(p.name), \(CourseMarks.percent(p.weight)) of the grade, " + (p.average == nil ? "no mark yet" : "average \(CourseMarks.percent(p.average))") + (p.detail.isEmpty ? "" : ", \(p.detail)"))
                    .accessibilityIdentifier("own-part")
                }
            }
            .cardOffPhone(phone, pad: 14)
            }
        }
    }

    private var needs: some View {
        VStack(alignment: .leading, spacing: phone ? 0 : 10) {
            PagePart(course.needsTitle, page: "own", id: "needs", count: nil, startsOpen: true, gap: 10) {
                CourseHead(title: course.needsTitle, note: course.needsNote)
            } content: {
            if phone, let more = course.needsNote { Text(more).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            if course.needs.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("The syllabus gave no letters. The usual ones are A from 93%, A- from 90%, and so on.").font(.nx(.callout)).foregroundStyle(Kit.muted)
                    if writable { Button("Use the usual ones") { useUsual() }.softButton().accessibilityIdentifier("own-usual") }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .cardOffPhone(phone, pad: 14, tall: 14)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(course.needs.enumerated()), id: \.offset) { i, n in
                        if i > 0 { Kit.line.frame(height: 1) }
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(n.letter).font(.nx(.callout, .semibold)).foregroundStyle(n.tone == .out ? Kit.muted : Kit.ink).frame(minWidth: 26, alignment: .leading)
                            Text("from \(CourseMarks.percent(n.from))").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                            Spacer(minLength: 8)
                            Text(n.said).font(.nx(.callout, n.tone == .open ? .medium : .regular)).multilineTextAlignment(.trailing)
                                .foregroundStyle(n.tone == .safe ? Theme.accent : n.tone == .out ? Kit.muted : Kit.ink)
                        }
                        .monospacedDigit()
                        .padding(.vertical, 10)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("own-need")
                    }
                }
                .cardOffPhone(phone, pad: 14)
            }
            }
        }
    }

    // MARK: the marks

    private var marks: some View {
        VStack(alignment: .leading, spacing: phone ? 0 : 10) {
            PagePart("Marks", page: "own", id: "marks", count: course.marks.isEmpty ? nil : "\(course.marks.count)", startsOpen: true, gap: 10) {
                CourseHead(title: "Marks", note: course.marks.isEmpty ? nil : "\(course.marks.count)")
            } content: {
            if writable {
                CourseMarkLine(parts: course.parts.map(\.name), start: .init(category: course.parts.count == 1 ? course.parts[0].name : "", due: store.today), go: "Add", wide: wide, id: "own-add") { d in
                    await save(d.json, item: nil, said: "Added \(d.name)")
                }
                .cardOffPhone(phone, pad: 12, tall: 12)
            }
            if course.marks.isEmpty && course.waiting.isEmpty {
                Text("Type a mark when you get one back. Work you tick off waits here for its mark.").font(.nx(.callout)).foregroundStyle(Kit.muted)
            }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(course.waiting) { w in
                    if open == "t:" + w.task {
                        CourseMarkLine(parts: course.parts.map(\.name), start: .init(title: w.title, category: w.category, due: w.due.isEmpty ? store.today : w.due, task: w.task), go: "Save", wide: wide, id: "own-wait-line", cancel: { open = nil }) { d in
                            await save(d.json, item: nil, said: "Added \(d.name)")
                        }
                        .padding(.vertical, 10)
                    } else {
                        Button { open = "t:" + w.task } label: {
                            row(w.title, [w.category, w.due.isEmpty ? "" : Days.label(w.due)]) {
                                Text("Type its mark").font(.nx(.callout, .medium)).foregroundStyle(Theme.accent)
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(!writable)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("own-wait")
                    }
                    Kit.line.frame(height: 1)
                }
                ForEach(course.marks) { m in
                    mark(m)
                    Kit.line.frame(height: 1)
                }
            }
            }
        }
    }

    @ViewBuilder private func mark(_ m: CourseMarks.Mark) -> some View {
        if open == m.id {
            CourseMarkLine(parts: course.parts.map(\.name), start: .init(title: m.title, category: m.category, score: m.score, max: m.max, due: m.due, task: m.task), go: "Save", wide: wide, id: "own-line",
                           cancel: { open = nil }, remove: { remove(m) }) { d in
                await save(d.json, item: m.id, said: "Changed \(d.name)")
            }
            .padding(.vertical, 10)
        } else {
            Button { open = m.id } label: {
                row(m.title, [m.category == m.title ? "" : m.category, m.due.isEmpty ? "" : Days.label(m.due), m.dropped ? "dropped, doesn't count" : ""]) {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        if !m.max.isEmpty { Text("\(m.score) / \(m.max)").font(.nx(.callout)).foregroundStyle(Kit.muted) }
                        Text(CourseMarks.percent(m.percent)).font(.nx(.callout, .semibold)).foregroundStyle(m.dropped ? Kit.muted : Kit.ink).frame(minWidth: 48, alignment: .trailing)
                    }
                    .monospacedDigit()
                }
            }
            .buttonStyle(.plain)
            .disabled(!writable)
            .contextMenu { if writable { Button("Take it off", systemImage: "trash", role: .destructive) { remove(m) } } }
            .accessibilityElement(children: .combine)
            .accessibilityHint("Opens it to change or take off")
            .accessibilityIdentifier("own-mark")
        }
    }

    private func remove(_ m: CourseMarks.Mark) { Task { _ = await save(nil, item: m.id, said: "Took off \(m.title)") } }

    private func row<T: View>(_ title: String, _ rest: [String], @ViewBuilder _ end: () -> T) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.nx(.body)).foregroundStyle(Kit.ink).multilineTextAlignment(.leading)
                let words = rest.filter { !$0.isEmpty }.joined(separator: " · ")
                if !words.isEmpty { Text(words).font(.nx(.footnote)).foregroundStyle(Kit.muted).multilineTextAlignment(.leading) }
            }
            Spacer(minLength: 8)
            end().fixedSize()
        }
        .padding(.vertical, 10)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }

    // MARK: what if

    private var whatIf: some View {
        VStack(alignment: .leading, spacing: phone ? 0 : 10) {
            PagePart("What if", page: "own", id: "if", count: "nothing here is saved", startsOpen: true, gap: 10) {
                HStack(alignment: .firstTextBaseline) {
                    CourseHead(title: "What if", note: "try a mark; nothing here is saved")
                    Spacer(minLength: 8)
                    if !tried.isEmpty { clear }
                }
            } content: {
            if phone && !tried.isEmpty { clear }
            VStack(alignment: .leading, spacing: 14) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 14, alignment: .bottomLeading)], alignment: .leading, spacing: 12) {
                    ForEach(course.parts) { p in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(p.name).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1)
                            HStack(spacing: 6) {
                                TextField("–", text: Binding(get: { ifs[p.name] ?? "" }, set: { ifs[p.name] = $0 }))
                                    .keyboardType(.numbersAndPunctuation).submitLabel(.done).multilineTextAlignment(.trailing).monospacedDigit().textFieldStyle(.kit)
                                    .frame(width: 84)
                                    .accessibilityLabel("What if \(p.name) were")
                                    .accessibilityIdentifier("own-if-\(p.name)")
                                Text("%").font(.nx(.callout)).foregroundStyle(Kit.muted)
                            }
                        }
                    }
                }
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(course.grade).font(.nx(.callout)).foregroundStyle(Kit.muted)
                    if let then {
                        Image(systemName: "arrow.right").font(.system(size: 12, weight: .medium)).foregroundStyle(Kit.muted).accessibilityLabel("becomes")
                        Text(then).font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink)
                    }
                }
                .monospacedDigit()
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("own-then")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardOffPhone(phone, pad: 14, tall: 14)
            }
        }
    }

    private var clear: some View {
        Button("Clear") { ifs = [:] }.font(.nx(.subheadline, .medium)).foregroundStyle(Kit.muted).frame(minHeight: 30).accessibilityIdentifier("own-if-clear")
    }
}

/// A part of the page: its name and a quiet word beside it.
struct CourseHead: View {
    let title: String
    var note: String?
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader)
            if let note { Text(note).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
        }
    }
}

/// A day, small, that may have none.
struct CourseDay: View {
    @Binding var iso: String
    var label = "Day"
    /// what the button says while there is no day
    var none = "Give it a day"
    let today: String

    var body: some View {
        if let d = Days.date(iso) {
            DatePicker(label, selection: Binding(get: { d }, set: { iso = Days.iso($0) }), displayedComponents: .date).labelsHidden().datePickerStyle(.compact)
        } else {
            Button(none) { iso = today }.softButton().fixedSize()
        }
    }
}

/// One mark as one line: what it was, which part of the grade, the score out of, and the day. Return saves it.
struct CourseMarkLine: View {
    struct Draft: Equatable {
        var title = ""
        var category = ""
        var score = ""
        var max = ""
        var due = ""
        var task = ""

        var name: String { title.trimmingCharacters(in: .whitespaces).isEmpty ? category : title.trimmingCharacters(in: .whitespaces) }
        var json: JSONValue {
            .object([("title", .string(title)), ("category", .string(category)), ("score", .string(score.trimmingCharacters(in: .whitespaces))), ("max", .string(max.trimmingCharacters(in: .whitespaces))),
                     ("due", .string(due)), ("task", .string(task))])
        }
    }

    let parts: [String]
    let start: Draft
    let go: String
    let wide: Bool
    let id: String
    var cancel: (() -> Void)?
    var remove: (() -> Void)?
    let save: (Draft) async -> Bool
    @State private var d = Draft()
    @State private var busy = false
    @FocusState private var on: Box?
    private enum Box { case title, score, max }

    private var ready: Bool { !busy && !d.score.trimmingCharacters(in: .whitespaces).isEmpty && (parts.isEmpty || !d.category.isEmpty) }

    var body: some View {
        Group {
            if wide {
                HStack(spacing: 8) {
                    what
                    part
                    score
                    day
                    buttons
                }
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    what
                    HStack(spacing: 8) { part; Spacer(minLength: 0); score }
                    HStack(spacing: 8) { day; Spacer(minLength: 0); buttons }
                }
            }
        }
        .onAppear {
            d = start
            if cancel != nil { on = start.score.isEmpty ? .score : nil }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(id)
    }

    private var what: some View {
        TextField("What was marked", text: $d.title)
            .submitLabel(.next).textFieldStyle(.kit).focused($on, equals: .title)
            .onSubmit { on = .score }
            .accessibilityIdentifier(id + "-what")
    }

    @ViewBuilder private var part: some View {
        if !parts.isEmpty {
            Menu {
                ForEach(parts, id: \.self) { p in
                    Button { d.category = p } label: { if p == d.category { Label(p, systemImage: "checkmark") } else { Text(p) } }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(d.category.isEmpty ? "Which part" : d.category).lineLimit(1)
                    Image(systemName: "chevron.down").font(.system(size: 11, weight: .medium))
                }
                .font(.nx(.callout)).foregroundStyle(d.category.isEmpty ? Kit.muted : Kit.ink)
                .padding(.horizontal, 12).frame(minHeight: 38)
                .background(Kit.page, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous).strokeBorder(Kit.line) }
            }
            .accessibilityLabel("Part of the grade")
            .accessibilityValue(d.category)
            .accessibilityIdentifier(id + "-part")
        }
    }

    private var score: some View {
        HStack(spacing: 6) {
            number("Score", $d.score, .score, "Score", "-score").onSubmit { if ready { keep() } else { on = .max } }
            Text("/").foregroundStyle(Kit.muted)
            number("100", $d.max, .max, "Out of", "-max").onSubmit { keep() }
        }
    }

    private func number(_ hint: String, _ text: Binding<String>, _ box: Box, _ label: String, _ tail: String) -> some View {
        TextField(hint, text: text)
            .keyboardType(.numbersAndPunctuation).submitLabel(.done).multilineTextAlignment(.trailing).monospacedDigit().textFieldStyle(.kit)
            .frame(width: 76).focused($on, equals: box)
            .accessibilityLabel(label)
            .accessibilityIdentifier(id + tail)
    }

    private var day: some View { CourseDay(iso: $d.due, today: start.due.isEmpty ? Days.today() : start.due) }

    private var buttons: some View {
        HStack(spacing: 8) {
            if let remove {
                Button(action: remove) { Image(systemName: "trash").font(.system(size: 14, weight: .medium)).foregroundStyle(Kit.muted).frame(width: 36, height: 38).contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityLabel("Take it off").accessibilityIdentifier(id + "-remove")
            }
            if let cancel { Button("Cancel", action: cancel).buttonStyle(KitButtonStyle(kind: .plain)).fixedSize() }
            Button(go) { keep() }.buttonStyle(.kitPrimary).fixedSize().disabled(!ready).opacity(ready ? 1 : 0.5).accessibilityIdentifier(id + "-go")
        }
    }

    private func keep() {
        guard ready else { return }
        busy = true
        on = nil
        Task {
            // a mark it can't read stays in its boxes, and the bar says how to write it
            if await save(d), cancel == nil { d.title = ""; d.score = ""; d.task = "" }
            busy = false
        }
    }
}
