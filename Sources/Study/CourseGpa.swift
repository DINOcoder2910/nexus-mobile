import SwiftUI
import NexusCore

/// The GPA over every course of his own with letters, by term and overall, weighted by credits, with the terms he typed himself (the
/// laptop's GpaSection in OwnCourse.tsx; backend `gpa` and `gpaSet`, `nexus-gpa.yaml`). Credits and a letter's points are typed in
/// their place; every change has Undo.
struct CourseGpa: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.selectScreen) private var selectScreen
    /// the subject whose page this is on
    let here: String
    let wide: Bool
    let version: Int
    let run: (String, [(String, JSONValue)], String) async -> JSONValue?
    @Environment(\.horizontalSizeClass) private var across
    private var phone: Bool { Device.isPhonePage(across) }
    @State private var gpa: CourseMarks.Gpa?
    @State private var problem: String?
    @State private var points = false
    /// the term being typed: -1 a new one, else its place in the file
    @State private var typing: Int?

    static let file = "nexus-gpa.yaml"
    private var writable: Bool { store.snapshot.readOnlyReason == nil }

    var body: some View {
        // (never empty: a `.task` on nothing never runs)
        VStack(alignment: .leading, spacing: 12) {
            if let problem { ProblemNote(what: "Couldn’t read the GPA", details: problem) }
            if let g = gpa { page(g) }
        }
        .frame(maxWidth: .infinity, minHeight: 1, alignment: .leading)
        .task(id: "\(version)|\(store.snapshot.loadedAt)") { await load() }
    }

    private func load() async {
        do {
            let v = try await Task.detached(priority: .userInitiated) { [folder = store.folder] in try SharedBackend.shared.call("gpa", [], folder: folder) }.value
            guard !Task.isCancelled else { return }
            gpa = CourseMarks.gpa(v)
            problem = nil
        } catch { problem = NexusStore.words(error) }
    }

    private func set(_ args: [(String, JSONValue)], _ said: String, file: String = Self.file) {
        Task {
            guard let r = await run("gpaSet", args, file) else { return }
            typing = nil
            let was = r["was"]?.object ?? []
            store.toast = .init(message: said, action: .init(label: "Undo", testId: "toast-undo-action", run: { Task { @MainActor in _ = await run("gpaSet", was, file) } }))
        }
    }

    @ViewBuilder private func page(_ g: CourseMarks.Gpa) -> some View {
        PagePart("GPA", page: "own", id: "gpa", count: CourseMarks.gpaText(g.gpa), startsOpen: true, gap: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                CourseHead(title: "GPA", note: wide ? "all your courses with letters, by credits" : nil)
                Spacer(minLength: 8)
                tools
            }
        } content: { terms(g) }
    }

    private var tools: some View {
        HStack(spacing: 8) {
            Button(points ? "Hide points" : "Points per letter") { withAnimation(Kit.snap) { points.toggle() } }.accessibilityIdentifier("gpa-points")
            if writable { Button { typing = -1 } label: { Label("Earlier term", systemImage: "plus").labelStyle(.titleAndIcon) }.accessibilityLabel("Add an earlier term").accessibilityIdentifier("gpa-earlier") }
        }
        .buttonStyle(KitButtonStyle(kind: .plain, small: true))
    }

    @ViewBuilder private func terms(_ g: CourseMarks.Gpa) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(CourseMarks.gpaText(g.gpa)).font(.nx(size: 34, .semibold, display: true)).foregroundStyle(store.color(workstream: here))
            Text(g.credits > 0 ? "over \(CourseMarks.plain(g.credits)) credits" : "No letter with credits yet").font(.nx(.callout)).foregroundStyle(Kit.muted)
        }
        .monospacedDigit()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("gpa-overall")
        if phone { tools.padding(.leading, -8) }
        if points {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 10)], alignment: .leading, spacing: 10) {
                ForEach(g.letters) { l in
                    HStack(spacing: 6) {
                        Text(l.letter).font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink).frame(width: 28, alignment: .leading)
                        CourseBox(value: JSONValue.format(l.points), hint: l.usual.map(JSONValue.format) ?? "", label: "Points for \(l.letter)", id: "gpa-letter-\(l.letter)", writable: writable) { v in
                            set([("points", g.points(l.letter, v))], "\(l.letter) is \(v.isEmpty ? l.usual.map(JSONValue.format) ?? "none" : v) now")
                        }
                    }
                }
            }
            .cardOffPhone(phone, pad: 14, tall: 14)
        }
        if typing == -1 { GpaTermLine(start: ("", "", ""), go: "Add", wide: wide, cancel: { typing = nil }) { t in set([("earlier", g.earlier(at: nil, t))], "Added \(t.term.isEmpty ? "an earlier term" : t.term)") } }
        ForEach(g.terms) { t in term(t, g) }
    }

    private func term(_ t: CourseMarks.Term, _ g: CourseMarks.Gpa) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            line { Text(t.name.isEmpty ? "No term" : t.name) } credits: { Text("Credits") } letter: { Text("Letter") } points: { Text(CourseMarks.gpaText(t.gpa)).font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink) }
                .font(.nx(.footnote)).foregroundStyle(Kit.muted)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(t.name.isEmpty ? "No term" : t.name), GPA \(CourseMarks.gpaText(t.gpa))")
                .accessibilityIdentifier("gpa-term")
            ForEach(t.courses) { c in
                Kit.line.frame(height: 1)
                line {
                    VStack(alignment: .leading, spacing: 2) {
                        if c.id == here || selectScreen == nil {
                            Text(c.name).foregroundStyle(Kit.ink)
                        } else {
                            Button(c.name) { selectScreen?(.subject(c.id)) }.buttonStyle(.plain).foregroundStyle(Theme.accent)
                        }
                        let more = [c.code, c.soFar ? "so far" : ""].filter { !$0.isEmpty }.joined(separator: " · ")
                        if !more.isEmpty { Text(more).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
                    }
                } credits: {
                    CourseBox(value: c.credits, hint: "Add", label: "Credits for \(c.name)", id: "gpa-credits-\(c.id)", writable: writable) { v in
                        set([("course", .string(c.id)), ("credits", v.isEmpty ? .null : .string(v))], "\(c.name): \(v.isEmpty ? "no" : v) credits", file: (store.workstream(c.id)?.folder ?? "") + "/study/course.yaml")
                    }
                } letter: { Text(c.letter ?? "–") } points: { Text(c.points.map { String(format: "%.1f", $0) } ?? "–") }
            }
            ForEach(t.earlier) { e in
                Kit.line.frame(height: 1)
                if typing == e.id {
                    GpaTermLine(start: (e.term, e.gpa, e.credits), go: "Save", wide: wide, cancel: { typing = nil }) { x in set([("earlier", g.earlier(at: e.id, x))], "Changed \(x.term.isEmpty ? "the term" : x.term)") }
                        .padding(.vertical, 10)
                } else {
                    Menu {
                        Button("Change it", systemImage: "pencil") { typing = e.id }
                        Button("Take it off", systemImage: "trash", role: .destructive) { set([("earlier", g.earlier(at: e.id, nil))], "Took off \(e.term.isEmpty ? "the term" : e.term)") }
                    } label: {
                        line {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("The whole term").foregroundStyle(Kit.ink)
                                Text("typed by you").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                            }
                        } credits: { Text(e.credits) } letter: { Text("–") } points: { Text(CourseMarks.gpaText(Double(e.gpa))) }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!writable)
                    .accessibilityLabel("\(e.term), the whole term, \(e.credits) credits, GPA \(e.gpa)")
                    .accessibilityIdentifier("gpa-typed")
                }
            }
        }
        .cardOffPhone(phone, pad: 14)
    }

    private func line<A: View, B: View, C: View, D: View>(@ViewBuilder _ what: () -> A, @ViewBuilder credits: () -> B, @ViewBuilder letter: () -> C, @ViewBuilder points: () -> D) -> some View {
        HStack(spacing: 8) {
            what().frame(maxWidth: .infinity, alignment: .leading)
            credits().frame(width: 64, alignment: .trailing)
            letter().frame(width: 48, alignment: .trailing)
            points().frame(width: 48, alignment: .trailing)
        }
        .font(.nx(.callout))
        .foregroundStyle(Kit.ink)
        .monospacedDigit()
        .multilineTextAlignment(.leading)
        .padding(.vertical, 8)
        .frame(minHeight: 40)
    }
}

/// A small number typed in its place: kept on Return or when he leaves it.
private struct CourseBox: View {
    let value: String
    let hint: String
    let label: String
    let id: String
    let writable: Bool
    let save: (String) -> Void
    @State private var text = ""
    @FocusState private var typing: Bool

    var body: some View {
        TextField(hint, text: $text)
            .keyboardType(.numbersAndPunctuation).submitLabel(.done).multilineTextAlignment(.trailing).monospacedDigit().textFieldStyle(.kit)
            .focused($typing)
            .disabled(!writable)
            .onSubmit { typing = false }
            .onChange(of: typing) { _, on in
                let t = text.trimmingCharacters(in: .whitespaces)
                if !on, t != value { save(t) }
            }
            .onChange(of: value, initial: true) { _, now in if !typing { text = now } }
            .accessibilityLabel(label)
            .accessibilityIdentifier(id)
    }
}

/// A term from before Nexus, typed: its name, its GPA and its credits.
private struct GpaTermLine: View {
    let start: (term: String, gpa: String, credits: String)
    let go: String
    let wide: Bool
    let cancel: () -> Void
    let save: ((term: String, gpa: String, credits: String)) -> Void
    @State private var term = ""
    @State private var gpa = ""
    @State private var credits = ""
    @FocusState private var first: Bool

    private var ready: Bool { Double(gpa.trimmingCharacters(in: .whitespaces)) != nil && Double(credits.trimmingCharacters(in: .whitespaces)) != nil }

    var body: some View {
        Group {
            if wide {
                HStack(spacing: 8) { name; number("GPA", $gpa, "gpa-line-gpa"); number("Credits", $credits, "gpa-line-credits"); buttons }
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    name
                    HStack(spacing: 8) { number("GPA", $gpa, "gpa-line-gpa"); number("Credits", $credits, "gpa-line-credits"); Spacer(minLength: 0); buttons }
                }
            }
        }
        .onAppear { term = start.term; gpa = start.gpa; credits = start.credits; first = true }
    }

    private var name: some View { TextField("Term, like Spring 2027", text: $term).textFieldStyle(.kit).focused($first).accessibilityIdentifier("gpa-line-term") }
    private func number(_ hint: String, _ text: Binding<String>, _ id: String) -> some View {
        TextField(hint, text: text).keyboardType(.numbersAndPunctuation).submitLabel(.done).multilineTextAlignment(.trailing).monospacedDigit().textFieldStyle(.kit)
            .frame(width: 84).onSubmit { if ready { save((term, gpa, credits)) } }
            .accessibilityLabel(hint).accessibilityIdentifier(id)
    }
    private var buttons: some View {
        HStack(spacing: 4) {
            Button("Cancel", action: cancel).buttonStyle(KitButtonStyle(kind: .plain)).fixedSize()
            Button(go) { save((term, gpa, credits)) }.buttonStyle(.kitPrimary).fixedSize().disabled(!ready).opacity(ready ? 1 : 0.5).accessibilityIdentifier("gpa-line-go")
        }
    }
}
