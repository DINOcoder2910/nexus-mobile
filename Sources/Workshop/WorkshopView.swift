import SwiftUI
import NexusCore

/// The Workshop on the iPad and iPhone (nexus desktop/src/workshop, backend workshop.rs through SharedBackend, Roadmap in5nmb2f; its new
/// layout Dec 28 2026): what is being built and what it waits for. The build he touched last is large, its real model turning slowly,
/// the others beside it with the printer and its queue (WorkshopCards.swift, Printer/PrinterPart.swift). A card opens the build's page
/// (BuildPage). A build is a project with a `build/` folder, so a new one is a new project, and any project can have a page here.
struct WorkshopView: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    let go: (Screen) -> Void
    @State private var front: Workshop.Front?
    /// counts the times the front came back different
    @State private var version = 0
    @State private var problem: String?
    @State private var making = false
    @State private var tab = Tab.now
    @State private var width: CGFloat = 0
    @State private var find = ""
    /// the parts of builds whose card doesn't name them (an older Rust library), read once he looks for one
    @State private var names: [String: [Workshop.PartName]] = [:]
    @State private var namesOf = -1

    private enum Tab: Hashable { case now, rest }
    /// from here the large card has the others beside it
    private static let wide: CGFloat = 880

    @Environment(\.horizontalSizeClass) private var across
    /// the iPhone's Find stands under the bar once its icon is pressed
    @State private var findOpen = false
    private var phone: Bool { Device.isPhone && across == .compact }
    private var finding: Bool { !find.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: space.partGap) {
                if let problem {
                    ProblemNote(what: "The Workshop did not open.", safe: "Your files are unchanged.", details: problem) { Task { await load() } }
                }
                if let front {
                    content(front)
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("workshop-front")
                } else if problem == nil {
                    LoadingNote(what: "Opening the Workshop", rows: 2)
                }
            }
            .padding(.horizontal, space.colPad).padding(.bottom, phone ? PhonePlus.room : space.colPad).padding(.top, phone ? 4 : space.colPad)
            .frame(maxWidth: 1400, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.immediately)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .background(Kit.page)
        .safeAreaInset(edge: .top, spacing: 0) {
            if phone && findOpen { PhoneFindField(prompt: "Find a build or part", id: "workshop-find", open: $findOpen, text: $find).background(Kit.page) }
        }
        .navigationTitle("Workshop")
        .navigationBarTitleDisplayMode(Device.isPhone ? .inline : .automatic)
        .phoneName("Workshop", taken: 166)
        .modifier(WorkshopFind(find: $find, on: !phone))
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if phone { PhoneFindButton(name: "Find a build or part", id: "workshop-find-open", open: $findOpen, text: $find) }
                Button { making = true } label: { Label("New build", systemImage: "plus") }.accessibilityIdentifier("workshop-new")
                Menu {
                    Button { go(.printer) } label: { Label("The printer’s page", systemImage: "printer") }
                    if let projects = front?.projects, !projects.isEmpty {
                        SwiftUI.Section("Give a project its page") {
                            ForEach(projects) { p in Button(p.name) { Task { await start([("id", .string(p.id))]) } } }
                        }
                    }
                } label: { Label("More", systemImage: "ellipsis.circle") }
                    .accessibilityIdentifier("workshop-from-project")
            }
        }
        .task(id: store.snapshot.loadedAt) { await load() }
        .task(id: "\(finding) \(version)") { await readNames() }
        .refreshable { await load() }
        .sheet(isPresented: $making) {
            NewBuildSheet { name, goal in Task { await start([("name", .string(name)), ("goal", .string(goal))]) } }
        }
    }

    // MARK: what it shows

    @ViewBuilder private func content(_ front: Workshop.Front) -> some View {
        if finding {
            WorkshopFound(found: Workshop.find(find, in: front.builds, names: names), reading: namesOf != version, go: go)
        } else {
            let now = front.builds.filter { !$0.resting }, rest = front.builds.filter(\.resting)
            let both = !now.isEmpty && !rest.isEmpty
            let at = both ? tab : rest.isEmpty ? .now : .rest
            VStack(alignment: .leading, spacing: space.partGap) {
                if both {
                    KitSwitch(items: [(Tab.now, "Building \(now.count)"), (.rest, "Done or paused \(rest.count)")], selection: $tab)
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("workshop-tabs")
                }
                if front.builds.isEmpty {
                    EmptyNote(title: "Nothing being built yet", detail: "Each build gets its 3D model, its parts and what they cost, its print files and the steps to put it together.", icon: "cube")
                    Button("Start one") { making = true }.mainButton().frame(maxWidth: .infinity)
                    PrinterPart(go: go)
                } else {
                    bench(at == .now ? now : rest, printer: at == .now)
                }
            }
        }
    }

    @ViewBuilder private func bench(_ builds: [Workshop.Card], printer: Bool) -> some View {
        if width >= Self.wide {
            let beside = Array(builds.dropFirst().prefix(2))
            HStack(alignment: .top, spacing: space.partGap) {
                if let first = builds.first {
                    card(first, big: true, shape: 1.05).frame(width: (width * 0.42).rounded())
                }
                VStack(alignment: .leading, spacing: space.partGap) {
                    if !beside.isEmpty {
                        HStack(alignment: .top, spacing: space.partGap) {
                            ForEach(beside) { b in card(b, shape: nil) }
                        }
                        // (both as tall as the taller one)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    if printer { PrinterPart(go: go) }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            grid(Array(builds.dropFirst(3)))
        } else {
            if let first = builds.first { card(first, big: true, shape: width > 600 ? 1.9 : 1.25) }
            grid(Array(builds.dropFirst()))
            if printer { PrinterPart(go: go) }
        }
    }

    @ViewBuilder private func grid(_ builds: [Workshop.Card]) -> some View {
        if !builds.isEmpty {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: space.partGap, alignment: .top)], alignment: .leading, spacing: space.partGap) {
                ForEach(builds) { b in card(b) }
            }
        }
    }

    private func card(_ b: Workshop.Card, big: Bool = false, shape: CGFloat? = 1.6) -> some View {
        WorkshopCard(b: b, big: big, shape: shape) { go(.workshop(b.id)) }
    }

    // MARK: reading and starting

    private func load() async {
        do {
            let f = Workshop.front(try await store.workshop("workshop"))
            if f != front { front = f; version += 1 }
            problem = nil
        } catch {
            problem = NexusStore.words(error)
        }
    }

    private func readNames() async {
        guard finding, namesOf != version, let builds = front?.builds else { return }
        let at = version, folder = store.folder
        let ids = builds.filter { $0.names.isEmpty && $0.sum.parts > 0 }.map(\.id)
        let read = await Task.detached(priority: .userInitiated) { () -> [String: [Workshop.PartName]] in
            var out: [String: [Workshop.PartName]] = [:]
            for id in ids {
                guard let v = try? SharedBackend.shared.call("workshopGet", [("id", .string(id))], folder: folder), let b = Workshop.build(v) else { continue }
                out[id] = b.parts.map { Workshop.PartName(id: $0.id, name: $0.name) }
            }
            return out
        }.value
        guard !Task.isCancelled else { return }
        names = read
        namesOf = at
    }

    private func start(_ args: [(String, JSONValue)]) async {
        do {
            let r = try await store.workshop("workshopStart", args)
            store.reload()
            store.didWrite(listChanged: true)
            if let id = r["id"]?.string { go(.workshop(id)) }
        } catch {
            store.toast = .init(message: NexusStore.words(error))
        }
    }
}

/// how much of a build is ready, as a thin bar
struct BuildBar: View {
    let share: Double

    var body: some View {
        Capsule().fill(Kit.hover)
            .overlay { GeometryReader { g in Capsule().fill(Theme.accent).frame(width: g.size.width * min(1, max(0, share))) } }
            .clipShape(Capsule())
            .frame(height: 5)
            .accessibilityHidden(true)
    }
}

/// What the find box found: builds by name with how far they stand, and parts with the build they are in.
private struct WorkshopFound: View {
    let found: Workshop.Found
    /// the parts of some builds are still being read
    let reading: Bool
    let go: (Screen) -> Void
    @Environment(\.space) private var space

    var body: some View {
        if found.isEmpty {
            if reading {
                LoadingNote(what: "Looking through the parts")
            } else {
                EmptyNote(title: "No build or part has that name.", icon: "magnifyingglass")
            }
        } else {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(found.builds) { b in
                    row(b.name, b.sum.stand, icon: "cube", id: "workshop-found-build") { go(.workshop(b.id)) }
                }
                ForEach(found.parts) { p in
                    row(p.name, p.buildName, icon: "list.bullet", id: "workshop-found-part") {
                        WorkshopAsk.part = (p.build, p.part)
                        go(.workshop(p.build))
                    }
                }
                if found.more > 0 {
                    Text("\(Workshop.plural(found.more, "more part")). A longer word finds fewer.")
                        .font(.nx(.footnote)).foregroundStyle(Kit.muted).padding(.vertical, 12)
                }
            }
            .padding(.horizontal, space.colPad)
            .kitSurface()
        }
    }

    private func row(_ name: String, _ side: String, icon: String, id: String, open: @escaping () -> Void) -> some View {
        Button(action: open) {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.nx(.subheadline)).foregroundStyle(Kit.muted).frame(width: 22)
                Text(name).font(.nx(.body)).foregroundStyle(Kit.ink).lineLimit(2).multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                Text(side).font(.nx(.subheadline)).foregroundStyle(Kit.muted).lineLimit(1)
            }
            .frame(minHeight: space.row)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottom) { Rectangle().fill(Kit.line).frame(height: 1) }
        .accessibilityIdentifier(id)
    }
}

private struct NewBuildSheet: View {
    @Environment(\.dismiss) private var dismiss
    let start: (String, String) -> Void
    @State private var name = ""
    @State private var goal = ""
    @FocusState private var typing: Bool

    private var ready: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("What are you building?", text: $name).focused($typing).accessibilityIdentifier("workshop-new-name")
                    TextField("What it is for, in a line", text: $goal)
                } footer: { Text("It starts as a project of yours, with its tasks and log.") }
            }
            .navigationTitle("New build")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Start") { start(name, goal); dismiss() }.disabled(!ready).accessibilityIdentifier("workshop-new-start")
                }
            }
        }
        .presentationDetents([.medium])
        .onAppear { typing = true }
    }
}

extension NexusStore {
    /// One of the Workshop's commands, off the main thread.
    func workshop(_ cmd: String, _ args: [(String, JSONValue)] = []) async throws -> JSONValue {
        try await Task.detached(priority: .userInitiated) { [folder = self.folder] in
            try SharedBackend.shared.call(cmd, args, folder: folder)
        }.value
    }

    /// A change to one build (`file`: what it writes, in the data folder): written, told to sync, and offered with Undo.
    /// On the main actor: the store is no actor's, so after the wait the rest ran on any thread, and a screen could miss the new list
    /// or never show the bar with Undo (UniversityMoneyTests, Dec 26 2026).
    @MainActor @discardableResult
    func changeBuild(_ cmd: String, _ args: [(String, JSONValue)], file: String) async -> Bool {
        do {
            let r = try await workshop(cmd, args)
            reload()
            didWrite(touched: [file, Self.actionsFile])
            offerUndo(r)
            return true
        } catch {
            toast = Toast(message: Self.words(error))
            return false
        }
    }

    static func words(_ error: Error) -> String { (error as? SharedBackend.Failure)?.description ?? error.localizedDescription }
}

/// The bar's own find; not on an upright iPhone, where Find is an icon.
private struct WorkshopFind: ViewModifier {
    @Binding var find: String
    let on: Bool

    func body(content: Content) -> some View {
        if on {
            content.searchable(text: $find, placement: Device.isPhone ? .navigationBarDrawer(displayMode: .always) : .automatic, prompt: "Find a build or part")
        } else {
            content
        }
    }
}
