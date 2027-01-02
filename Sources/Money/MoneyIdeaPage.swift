import NexusCore
import QuickLook
import SwiftUI

/// One idea on its own page (nexus `desktop/src/income/StreamPage.tsx`): its next step in one lit band, the sample beside what it is, who
/// it is going to, then the rest. An email or bid opens over it at the side.
struct MoneyIdeaPage: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    let model: MoneyModel
    let id: String
    @State private var talk: MoneyTried.Row?

    var body: some View {
        ScrollView {
            if let x = model.page.stream(id) {
                VStack(alignment: .leading, spacing: space.partGap) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(x.title).font(.nx(.title2, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader).accessibilityIdentifier("money-idea-title")
                        Text(under(x)).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                    }
                    MoneyIdeaBody(model: model, x: x, talk: $talk)
                }
                .padding(.horizontal, space.colPad).padding(.top, 12).padding(.bottom, 72)
                .frame(maxWidth: 1240)
                .frame(maxWidth: .infinity)
            } else {
                EmptyNote(title: "This idea isn’t on Money any more", icon: "lightbulb")
            }
        }
        .accessibilityIdentifier("money-idea-page")
        .background(Kit.page)
        .modifier(MoneyTalkOver(model: model, row: $talk, stream: id))
        .safeAreaInset(edge: .bottom) { if let problem = model.problem { ProblemNote(what: problem).padding(.horizontal, 16).padding(.bottom, 8) } }
        .navigationBarTitleDisplayMode(.inline)
        .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("-NexusTestDark") ? .dark : nil)
        .refreshable { await model.load(store) }
        .toolbar {
            if let x = model.page.stream(id) {
                ToolbarItem(placement: .primaryAction) {
                    Menu { MoneyStreamMenu(model: model, s: x) } label: { Label("More for \(x.title)", systemImage: "ellipsis") }
                        .accessibilityIdentifier("money-idea-more")
                }
            }
        }
    }

    private func under(_ x: MoneyMap.Stream) -> String {
        var parts: [String] = []
        if !x.open { parts.append(x.stateWord) }
        if x.quiet < 999 { parts.append("Last moved \(MoneyMap.movedWord(x.quiet).lowercased())") }
        if let w = x.worth, w > 0 { parts.append("Could bring \(MoneyMap.rupees(w)) a month") }
        parts += model.brandNames(x.id)
        return parts.joined(separator: " · ")
    }
}

/// A name and its words, line by line: beside each other, or one over the other with big letters.
struct MoneyFactRows: View {
    @Environment(\.dynamicTypeSize) private var type
    let facts: [(name: String, words: String)]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(facts, id: \.name) { f in
                let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
                layout {
                    Text(f.name).font(.nx(.callout)).foregroundStyle(Kit.muted).frame(width: type.isAccessibilitySize ? nil : 96, alignment: .leading)
                    Text(f.words).font(.nx(.callout)).foregroundStyle(Kit.ink).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// Everything about an idea under its name, on its page and beside the iPad's list: whose step is next, its samples, what it is, who it is
/// going to, what Claude thinks, tests and lessons, what happened, its files.
struct MoneyIdeaBody: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.openURL) private var openURL
    let model: MoneyModel
    let x: MoneyMap.Stream
    /// the email or bid open over it
    @Binding var talk: MoneyTried.Row?
    @Environment(\.space) private var space
    @Environment(\.dynamicTypeSize) private var type
    @State private var width: CGFloat = 0
    @State private var picked = ""
    @State private var notes = false
    @State private var allFiles = false
    @State private var folder: MoneyFolder?
    @State private var preview: URL?
    @State private var pdf: PdfOpen?
    @State private var solid: ModelOpen?

    private var tried: MoneyTried? { model.ideas[x.id] }

    var body: some View {
        VStack(alignment: .leading, spacing: space.partGap + 6) {
            step
            top
            if let tried {
                ForEach(tried.broken, id: \.self) { ProblemNote(what: $0) }
                going(tried)
                think
                tests(tried)
                happened(tried)
                files(tried)
                if let none = none(tried) { Text(none).font(.nx(.footnote)).foregroundStyle(Kit.muted).accessibilityIdentifier("money-idea-none") }
            } else {
                think
                LoadingNote(what: "Opening the idea", rows: 3)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .task(id: x.id) { await model.loadIdea(x.id, store) }
        .quickLookPreview($preview)
        .pdfPage($pdf)
        .modelPage($solid)
        .navigationDestination(item: $folder) { FilesView(path: $0.path, go: { PagePushes.ask($0) }) }
    }

    private func title(_ t: String) -> some View {
        Text(t).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader)
    }

    // MARK: the top

    @ViewBuilder private var top: some View {
        let samples = tried?.samples ?? []
        // (its picture is known before its own records are read: it holds its place from the start)
        let shows = !samples.isEmpty || !(model.page.selling[x.id]?.picture ?? "").isEmpty
        if width >= 640 && shows && !type.isAccessibilitySize {
            HStack(alignment: .top, spacing: space.partGap + 6) {
                sample(samples).frame(maxWidth: .infinity)
                facts.frame(width: width * 0.45, alignment: .topLeading)
            }
        } else {
            if shows { sample(samples).frame(maxWidth: 560) }
            facts
        }
    }

    private func sample(_ l: [MoneyTried.Entry]) -> some View {
        let on = l.first { $0.id == picked } ?? l.first { !$0.picture.isEmpty } ?? l.first
        return VStack(alignment: .leading, spacing: 10) {
            Button { if let on { open(on) } } label: {
                MoneyPicture(path: on?.picture ?? model.page.selling[x.id]?.picture ?? "", icon: on?.web != nil ? "globe" : "doc")
            }
            .buttonStyle(.plain)
            .disabled(on == nil)
            .accessibilityLabel("Open \(on?.title ?? "the sample")")
            .accessibilityIdentifier("money-sample")
            if l.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) { ForEach(l) { thumb($0, on: $0.id == on?.id) } }.padding(2)
                }
            }
            if let on {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { sampleName(on).lineLimit(1); Spacer(minLength: 8); sampleActs(on).fixedSize() }
                    VStack(alignment: .leading, spacing: 8) { sampleName(on); sampleActs(on) }
                }
            }
        }
    }

    private func sampleName(_ e: MoneyTried.Entry) -> some View {
        Text(e.title).font(.nx(.subheadline)).foregroundStyle(Kit.muted).accessibilityIdentifier("money-sample-name")
    }

    private func sampleActs(_ e: MoneyTried.Entry) -> some View {
        HStack(spacing: 8) {
            if let web = e.web {
                ShareLink(item: web) { Image(systemName: "square.and.arrow.up") }
                    .softButton().accessibilityLabel("Share the link").accessibilityIdentifier("money-sample-share")
                Button { copy(web.absoluteString, "Link copied") } label: { Label("Copy link", systemImage: "doc.on.doc") }
                    .softButton().accessibilityIdentifier("money-sample-copy")
            }
            Button { open(e) } label: { Label("Open", systemImage: "arrow.up.right.square") }
                .softButton().accessibilityIdentifier("money-sample-open")
        }
        .font(.nx(.subheadline, .medium))
    }

    private func thumb(_ y: MoneyTried.Entry, on: Bool) -> some View {
        Button { picked = y.id } label: {
            MoneyPicture(path: y.picture, icon: y.web != nil ? "globe" : "doc", radius: Kit.chipRadius)
                .frame(width: 88)
                .overlay { RoundedRectangle(cornerRadius: Kit.chipRadius, style: .continuous).strokeBorder(on ? Theme.accent : .clear, lineWidth: 2) }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(y.title)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("money-thumb-\(y.id)")
    }

    private var step: some View {
        let his = x.open && x.whose == .you
        let across = width >= 640 && !type.isAccessibilitySize
        return AdaptiveLine(across: across) {
            VStack(alignment: .leading, spacing: 4) {
                Text(MoneyIdeas.stepHead(x)).font(.nx(.footnote, .medium))
                    .foregroundStyle(his ? Theme.accent : x.open && x.whose == .claude ? Theme.claude : Kit.muted)
                    .accessibilityAddTraits(.isHeader)
                // (its words stand in line with the ones over it: the box starts 10 in)
                MoneyStepField(id: x.id, title: x.title, was: x.next, open: x.open) { words in Task { await model.set(x.id, [("next", .string(words))], store) } }
                    .fontWeight(.semibold)
                    .padding(.horizontal, -10)
                if !x.next.isEmpty {
                    if !x.unlocks.isEmpty { Text(x.unlocks).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
                    if !x.due.isEmpty || (x.mins ?? 0) > 0 { MoneyWhen(x: x) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !x.next.isEmpty && x.open { stepActs(his) }
        }
        .padding(.horizontal, 18).padding(.vertical, 12)
        .kitSurface(his ? Kit.accentWash : Kit.rests)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("money-idea-step")
    }

    private func stepActs(_ his: Bool) -> some View {
        let done = Button { Task { await model.done(x, store) } } label: { Label("Done", systemImage: "checkmark") }.accessibilityIdentifier("money-idea-did")
        return HStack(spacing: 8) {
            if his { done.mainButton() } else { done.softButton() }
            Button { model.talk(x) } label: { Label("Help me", systemImage: "sparkles") }.softButton().tint(Theme.claude).accessibilityIdentifier("money-idea-talk")
        }
        .font(.nx(.subheadline, .medium))
        .fixedSize()
    }

    @ViewBuilder private var facts: some View {
        let l = MoneyIdeas.facts(x)
        if !l.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                MoneyFactRows(facts: l)
                if !x.what.isEmpty && !x.note.isEmpty {
                    MoneyFoldRow(title: "Notes", quiet: true, id: "money-idea-notes", open: $notes)
                    if notes { Text(x.note).font(.nx(.callout)).foregroundStyle(Kit.ink).textSelection(.enabled) }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("money-idea-facts")
        }
    }

    // MARK: who it is going to, and what is thought of it

    @ViewBuilder private func going(_ t: MoneyTried) -> some View {
        if !t.rows.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                title("Who it’s going to").padding(.bottom, 4)
                ForEach(t.rows) { r in
                    Kit.line.frame(height: 1)
                    MoneyRowLine(r: r, today: store.today, wide: width >= 560 && !type.isAccessibilitySize, pad: 0) { talk = r }
                }
            }
        }
    }

    private var think: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles").foregroundStyle(Theme.claude).accessibilityHidden(true)
                title("What Claude thinks")
            }
            if x.think.isEmpty {
                Text("Claude hasn’t said yet.").font(.nx(.callout)).foregroundStyle(Kit.muted)
                Button { model.think(x) } label: { Label("Ask what Claude thinks", systemImage: "sparkles") }.softButton().tint(Theme.claude).accessibilityIdentifier("money-idea-ask")
            } else {
                Text(x.think).font(.nx(.callout)).foregroundStyle(Kit.ink).textSelection(.enabled)
                Text(x.verdict.word + (x.thought.isEmpty ? "" : ", as of \(Days.label(x.thought))")).font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
        }
    }

    // MARK: what was learned and what happened

    @ViewBuilder private func tests(_ t: MoneyTried) -> some View {
        if !t.tests.isEmpty { VStack(alignment: .leading, spacing: 12) { title("Tests"); ForEach(t.tests) { MoneyTestCard(t: $0, tried: t) { talk = $0 } } } }
        let got = t.entries.filter { $0.kind == "result" || $0.kind == "learned" }
        if !got.isEmpty || !t.lessons.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                title("Results and lessons")
                MoneyLessons(lessons: t.lessons, entries: got)
            }
        }
    }

    @ViewBuilder private func happened(_ t: MoneyTried) -> some View {
        let l = t.entries.filter { !["result", "learned", "talk"].contains($0.kind) }
        if !l.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                title("What happened")
                ForEach(l) { e in
                    VStack(alignment: .leading, spacing: 0) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(e.text.isEmpty ? e.title : e.text).font(.nx(.callout)).foregroundStyle(Kit.ink)
                            Text("\(e.word) · \(Days.label(e.day))").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                        }
                        .accessibilityElement(children: .combine)
                        // (a sample has its own Open at the top)
                        if !e.isSample, let web = e.web { MoneyWebLink(web: web) }
                    }
                }
            }
        }
    }

    // MARK: its files

    @ViewBuilder private func files(_ t: MoneyTried) -> some View {
        if !t.folder.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    title("Files")
                    Spacer(minLength: 8)
                    Button { folder = MoneyFolder(path: t.folder) } label: { Label("Open the folder", systemImage: "folder") }
                        .softButton().font(.nx(.subheadline, .medium)).accessibilityIdentifier("money-folder")
                }
                if t.files.isEmpty { Text("Nothing in it yet.").font(.nx(.callout)).foregroundStyle(Kit.muted) }
                ForEach(allFiles ? t.files : Array(t.files.prefix(8))) { f in
                    Divider()
                    file(f)
                }
                if t.files.count > 8 {
                    Button(allFiles ? "Show fewer" : "Show all \(t.files.count)") { allFiles.toggle() }.font(.nx(.subheadline, .medium)).foregroundStyle(Kit.muted).frame(minHeight: 40)
                }
            }
        }
    }

    private func file(_ f: MoneyTried.File) -> some View {
        Button { if f.isFolder { folder = MoneyFolder(path: f.path) } else { open(path: f.path) } } label: {
            HStack(spacing: 12) {
                Image(systemName: icon(f)).foregroundStyle(Kit.muted).frame(width: 24).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(f.name).font(.nx(.callout, .medium)).foregroundStyle(Kit.ink)
                    Text("\(f.words) · \(Days.label(f.day))").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("money-file-\(f.name)")
    }

    private func icon(_ f: MoneyTried.File) -> String {
        if f.isFolder { return "folder" }
        switch (f.name as NSString).pathExtension.lowercased() {
        case "pdf": return "doc.richtext"
        case "png", "jpg", "jpeg", "gif", "webp", "heic", "svg", "avif": return "photo"
        case "mp4", "mov", "webm": return "film"
        case "eml", "msg": return "envelope"
        case "html", "htm": return "globe"
        default: return "doc"
        }
    }

    // MARK: opening

    private func open(_ e: MoneyTried.Entry) {
        if let web = e.web { openURL(web) } else { open(path: e.link.isEmpty ? e.picture : e.link) }
    }

    private func open(path: String) {
        let url = store.folder.appendingPathComponent(path)
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder) else {
            store.toast = .init(message: "“\((path as NSString).lastPathComponent)” isn’t on this device yet")
            return
        }
        if isFolder.boolValue { folder = MoneyFolder(path: path) }
        else if ModelOpen.opens(url) { solid = ModelOpen(url: url) }
        else { PdfOpen.route(url, root: store.folder, pdf: $pdf, preview: $preview) }
    }

    private func copy(_ t: String, _ says: String) {
        UIPasteboard.general.string = t
        store.toast = .init(message: says)
    }

    /// the parts with nothing in them, in one line at the end
    private func none(_ t: MoneyTried) -> String? {
        var l: [String] = []
        if t.samples.isEmpty { l.append("sample") }
        if t.rows.isEmpty { l.append("email or bid") }
        if t.folder.isEmpty { l.append("folder of files") }
        guard let last = l.popLast() else { return nil }
        return "No \(l.isEmpty ? last : l.joined(separator: ", ") + " or " + last) yet."
    }
}

/// a folder to open over an idea
struct MoneyFolder: Identifiable, Hashable { let path: String; var id: String { path } }
