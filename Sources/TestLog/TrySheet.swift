import SwiftUI
import QuickLook
import NexusCore

/// Log a try, open while he works through them: the settings keep the last try's values. With one result that is a choice, a tap on
/// it is the whole try (counted at once, with Undo; a note or a photo goes on the try just logged). Otherwise it is filled in and
/// logged with Log.
struct TrySheet: View {
    let model: TestLogModel
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    /// a try logged while this sheet is open
    private struct Logged: Equatable {
        var id: String
        var action: String?
        var words: String
        var note = ""
        var photos: [Data] = []
        /// a note or photo was added since: Undo takes the try off instead of the first line written
        var touched = false
    }

    @State private var v: [String: TestLog.Value] = [:]
    @State private var bad: Set<String> = []
    @State private var note = ""
    /// photos waiting for Log (a test that isn't one tap)
    @State private var photos: [Data] = []
    @State private var logged: [Logged] = []
    @State private var problem: String?
    @State private var keyboard = false
    @State private var saving = false
    @State private var ready = false

    private var d: TestLog.Detail? { model.detail }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if let d {
                        count(d)
                        ForEach(d.settings) { f in
                            TestLogInput(field: f, value: value(f.id), used: f.isNumber ? TestLog.used(f.id, d.tries) : []) { mark(f.id, $0) }
                        }
                        if d.oneTap == nil {
                            ForEach(d.results) { f in TestLogInput(field: f, value: value(f.id)) { mark(f.id, $0) } }
                            noteBox("Note (optional)")
                            if !photos.isEmpty { TestLogNewPhotos(photos: photos) { photos.remove(at: $0) } }
                            TestLogPhotoButtons { photos = Array((photos + $0).prefix(TestLog.photosMax)) }
                        }
                        if let l = logged.last { newest(l, oneTap: d.oneTap != nil) }
                    }
                    if let problem {
                        Text(problem).font(.nx(.callout)).foregroundStyle(Theme.late).accessibilityIdentifier("trial-problem")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Kit.page)
            .safeAreaInset(edge: .bottom) { foot }
            .navigationTitle(d?.title ?? "Log a try")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { saveNote(); dismiss() }.accessibilityIdentifier("trial-done")
                }
            }
            .testLogKeyboardDone()
        }
        .presentationDetents([.large])
        .onAppear {
            guard !ready else { return }
            ready = true
            v = d?.last ?? [:]
        }
        .onDisappear { saveNote() }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in keyboard = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboard = false
            saveNote() // a note's Return is a new line: it is saved as the keyboard goes
        }
    }

    /// "38 tries", and how many of them just now
    private func count(_ d: TestLog.Detail) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(TestLog.tries(d.tries.count)).font(.nx(.title2, .semibold)).foregroundStyle(Kit.ink)
                .contentTransition(.numericText())
                .accessibilityIdentifier("trial-count")
            if !logged.isEmpty { Text("\(logged.count) just now").font(.nx(.callout)).foregroundStyle(Kit.muted) }
        }
    }

    /// the result's buttons (or Log) where a thumb reaches them; away while he types on the iPhone, where they'd cover the page
    @ViewBuilder private var foot: some View {
        if let d, !(keyboard && Device.isPhone) {
            VStack(alignment: .leading, spacing: 8) {
                if let f = d.oneTap {
                    Text(f.name).font(.nx(.subheadline, .medium)).foregroundStyle(Kit.muted)
                    if f.options.count <= 6 {
                        TestLogResults(options: f.options) { log($0, f) }
                    } else {
                        ScrollView { TestLogResults(options: f.options) { log($0, f) } }.frame(height: 270)
                    }
                } else {
                    Button { logFilled(d) } label: { Text("Log").frame(maxWidth: .infinity, minHeight: 50) }
                        .buttonStyle(.kitPrimary)
                        .disabled(saving)
                        .accessibilityIdentifier("trial-log")
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
            .background(Kit.page)
            .overlay(alignment: .top) { Kit.line.frame(height: 1) }
        }
    }

    private func newest(_ l: Logged, oneTap: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "checkmark").foregroundStyle(Theme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Logged").font(.nx(.caption)).foregroundStyle(Kit.muted)
                    Text(l.words).font(.nx(.body, .medium)).foregroundStyle(Kit.ink).accessibilityIdentifier("trial-logged")
                }
                Spacer(minLength: 8)
                Button("Undo") { undo() }.buttonStyle(.kit).accessibilityIdentifier("trial-undo")
            }
            if oneTap {
                noteBox("Note for this try").onSubmit { saveNote() }
                if !l.photos.isEmpty { TestLogNewPhotos(photos: l.photos) }
                TestLogPhotoButtons { add($0) }
            }
        }
        .padding(14)
        .kitSurface()
    }

    private func noteBox(_ words: String) -> some View {
        TextField(words, text: $note, axis: .vertical)
            .lineLimit(1...5)
            .font(.nx(.body))
            .padding(12)
            .frame(minHeight: 44)
            .background(Kit.hover, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
            .accessibilityIdentifier("trial-note")
    }

    private func value(_ id: String) -> Binding<TestLog.Value?> { Binding(get: { v[id] }, set: { v[id] = $0 }) }
    private func mark(_ id: String, _ isBad: Bool) { if isBad { bad.insert(id) } else { bad.remove(id) } }

    /// what is typed can be read, or the words why not
    private func readable() -> Bool {
        guard bad.isEmpty else { problem = "One of the numbers can't be read yet. Nothing was logged."; return false }
        problem = nil
        return true
    }

    /// One tap: the settings as they stand and this result.
    private func log(_ option: String, _ f: TestLog.Field) {
        guard let d, readable() else { return }
        saveNote()
        var all = v
        all[f.id] = .text(option)
        guard let args = TestLog.addArgs(all, fields: d.fields) else { return }
        let words = said(all, d)
        Task { @MainActor in
            do {
                let r = try await model.send("trialAdd", args, store: store)
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                // what he typed for the try before, while this one was being written, still goes on that one
                saveNote()
                note = ""
                withAnimation(Kit.spring) { logged.append(Logged(id: r["try"]?.string ?? "", action: r["action"]?["id"]?.string, words: words)) }
            } catch { problem = TestLogModel.words(error) }
            await model.load(store)
        }
    }

    private func logFilled(_ d: TestLog.Detail) {
        guard !saving, readable() else { return }
        guard let args = TestLog.addArgs(v, fields: d.fields, note: note, photos: photos) else {
            problem = "Fill in what you saw, or add a note or a photo."
            return
        }
        let words = said(v, d), withPhotos = !photos.isEmpty
        saving = true
        Task { @MainActor in
            do {
                let r = try await model.send("trialAdd", args, store: store, photos: withPhotos)
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                withAnimation(Kit.spring) { logged.append(Logged(id: r["try"]?.string ?? "", action: r["action"]?["id"]?.string, words: words)) }
                for f in d.results { v[f.id] = nil }
                note = ""
                photos = []
            } catch { problem = TestLogModel.words(error) }
            saving = false
            await model.load(store)
        }
    }

    private func said(_ v: [String: TestLog.Value], _ d: TestLog.Detail) -> String {
        let w = TestLog.words(v, d.settings + d.results)
        return w.isEmpty ? "A note" : w
    }

    /// The note typed under the newest try, written on it (once: only when it differs from what it has).
    private func saveNote() {
        guard d?.oneTap != nil, let i = logged.indices.last else { return }
        let t = note.trimmingCharacters(in: .whitespacesAndNewlines), had = logged[i].note
        guard t != had else { return }
        logged[i].note = t
        logged[i].touched = true
        edit(logged[i].id, [("note", .string(t))]) { id in
            if let j = logged.firstIndex(where: { $0.id == id }) { logged[j].note = had }
        }
    }

    private func add(_ jpegs: [Data]) {
        guard let i = logged.indices.last else { return }
        logged[i].photos += jpegs
        logged[i].touched = true
        edit(logged[i].id, [("photos", TestLog.photoArgs(jpegs))], photos: true) { id in
            if let j = logged.firstIndex(where: { $0.id == id }) { logged[j].photos.removeLast(min(jpegs.count, logged[j].photos.count)) }
        }
    }

    private func edit(_ id: String, _ args: [(String, JSONValue)], photos: Bool = false, failed: @escaping @MainActor (String) -> Void) {
        Task { @MainActor in
            do { try await model.send("trialEdit", [("try", .string(id))] + args, store: store, photos: photos) } catch {
                failed(id)
                problem = TestLogModel.words(error)
                store.toast = .init(message: TestLogModel.words(error)) // the sheet may have closed
            }
            await model.load(store)
        }
    }

    private func undo() {
        guard let l = logged.last else { return }
        withAnimation(Kit.spring) { _ = logged.removeLast() }
        if d?.oneTap != nil { note = logged.last?.note ?? "" }
        Task { @MainActor in
            do {
                if let a = l.action, !l.touched {
                    try await model.run("actionUndo", [("id", .string(a))], store: store)
                } else {
                    try await model.send("trialEdit", [("try", .string(l.id)), ("remove", .bool(true))], store: store)
                }
            } catch { problem = TestLogModel.words(error) }
            await model.load(store)
        }
    }
}

/// One try, opened: its values, note and photos to change, left out of the chart or counted, or deleted.
struct TryEditSheet: View {
    let model: TestLogModel
    let attempt: TestLog.Try
    let editable: Bool
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var v: [String: TestLog.Value]
    @State private var note: String
    @State private var out: Bool
    @State private var why: String
    @State private var at: Date
    @State private var dropped: [String] = []
    @State private var added: [Data] = []
    @State private var bad: Set<String> = []
    @State private var problem: String?
    @State private var saving = false
    @State private var large: URL?

    init(model: TestLogModel, attempt: TestLog.Try, editable: Bool) {
        self.model = model
        self.attempt = attempt
        self.editable = editable
        _v = State(initialValue: attempt.v)
        _note = State(initialValue: attempt.note)
        _out = State(initialValue: attempt.out)
        _why = State(initialValue: attempt.why)
        _at = State(initialValue: TestLog.moment(attempt.at) ?? Date())
    }

    private var fields: [TestLog.Field] { model.detail?.fields ?? [] }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if !editable || attempt.by != nil { Text(when).font(.nx(.callout)).foregroundStyle(Kit.muted) }
                    if editable {
                        DatePicker("When", selection: $at).font(.nx(.body)).accessibilityIdentifier("trial-when")
                    }
                    Group {
                        ForEach(fields.filter { !$0.hidden }) { f in
                            TestLogInput(field: f, value: Binding(get: { v[f.id] }, set: { v[f.id] = $0 })) { isBad in
                                if isBad { bad.insert(f.id) } else { bad.remove(f.id) }
                            }
                        }
                        TextField("Note", text: $note, axis: .vertical)
                            .lineLimit(2...8).font(.nx(.body)).padding(12)
                            .background(Kit.hover, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                            .accessibilityIdentifier("trial-edit-note")
                    }
                    .disabled(!editable)
                    photos
                    if editable { leaveOut }
                    if let problem { Text(problem).font(.nx(.callout)).foregroundStyle(Theme.late) }
                    if editable {
                        Button(role: .destructive) { remove() } label: { Label("Delete this try", systemImage: "trash").frame(minHeight: 44) }
                            .foregroundStyle(Theme.late)
                            .accessibilityIdentifier("trial-delete")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Kit.page)
            .navigationTitle("Try")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(editable ? "Cancel" : "Close") { dismiss() } }
                if editable {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") { save() }.disabled(saving).accessibilityIdentifier("trial-save")
                    }
                }
            }
            .testLogKeyboardDone()
            .quickLookPreview($large)
        }
    }

    private var when: String {
        let day = Days.label(String(attempt.at.prefix(10))), time = String(attempt.at.dropFirst(11).prefix(5))
        let by = attempt.by.map { ", logged by \($0)" } ?? ""
        return time.isEmpty ? day + by : "\(day) at \(time)\(by)"
    }

    private var photos: some View {
        VStack(alignment: .leading, spacing: 10) {
            let kept = attempt.photos.filter { !dropped.contains($0) }
            if !kept.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(kept, id: \.self) { p in
                            Button { large = store.folder.appendingPathComponent(p) } label: { TestLogPhoto(path: p, side: 96) }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Photo")
                                .accessibilityIdentifier("trial-photo")
                                .overlay(alignment: .topTrailing) { if editable { TestLogRemoveBadge { dropped.append(p) } } }
                        }
                    }
                }
            }
            if !added.isEmpty { TestLogNewPhotos(photos: added) { added.remove(at: $0) } }
            if editable { TestLogPhotoButtons { added = Array((added + $0).prefix(TestLog.photosMax)) } }
        }
    }

    private var leaveOut: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Leave out of the chart", isOn: $out).font(.nx(.body)).tint(Theme.accent).accessibilityIdentifier("trial-out")
            if out {
                TextField("Why (optional)", text: $why)
                    .font(.nx(.body)).padding(12)
                    .background(Kit.hover, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                    .accessibilityIdentifier("trial-why")
            }
        }
        .padding(14)
        .kitSurface()
    }

    private func save() {
        guard !saving else { return }
        guard bad.isEmpty else { problem = "One of the numbers can't be read yet."; return }
        guard let args = TestLog.editArgs(attempt, v: v, fields: fields, note: note, dropped: dropped, photos: added, out: out, why: why, at: at) else { dismiss(); return }
        send(args, photos: !added.isEmpty)
    }

    private func remove() { send([("remove", .bool(true))], photos: false) }

    private func send(_ args: [(String, JSONValue)], photos: Bool) {
        guard !saving else { return }
        saving = true
        Task { @MainActor in
            do {
                let r = try await model.send("trialEdit", [("try", .string(attempt.id))] + args, store: store, photos: photos)
                await model.load(store)
                dismiss()
                model.offerUndo([r], store: store)
            } catch {
                problem = TestLogModel.words(error)
                saving = false
            }
        }
    }
}
