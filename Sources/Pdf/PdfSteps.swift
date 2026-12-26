import NexusCore
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

/// All tools › Same steps on many PDFs (the laptop's Steps.tsx and steprun.ts): the PDFs, the steps in order, each set once, and the
/// run, PDF by PDF, with what worked and what didn't. The list, its troubles and the run are NexusCore's `PdfSteps`; the work here is
/// the same functions the tools of the open PDF use. What comes out is always new files; the originals are only read.
struct PdfStepSource: Identifiable {
    let id = UUID()
    let name: String
    let url: URL?
    /// what was picked in Files and gives leave to read it (the file, or the folder it is in)
    let scope: URL?
    /// the open PDF as it is now
    var data: Data?

    func read() -> Data? {
        if let data { return data }
        guard let url else { return nil }
        let access = scope?.startAccessingSecurityScopedResource() ?? false
        defer { if access { scope?.stopAccessingSecurityScopedResource() } }
        return try? Data(contentsOf: url)
    }
}

@MainActor
final class PdfStepsWorker: PdfStepWork {
    private let files: [PdfStepSource]
    private let folder: URL
    private let secrets: [UUID: PdfStepSecret]
    /// the files it wrote, by the name told in their row
    private(set) var made: [String: URL] = [:]
    /// the engine is at a scan, which it can stop between two pages
    private(set) var cleaning = false

    init(_ files: [PdfStepSource], into folder: URL, secrets: [UUID: PdfStepSecret]) {
        self.files = files
        self.folder = folder
        self.secrets = secrets
    }

    func open(_ i: Int, changes: Bool) async throws -> PdfStepOpened {
        guard let data = files[i].read() else { throw PdfStepFailure("It isn’t there any more") }
        guard let d = PDFDocument(data: data) else { throw PdfStepFailure("It can’t be read: the file is damaged, or not a PDF") }
        if d.isLocked { throw PdfStepFailure("It needs a password to open: take the password off first") }
        if changes, PdfSign.hasOne(data) { return .skip("It is signed, and these steps would break the signature") }
        if d.isEncrypted { throw PdfStepFailure("Its owner limits what can be done with it: take the limits off first") }
        return .pdf(data)
    }

    func apply(_ s: PdfStep, to data: Data, name: String, bates: Int, note: @escaping @MainActor (String) -> Void) async throws -> PdfStepMade {
        let b64 = { data.base64EncodedString() }
        switch s.kind {
        case .clean: return try await clean(s, data, note)
        case .ocr:
            let say: @Sendable (Int, Int) -> Void = { k, n in
                Task { @MainActor in note(n > 1 ? "Reading page \(k + 1) of \(n)…" : "Reading the words…") }
            }
            let r = try await Task.detached { try PdfTWork.readWords(data, note: say) }.value
            return r.pages == 0 ? PdfStepMade(data, said: "had its words already") : PdfStepMade(Self.keyed(r.data, data), said: "\(r.words) words read")
        case .compress:
            if PdfLayerList.has(PDFDocument(data: data)) { return PdfStepMade(data, said: "left at its size, as it has layers") }
            let out = try await Task.detached { try PdfTWork.compress(data) }.value
            guard out.count < data.count else { return PdfStepMade(data, said: "as small as it gets") }
            return PdfStepMade(Self.keyed(out, data), said: "\(PdfTOut.mb(data.count)) → \(PdfTOut.mb(out.count))")
        case .scrub:
            // (asked of the PDF's own list, so one the engine can't read stops here and isn't passed off as clean)
            var less: Data?
            if PdfLayerList.has(PDFDocument(data: data)), let s = try await PdfEngine.shared.call("layersOut", [b64()])["pdf"] as? String {
                guard let d = Data(base64Encoded: s) else { throw PdfTWork.Failure.write }
                less = d
            }
            let from = less ?? data
            let (out, n) = try await Task.detached { try PdfTWork.scrub(from) }.value
            let took = PdfTWork.scrubbed(n, layers: less != nil)
            return took.isEmpty ? PdfStepMade(data, said: "nothing hidden in it") : PdfStepMade(Self.keyed(out, data), said: "took out \(took)")
        case .flatten:
            return PdfStepMade(try await PdfEngine.shared.pdf("flat", [b64(), ["forms": true, "marks": true]]))
        case .header, .numbers, .bates:
            let arg = Self.header(s.look, count: try Self.count(data), file: name, bates: bates)
            let n = s.look.usesBates ? (arg["pages"] as? [Int] ?? []).count : 0
            return PdfStepMade(try await PdfEngine.shared.pdf("header", [b64(), arg]), numbered: n)
        case .watermark:
            return PdfStepMade(try await PdfEngine.shared.pdf("mark", [b64(), Self.mark(s.look, count: try Self.count(data))]))
        case .turn:
            guard let d = PDFDocument(data: data) else { throw PdfTWork.Failure.read }
            for i in 0..<d.pageCount { if let p = d.page(at: i) { p.rotation = (p.rotation + s.by) % 360 } }
            guard let out = PdfLayerList.data(d, from: [PdfSource(d, data)].compactMap { $0 }) else { throw PdfTWork.Failure.write }
            return PdfStepMade(Self.keyed(out, data))
        case .archive:
            PdfEngine.shared.onNote = { t, _, _ in note(t) }
            defer {
                PdfEngine.shared.onNote = nil
                PdfHeld.letGo()
            }
            try await PdfHeld.hold(data)
            let r = try await PdfHeld.job(data, "archive", [], within: 120 + 10 * Double(max(1, try Self.count(data))))
            if let no = r["no"] as? String { throw PdfStepFailure(no) }
            return PdfStepMade(try await PdfHeld.take())
        case .protect:
            let open = secrets[s.id]?.open ?? ""
            guard !open.isEmpty else { throw PdfStepFailure("Type a password") }
            return PdfStepMade(try await Task.detached { try PdfTWork.protect(data, open: open, owner: "") }.value)
        case .export: return try await export(s, data, (name as NSString).deletingPathExtension)
        case .combine: return PdfStepMade(data)
        }
    }

    private func clean(_ s: PdfStep, _ data: Data, _ note: @escaping @MainActor (String) -> Void) async throws -> PdfStepMade {
        PdfEngine.shared.onNote = { t, _, _ in note(t) }
        cleaning = true
        defer {
            cleaning = false
            PdfEngine.shared.onNote = nil
            PdfHeld.letGo()
        }
        try await PdfHeld.hold(data)
        let seen = try await PdfHeld.job(data, "scans", [], within: 120)
        let pages = seen["pages"] as? [[String: Any]] ?? []
        let todo = pages.indices.filter { pages[$0]["scan"] as? Bool ?? false }
        guard !todo.isEmpty else { return PdfStepMade(data, said: "no scans to clean") }
        let o: [String: Any] = ["straighten": s.straighten, "whiten": s.whiten, "specks": s.specks, "trim": s.trim]
        let r = try await PdfHeld.job(data, "clean", [todo, o, false], within: 120 + 60 * Double(todo.count))
        if r["stopped"] as? Bool ?? false { throw PdfStepStopped() }
        guard r["made"] as? Bool == true else { return PdfStepMade(data, said: "its scans can’t be drawn, so they were left as they are") }
        let n = (r["done"] as? [NSNumber] ?? []).count
        return PdfStepMade(try await PdfHeld.take(), said: "\(n) scan\(n == 1 ? "" : "s") cleaned")
    }

    private func export(_ s: PdfStep, _ data: Data, _ name: String) async throws -> PdfStepMade {
        let f = PdfTExport(rawValue: s.to) ?? .word
        let (made, words) = await Task.detached { () -> ([(String, Data)], Bool) in
            guard let d = PDFDocument(data: data) else { return ([], false) }
            return (f.files(d, name: name), !PdfTWork.plainText(d).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }.value
        guard !made.isEmpty else { return PdfStepMade(data, said: "nothing to export") }
        if f == .pictures {
            // a folder of its own for each PDF's pages
            let dir = PdfTOut.free(folder, name + " pages")
            for (n, d) in made { try FolderAccess.writeData(dir.appendingPathComponent(n), d) }
            self.made[dir.lastPathComponent] = dir
            return PdfStepMade(data, files: [dir.lastPathComponent])
        }
        let out = try made.map { try write($0.1, name: $0.0) }
        return PdfStepMade(data, said: words ? nil : "its export has no words: recognise its text first", files: out)
    }

    func join(_ parts: [Data]) async throws -> Data {
        let out = PDFDocument()
        var keys: [PdfAnnots.Mark] = [], from: [PDFDocument] = [], layered: [PdfSource] = []
        for p in parts {
            guard let d = PDFDocument(data: p) else { continue }
            let at = out.pageCount
            keys += Self.keys(p).map { PdfAnnots.Mark(page: $0.page + at, rect: $0.rect, nm: $0.nm, json: $0.json) }
            for i in 0..<d.pageCount { if let q = d.page(at: i)?.copy() as? PDFPage { out.insert(q, at: out.pageCount) } }
            from.append(d)
            if let s = PdfSource(d, p) { layered.append(s) }
        }
        guard out.pageCount > 0, let joined = PdfLayerList.data(out, from: layered, own: false) else { throw PdfTWork.Failure.write }
        _ = from
        return Self.stamped(joined, keys)
    }

    func write(_ data: Data, name: String) throws -> String {
        let taken = Set((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
        let file = PdfNames.free(PdfNames.clean(name), taken: taken)
        let u = folder.appendingPathComponent(file)
        try FolderAccess.writeData(u, data)
        made[file] = u
        return file
    }

    // MARK: helpers

    private static func count(_ data: Data) throws -> Int {
        guard let d = PDFDocument(data: data) else { throw PdfTWork.Failure.read }
        return d.pageCount
    }

    /// Nexus's marks' own keys, which PDFKit drops as it writes
    private static func keys(_ data: Data) -> [PdfAnnots.Mark] {
        PdfAnnots.read([UInt8](data)).compactMap { f in
            guard let nm = f.nm, nm.hasPrefix("nexus:"), let json = f.json else { return nil }
            return PdfAnnots.Mark(page: f.page, rect: f.rect, nm: nm, json: json)
        }
    }
    private static func stamped(_ out: Data, _ keys: [PdfAnnots.Mark]) -> Data {
        keys.isEmpty ? out : PdfAnnots.stamp([UInt8](out), marks: keys).map { Data($0) } ?? out
    }
    private static func keyed(_ out: Data, _ before: Data) -> Data { stamped(out, keys(before)) }

    static func header(_ l: PdfStep.Look, count: Int, file: String, bates: Int) -> [String: Any] {
        var a: [String: Any] = ["pages": PdfPageRange.pages(l.pages, count: count), "text": l.text, "size": l.size, "color": PdfTab.editRGB(l.ink), "family": l.family,
                                "margin": l.margin, "first": l.first, "file": (file as NSString).deletingPathExtension,
                                "date": Date().formatted(date: .long, time: .omitted)]
        if l.usesBates { a["bates"] = ["prefix": l.prefix, "start": bates, "digits": l.digits, "suffix": l.suffix] as [String: Any] }
        return a
    }
    static func mark(_ l: PdfStep.Look, count: Int) -> [String: Any] {
        ["pages": PdfPageRange.pages(l.pages, count: count), "text": l.words, "size": l.size, "color": PdfTab.editRGB(l.ink), "family": l.family,
         "opacity": l.opacity / 100, "angle": l.angle, "behind": l.behind]
    }
}

/// A run, its rows as they change.
@MainActor @Observable
final class PdfStepsGoing {
    var rows: [PdfStepRow] = []
    var over = false
    var stopping = false
    @ObservationIgnored var worker: PdfStepsWorker?

    func stop() {
        guard !over, !stopping else { return }
        stopping = true
        if worker?.cleaning == true { PdfEngine.shared.stop() }
    }
}

struct PdfStepsView: View {
    let tab: PdfTab
    let close: () -> Void
    @Environment(NexusStore.self) private var store
    @Environment(SyncService.self) private var sync

    private enum Pick { case files, folder, into }
    static let keptKey = "pdfSteps"
    @State private var files: [PdfStepSource] = []
    @State private var list = PdfStepList()
    @State private var kept: [PdfStepList] = []
    @State private var secrets: [UUID: PdfStepSecret] = [:]
    @State private var into: URL?
    @State private var going: PdfStepsGoing?
    @State private var folder: URL?
    @State private var picking = false
    @State private var pick = Pick.files
    @State private var naming = false
    @State private var name = ""
    @State private var look: PdfStep?
    @State private var said: String?
    @State private var started = false

    var body: some View {
        Group {
            if let going { runList(going) } else { setList }
        }
        .navigationBarBackButtonHidden(going.map { !$0.over } ?? false)
        .interactiveDismissDisabled(going.map { !$0.over } ?? false)
        .navigationDestination(item: $look) { s in
            PdfStepLookPage(step: step(s), sample: files.first)
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: pick == .files ? [.pdf] : [.folder], allowsMultipleSelection: pick == .files) { r in
            if case .success(let urls) = r { picked(urls) }
        }
        .alert("Keep these steps", isPresented: $naming) {
            TextField("Name", text: $name)
            Button("Cancel", role: .cancel) {}
            Button("Keep") { keep() }
        } message: { Text("They are here next time, under the name you give them. A password isn’t kept.") }
        .onAppear { start() }
        // (closed while it runs: the PDF in hand is finished and the rest are left)
        .onDisappear { going?.stop() }
    }

    private func start() {
        guard !started else { return }
        started = true
        kept = PdfStepList.read(UserDefaults.standard.data(forKey: Self.keptKey))
        if let data = tab.bytes() { files = [PdfStepSource(name: tab.name + ".pdf", url: nil, scope: nil, data: data)] }
        if TestHooks.pdfLayersCheck {
            let u = store.folder.appendingPathComponent(TestHooks.pdfAppFile)
            files.append(PdfStepSource(name: u.lastPathComponent, url: u, scope: nil))
        }
    }

    // MARK: the PDFs and the steps

    private var setList: some View {
        let bad = list.troubles(secrets), why = list.why(files: files.count, secrets)
        return List {
            filesSection
            if list.steps.isEmpty { readySection } else {
                Section {
                    ForEach(list.steps) { s in stepRow(s, bad[s.id]) }
                        .onMove { from, to in list.steps.move(fromOffsets: from, toOffset: to) }
                        .onDelete { at in list.steps.remove(atOffsets: at) }
                } header: { Text(list.name.isEmpty ? "Steps" : list.name) } footer: { Text("Hold a step and drag it to change the order.") }
            }
            Section {
                addMenu
                if !list.steps.isEmpty {
                    listsMenu
                    Button { name = list.name; naming = true } label: { Label("Keep for next time…", systemImage: "bookmark") }
                        .accessibilityIdentifier("pdf-steps-keep")
                }
            }
            Section {
                Button(files.count > 1 ? "Run on \(files.count) PDFs" : "Run") { run() }
                    .disabled(why != nil)
                    .accessibilityIdentifier("pdf-steps-go")
                if let why { Text(why).font(.nx(.footnote)).foregroundStyle(Kit.muted).accessibilityIdentifier("pdf-steps-why") }
                if let said { Text(said).font(.nx(.footnote)).foregroundStyle(Theme.accent) }
            } header: { Text("Results") } footer: { Text(whereWords) }
            Section {
                Button { ask(.into) } label: { Label("Choose a folder…", systemImage: "folder") }.accessibilityIdentifier("pdf-steps-into")
                if into != nil { Button("Use a new folder") { into = nil } }
            }
        }
    }

    private var beside: Bool { tab.dataPath != nil && !tab.unsaved }
    private var whereWords: String {
        if let into { return "New PDFs in \(into.lastPathComponent). Your own are never changed." }
        return (beside ? "New PDFs in a new folder beside \(tab.name)." : "New PDFs, to share or save when they are done.") + " Your own are never changed."
    }

    private var filesSection: some View {
        Section(files.isEmpty ? "PDFs" : files.count == 1 ? "1 PDF" : "\(files.count) PDFs") {
            ForEach(files) { f in
                HStack {
                    Label((f.name as NSString).deletingPathExtension, systemImage: "doc.richtext")
                    Spacer(minLength: 0)
                    Button { files.removeAll { $0.id == f.id } } label: { Image(systemName: "xmark").foregroundStyle(Kit.faint).frame(width: 34, height: 34).contentShape(Rectangle()) }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Take \(f.name) off the list")
                }
            }
            Button { ask(.files) } label: { Label("Add PDFs…", systemImage: "plus") }.accessibilityIdentifier("pdf-steps-pick")
            Button { ask(.folder) } label: { Label("Every PDF in a folder…", systemImage: "folder") }.accessibilityIdentifier("pdf-steps-folder")
        }
    }

    private var readySection: some View {
        Section {
            ForEach(kept, id: \.name) { l in card(l.name, l.steps.map(\.kind), "bookmark") { use(l) } }
            ForEach(PdfStepList.ready, id: \.name) { r in card(r.name, r.kinds, "list.bullet") { use(PdfStepList(name: r.name, steps: r.kinds.map { PdfStep($0) })) } }
        } header: { Text("Steps") } footer: { Text("Start from one of these, or add steps of your own.") }
    }

    private func card(_ title: String, _ kinds: [PdfStep.Kind], _ icon: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            HStack(spacing: 12) {
                Image(systemName: icon).foregroundStyle(Theme.accent).frame(width: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.nx(.body, .medium)).foregroundStyle(Kit.ink)
                    Text(kinds.map(\.title).joined(separator: ", ")).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("pdf-steps-ready-" + title)
    }

    private var addMenu: some View {
        Menu {
            ForEach(PdfStep.Kind.allCases, id: \.self) { k in
                Button { list.steps.append(PdfStep(k)) } label: { Label(k.title, systemImage: k.icon) }.accessibilityIdentifier("pdf-steps-add-" + k.rawValue)
            }
        } label: { Label("Add a step", systemImage: "plus") }
            .accessibilityIdentifier("pdf-steps-add")
    }

    private var listsMenu: some View {
        Menu {
            if !kept.isEmpty {
                Section("Yours") { ForEach(kept, id: \.name) { l in Button(l.name) { use(l) } } }
            }
            Section("Ready to use") {
                ForEach(PdfStepList.ready, id: \.name) { r in Button(r.name) { use(PdfStepList(name: r.name, steps: r.kinds.map { PdfStep($0) })) } }
            }
            if kept.contains(where: { $0.name == list.name }) {
                Section { Button("Delete “\(list.name)”", role: .destructive) { forget() } }
            }
        } label: { Label("Lists", systemImage: "list.bullet") }
            .accessibilityIdentifier("pdf-steps-lists")
    }

    private func use(_ l: PdfStepList) {
        secrets = [:]
        list = l.fresh()
        said = nil
    }
    private func keep() {
        list.name = name.trimmingCharacters(in: .whitespaces)
        guard !list.name.isEmpty else { return }
        put(list.kept(in: kept))
        said = "\(list.name) is kept"
    }
    private func forget() {
        put(kept.filter { $0.name != list.name })
        said = "\(list.name) deleted"
    }
    private func put(_ l: [PdfStepList]) {
        kept = l
        UserDefaults.standard.set(PdfStepList.write(l), forKey: Self.keptKey)
    }

    /// the step as it is in the list now
    private func step(_ s: PdfStep) -> Binding<PdfStep> {
        Binding(get: { list.steps.first { $0.id == s.id } ?? s },
                set: { v in if let i = list.steps.firstIndex(where: { $0.id == s.id }) { list.steps[i] = v } })
    }
    private func secret(_ s: PdfStep, _ part: WritableKeyPath<PdfStepSecret, String>) -> Binding<String> {
        Binding(get: { secrets[s.id]?[keyPath: part] ?? "" }, set: { v in
            var p = secrets[s.id] ?? PdfStepSecret()
            p[keyPath: part] = v
            secrets[s.id] = p
        })
    }

    private func stepRow(_ s: PdfStep, _ trouble: String?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: s.kind.icon).foregroundStyle(Theme.accent).frame(width: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.kind.title).font(.nx(.body, .medium))
                    if !s.saying.isEmpty { Text(s.saying).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
                }
                Spacer(minLength: 0)
                Button { list.steps.removeAll { $0.id == s.id } } label: { Image(systemName: "xmark").foregroundStyle(Kit.faint).frame(width: 34, height: 34).contentShape(Rectangle()) }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Take \(s.kind.title) out")
            }
            stepSet(s)
            if let trouble { Text(trouble).font(.nx(.footnote)).foregroundStyle(Color.orange).accessibilityIdentifier("pdf-step-no") }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("pdf-step-" + s.kind.rawValue)
    }

    @ViewBuilder private func stepSet(_ s: PdfStep) -> some View {
        let b = step(s)
        switch s.kind {
        case .clean:
            Toggle("Straighten", isOn: b.straighten)
            Toggle("Whiten", isOn: b.whiten)
            Toggle("Remove specks", isOn: b.specks)
            Toggle("Trim dark edges", isOn: b.trim)
        case .turn:
            Picker("Which way", selection: b.by) {
                Text("Right").tag(90)
                Text("Left").tag(270)
                Text("Upside down").tag(180)
            }
            .pickerStyle(.segmented)
        case .export:
            Picker("Export to", selection: b.to) { ForEach(PdfTExport.allCases) { f in Text(f.title).tag(f.rawValue) } }
        case .header, .numbers, .bates, .watermark:
            Button("Change how it looks…") { look = s }.buttonStyle(.borderless).accessibilityIdentifier("pdf-step-look")
        case .protect:
            SecureField("Password to open them", text: secret(s, \.open)).textContentType(.newPassword).accessibilityIdentifier("pdf-step-pw")
            SecureField("The same again", text: secret(s, \.again)).textContentType(.newPassword).accessibilityIdentifier("pdf-step-pw2")
            Text("Asked for each time: never kept in the list.").font(.nx(.footnote)).foregroundStyle(Kit.muted)
        default: EmptyView()
        }
    }

    private func ask(_ p: Pick) {
        pick = p
        picking = true
    }

    private func picked(_ urls: [URL]) {
        said = nil
        switch pick {
        case .files: add(urls.map { PdfStepSource(name: $0.lastPathComponent, url: $0, scope: $0) })
        case .into: into = urls.first
        case .folder:
            guard let dir = urls.first else { return }
            let access = dir.startAccessingSecurityScopedResource()
            defer { if access { dir.stopAccessingSecurityScopedResource() } }
            let all = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
            let pdfs = all.filter { $0.pathExtension.lowercased() == "pdf" }.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            if pdfs.isEmpty { said = "There are no PDFs in \(dir.lastPathComponent)" }
            add(pdfs.map { PdfStepSource(name: $0.lastPathComponent, url: $0, scope: dir) })
        }
    }
    private func add(_ more: [PdfStepSource]) {
        files += more.filter { m in !files.contains { $0.url != nil && $0.url == m.url } }
    }

    // MARK: the run

    private func run() {
        let g = PdfStepsGoing(), todo = files, l = list, s = secrets, picked = into
        let title = PdfNames.clean(l.name.isEmpty ? "Finished PDFs" : l.name)
        let dir: URL
        if let picked { dir = picked } else if beside { dir = PdfTOut.free(tab.url.deletingLastPathComponent(), title) } else {
            dir = FileManager.default.temporaryDirectory.appendingPathComponent("nexus-steps-\(UUID().uuidString.prefix(6))", isDirectory: true).appendingPathComponent(title, isDirectory: true)
        }
        let worker = PdfStepsWorker(todo, into: dir, secrets: s)
        g.worker = worker
        g.rows = todo.map { PdfStepRow(name: $0.name) }
        folder = dir
        going = g
        Task { @MainActor in
            let access = picked?.startAccessingSecurityScopedResource() ?? false
            defer { if access { picked?.stopAccessingSecurityScopedResource() } }
            g.rows = await PdfStepRun.run(l, files: todo.map(\.name), work: worker, stopped: { g.stopping }, tell: { g.rows = $0 })
            g.over = true
            tellNexus(worker)
        }
    }

    /// results put in the data folder show in its lists and sync
    private func tellNexus(_ w: PdfStepsWorker) {
        let root = store.folder.standardizedFileURL.path + "/"
        let paths = w.made.values.map { $0.standardizedFileURL.path }.filter { $0.hasPrefix(root) }.map { String($0.dropFirst(root.count)) }
        guard !paths.isEmpty else { return }
        store.didWrite(listChanged: true, touched: paths)
        sync.wake(touched: paths)
    }

    private func runList(_ g: PdfStepsGoing) -> some View {
        let finished = g.rows.filter { $0.state != .waiting && $0.state != .going }.count
        return List {
            Section {
                Text(sumWords(g)).font(.nx(.callout)).accessibilityIdentifier(g.over ? "pdf-steps-sum" : "pdf-steps-at")
                if !g.over {
                    ProgressView(value: Double(finished), total: Double(max(1, g.rows.count)))
                    Button { g.stop() } label: { Label("Stop", systemImage: "stop.fill") }.disabled(g.stopping).accessibilityIdentifier("pdf-steps-stop")
                }
            }
            Section { ForEach(Array(g.rows.enumerated()), id: \.offset) { k, r in resultRow(k, r, g) } }
            if g.over { endSection(g) }
        }
    }

    private func sumWords(_ g: PdfStepsGoing) -> String {
        if g.over { return PdfStepRun.sum(g.rows) }
        let at = g.rows.firstIndex { $0.state == .going }
        return (g.stopping ? "Stopping after this step. " : "") + (at.map { "\($0 + 1) of \(g.rows.count)" } ?? "Starting…")
    }

    private func resultRow(_ k: Int, _ r: PdfStepRow, _ g: PdfStepsGoing) -> some View {
        HStack(spacing: 12) {
            mark(r.state).frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text((r.name as NSString).deletingPathExtension).font(.nx(.body, .medium))
                if !r.note.isEmpty { Text(r.note).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            }
            Spacer(minLength: 0)
            if g.over, let file = r.out.first(where: { $0.lowercased().hasSuffix(".pdf") }), let u = g.worker?.made[file] {
                Button("Open") { open(u) }.buttonStyle(.borderless).accessibilityIdentifier("pdf-steps-open-\(k)")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("pdf-steps-row-\(r.state.rawValue)")
    }

    @ViewBuilder private func mark(_ s: PdfStepRow.State) -> some View {
        switch s {
        case .waiting: Image(systemName: "circle").foregroundStyle(Kit.faint)
        case .going: ProgressView()
        case .done: Image(systemName: "checkmark").foregroundStyle(Theme.accent)
        case .skipped: Image(systemName: "forward.end").foregroundStyle(Kit.muted)
        case .failed: Image(systemName: "exclamationmark.triangle").foregroundStyle(Color.orange)
        }
    }

    private func endSection(_ g: PdfStepsGoing) -> some View {
        let made = g.rows.flatMap(\.out)
        return Section {
            if !made.isEmpty {
                Button { share(g, made) } label: { Label(made.count == 1 ? "Share or save it…" : "Share or save them…", systemImage: "square.and.arrow.up") }
                    .accessibilityIdentifier("pdf-steps-share")
            }
            Button { going = nil } label: { Label("Back to the steps", systemImage: "chevron.left") }.accessibilityIdentifier("pdf-steps-back")
        } footer: { Text(endWords(made)) }
    }
    private func endWords(_ made: [String]) -> String {
        if made.isEmpty { return "Nothing was made" }
        return into == nil && !beside ? "Share or save them before you close this: they are kept nowhere else." : "In \(folder?.lastPathComponent ?? "the folder")"
    }

    private func share(_ g: PdfStepsGoing, _ made: [String]) {
        let urls = made.compactMap { g.worker?.made[$0] }
        guard let first = urls.first else { return }
        guard let picked = into else { return PdfShare.present(urls.count == 1 ? first : folder ?? first) }
        // out of a folder picked in Files: copies, since leave to read it ends here
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("nexus-steps-\(UUID().uuidString.prefix(6))", isDirectory: true)
            .appendingPathComponent(list.name.isEmpty ? "Finished PDFs" : PdfNames.clean(list.name), isDirectory: true)
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        let access = picked.startAccessingSecurityScopedResource()
        for u in urls { try? FileManager.default.copyItem(at: u, to: tmp.appendingPathComponent(u.lastPathComponent)) }
        if access { picked.stopAccessingSecurityScopedResource() }
        PdfShare.present(urls.count == 1 ? tmp.appendingPathComponent(first.lastPathComponent) : tmp)
    }

    private func open(_ u: URL) {
        if u.standardizedFileURL.path.hasPrefix(store.folder.standardizedFileURL.path + "/") {
            close()
            NexusPdf.shared.open(u, root: store.folder)
            return
        }
        let access = into?.startAccessingSecurityScopedResource() ?? false
        let data = try? Data(contentsOf: u)
        if access { into?.stopAccessingSecurityScopedResource() }
        guard let data, PDFDocument(data: data) != nil else { return }
        close()
        NexusPdf.shared.open(made: data, name: u.lastPathComponent, root: store.folder)
    }
}

/// How a step's words look, with the first PDF's page as it will be.
private struct PdfStepLookPage: View {
    @Binding var step: PdfStep
    let sample: PdfStepSource?
    @State private var preview: UIImage?
    @State private var data: Data?

    private static let places = [("tl", "Top left"), ("tc", "Top middle"), ("tr", "Top right"), ("bl", "Bottom left"), ("bc", "Bottom middle"), ("br", "Bottom right")]

    var body: some View {
        Form {
            if let preview {
                Image(uiImage: preview).resizable().scaledToFit().overlay(Rectangle().stroke(Kit.line)).frame(height: 240).frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                    .accessibilityIdentifier("pdf-step-preview")
            }
            if step.kind == .watermark { markRows } else { headRows }
            Section("Looks like") {
                Picker("Font", selection: $step.look.family) { ForEach(PdfFontFamily.allCases) { f in Text(f.title).tag(f.rawValue) } }
                Stepper("Size \(Int(step.look.size))", value: $step.look.size, in: 6...200, step: step.kind == .watermark ? 6 : 1)
                PdfColours(color: $step.look.ink)
            }
            Section {
                TextField("All pages, or some like 1-3, 6", text: $step.look.pages).keyboardType(.numbersAndPunctuation)
            } header: { Text("Pages") }
        }
        .navigationTitle(step.kind.title)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: step.look) { await draw() }
    }

    private var headRows: some View {
        Group {
            Section {
                ForEach(Self.places, id: \.0) { p in
                    TextField(p.1, text: Binding(get: { step.look.text[p.0] ?? "" }, set: { step.look.text[p.0] = $0 })).accessibilityIdentifier("pdf-step-text-" + p.0)
                }
            } header: { Text("Words") } footer: {
                Text("{n} the page's number, {total} how many, {date} today, {file} the PDF's name" + (step.kind == .bates ? ", {bates} the running number" : ""))
            }
            Section("Numbers") {
                if step.kind == .bates {
                    TextField("Before the number", text: $step.look.prefix)
                    Stepper("First number \(step.look.start)", value: $step.look.start, in: 0...999_999)
                    Stepper("Digits \(step.look.digits)", value: $step.look.digits, in: 1...12)
                    TextField("After the number", text: $step.look.suffix)
                } else {
                    Stepper("First number \(step.look.first)", value: $step.look.first, in: 0...9999)
                }
                Stepper("From the edge \(Int(step.look.margin)) pt", value: $step.look.margin, in: 6...144, step: 2)
            }
        }
    }

    private var markRows: some View {
        Section("Words") {
            TextField("Words", text: $step.look.words).accessibilityIdentifier("pdf-step-words")
            Stepper("Strength \(Int(step.look.opacity))%", value: $step.look.opacity, in: 5...100, step: 5)
            Stepper("Turned \(Int(step.look.angle))°", value: $step.look.angle, in: -90...90, step: 15)
            Toggle("Behind the page's words", isOn: $step.look.behind)
        }
    }

    private func draw() async {
        try? await Task.sleep(for: .milliseconds(350))
        guard !Task.isCancelled else { return }
        if data == nil { data = sample?.read() }
        guard let data, let d = PDFDocument(data: data), !d.isLocked else { return }
        let l = step.look
        let arg = step.kind == .watermark ? PdfStepsWorker.mark(l, count: d.pageCount) : PdfStepsWorker.header(l, count: d.pageCount, file: sample?.name ?? "", bates: l.start)
        guard let out = try? await PdfEngine.shared.pdf(step.kind == .watermark ? "mark" : "header", [data.base64EncodedString(), arg]), !Task.isCancelled,
              let made = PDFDocument(data: out) else { return }
        let first = (arg["pages"] as? [Int])?.first ?? 0
        preview = made.page(at: first)?.thumbnail(of: CGSize(width: 400, height: 520), for: .cropBox)
    }
}
