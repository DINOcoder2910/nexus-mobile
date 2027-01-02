import SwiftUI
import NexusCore

/// What a photo of his answer is an answer to: a bank question, a question in words, or (from capture) still to be said.
struct RedPenAsk: Identifiable, Hashable {
    var workstreamId = ""
    var paper = ""
    var q = ""
    var text = ""
    var id: String { workstreamId + "|" + paper + "#" + q + "|" + text }
    var title: String { q.isEmpty ? "Mark my answer" : QuestionName.of(q) }
}

/// Marking paper: up to four photos of an answer (camera, scanner or library), then the photos with their marks listed under them.
struct RedPenPhotoSheet: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let ask: RedPenAsk
    /// said when the marks come, and when he changes one (a practice set gives them to its question)
    var marked: (RedPen.Record) -> Void = { _ in }
    @State private var subject = ""
    @State private var words = ""
    @State private var marks = 0
    @State private var photos: [Data] = []
    @State private var run: RedPenRun?

    private var subjects: [StudyLibrary.Study] { StudyLibrary.shared.studies }
    private var bank: Bool { !ask.q.isEmpty }
    private var ready: Bool { !photos.isEmpty && !subject.isEmpty && (bank || !words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let run {
                        pictures
                        RedPenResult(run: run, close: { dismiss() }, again: { self.run = nil; photos = [] })
                        if run.failed != nil, run.busy == nil {
                            Button("Mark it again") { markIt(run) }.buttonStyle(.kit).accessibilityIdentifier("redpen-retry")
                        }
                    } else {
                        if !bank { question }
                        pictures
                        add
                    }
                }
                .padding(16)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .background(Kit.page)
            .safeAreaInset(edge: .bottom) { if run == nil { foot } }
            .navigationTitle(ask.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(run == nil ? "Cancel" : "Done") { dismiss() }.accessibilityIdentifier("redpen-close")
                }
            }
        }
        .modifier(SheetUndoBar())
        .onAppear {
            if StudyLibrary.shared.studies.isEmpty { StudyLibrary.shared.load(store) }
            subject = ask.workstreamId
            words = ask.text
            if let d = TestHooks.redPenPhoto { photos = [d] }
        }
        .onChange(of: store.openBoard?.path) { dismiss() }
    }

    private var question: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Class", selection: $subject) {
                Text("Pick a class").tag("")
                ForEach(subjects) { s in Text(s.workstream.name).tag(s.id) }
            }
            .accessibilityIdentifier("redpen-class")
            TextField("The question, in words", text: $words, axis: .vertical)
                .lineLimit(2...6).font(.nx(.body)).padding(12).kitSurface()
                .accessibilityIdentifier("redpen-question")
            Stepper(marks == 0 ? "Marks: let Claude decide" : BankView.plural(marks, "mark"), value: $marks, in: 0...30)
                .font(.nx(.callout)).accessibilityIdentifier("redpen-marks")
        }
    }

    private var pictures: some View {
        VStack(spacing: 8) {
            ForEach(Array(photos.enumerated()), id: \.offset) { i, d in
                if let img = UIImage(data: d) {
                    Image(uiImage: img).resizable().scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                        .overlay(alignment: .topTrailing) {
                            if run == nil {
                                Button { photos.remove(at: i) } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 24)).frame(width: 44, height: 44) }
                                    .foregroundStyle(Kit.muted).accessibilityLabel("Take page \(i + 1) away")
                            }
                        }
                        .accessibilityIdentifier("redpen-photo-\(i + 1)")
                }
            }
        }
    }

    @ViewBuilder private var add: some View {
        if photos.isEmpty { Text("Photograph your written answer, up to \(RedPen.photosMax) pages.").font(.nx(.callout)).foregroundStyle(Kit.muted) }
        if photos.count < RedPen.photosMax {
            TestLogPhotoButtons(most: RedPen.photosMax - photos.count) { take($0) }
            if ScanCamera.isSupported {
                Button { ScanCamera.present(from: nil) { pages in take(pages.compactMap { TestLogPhotos.jpeg($0) }) } } label: {
                    Label("Scan pages", systemImage: "doc.viewfinder").frame(minHeight: 44)
                }
                .buttonStyle(.kit).accessibilityIdentifier("redpen-scan")
            }
        }
    }

    private var foot: some View {
        Button { markIt(nil) } label: { Text("Mark it").frame(maxWidth: .infinity, minHeight: 30) }
            .mainButton().disabled(!ready).accessibilityIdentifier("redpen-mark")
            .padding(16).background(.bar)
    }

    private func take(_ more: [Data]) { photos = Array((photos + more).prefix(RedPen.photosMax)) }

    private func markIt(_ old: RedPenRun?) {
        let r = old ?? RedPenRun(subject)
        run = r
        r.changed = { [weak r] in if let done = r?.record { marked(done) } }
        var args: [(String, JSONValue)] = [("photos", .array(photos.map { .string($0.base64EncodedString()) }))]
        if bank { args += [("paper", .string(ask.paper)), ("q", .string(ask.q))] } else {
            args.append(("text", .string(words.trimmingCharacters(in: .whitespacesAndNewlines))))
            if marks > 0 { args.append(("marks", .number(Double(marks)))) }
        }
        r.mark(store, args)
    }
}

/// "Mark a photo of my answer", wherever a question is.
struct RedPenPhotoButton: View {
    let ask: RedPenAsk
    /// only its sign, where a row has no room for words
    var sign = false
    @State private var open = false

    var body: some View {
        Button { open = true } label: {
            if sign { Image(systemName: "camera").font(.system(size: 16, weight: .medium)).frame(width: 38, height: 38) } else { Label("Mark a photo of my answer", systemImage: "camera") }
        }
        .accessibilityLabel("Mark a photo of my answer")
        .accessibilityIdentifier("redpen-photo")
        .sheet(isPresented: $open) { RedPenPhotoSheet(ask: ask) }
    }
}
