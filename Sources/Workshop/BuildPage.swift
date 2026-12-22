import SwiftUI
import SceneKit
import NexusCore

/// One build in the Workshop (the laptop's workshop/Build.tsx): its 3D model, always there, and beside it (under it on the iPhone) its
/// parts, print files, steps and log. The two follow each other: a part picked in either is lit in both, a step shows only its own
/// parts, and Where it stands colours the model by what is ready and what is missing. Nothing here talks to the printer: a part goes
/// into the print queue and he starts the print himself.
struct BuildPage: View {
    enum Tab: Hashable { case parts, prints, steps, log }

    @Environment(NexusStore.self) private var store
    @Environment(\.openURL) private var openURL
    let id: String
    let go: (Screen) -> Void

    @State private var build: Workshop.Build?
    @State private var problem: String?
    @State private var model: Model3D?
    @State private var joints: [ModelJoint] = []
    @State private var modelProblem: String?
    @State private var tab = Tab.parts
    /// the part picked: a row's id, or a piece of the model no row has yet
    @State private var picked: String?
    @State private var piece: String?
    /// picked from the list: the rest fades, so a part deep inside is seen where it sits
    @State private var solo = false
    @State private var step: String?
    @State private var stands = false
    @State private var apart = 0.0
    @State private var cut: Double?
    @State private var moving = false
    @State private var values: [String: Double] = [:]
    @State private var hidden: Set<String> = []
    @State private var recentre = 0
    @State private var form: PartForm.Subject?
    @State private var opened: ModelOpen?
    /// a change open over the page, or a part he is saying one for
    @State private var change: ChangeSheet.Subject?

    var body: some View {
        Group {
            if let problem {
                broken(problem)
            } else if let build {
                page(build)
            } else {
                LoadingNote(what: "Opening the build", rows: 4).padding(20)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Kit.page)
        .navigationTitle(build?.name ?? store.workstream(id)?.name ?? "Workshop")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { bar }
        .task(id: store.snapshot.loadedAt) { await load() }
        .task(id: modelKey) { await loadModel() }
        .sheet(item: $form) { f in PartForm(subject: f, build: build) { args in send("workshopPart", args) } }
        .sheet(item: $change) { s in ChangeSheet(subject: s, build: build) { args in await answer(args) } }
        .modelPage($opened)
    }

    // MARK: the bar

    @ToolbarContentBuilder private var bar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            if let build {
                Button { form = .new } label: { Label("Add a part", systemImage: "plus") }.accessibilityIdentifier("build-add-part")
                Menu {
                    Button { go(.subject(id)) } label: { Label("Open the project", systemImage: "folder") }
                    Button { go(.files(build.folder + "/build")) } label: { Label("Show its files", systemImage: "doc.on.doc") }
                    Button { addFiles(build) } label: { Label("Add files", systemImage: "square.and.arrow.down") }
                    if let live = build.live.flatMap({ URL(string: $0) }) {
                        Button { openURL(live) } label: { Label("Open the live model on claude.ai", systemImage: "globe") }
                    }
                    if build.models.count > 1 {
                        SwiftUI.Section("The model shown") {
                            ForEach(build.models) { m in
                                Button { show(m, build) } label: {
                                    if m.path == build.model { Label(m.name, systemImage: "checkmark") } else { Text(m.name) }
                                }
                            }
                        }
                    }
                } label: { Label("More", systemImage: "ellipsis.circle") }
                    .accessibilityIdentifier("build-more")
            }
        }
    }

    // MARK: the page

    private func page(_ b: Workshop.Build) -> some View {
        GeometryReader { g in
            if g.size.width >= 700 {
                let list = min(420, g.size.width * 0.42)
                // the card lies over the model only where the model still shows beside it
                let over = g.size.width - list >= 720
                HStack(spacing: 0) {
                    stage(b)
                        .overlay(alignment: .topLeading) {
                            if over, hasPick(b) {
                                partCard(b).frame(width: 300).padding(4).background(Kit.page, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
                                    .shadow(color: .black.opacity(0.12), radius: 12, y: 3).padding(14)
                            }
                        }
                    Kit.line.frame(width: 1)
                    sideOrCard(b, card: !over).frame(width: list)
                }
            } else {
                VStack(spacing: 0) {
                    stage(b).frame(height: max(220, g.size.height * 0.4))
                    Kit.line.frame(height: 1)
                    sideOrCard(b, card: true)
                }
            }
        }
    }

    /// the lists; with `card` the picked part takes their place until it is closed, and they wait under it where they were
    private func sideOrCard(_ b: Workshop.Build, card: Bool) -> some View {
        let away = card && hasPick(b)
        return ZStack(alignment: .top) {
            side(b).opacity(away ? 0 : 1).accessibilityHidden(away)
            if away { ScrollView { partCard(b).padding(8) }.background(Kit.page) }
        }
    }

    private func hasPick(_ b: Workshop.Build) -> Bool { b.part(picked) != nil || piece != nil }

    private func side(_ b: Workshop.Build) -> some View {
        VStack(spacing: 0) {
            KitSwitch(items: [(Tab.parts, "Parts"), (.prints, "Print files"), (.steps, "Steps"), (.log, "Log")], selection: $tab)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("build-tabs")
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            switch tab {
            case .parts:
                BuildParts(build: b, picked: picked, unlisted: unlisted(b).count, pick: pickRow, have: toggleHave, edit: { form = .part($0) }, queue: queue, addFromModel: { addFromModel(b) }, openChange: { change = .look($0) })
            case .prints:
                BuildPrints(build: b, picked: picked, pick: pickRow, queue: queue, open: { f in show(file: f) }, addFiles: { addFiles(b) })
            case .steps:
                BuildSteps(build: b, open: $step, today: store.today) { args in send("workshopStep", args) }
            case .log:
                BuildLog(build: b)
            }
        }
        .onChange(of: tab) { _, _ in clearPick() }
    }

    private func broken(_ words: String) -> some View {
        Group {
            if words.contains("no Workshop page") {
                VStack(spacing: 4) {
                    EmptyNote(title: "This project has no Workshop page yet", detail: "Its page holds the 3D model, the parts, the print files and the steps.", icon: "cube")
                    Button("Make its page") { Task { await makePage() } }.mainButton().accessibilityIdentifier("build-start")
                }
            } else {
                ProblemNote(what: "This build did not open.", safe: "Its files are unchanged.", details: words) { Task { await load() } }.padding(20)
            }
        }
    }

    // MARK: the model

    @ViewBuilder private func stage(_ b: Workshop.Build) -> some View {
        if let model {
            VStack(spacing: 0) {
                ModelView(model: model, selected: lit(b), onSelect: { pickPiece($0, b) }, explode: apart, hidden: hidden, focus: focus(b),
                          tints: stands ? tints(b, model) : [:], joints: joints, values: values, cut: cut, recentre: recentre)
                    .overlay(alignment: .bottomLeading) { if stands { legend.padding(14) } }
                tools(model)
            }
        } else if let modelProblem {
            ProblemNote(what: "The 3D model did not open.", safe: "Its file is unchanged.", details: modelProblem) { Task { await loadModel() } }
                .padding(16).frame(maxHeight: .infinity, alignment: .top)
        } else if b.model == nil {
            EmptyNote(title: "No 3D model yet", detail: "Add a .glb, .3mf or .stl of it. A .glb with named parts can also be taken apart and tapped.", icon: "cube")
                .frame(maxHeight: .infinity)
        } else {
            LoadingNote(what: "Opening the 3D model", page: true)
        }
    }

    private func tools(_ m: Model3D) -> some View {
        let movable = joints.filter(\.movable)
        return VStack(spacing: 8) {
            if moving {
                ForEach(movable) { j in
                    let low = j.min ?? 0, high = max(low + 1, j.max ?? 360), now = values[j.name] ?? 0
                    HStack(spacing: 10) {
                        Text(j.name).font(.nx(.footnote)).foregroundStyle(Kit.ink).lineLimit(1).frame(width: 90, alignment: .leading)
                        Slider(value: Binding(get: { now }, set: { values[j.name] = $0 }), in: low...high).accessibilityIdentifier("build-joint-\(j.name)")
                        Text("\(Int(now.rounded()))\(j.kind == "turn" ? "°" : " mm")").font(.nx(.footnote)).monospacedDigit().foregroundStyle(Kit.muted).frame(width: 52, alignment: .trailing)
                    }
                }
            }
            if let at = cut {
                HStack(spacing: 10) {
                    Text("Cut through").font(.nx(.footnote)).foregroundStyle(Kit.ink).frame(width: 90, alignment: .leading)
                    Slider(value: Binding(get: { at }, set: { cut = $0 }), in: 0...1).accessibilityIdentifier("build-cut-at")
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    if m.parts.count > 1 {
                        tool("Where it stands", on: stands, id: "build-stands") { stands.toggle() }
                        HStack(spacing: 8) {
                            Text("Take apart").font(.nx(.footnote, .medium)).foregroundStyle(Kit.ink)
                            Slider(value: $apart, in: 0...1).frame(width: 110).accessibilityIdentifier("build-apart")
                        }
                        .padding(.horizontal, 12).frame(height: 34).background(Kit.hover, in: Capsule())
                    }
                    tool("Cut through", on: cut != nil, id: "build-cut") { cut = cut == nil ? 0.5 : nil }
                    if !movable.isEmpty { tool("Move it", on: moving, id: "build-move") { moving.toggle() } }
                    if !hidden.isEmpty { tool("Show \(Workshop.plural(hidden.count, "hidden part"))", on: false, id: "build-show-all") { hidden = [] } }
                    tool("Whole", on: false, id: "build-whole") { recentre += 1 }
                }
                .padding(.horizontal, 14)
            }
            .padding(.horizontal, -14)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .animation(Kit.snap, value: moving)
        .animation(Kit.snap, value: cut == nil)
    }

    private func tool(_ words: String, on: Bool, id: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Text(words).font(.nx(.footnote, .medium)).foregroundStyle(on ? Kit.onAccent : Kit.ink)
                .padding(.horizontal, 12).frame(height: 34).background(on ? Theme.accent : Kit.hover, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier(id)
    }

    private var legend: some View {
        HStack(spacing: 12) {
            ForEach([Workshop.Status.ready, .ordered, .missing], id: \.self) { s in
                HStack(spacing: 5) {
                    Circle().fill(Color(uiColor: PartDot.tint(s))).frame(width: 9, height: 9)
                    Text(s == .ordered ? "On its way" : s.words).font(.nx(.caption)).foregroundStyle(Kit.muted)
                }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 7)
        .background(Kit.rests, in: Capsule())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("build-legend")
    }

    private func lit(_ b: Workshop.Build) -> Set<String> {
        if let p = b.part(picked) { return Set(p.nodes) }
        return piece.map { [$0] } ?? []
    }

    private func focus(_ b: Workshop.Build) -> Set<String>? {
        guard let model else { return nil }
        let names = Set(model.parts.map(\.name))
        let on = lit(b)
        if solo, !on.isDisjoint(with: names) { return on }
        guard tab == .steps, let s = b.steps.first(where: { $0.id == step }) else { return nil }
        let uses = b.nodes(of: s).intersection(names)
        return uses.isEmpty ? nil : uses
    }

    private func tints(_ b: Workshop.Build, _ m: Model3D) -> [String: UIColor] {
        var out: [String: UIColor] = [:]
        for p in m.parts { out[p.name] = PartDot.tint(b.part(node: p.name)?.status ?? .missing) }
        return out
    }

    /// the pieces of the model the parts list doesn't have
    private func unlisted(_ b: Workshop.Build) -> [Model3D.Part] {
        guard let model, model.parts.count > 1 else { return [] }
        let had = Set(b.parts.flatMap(\.nodes))
        return model.parts.filter { !had.contains($0.name) }
    }

    // MARK: the picked part

    private func partCard(_ b: Workshop.Build) -> some View {
        let p = b.part(picked)
        let shown = lit(b)
        let m = model?.parts.first { shown.contains($0.name) }
        let using = tab == .steps ? b.steps.first { $0.id == step } : nil
        return PartCard(
            build: b, part: p, piece: piece, size: m.map { BedFit.dims($0.size) }, inModel: m != nil, step: using,
            close: clearPick,
            hide: { hidden.formUnion(shown); clearPick() },
            edit: { if let p { form = .part(p) } },
            set: { args in if let p { changePart(p.id, args) } },
            queue: { if let p { queue(p) } },
            openFile: { f in show(file: f) },
            add: { if let piece { addPiece(piece, b) } },
            addToStep: { if let p, let using { use(p, in: using) } },
            ask: { if let p, p.how != .buy { change = .ask(p) } else { ask(b, p) } },
            changed: p.flatMap { b.change(of: $0.id) },
            openChange: { change = .look($0) })
    }

    private func pickRow(_ p: Workshop.Part) {
        let same = picked == p.id
        withAnimation(Kit.snap) { picked = same ? nil : p.id; piece = nil; solo = !same }
    }
    private func pickPiece(_ name: String?, _ b: Workshop.Build) {
        let p = name.flatMap { b.part(node: $0) }
        withAnimation(Kit.snap) { picked = p?.id; piece = p == nil ? name : nil; solo = false }
    }
    private func addPiece(_ name: String, _ b: Workshop.Build) {
        changePart(name, [("node", .string(name)), ("name", .string(b.name(node: name))), ("how", .string("make"))])
        piece = nil
        picked = name
    }
    private func use(_ p: Workshop.Part, in s: Workshop.Step) {
        let parts: [JSONValue] = (s.parts + [p.id]).map { JSONValue.string($0) }
        let row: [(String, JSONValue)] = [("id", .string(s.id)), ("parts", .array(parts))]
        send("workshopStep", [("step", .object(row))])
        clearPick()
    }
    private func clearPick() { withAnimation(Kit.snap) { picked = nil; piece = nil; solo = false } }

    /// Claude with this part named, in his words to finish: what a change does to the design is Claude's and the build's files'
    private func ask(_ b: Workshop.Build, _ p: Workshop.Part?) {
        let what = p.map { ", the part “\($0.name)” (\($0.id))" } ?? piece.map { ", the part \($0) in the model" } ?? ""
        ClaudeChatSession.open(looking: "the Workshop build \(b.name) (\(b.folder)/build)", draft: "On my build “\(b.name)” (\(b.folder)/build)\(what): ")
    }

    // MARK: changes

    private var file: String { (build?.folder ?? "") + "/build/build.yaml" }

    /// what he says about a change: asked for, kept, turned down, taken back
    private func answer(_ args: [(String, JSONValue)]) async -> Bool {
        let done = await store.changeBuild("workshopChange", [("id", .string(id))] + args, file: file)
        if done { clearPick() }
        return done
    }

    private func send(_ cmd: String, _ args: [(String, JSONValue)]) {
        Task { await store.changeBuild(cmd, [("id", .string(id))] + args, file: file) }
    }

    private func changePart(_ part: String, _ set: [(String, JSONValue)]) {
        let row: [(String, JSONValue)] = [("id", .string(part))] + set
        send("workshopPart", [("part", .object(row))])
    }

    private func toggleHave(_ p: Workshop.Part) { changePart(p.id, [("have", .number(p.ready >= p.qty ? 0 : p.qty))]) }

    private func queue(_ p: Workshop.Part) {
        let n = max(1, p.left)
        let note = [n > 1 ? "\(Workshop.figure(n)) of them" : "", p.settings].filter { !$0.isEmpty }.joined(separator: ", ")
        let args: [(String, JSONValue)] = [("name", .string(p.name)), ("project", .string(id)), ("part", .string(p.id)), ("material", .string(p.material)), ("note", .string(note))]
        Task {
            guard await store.changeBuild("printerQueueAdd", args, file: "printer/queue.yaml") else { return }
            if store.toast == nil { store.toast = .init(message: "\(p.name) is in the print queue. You start the print yourself.") }
        }
    }

    private func addFromModel(_ b: Workshop.Build) {
        let rows: [JSONValue] = unlisted(b).map { p in
            let mm: [String] = p.size.map { (n: Float) -> String in String(Int(n.rounded())) }
            let size = mm.joined(separator: " x ")
            let row: [(String, JSONValue)] = [("id", .string(p.name)), ("node", .string(p.name)), ("name", .string(b.name(node: p.name))), ("how", .string("make")), ("size", .string(size))]
            return .object(row)
        }
        send("workshopPart", [("parts", .array(rows))])
    }

    private func show(_ m: Workshop.File, _ b: Workshop.Build) {
        let rel = String(m.path.dropFirst((b.folder + "/build/").count))
        send("workshopSet", [("set", .object([("model", .string(rel))]))])
    }

    private func show(file f: Workshop.File) {
        let url = store.folder.appendingPathComponent(f.path)
        if ModelOpen.opens(url) { opened = ModelOpen(url: url) } else { store.fileOpen = f.path; go(.files((f.path as NSString).deletingLastPathComponent)) }
    }

    /// files chosen in the Files app, copied into the build's folder (each finds its part by its name); one already there is kept and
    /// the new one takes the next version
    private func addFiles(_ b: Workshop.Build) {
        FilePicker.pick([.item]) { urls in
            guard !urls.isEmpty else { return }
            let folder = store.folder, dir = b.folder + "/build"
            Task {
                let r = await Task.detached(priority: .userInitiated) { () -> (added: [String], failed: String?) in
                    var added: [String] = [], failed: String?
                    try? FileManager.default.createDirectory(at: folder.appendingPathComponent(dir), withIntermediateDirectories: true)
                    for u in urls {
                        let name = Workshop.freeName(u.lastPathComponent) { FileManager.default.fileExists(atPath: folder.appendingPathComponent(dir + "/" + $0).path) }
                        do { try FileManager.default.copyItem(at: u, to: folder.appendingPathComponent(dir + "/" + name)); added.append(dir + "/" + name) } catch { failed = error.localizedDescription }
                    }
                    return (added, failed)
                }.value
                if !r.added.isEmpty { store.reload(); store.didWrite(listChanged: true, touched: r.added) }
                store.toast = .init(message: r.failed.map { "Not every file was added: \($0)" } ?? "Added \(Workshop.plural(r.added.count, "file")) to \(b.name)")
            }
        }
    }

    // MARK: reading

    private func load() async {
        do {
            guard let b = Workshop.build(try await store.workshop("workshopGet", [("id", .string(id))])) else { problem = "The page's answer could not be read."; return }
            build = b
            problem = nil
        } catch {
            problem = NexusStore.words(error)
        }
    }

    private func makePage() async {
        do {
            _ = try await store.workshop("workshopStart", [("id", .string(id))])
            problem = nil
            store.reload()
            store.didWrite(listChanged: true)
        } catch {
            store.toast = .init(message: NexusStore.words(error))
        }
    }

    /// the model's file and when it was written: a new one of the same name is read again
    private var modelKey: String {
        guard let m = build?.model else { return "" }
        let at = (try? FileManager.default.attributesOfItem(atPath: store.folder.appendingPathComponent(m).path))?[.modificationDate] as? Date
        return "\(m) \(at?.timeIntervalSince1970 ?? 0)"
    }

    private func loadModel() async {
        modelProblem = nil
        guard let rel = build?.model else { model = nil; joints = []; return }
        let url = store.folder.appendingPathComponent(rel)
        do {
            let r = try await Task.detached(priority: .userInitiated) { () throws -> (Model3D, [ModelJoint]) in
                let m = try Model3D.read(try Data(contentsOf: url, options: .mappedIfSafe), name: url.lastPathComponent)
                let beside = url.deletingPathExtension().appendingPathExtension("joints.json")
                return (m, (try? Data(contentsOf: beside)).map { ModelJoint.read($0) } ?? [])
            }.value
            values = [:]
            joints = r.1
            model = r.0
            await takeCover(r.0)
        } catch {
            model = nil
            modelProblem = (error as? Model3D.Failure)?.description ?? error.localizedDescription
        }
    }

    /// the picture on the Workshop's front, when the build has none yet (the laptop's page takes a new one when the model changes)
    private func takeCover(_ m: Model3D) async {
        guard let b = build, !FileManager.default.fileExists(atPath: store.folder.appendingPathComponent(b.folder + "/build/cover.jpg").path) else { return }
        let v = SCNView(frame: CGRect(x: 0, y: 0, width: 960, height: 600))
        v.contentScaleFactor = 1
        v.overrideUserInterfaceStyle = .light
        v.backgroundColor = Kit.ui.rests.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))
        v.antialiasingMode = .multisampling4X
        let stage = ModelView.Stage()
        stage.build(m, in: v)
        stage.paint(selected: [], hidden: [], focus: nil, tints: [:])
        guard let jpg = v.snapshot().jpegData(compressionQuality: 0.85) else { return }
        guard (try? await store.workshop("workshopCover", [("id", .string(id)), ("jpg", .string(jpg.base64EncodedString()))])) != nil else { return }
        store.didWrite(touched: [b.folder + "/build/cover.jpg"])
    }
}

/// a part's status as a dot, the same colours the model takes in Where it stands
struct PartDot: View {
    let status: Workshop.Status

    var body: some View {
        Circle().strokeBorder(status == .missing ? Kit.faint : .clear, lineWidth: 1.5)
            .background(Circle().fill(status == .missing ? .clear : Color(uiColor: Self.tint(status))))
            .frame(width: 12, height: 12)
            .accessibilityHidden(true)
    }

    static func tint(_ s: Workshop.Status) -> UIColor {
        switch s {
        case .ready: return Kit.ui.accent
        case .queued, .ordered: return Theme.uiDynamic(light: "#8A7BD0", dark: "#A99CF0")
        case .missing: return Theme.uiDynamic(light: "#CFD2D6", dark: "#4A4E54")
        }
    }
}
