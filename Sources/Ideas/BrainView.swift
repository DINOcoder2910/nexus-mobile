import SwiftUI
import UIKit
import NexusCore

/// The Brain on the iPad and iPhone (ledger-27; the laptop's Brain place, backend brain.rs): what you kept (Keep in the Capture
/// sheet, the laptop's Alt+K, Mail, WhatsApp, Web, Recordings), newest first by day, each with its people and topics; and the
/// people and topics themselves, each page with its notes, its dated Log (what any Claude did about it) and the things linked to
/// it. Read from `brain/` in the data folder as it syncs (Claude on the G14 sorts and links what you keep); Keep opens Capture.
/// The Research library's sources stand among what was kept, under Research and in the find (Dec 22 2026, the laptop's
/// brain/Sources.tsx); nothing is copied, and the library stays its own place. Ideas' Brain tab (IdeasView's switch).
struct BrainView: View {
    @Environment(NexusStore.self) private var store
    @State private var items: [Brain.Item] = []
    @State private var pages: [Brain.Page] = []
    /// the Research library's sources (papers/library.json, backend `papers`), newest first
    @State private var sources: [LibraryPaper] = []
    @State private var loaded = false
    @State private var find = ""
    @State private var show = "kept"
    /// a tag picked over the topics ("Claude research"): only its pages, each saying how old its notes are
    @State private var tag: String?
    @State private var stamp: Date?
    /// Claude's memory topics (claude/memory/): Brain › What Claude knows
    @State private var knows: [ClaudeMemory.Topic] = []

    var body: some View {
        List {
            Section {
                Picker("Show", selection: $show) {
                    Text("Kept").tag("kept")
                    // pages kept with the Browser's Read later on the laptop (Dec 12 2026, its Brain filter 'later')
                    Text("Read later").tag("later")
                    if !sources.isEmpty || show == "research" { Text("Research").tag("research") }
                    // four names don't fit the iPhone's width in full
                    Text(Device.isPhone ? "Topics" : "People and topics").tag("topics")
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("brain.show")
                Button { store.capture = .init(workstream: nil, parent: nil, plan: nil) } label: {
                    Label("Capture something", systemImage: "plus.bubble")
                }
                .accessibilityIdentifier("brain.keep")
            } footer: {
                Text("A note, a link or a photo, in the one Capture box: Claude files it, and what isn't a task, an idea or a project's stays here. Claude on the G14 links it to its people and topics; the laptop's Brain shows the same.")
            }
            if show == "topics" { topicList } else { keptList }
        }
        .listStyle(.insetGrouped)
        .textCase(nil)
        .searchable(text: $find, prompt: show == "topics" ? "Find a person or topic" : "Find in your Brain")
        .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("-NexusTestDark") ? .dark : nil)
        .task {
            load()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3))
                if Self.modified(store.folder) != stamp { load() }
            }
        }
        .onChange(of: store.toast?.id) { _, _ in load() }
    }

    @ViewBuilder private var keptList: some View {
        let found = Brain.found(items, find)
        let later: Bool = show == "later"
        let research: Bool = show == "research"
        let shown: [Brain.Item] = research ? [] : later ? found.filter { Self.isLater($0) } : found
        let papers: [LibraryPaper] = later ? [] : Brain.sourcesFound(sources, find)
        let days: [String] = Brain.days(shown, papers)
        if research && find.isEmpty {
            Section {
                NavigationLink { LibraryView() } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Open the Research library")
                            Text("These are its sources: cite them and sort them by tag there").font(.nx(.caption)).foregroundStyle(.secondary)
                        }
                    } icon: { Image(systemName: "books.vertical") }
                }
                .accessibilityIdentifier("brain.library")
            }
        }
        if loaded && shown.isEmpty && papers.isEmpty {
            Group {
                if research {
                    EmptyNote(title: find.isEmpty ? "No sources yet" : "No source holds “\(find)”", icon: "books.vertical")
                } else if later {
                    EmptyNote(title: "Nothing waits to be read", detail: "Read later in the laptop's Browser keeps a page here.", icon: "bookmark")
                } else if find.isEmpty {
                    EmptyNote(title: "Nothing kept yet", detail: "Keep a note, a link or a photo from the Capture sheet.", icon: "brain")
                } else {
                    EmptyNote(title: "Nothing kept holds “\(find)”", icon: "magnifyingglass")
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("brain.none")
            .listRowBackground(Color.clear)
        }
        if find.trimmingCharacters(in: .whitespaces).isEmpty {
            ForEach(days, id: \.self) { d in
                Section(d.isEmpty ? "Earlier" : Days.label(d)) {
                    ForEach(shown.filter { $0.day == d }) { x in
                        NavigationLink { BrainItemPage(item: x, pages: pages, items: items) } label: { BrainRow(item: x) }
                    }
                    ForEach(papers.filter { $0.day == d }) { p in sourceLink(p) }
                }
            }
        } else {
            // finding (Dec 16, his "the search is not good"): the people and topics the words name first, then everything kept that
            // holds every word, best match first (its title, then its topics), as the laptop's Brain find lists them
            let named = research ? [] : Brain.pagesFound(items: items, pages: pages, find)
            if !named.isEmpty {
                Section("People and topics") { ForEach(named.prefix(6)) { r in topicLink(r) } }
            }
            if !shown.isEmpty {
                Section("Kept · \(shown.count)") {
                    ForEach(Brain.best(shown, find)) { x in
                        NavigationLink { BrainItemPage(item: x, pages: pages, items: items) } label: { BrainRow(item: x) }
                    }
                }
            }
            if !papers.isEmpty {
                Section("Research library · \(papers.count)") { ForEach(papers) { p in sourceLink(p) } }
            }
        }
    }

    /// a source opens its own page in the library: its link, reading status, notes and references
    private func sourceLink(_ p: LibraryPaper) -> some View {
        NavigationLink { PaperPage(paper: p, changed: { loadSources() }) } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "books.vertical").foregroundStyle(Theme.claude).frame(width: 24).padding(.top, 2)
                VStack(alignment: .leading, spacing: 3) {
                    Text(p.title).lineLimit(2)
                    if !p.byline.isEmpty { Text(p.byline).font(.nx(.footnote)).foregroundStyle(.secondary).lineLimit(1) }
                    Text(Brain.sourceLine(p)).font(.nx(.caption)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .padding(.vertical, 2)
        }
        .accessibilityIdentifier("brain.source." + p.id)
    }

    private func loadSources() {
        let folder = store.folder
        Task { @MainActor in
            let v = try? await Task.detached(priority: .userInitiated, operation: { try SharedBackend.shared.call("papers", folder: folder) }).value
            if let v { sources = (v["papers"]?.array ?? []).map(LibraryPaper.init) }
        }
    }

    @ViewBuilder private var topicList: some View {
        let tags = Brain.tagCounts(pages)
        if !tags.isEmpty {
            Section("Tags") {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(tags) { g in
                            Button { tag = tag == g.name ? nil : g.name } label: {
                                Label("\(g.name) \(g.pages)", systemImage: "tag").font(.nx(.footnote, .semibold))
                                    .padding(.horizontal, 10).padding(.vertical, 5)
                                    .background(Capsule().fill(tag == g.name ? Theme.claude.opacity(0.18) : Color.secondary.opacity(0.12)))
                                    .foregroundStyle(tag == g.name ? Theme.claude : .primary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("brain.tag." + g.name)
                        }
                    }
                }
            }
        }
        let rows = Brain.topicRows(items: items, pages: pages).filter { find.isEmpty || $0.name.localizedCaseInsensitiveContains(find) }
            .filter { r in tag.map { t in r.tags.contains { $0.lowercased() == t.lowercased() } } ?? true }
        if loaded && rows.isEmpty {
            Text(find.isEmpty ? "No people or topics yet: Claude links each thing you keep to the people and topics it is about." : "No person or topic called “\(find)”.")
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("brain.none")
        }
        let people = rows.filter { $0.kind == "person" }
        let topics = rows.filter { $0.kind != "person" }
        if let tag { Section("\(tag) · \(rows.count)") { ForEach(rows) { r in topicLink(r) } } } else {
        if !knows.isEmpty && find.isEmpty {
            Section("What Claude knows · \(knows.count)") {
                ForEach(knows) { t in
                    NavigationLink { ClaudeMemoryView(only: t.name) } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "sparkles").foregroundStyle(Theme.claude).frame(width: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(t.title)
                                Text(t.facts.count == 1 ? "1 fact" : "\(t.facts.count) facts").font(.nx(.caption)).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .accessibilityIdentifier("brain-memory-topic")
                }
            }
        }
        if !people.isEmpty { Section("People · \(people.count)") { ForEach(people) { r in topicLink(r) } } }
        if !topics.isEmpty { Section("Topics · \(topics.count)") { ForEach(topics) { r in topicLink(r) } } }
        }
    }

    private func topicLink(_ r: Brain.TopicRow) -> some View {
        NavigationLink { BrainTopicPage(name: r.name, pages: pages, items: items) } label: {
            HStack(spacing: 10) {
                Image(systemName: r.kind == "person" ? "person.crop.circle" : "number").foregroundStyle(Theme.claude).frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(r.name)
                    Text(Self.topicFacts(r)).font(.nx(.caption)).foregroundStyle(.secondary)
                    if !r.updated.isEmpty {
                        Text(Brain.asOf(r.updated, today: store.today)).font(.nx(.caption))
                            .foregroundStyle(Brain.isStale(r.updated, today: store.today) ? Color.orange : .secondary)
                    }
                }
            }
        }
        .accessibilityIdentifier("brain.topic." + r.name)
    }

    static func topicFacts(_ r: Brain.TopicRow) -> String {
        var f: [String] = []
        f.append(r.items == 1 ? "1 thing kept" : "\(r.items) things kept")
        if !r.last.isEmpty { f.append("last \(Days.label(r.last))") }
        if !r.hasPage { f.append("no page yet") }
        return f.joined(separator: " · ")
    }

    /// kept with the Browser's Read later, still to read
    static func isLater(_ i: Brain.Item) -> Bool { (i.place ?? "").trimmingCharacters(in: .whitespaces).lowercased() == "read later" }

    static func modified(_ folder: URL) -> Date? {
        let a = (try? FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent(Brain.dir).path))?[.modificationDate] as? Date
        let b = (try? FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent(Brain.topicsDir).path))?[.modificationDate] as? Date
        let c = (try? FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent("papers/library.json").path))?[.modificationDate] as? Date
        return max(a ?? .distantPast, b ?? .distantPast, c ?? .distantPast)
    }

    /// Every item in brain/ and every page in brain/topics/ (conflict copies and hidden files left out, as brain.rs does).
    private func load() {
        let root = store.folder
        if Self.testSeed, !Self.seeded { Self.seeded = true; Self.seed(root) }
        stamp = Self.modified(root)
        knows = ClaudeMemory.topics(in: root)
        loadSources()
        var its: [Brain.Item] = []
        let fm = FileManager.default
        for n in (try? fm.contentsOfDirectory(atPath: root.appendingPathComponent(Brain.dir).path)) ?? [] where n.hasSuffix(".md") && !n.hasPrefix(".") && !n.contains("(conflict") {
            let rel = Brain.dir + "/" + n
            if let t = try? FolderAccess.read(root.appendingPathComponent(rel)) { its.append(Brain.parseItem(path: rel, text: t)) }
        }
        var pgs: [Brain.Page] = []
        for n in (try? fm.contentsOfDirectory(atPath: root.appendingPathComponent(Brain.topicsDir).path)) ?? [] where n.hasSuffix(".md") && !n.hasPrefix(".") && !n.contains("(conflict") {
            if let t = try? FolderAccess.read(root.appendingPathComponent(Brain.topicsDir + "/" + n)) { pgs.append(Brain.parsePage(name: String(n.dropLast(3)), text: t)) }
        }
        items = Brain.sorted(its)
        pages = pgs.sorted { $0.name < $1.name }
        loaded = true
    }

    // MARK: the UI check's Brain (-NexusTestBrain): three kept things, a page with notes and a Log, a person with no page

    static let testSeed = ProcessInfo.processInfo.arguments.contains("-NexusTestBrain")
    static var seeded = false
    static func seed(_ root: URL) {
        let today = Days.today()
        let files: [(String, String)] = [
            ("brain/\(today) Ms Rao mock covers redox.md", "---\nid: b1\ntitle: \"Ms Rao: the mock covers redox and organic\"\nadded: \"\(today)T09:10\"\nfrom: iPad\nkind: note\ntopics: [Ms Rao, Chemistry]\nsorted: true\n---\n\nShe said the mock on the 12th covers **redox** and organic. Bring the data booklet.\n"),
            ("brain/\(today) A video on entropy.md", "---\nid: b2\ntitle: A video on entropy\nadded: \"\(today)T18:00\"\nfrom: iPhone\nkind: video\nurl: \"https://youtu.be/dQw4w9WgXcQ\"\ntopics: [chem]\n---\n\nWatch before Thursday's class.\n"),
            ("brain/\(Days.add(today, -2)) Bed alarm wake time idea.md", "---\nid: b3\ntitle: Show the bed alarm's wake time on Today\nadded: \"\(Days.add(today, -2))T21:30\"\nfrom: laptop\nkind: note\ntopics: [Bed alarm]\n---\n\nA small line under the day's first block.\n"),
            ("brain/\(today) Equilibrium explained.md", "---\nid: b4\ntitle: Equilibrium explained\nadded: \"\(today)T20:00\"\nfrom: laptop\nkind: link\nurl: \"https://www.chemguide.co.uk/physical/equilibria/lechatelier.html\"\nplace: Read later\n---\n\nKept with Read later in the Browser.\n"),
            ("brain/topics/Chemistry.md", "---\nkind: topic\naliases: [chem]\n---\n\n# Chemistry\n\nFinals paper 1 on the 9th. Weakest: redox.\n\n## Log\n- \(today): Filed the redox class and made 6 cards\n- \(Days.add(today, -1)): Planned two revision blocks\n"),
            ("brain/topics/Browser research.md", "---\nkind: topic\ntags: [Claude research]\nupdated: \(Days.add(today, -20))\n---\n\n# Browser research\n\nEngine: WebView2 (checked \(Days.add(today, -20))).\n\n## Log\n- \(Days.add(today, -20)): Merged four passes into one note\n"),
            // Claude's memory (claude/memory/, claudemem.rs): one topic, as Brain › What Claude knows lists it
            ("claude/memory/MEMORY.md", "# What Claude remembers\n\n- [School](school.md): School\n"),
            // with where each fact came from (Dec 14 2026): the first seen three times, the second from a Claude chat
            ("claude/memory/school.md", "# School\n\n- Takes Chemistry HL and Physics HL (\(Days.add(today, -3)))\n  - mail: [Your IB subjects confirmed](https://mail.google.com/mail/u/0/#all/18c9) (\(Days.add(today, -3)))\n  - recording: Chem class with Sumit Sir (\(Days.add(today, -2)))\n  - told: In the Claude panel (\(today))\n- Likes answers short, with the working shown (\(today))\n  - chat: [Plan my finals week](nexus://claude/c1765100000000) (\(today))\n"),
            ("brain/topics/Money ideas research.md", "---\nkind: topic\ntags: [Claude research, money]\nupdated: \(today)\n---\n\n# Money ideas research\n\nApify tools first (checked \(today)).\n"),
        ]
        for (rel, text) in files { try? FolderAccess.write(root.appendingPathComponent(rel), text) }
    }
}

/// One kept thing in a list: its kind, title, the start of its words, its people and topics.
struct BrainRow: View {
    let item: Brain.Item
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: BrainItemPage.icon(item.kind)).foregroundStyle(Theme.claude).frame(width: 24).padding(.top, 2)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title).lineLimit(2)
                if !item.excerpt.isEmpty { Text(item.excerpt).font(.nx(.footnote)).foregroundStyle(.secondary).lineLimit(2) }
                if !item.topics.isEmpty { Text(item.topics.joined(separator: " · ")).font(.nx(.caption, .semibold)).foregroundStyle(Theme.claude) }
            }
        }
        .padding(.vertical, 2)
    }
}

/// A kept thing in full: when and where from, the photo, the words, the link, and its people and topics (each opens its page).
struct BrainItemPage: View {
    @Environment(NexusStore.self) private var store
    let item: Brain.Item
    let pages: [Brain.Page]
    let items: [Brain.Item]
    @State private var doneReading = false

    /// Done reading (and its Undo): the item's place through the laptop's backend (`brainSet`), never deleted
    private func setPlace(_ place: String, undo: Bool) {
        let folder = store.folder
        let id = item.id
        doneReading = place != "Read later"
        Task {
            _ = try? await Task.detached(priority: .userInitiated, operation: { try SharedBackend.shared.call("brainSet", [("id", .string(id)), ("place", .string(place))], folder: folder) }).value
            if undo {
                store.toast = .init(message: "Done reading: it's under Web in your Brain", action: .init(label: "Undo", testId: "brain.undo", run: { setPlace("Read later", undo: false) }))
            } else {
                store.toast = .init(message: "Back in Read later")
            }
        }
    }

    static func icon(_ kind: String) -> String {
        switch kind {
        case "link": return "link"
        case "photo": return "photo"
        case "voice": return "waveform"
        case "video": return "play.rectangle"
        default: return "note.text"
        }
    }

    var body: some View {
        List {
            Section {
                Text(item.title).font(.nx(.title3, .semibold)).accessibilityIdentifier("brain.item.title")
                Text(facts).font(.nx(.caption)).foregroundStyle(.secondary)
            }
            if let f = item.file, let img = UIImage(contentsOfFile: store.folder.appendingPathComponent(f).path) {
                Section { Image(uiImage: img).resizable().scaledToFit().frame(maxHeight: 360).clipShape(RoundedRectangle(cornerRadius: 10)) }
            }
            if !words.isEmpty {
                Section { Text((try? AttributedString(markdown: words, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(words)).textSelection(.enabled) }
            }
            if let u = item.url, let url = URL(string: u) {
                Section { Link(destination: url) { Label(u, systemImage: "arrow.up.right.square").lineLimit(1) } }
            }
            if BrainView.isLater(item) && !doneReading {
                Section {
                    Button { setPlace("Web", undo: true) } label: { Label("Done reading", systemImage: "checkmark.circle") }
                        .accessibilityIdentifier("brain.done-reading")
                } footer: { Text("It stays in your Brain, filed under Web.") }
            }
            if !item.topics.isEmpty {
                Section("People and topics") {
                    ForEach(item.topics, id: \.self) { t in
                        NavigationLink(Brain.canonical(t, pages: pages)) { BrainTopicPage(name: t, pages: pages, items: items) }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Kept")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// the words without the photo line the laptop puts on top (the photo shows above)
    private var words: String {
        item.body.split(separator: "\n", omittingEmptySubsequences: false).filter { !$0.hasPrefix("![](") }.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    private var facts: String {
        var f: [String] = []
        if !item.day.isEmpty {
            var when: String = Days.label(item.day)
            if item.added.count >= 16 { when += " " + String(item.added.dropFirst(11).prefix(5)) }
            f.append(when)
        }
        if !item.from.isEmpty { f.append("from \(item.from)") }
        f.append(item.kind)
        if let p = item.place { f.append("in \(p)") }
        return f.joined(separator: " · ")
    }
}

/// A person or topic: its own notes, its Log (newest first: what any Claude did about it), and what is kept about it.
struct BrainTopicPage: View {
    @Environment(NexusStore.self) private var store
    let name: String
    let pages: [Brain.Page]
    let items: [Brain.Item]

    var body: some View {
        let found = Brain.page(name, items: items, pages: pages)
        let p: Brain.Page = found.page
        let linked: [Brain.Item] = found.items
        List {
            Section {
                Label(p.kind == "person" ? "Person" : "Topic", systemImage: p.kind == "person" ? "person.crop.circle" : "number").foregroundStyle(Theme.claude)
                if !p.aliases.isEmpty { Text("Also called " + p.aliases.joined(separator: ", ")).font(.nx(.footnote)).foregroundStyle(.secondary) }
                if !p.tags.isEmpty { Label(p.tags.joined(separator: ", "), systemImage: "tag").font(.nx(.footnote)).foregroundStyle(.secondary).accessibilityIdentifier("brain.page.tags") }
                if !p.updated.isEmpty {
                    Text("Notes " + Brain.asOf(p.updated, today: store.today)).font(.nx(.footnote))
                        .foregroundStyle(Brain.isStale(p.updated, today: store.today) ? Color.orange : .secondary)
                        .accessibilityIdentifier("brain.page.asof")
                }
                if !p.notes.isEmpty { Text((try? AttributedString(markdown: p.notes, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(p.notes)).accessibilityIdentifier("brain.page.notes") }
                if !p.hasPage { Text("No page yet: Claude makes one the first time it writes about \(p.name).").font(.nx(.footnote)).foregroundStyle(.secondary) }
            }
            if !p.log.isEmpty {
                Section("Log") {
                    ForEach(p.log) { l in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(l.day.isEmpty ? "" : Days.label(l.day)).font(.nx(.caption)).foregroundStyle(.secondary).frame(width: 84, alignment: .leading)
                            Text(l.text)
                        }
                    }
                }
            }
            Section(linked.count == 1 ? "1 thing kept" : "\(linked.count) things kept") {
                ForEach(linked) { x in
                    NavigationLink { BrainItemPage(item: x, pages: pages, items: items) } label: { BrainRow(item: x) }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(p.name)
    }
}
