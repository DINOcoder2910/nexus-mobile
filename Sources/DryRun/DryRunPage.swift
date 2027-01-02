import NexusCore
import SwiftUI

/// A build's Dry run (nexus docs/dry-run.md; the laptop's desktop/src/dryrun): his sketch on pretend parts with his wiring, what would fail
/// and why, and a fix to try. The drawing stays where it is, with the run over time under it; what the run came to scrolls below it, or
/// beside it where the window is wide. `id`: the build.
struct DryRunPage: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.colorScheme) private var scheme
    let id: String
    let go: (Screen) -> Void
    @State private var model: DryModel
    @State private var code: DryCode.At?
    @State private var adding = false

    init(id: String, go: @escaping (Screen) -> Void) {
        self.id = id
        self.go = go
        _model = State(initialValue: DryModel(id: id))
    }

    var body: some View {
        Group {
            if let b = model.bench { page(b) } else if let p = model.problem {
                ProblemNote(what: "Dry run did not open.", safe: "Its files are unchanged.", details: p) { Task { await model.load(store) } }.padding(20)
            } else { LoadingNote(what: "Opening Dry run", rows: 4).padding(20) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Kit.page)
        .navigationTitle("Dry run")
        .navigationBarTitleDisplayMode(.inline)
        .phoneHead("Dry run", taken: 112)
        .toolbar { bar }
        .task(id: store.snapshot.loadedAt) { await model.load(store) }
        .sheet(item: $code) { at in
            if let b = model.bench { DryCode(bench: b, at: at, open: inFolder(b)) }
        }
        .sheet(isPresented: $adding) { DryAdd(kinds: model.kinds) { model.add($0) } }
        .sheet(item: Binding(get: { model.picked }, set: { if $0 == nil { model.unpick() } })) { _ in
            DryPartSheet(model: model) { row in
                WorkshopAsk.part = (build: id, part: row)
                go(.workshop(id))
            }
            .presentationDetents([.medium, .large])
            .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        }
    }

    @ToolbarContentBuilder private var bar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            if let b = model.bench {
                if model.there {
                    Button { model.run() } label: { Label("Run", systemImage: "play.fill") }.disabled(b.files.isEmpty).accessibilityIdentifier("dry-run")
                }
                Menu {
                    Menu { sketches(b) } label: { Label("Another sketch", systemImage: "curlybraces") }
                    if !b.files.isEmpty { Button { code = .init() } label: { Label("Show the sketch", systemImage: "doc.plaintext") } }
                    if model.there { Button { adding = true } label: { Label("Add a part", systemImage: "plus") } }
                    Button { model.askToWire() } label: { Label("Ask Claude to wire it", systemImage: "sparkles") }
                    if model.result != nil { Button { model.log(model.result?.first) } label: { Label("Note it in the project’s log", systemImage: "text.badge.plus") } }
                    Button { go(.workshop(id)) } label: { Label("Open the build", systemImage: "cube") }
                } label: { Label("More", systemImage: "ellipsis.circle") }.accessibilityIdentifier("dry-more-menu")
            }
        }
    }

    @ViewBuilder private func sketches(_ b: DryRun.Bench) -> some View {
        if b.sketches.isEmpty { Text("No .ino file in this project") }
        ForEach(b.sketches, id: \.self) { s in
            Button { Task { await model.save([DryRun.op("about", [("about", .object([("code", .string(s))]))])]) } } label: {
                if s == b.code { Label(s, systemImage: "checkmark") } else { Text(s) }
            }
        }
    }

    private func inFolder(_ b: DryRun.Bench) -> (() -> Void)? {
        guard let c = b.code, !b.elsewhere else { return nil }
        return {
            store.fileOpen = c
            go(.files((c as NSString).deletingLastPathComponent))
        }
    }

    // MARK: the page

    private func page(_ b: DryRun.Bench) -> some View {
        GeometryReader { g in
            let beside = g.size.width >= 700
            let side = beside ? min(400, (g.size.width * 0.38).rounded()) : g.size.width
            let drawing = beside ? g.size.height : max(200, (g.size.height * 0.36).rounded())
            // one web view for both shapes, and under the start too: an iPad turned round or a bench begun doesn't read it again
            ZStack(alignment: .topLeading) {
                VStack(spacing: 0) {
                    head(b)
                    DryWeb(model: model, dark: scheme == .dark)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .overlay(alignment: .top) { if model.choosing { hint } }
                    Kit.line.frame(height: 1)
                    if beside, let r = model.result, r.verdict != "nocode" { DryTimeline(model: model, result: r) }
                }
                .frame(width: beside ? g.size.width - side : g.size.width, height: drawing)
                .opacity(model.there ? 1 : 0)
                .accessibilityHidden(!model.there)
                if model.there {
                    VStack(spacing: 0) {
                        if !beside, let r = model.result, r.verdict != "nocode" { DryTimeline(model: model, result: r) }
                        ScrollView { found(b).padding(16).padding(.bottom, 40) }.scrollDismissesKeyboard(.interactively).accessibilityIdentifier("dry-side")
                    }
                    .frame(width: side, height: beside ? g.size.height : g.size.height - drawing)
                    .overlay(alignment: .leading) { if beside { Kit.line.frame(width: 1) } }
                    .offset(x: beside ? g.size.width - side : 0, y: beside ? 0 : drawing)
                } else {
                    DryStart(model: model, bench: b) { sketches(b) }
                }
            }
        }
    }

    private func head(_ b: DryRun.Bench) -> some View {
        HStack(spacing: 8) {
            let w = store.workstream(id)
            RoundedRectangle(cornerRadius: 3).fill(Theme.workstream(w?.color, key: id)).frame(width: 10, height: 10)
            Text(b.name).lineLimit(1)
            Spacer(minLength: 12)
            if let s = b.sketch { Button(s) { code = .init() }.buttonStyle(.plain).lineLimit(1).disabled(b.files.isEmpty).accessibilityHint("Shows the sketch").accessibilityIdentifier("dry-sketch") }
        }
        .font(.nx(.subheadline)).foregroundStyle(Kit.muted)
        .padding(.horizontal, 16).frame(minHeight: 44)
        .overlay(alignment: .bottom) { Kit.line.frame(height: 1) }
    }

    private var hint: some View {
        HStack(spacing: 6) {
            Text("Touch the wire that comes off")
            Button { model.choose(false) } label: { Image(systemName: "xmark").frame(width: 44, height: 44).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel("Stop choosing a wire")
        }
        .font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink).padding(.leading, 14)
        .background(Kit.rests, in: Capsule()).padding(.top, 8)
    }

    @ViewBuilder private func found(_ b: DryRun.Bench) -> some View {
        let show = { (line: Int, file: String?) in code = DryCode.At(line: line, file: file) }
        VStack(alignment: .leading, spacing: 18) {
            if model.acts > 0 {
                DryCard(fill: Kit.rests, id: "dry-presses") {
                    Text("\(model.acts == 1 ? "One thing you did" : "\(model.acts) things you did"), not saved").font(.nx(.callout)).foregroundStyle(Kit.ink)
                    DryButtons {
                        DryButton("Keep", id: "dry-presses-keep") { model.keep() }
                        DryButton("Put back", id: "dry-presses-drop") { model.dropActs() }
                    }
                }
            }
            if let f = model.fail { ProblemNote(what: "The run stopped.", safe: "Your files are unchanged.", details: f) { model.run() } }
            if let r = model.result {
                DryVerdict(model: model, result: r, showLine: show)
                if r.verdict != "nocode" {
                    DryBreaks(model: model, result: r)
                    DryLog(model: model, result: r, showLine: show)
                }
            } else if b.files.isEmpty { without(b) } else if model.fail == nil {
                // until this run has an answer, what the last one said
                if let last = b.runs.first { Text("Last run: \(DryRun.last(last))").font(.nx(.callout)).foregroundStyle(Kit.muted) }
                LoadingNote(what: "Running it", rows: 3)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// the bench is here, its sketch isn't
    private func without(_ b: DryRun.Bench) -> some View {
        DryCard(fill: Kit.rests, id: "dry-nosketch") {
            Text(b.elsewhere ? "The sketch is on your computer" : b.code == nil ? "No sketch chosen yet" : "The sketch isn’t there any more")
                .font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader)
            Text(b.elsewhere ? "\(b.sketch ?? "It") is in a code repo, which this device doesn’t have, so it can’t run here. Open this Dry run on the computer." : b.code == nil ? "Choose the code this board runs, and it runs here." : b.problem ?? "Choose another, and it runs here.")
                .font(.nx(.callout)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true)
            if let r = b.runs.first { Text("The last run, \(r.at.prefix(10)): \(DryRun.last(r)).").font(.nx(.callout)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true) }
            if !b.sketches.isEmpty { Menu("Choose a sketch") { sketches(b) }.frame(minHeight: 44).accessibilityIdentifier("dry-choose") }
        }
    }
}

/// Nothing on the bench yet: what it is, and the ways to begin.
private struct DryStart<Choices: View>: View {
    let model: DryModel
    let bench: DryRun.Bench
    @ViewBuilder let choices: () -> Choices

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Try the sketch before you build it").font(.nx(.title2, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader)
                Text("Your code runs on pretend parts with your wiring. You see what each part does, what would fail and why, and a fix to try.").foregroundStyle(Kit.muted)
                if let s = bench.sketch { Label("\(s) is chosen. The parts and wires come next.", systemImage: "curlybraces").foregroundStyle(Kit.ink) }
                DryButtons {
                    DryButton("Ask Claude to wire it", kind: .claude, id: "dry-ask") { model.askToWire() }
                    Menu { choices() } label: { Text(bench.sketch == nil ? "Choose a sketch" : "Another sketch").frame(maxWidth: .infinity, minHeight: 44) }.buttonStyle(KitButtonStyle()).accessibilityIdentifier("dry-choose")
                }
                DryHead("Or start from an example").padding(.top, 14)
                if let f = model.fail { Text(f).foregroundStyle(Theme.late) }
                ForEach(model.examples) { e in
                    Button { model.example(e.id) } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(e.name).font(.nx(.callout, .medium)).foregroundStyle(Kit.ink)
                            Text(e.about).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                        }
                        .multilineTextAlignment(.leading).padding(14).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).kitSurface().contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).disabled(model.busy).accessibilityIdentifier("dry-example-\(e.id)")
                }
            }
            .font(.nx(.callout)).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 640, alignment: .leading).padding(20).frame(maxWidth: .infinity)
        }
        .background(Kit.page)
        .accessibilityIdentifier("dry-start")
    }
}

/// The way in on the build's page, with how the last run went.
struct DryWay: View {
    let build: Workshop.Build
    let go: () -> Void
    var body: some View {
        Button(action: go) {
            HStack(spacing: 10) {
                Image(systemName: "play.circle").foregroundStyle(Theme.accent)
                Text("Dry run").font(.nx(.callout, .medium)).foregroundStyle(Kit.ink)
                Text(DryRun.last(build.dry)).font(.nx(.footnote)).foregroundStyle(build.dry?.verdict == "bad" ? Theme.late : Kit.muted).lineLimit(1)
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.faint)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("build-dry")
    }
}
