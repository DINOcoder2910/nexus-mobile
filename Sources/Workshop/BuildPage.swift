import SwiftUI
import SceneKit
import NexusCore

/// One build in the Workshop (the laptop's workshop/Build.tsx): its 3D model, always there with its tools on it (BuildStage), and
/// beside it (under it on the iPhone) its parts, print files, steps and log, with the picked part at their foot. The two follow each
/// other: a part picked in either is lit in both and named on the model, a step shows only its own parts, and Where it stands colours
/// the model by what is ready and what is missing. Nothing here talks to the printer: a part goes into the print queue and he starts
/// the print himself.
struct BuildPage: View {
    enum Tab: Hashable { case parts, prints, steps, log }

    @Environment(NexusStore.self) private var store
    @Environment(\.openURL) private var openURL
    @Environment(\.space) private var space
    @Environment(\.horizontalSizeClass) private var width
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
    @State private var hidden: Set<String> = []
    /// the model has the whole page
    @State private var full = false
    /// counts the models read: a new one starts with its sliders at rest
    @State private var read = 0
    /// what the parts list is looked at with, kept while the page is open
    @State private var look = PartsLook()
    @State private var printing: Workshop.Printing?
    @State private var printer: Printer.Now?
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
        .phoneName(build?.name ?? store.workstream(id)?.name ?? "Workshop", taken: picked == nil ? 112 : 166)
        .toolbar { bar }
        .task(id: store.snapshot.loadedAt) { await load() }
        .task(id: modelKey) { await loadModel() }
        .task { await watchPrinter() }
        .onAppear { takeAsk() }
        .sheet(item: $form) { f in PartForm(subject: f, build: build) { args in send("workshopPart", args) } }
        .sheet(item: $change) { s in ChangeSheet(subject: s, build: build) { args in await answer(args) } }
        .modelPage($opened)
    }

    // MARK: the bar

    @ToolbarContentBuilder private var bar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            if let build {
                let words = !Device.isPhone && width != .compact
                if let p = build.part(picked), p.how == .print || p.how == .make {
                    Button { change = .ask(p) } label: { Label("Change this part", systemImage: "sparkles") }
                        .labelStyle(BarLabel(words: words)).tint(Theme.claude)
                        .accessibilityLabel("Change this part with Claude").accessibilityIdentifier("part-ask")
                }
                Button { form = .new } label: { Label("Add a part", systemImage: "plus") }
                    .labelStyle(BarLabel(words: words)).accessibilityIdentifier("build-add-part")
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
            let all = g.size
            let beside = all.width >= 700
            let list = beside ? min(400, (all.width * 0.42).rounded()) : all.width
            // typing in the log under the model: the model gives way, or Log it sits behind the keyboard
            let typing = !beside && KeyboardWatch.shared.up
            let high = beside ? all.height : typing ? 140 : max(200, (all.height * 0.45).rounded())
            // the lists stay where they are under the model when it takes the whole page, so nothing half typed is lost
            ZStack(alignment: .topLeading) {
                side(b, under: !beside, height: beside ? all.height : max(0, all.height - high))
                    .frame(width: list, height: beside ? all.height : max(0, all.height - high))
                    .offset(x: beside ? all.width - list : 0, y: beside ? 0 : high)
                    .opacity(full ? 0 : 1)
                    .allowsHitTesting(!full)
                    .accessibilityHidden(full)
                stage(b)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .modelGround()
                    .clipped()
                    .overlay(alignment: beside ? .trailing : .bottom) {
                        if !full { Kit.line.frame(width: beside ? 1 : nil, height: beside ? nil : 1) }
                    }
                    .frame(width: beside && !full ? all.width - list : all.width, height: full ? all.height : high)
            }
        }
    }

    private func hasPick(_ b: Workshop.Build) -> Bool { b.part(picked) != nil || piece != nil }

    /// another tab lets go of the part picked
    private var tabs: Binding<Tab> {
        Binding(get: { tab }, set: { t in
            guard t != tab else { return }
            tab = t
            clearPick()
        })
    }

    private func named(_ words: String, _ n: Int) -> String { n > 0 ? "\(words) \(n)" : words }

    private static let tabsHeight: CGFloat = 56
    /// the way to its Dry run, over the tabs
    private static let dryHeight: CGFloat = 46

    /// the lists, and the picked part at their foot; `under` the model there may be too little room for both: then the part takes the
    /// lists' place until it is closed, and they wait under it where they were
    private func side(_ b: Workshop.Build, under: Bool, height: CGFloat) -> some View {
        let dry = !(under && KeyboardWatch.shared.up)
        let most = Workshop.foot(column: Double(height - (dry ? Self.dryHeight : 0)), tabs: Double(Self.tabsHeight), under: under)
        let away = hasPick(b) && most == nil
        let toPrint = b.parts.filter { $0.how == .print && $0.status != .ready }.count
        return VStack(spacing: 0) {
            if dry {
                DryWay(build: b) { go(.workshop(DryRun.place(id))) }
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                    .padding(.horizontal, max(12, space.colPad)).frame(height: Self.dryHeight)
                    .overlay(alignment: .bottom) { Kit.line.frame(height: 1) }
            }
            KitSwitch(items: [(Tab.parts, named("Parts", b.parts.count)), (.prints, named("Print", toPrint)), (.steps, "Steps"), (.log, "Log")], selection: tabs)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("build-tabs")
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, max(10, space.colPad - 4))
                .frame(height: Self.tabsHeight)
            ZStack(alignment: .top) {
                lists(b).opacity(away ? 0 : 1).allowsHitTesting(!away).accessibilityHidden(away)
                if away { ScrollView { partCard(b) }.background(Kit.rests) }
            }
            .frame(maxHeight: .infinity)
            if hasPick(b), let most { PartFoot(most: CGFloat(most)) { partCard(b) } }
        }
        .background(Kit.page)
    }

    @ViewBuilder private func lists(_ b: Workshop.Build) -> some View {
        switch tab {
        case .parts:
            BuildParts(build: b, look: look, printing: printing, picked: picked, unlisted: unlisted(b).count, pick: pickRow, have: toggleHave, edit: { form = .part($0) }, queue: queue, addFromModel: { addFromModel(b) }, openChange: { change = .look($0) })
        case .prints:
            BuildPrints(build: b, picked: picked, pick: pickRow, queue: queue, open: { f in show(file: f) }, addFiles: { addFiles(b) })
        case .steps:
            BuildSteps(build: b, open: $step, today: store.today) { args in send("workshopStep", args) }
        case .log:
            BuildLog(build: b)
        }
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
            BuildStage(build: b, model: model, joints: joints, lit: lit(b), focus: focus(b), tag: tag(b, model), hidden: $hidden, full: $full) { pickPiece($0, b) }
                .id(read)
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

    /// the picked part's name, said on the model
    private func tag(_ b: Workshop.Build, _ m: Model3D) -> ModelView.Tag? {
        let on = lit(b)
        guard let mesh = m.parts.first(where: { on.contains($0.name) })?.name else { return nil }
        if let p = b.part(picked) { return ModelView.Tag(part: mesh, name: p.name, words: Workshop.state(p, printing)) }
        return ModelView.Tag(part: mesh, name: b.name(node: mesh), words: "not on the list")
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
            ask: { ask(b, p) },
            changed: p.flatMap { b.change(of: $0.id) },
            openChange: { change = .look($0) },
            onBench: p.flatMap { x in b.onBench.contains(x.id) || b.onBench.contains(x.name) ? { toBench(x, b) } : nil })
    }

    /// the same part on the pretend bench
    private func toBench(_ p: Workshop.Part, _ b: Workshop.Build) {
        DryAsk.part = (build: id, part: b.onBench.contains(p.id) ? p.id : p.name)
        go(.workshop(DryRun.place(id)))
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
            say(printer)
            takeAsk()
        } catch {
            problem = NexusStore.words(error)
        }
    }

    /// the front's find sent him here for a part
    private func takeAsk() {
        guard let build, let asked = WorkshopAsk.take(id), let p = build.part(asked)?.id ?? build.parts.first(where: { $0.name == asked })?.id else { return }
        tab = .parts
        full = false
        piece = nil
        picked = p
        solo = true
    }

    /// what the printer is on, as the laptop last wrote it: looked at again each minute while the page is open
    private func watchPrinter() async {
        while !Task.isCancelled {
            let root = store.folder
            let now = await Task.detached(priority: .utility) { Printer.now(root: root) }.value
            printer = now
            say(now)
            try? await Task.sleep(for: .seconds(60))
        }
    }

    private func say(_ now: Printer.Now?) {
        let on = build.flatMap { Workshop.printing($0, now, at: Date()) }
        if on != printing { printing = on }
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
            joints = r.1
            model = r.0
            read += 1
            await takeCover(r.0)
        } catch {
            model = nil
            modelProblem = (error as? Model3D.Failure)?.description ?? error.localizedDescription
        }
    }

    /// the picture on the Workshop's front, when the build has none yet (the laptop's page takes a new one when the model changes): on
    /// the dark ground the model stands on, drawn off the main thread
    private func takeCover(_ m: Model3D) async {
        guard let b = build, !FileManager.default.fileExists(atPath: store.folder.appendingPathComponent(b.folder + "/build/cover.jpg").path) else { return }
        guard let jpg = await BuildCoverMaker.jpg(m) else { return }
        guard (try? await store.workshop("workshopCover", [("id", .string(id)), ("jpg", .string(jpg.base64EncodedString()))])) != nil else { return }
        store.didWrite(touched: [b.folder + "/build/cover.jpg"])
    }
}

/// Draws a model's cover picture. The scene is set up on the main thread, where ModelView makes it; the drawing, which took seconds in
/// the simulator, isn't.
@MainActor private enum BuildCoverMaker {
    /// a scene handed over whole: nothing else draws or changes it by then
    private struct Shot: @unchecked Sendable { let scene: SCNScene; let eye: SCNNode? }

    static func jpg(_ m: Model3D) async -> Data? {
        let size = CGSize(width: 960, height: 600)
        let v = SCNView(frame: CGRect(origin: .zero, size: size))
        let stage = ModelView.Stage()
        stage.build(m, in: v)
        stage.paint(selected: [], hidden: [], focus: nil, tints: [:])
        guard let scene = v.scene else { return nil }
        scene.background.contents = Kit.ui.rests.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark))
        let shot = Shot(scene: scene, eye: v.pointOfView)
        v.scene = nil
        SCNTransaction.flush()
        return await Task.detached(priority: .utility) {
            let r = SCNRenderer(device: nil, options: nil)
            r.scene = shot.scene
            r.pointOfView = shot.eye
            return r.snapshot(atTime: 0, with: size, antialiasingMode: .multisampling4X).jpegData(compressionQuality: 0.85)
        }.value
    }
}

/// a button of the bar: with its words where there is room, else its picture
private struct BarLabel: LabelStyle {
    let words: Bool

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) {
            configuration.icon
            if words { configuration.title }
        }
    }
}

/// The picked part at the foot of the lists: as high as it needs, to `most`, then it scrolls.
private struct PartFoot<Card: View>: View {
    let most: CGFloat
    @ViewBuilder let card: () -> Card
    @State private var needs: CGFloat?

    var body: some View {
        ScrollView {
            card().onGeometryChange(for: CGFloat.self) { $0.size.height } action: { needs = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: min(needs ?? most, most))
        .background(Kit.rests)
        .overlay(alignment: .top) { Kit.line.frame(height: 1) }
    }
}

/// a part's status as a ring, with a tick in it once it is ready
struct PartDot: View {
    let status: Workshop.Status

    var body: some View {
        ZStack {
            if status == .ready {
                Circle().fill(Theme.accent)
                Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Kit.onAccent)
            } else {
                Circle().strokeBorder(status == .missing ? Theme.soon : Color(uiColor: Self.tint(status)), lineWidth: 2)
            }
        }
        .frame(width: 18, height: 18)
        .accessibilityHidden(true)
    }

    /// its colour on the model in Where it stands
    static func tint(_ s: Workshop.Status) -> UIColor {
        switch s {
        case .ready: return Kit.ui.accent
        case .queued, .ordered: return Theme.uiDynamic(light: "#8A7BD0", dark: "#A99CF0")
        case .missing: return Theme.uiDynamic(light: "#CFD2D6", dark: "#4A4E54")
        }
    }
}
