import SwiftUI
import UniformTypeIdentifiers
import NexusCore

/// From a syllabus (nexus desktop/src/screens/study/Syllabus.tsx): a university course's syllabus picked in Files, pasted, or sent here
/// from Nexus PDF (a PDF shared into Nexus opens there). Claude reads it, he checks every fact on this page with the page it came from,
/// and Make the course writes the subject with its units, deadlines, exams and grading; one Undo takes it all back.
struct SyllabusView: View {
    /// this page is one of the stack's path (`Screen.syllabus`), not pushed by a plain link (Courses on the iPhone)
    var inPath = false
    @Environment(NexusStore.self) private var store
    @Environment(\.pushPage) private var pushPage
    @Environment(\.selectScreen) private var selectScreen
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.horizontalSizeClass) private var across
    @Environment(\.space) private var space
    /// the iPhone's parts, kept as he left them
    private let folds = PhoneFolds("syllabus")
    @State private var width: CGFloat = 0
    @State private var pasting = false
    @State private var text = ""
    /// the entry whose boxes are open
    @State private var open: Int?
    @State private var made: String?

    private var work: SyllabusWork { SyllabusWork.shared }
    private var phone: Bool { Device.isPhonePage(across) }
    private var wide: Bool { width >= 760 && !type.isAccessibilitySize }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: phone ? 14 : 20) {
                if work.form != nil { review } else { start }
            }
            .padding(.horizontal, phone ? phoneEdge : space.colPad)
            .padding(.top, 8)
            .padding(.bottom, Device.isPhone ? 90 : 64)
            .frame(maxWidth: 1080, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(Kit.page)
        .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("-NexusTestDark") ? .dark : nil)
        .scrollDismissesKeyboard(.interactively)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .navigationTitle("From a syllabus")
        .phoneName("From a syllabus", taken: work.form == nil ? 24 : 112)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $made) { id in StudyPage(workstreamId: id) }
        // Undo of Make the course brings the review back: the course's own page, pushed from here, goes
        .onChange(of: work.form != nil) { _, back in if back { made = nil } }
        .toolbar {
            if work.form != nil {
                ToolbarItem(placement: .primaryAction) {
                    Button(work.making ? "Making it" : phone ? "Make it" : "Make the course") { make() }
                        .buttonStyle(.kitPrimary)
                        .disabled(work.making || work.form?.name.isEmpty != false)
                        .accessibilityIdentifier("syllabus-make")
                }
            }
        }
    }

    private func make() {
        Task {
            guard let id = await work.make(store) else { return }
            // a page of the stack's path where this one is, so Undo's way back here takes it off (an item pushed over a path page stayed)
            if inPath, let pushPage { pushPage(.studyPage(id)) } else { made = id }
        }
    }

    // MARK: the way in

    @ViewBuilder private var start: some View {
        Text("Pick a course's syllabus and Nexus makes the course: its units, deadlines, exams, grading and office hours. You check everything first.")
            .font(.nx(.callout)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
        if let p = work.problem { ProblemNote(what: p, safe: "Nothing was made.", id: "syllabus-problem", action: work.source == nil ? nil : { work.again(folder: store.folder) }) }
        if work.reading {
            LoadingNote(what: "Claude is reading \(work.readingName)", rows: 4, claude: true, since: work.since, onStop: { work.stop() }, now: true)
                .cardOffPhone(phone, pad: 14, tall: 14)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("syllabus-reading")
        } else if !StudyLibrary.shared.canWrite(store) {
            Text("The folder is read-only here, so a course can't be made.").font(.nx(.callout)).foregroundStyle(Kit.muted)
        } else {
            VStack(alignment: .leading, spacing: 12) {
                Button { pick() } label: { Label("Choose the syllabus", systemImage: "doc") }.mainButton().accessibilityIdentifier("syllabus-pick")
                Text("A PDF, a Word file or a picture. A PDF shared to Nexus has “Make a course from it” in its All tools.").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                if pasting {
                    TextEditor(text: $text)
                        .font(.nx(.body)).scrollContentBackground(.hidden).frame(height: 200).padding(8)
                        .background(Kit.page, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                        .overlay { RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous).strokeBorder(Kit.line).allowsHitTesting(false) }
                        .accessibilityLabel("The syllabus's text")
                        .accessibilityIdentifier("syllabus-text")
                    HStack(spacing: 8) {
                        Button("Read it") { pasting = false; work.read(.init(text: text), folder: store.folder) }.buttonStyle(.kitPrimary)
                            .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty).accessibilityIdentifier("syllabus-text-go")
                        Button("Cancel") { pasting = false }.buttonStyle(KitButtonStyle(kind: .plain))
                    }
                } else {
                    Button("Paste its text instead") { pasting = true }.buttonStyle(KitButtonStyle(kind: .tone)).accessibilityIdentifier("syllabus-paste")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardOffPhone(phone, pad: 16, tall: 16)
        }
    }

    private func pick() {
        var types: [UTType] = [.pdf, .image, .plainText]
        if let word = UTType(filenameExtension: "docx") { types.append(word) }
        FilePicker.pick(types, multiple: false) { urls in
            guard let u = urls.first else { return }
            let ok = u.startAccessingSecurityScopedResource()
            defer { if ok { u.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: u) else { work.problem = "That file could not be read."; return }
            work.read(.init(name: u.lastPathComponent, data: data), folder: store.folder)
        }
    }

    // MARK: the review

    private var form: SyllabusForm { work.form ?? SyllabusForm(.null) }

    @ViewBuilder private var review: some View {
        let look = form.flagged(today: store.today)
        VStack(alignment: .leading, spacing: 6) {
            Text(form.name.isEmpty ? "A course with no name" : form.name).font(.nx(.title2, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader)
            Text("Check what Claude read. Tap anything to change it, or untick it." + (look > 0 ? " \(look) thing\(look == 1 ? "" : "s") to look at." : ""))
                .font(.nx(.callout)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("syllabus-lede")
            Button("Another syllabus") { open = nil; work.clear() }.buttonStyle(KitButtonStyle(kind: .tone, small: true)).accessibilityIdentifier("syllabus-again")
        }
        if let p = work.problem { ProblemNote(what: p, safe: "Nothing was made.", id: "syllabus-problem") }
        ForEach(work.same) { s in
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("You already have \(s.name). This makes a second course; to read a newer syllabus onto it, use the laptop.").font(.nx(.callout)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if let selectScreen { Button("Open it") { selectScreen(.subject(s.id)) }.buttonStyle(KitButtonStyle(kind: .tone, small: true)) }
            }
            .padding(12)
            .background(Kit.warnWash, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("syllabus-same")
        }
        facts
        if wide {
            HStack(alignment: .top, spacing: 24) {
                column(["categories", "scale", "teachers", "hours", "classes"])
                column(["exams", "deadlines", "units", "policies"])
            }
        } else {
            column(SyllabusForm.parts.map(\.key))
        }
    }

    private var facts: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14, alignment: .top), count: wide ? 4 : 2), alignment: .leading, spacing: 12) {
            ForEach(form.facts) { f in
                VStack(alignment: .leading, spacing: 4) {
                    HStack { Text(f.label); Spacer(minLength: 4); if let p = f.page { Text("p. \(p)").accessibilityLabel("page \(p)") } }
                        .font(.nx(.footnote)).foregroundStyle(Kit.muted)
                    TextField("Not in it", text: Binding(get: { form.fact(f.key) }, set: { work.form?.set(fact: f.key, $0) }))
                        .textFieldStyle(.kit).keyboardType(f.key == "credits" ? .numbersAndPunctuation : .default).submitLabel(.done).autocorrectionDisabled()
                        .accessibilityLabel(f.label)
                        .accessibilityIdentifier("syllabus-\(f.key)")
                }
            }
        }
        .cardOffPhone(phone, pad: 14, tall: 14)
    }

    private func column(_ keys: [String]) -> some View {
        VStack(alignment: .leading, spacing: phone ? 0 : 22) {
            ForEach(SyllabusForm.parts.filter { keys.contains($0.key) }) { p in section(p) }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    @ViewBuilder private func section(_ p: SyllabusForm.Part) -> some View {
        let rows = form[p.key]
        let note: String? = p.key == "categories" && form.weightSum == 100 ? "adds up to 100%" : rows.isEmpty ? nil : "\(rows.filter(\.on).count)"
        if phone {
            PhoneFold(p.title, page: "syllabus", id: p.key, count: note, held: folds(p.key), trail: { plus(p) }) {
                entries(p, rows).padding(.bottom, 14)
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    CourseHead(title: p.title, note: note)
                    Spacer(minLength: 8)
                    plus(p)
                }
                entries(p, rows)
            }
        }
    }

    private func plus(_ p: SyllabusForm.Part) -> some View {
        Button {
            open = work.form?.add(p)
            // what was added is in sight, in a part he had shut too
            if phone { folds(p.key).wrappedValue = true }
        } label: { Image(systemName: "plus").font(.system(size: 14, weight: .semibold)).foregroundStyle(Kit.muted).frame(width: 40, height: 36).contentShape(Rectangle()) }
            .buttonStyle(.plain).accessibilityLabel("Add a \(p.one)").accessibilityIdentifier("syllabus-add-\(p.key)")
    }

    private func entries(_ p: SyllabusForm.Part, _ rows: [SyllabusForm.Entry]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if p.key == "categories", let sum = form.weightSum, sum != 100 {
                flag("The weights add up to \(CourseMarks.percent(sum)), not 100%. Check them against the syllabus.").accessibilityIdentifier("syllabus-weights")
            }
            if rows.isEmpty {
                Text("The syllabus didn't say \(p.none).").font(.nx(.callout)).foregroundStyle(Kit.muted)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(rows) { x in
                        if x.id != rows.first?.id { Kit.line.frame(height: 1) }
                        entry(p, x)
                    }
                }
                .cardOffPhone(phone, pad: 12)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func flag(_ words: String) -> some View {
        Label(words, systemImage: "flag").font(.nx(.footnote)).foregroundStyle(Theme.soon).fixedSize(horizontal: false, vertical: true)
    }

    private func entry(_ p: SyllabusForm.Part, _ x: SyllabusForm.Entry) -> some View {
        let words = SyllabusForm.words(p.key, x), on = open == x.id
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 4) {
                Button { work.form?.change(p.key, x.id) { $0.on.toggle() } } label: {
                    Image(systemName: x.on ? "checkmark.square.fill" : "square").font(.system(size: 18)).foregroundStyle(x.on ? Theme.accent : Kit.muted).frame(width: 34, height: 40).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Take \(words.main)")
                .accessibilityAddTraits(x.on ? .isSelected : [])
                .accessibilityIdentifier("syllabus-keep")
                Button { withAnimation(Kit.snap) { open = on ? nil : x.id } } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(words.main.isEmpty ? "A new \(p.one)" : words.main).font(.nx(.callout, .medium)).foregroundStyle(x.on ? Kit.ink : Kit.muted).strikethrough(!x.on)
                            if !words.rest.isEmpty { Text(words.rest).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
                            if x.on, let f = form.flag(p.key, x, today: store.today) { flag(f).accessibilityIdentifier("syllabus-flag") }
                        }
                        .multilineTextAlignment(.leading)
                        Spacer(minLength: 4)
                        if let page = x.page { Text("p. \(page)").font(.nx(.footnote)).foregroundStyle(Kit.muted).fixedSize().accessibilityLabel("page \(page)") }
                    }
                    .padding(.vertical, 9)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens it to change")
                .accessibilityIdentifier("syllabus-row-\(p.key)")
            }
            if on {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(p.fields) { f in field(p, x, f) }
                }
                .padding(.leading, 38)
                .padding(.bottom, 12)
            }
        }
    }

    private func field(_ p: SyllabusForm.Part, _ x: SyllabusForm.Entry, _ f: SyllabusForm.Field) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Text(f.label).font(.nx(.footnote)).foregroundStyle(Kit.muted).frame(width: 92, alignment: .leading)
            box(p, x, f)
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder private func box(_ p: SyllabusForm.Part, _ x: SyllabusForm.Entry, _ f: SyllabusForm.Field) -> some View {
        let id = "syllabus-f-\(f.key)"
        switch f.kind {
        case .tick:
            Toggle(f.label, isOn: Binding(get: { x.flag(f.key) }, set: { put(p, x, f.key, .bool($0)) })).labelsHidden().accessibilityIdentifier(id)
        case .date:
            CourseDay(iso: Binding(get: { x.text(f.key) }, set: { v in work.form?.change(p.key, x.id) { $0.set(f.key, .string(v)); $0.set("noYear", .bool(false)) } }), today: store.today)
        case .days:
            HStack(spacing: 4) {
                ForEach(1...7, id: \.self) { d in
                    let on = x.days.contains(d)
                    Button { put(p, x, f.key, .array((on ? x.days.filter { $0 != d } : x.days + [d]).sorted().map { .number(Double($0)) })) } label: {
                        Text(["M", "T", "W", "T", "F", "S", "S"][d - 1]).font(.nx(.footnote, on ? .semibold : .regular)).foregroundStyle(on ? Kit.onAccent : Kit.muted).frame(width: 28, height: 32)
                            .background(on ? Theme.accent : Kit.hover, in: RoundedRectangle(cornerRadius: Kit.chipRadius, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"][d - 1])
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        case .text, .number, .time:
            let number = f.kind == .number
            TextField(f.kind == .time ? "18:00" : "", text: Binding(get: { now(p, x).text(f.key) }, set: { put(p, x, f.key, number ? Self.number($0) : .string($0)) }), axis: f.key == "text" ? .vertical : .horizontal)
                .textFieldStyle(.kit).keyboardType(f.kind == .text ? .default : .numbersAndPunctuation).submitLabel(.done).autocorrectionDisabled()
                .frame(maxWidth: f.kind == .text ? .infinity : 96)
                .accessibilityLabel(f.label)
                .accessibilityIdentifier(id)
        }
    }

    /// the entry as it is this moment: a box that read the row as it was last drawn put the old words back between two quick keys
    private func now(_ p: SyllabusForm.Part, _ x: SyllabusForm.Entry) -> SyllabusForm.Entry { work.form?[p.key].first { $0.id == x.id } ?? x }
    private func put(_ p: SyllabusForm.Part, _ x: SyllabusForm.Entry, _ k: String, _ v: JSONValue) { work.form?.change(p.key, x.id) { $0.set(k, v) } }
    /// a number once it reads as one; "2." stays as typed until it does
    private static func number(_ t: String) -> JSONValue {
        if t.isEmpty { return .null }
        guard let n = Double(t), JSONValue.format(n) == t else { return .string(t) }
        return .number(n)
    }
}

/// Nexus PDF › All tools › Make a course from it: the open PDF handed to From a syllabus.
struct PdfTSyllabus: View {
    @Environment(NexusStore.self) private var store
    let tab: PdfTab
    let close: () -> Void
    @State private var bad = false

    var body: some View {
        Form {
            Section {
                Text("For a university course's syllabus. Claude reads its units, deadlines, exams, grading and office hours; you check them before anything is made.").font(.nx(.callout)).foregroundStyle(Kit.muted)
                if bad { Text("This PDF could not be read.").font(.nx(.callout)).foregroundStyle(Theme.late) }
                Button { go() } label: { Label("Read it with Claude", systemImage: "sparkles") }
                    .disabled(!StudyLibrary.shared.canWrite(store))
                    .accessibilityIdentifier("pdf-syllabus-go")
            }
        }
    }

    private func go() {
        guard let data = tab.bytes() else { bad = true; return }
        SyllabusWork.shared.read(.init(name: tab.url.lastPathComponent, data: data), folder: store.folder)
        close()
        NexusPdf.shared.shown = false
        WindowRouter.shared.link = URL(string: "nexus://syllabus")
    }
}
