import SwiftUI
import NexusCore

/// The Workshop on the iPad and iPhone (nexus desktop/src/workshop, backend workshop.rs through SharedBackend, Roadmap in5nmb2f): a
/// card for each physical thing he builds, with its picture, how far its parts are and the next step. A card opens the build's page
/// (BuildPage). A build is a project with a `build/` folder, so a new one is a new project, and any project can have a page here.
struct WorkshopView: View {
    @Environment(NexusStore.self) private var store
    let go: (Screen) -> Void
    @State private var front: Workshop.Front?
    @State private var problem: String?
    @State private var making = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let problem {
                    ProblemNote(what: "The Workshop did not open.", safe: "Your files are unchanged.", details: problem) { Task { await load() } }
                } else if let front {
                    if front.builds.isEmpty {
                        EmptyNote(title: "Nothing being built yet", detail: "Each build gets its 3D model, its parts and what they cost, its print files and the steps to put it together.", icon: "cube")
                        Button("Start one") { making = true }.mainButton().frame(maxWidth: .infinity)
                    } else {
                        Text(front.lede).font(.nx(.callout)).foregroundStyle(Kit.muted).accessibilityIdentifier("workshop-lede")
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 290), spacing: 16, alignment: .top)], alignment: .leading, spacing: 16) {
                            ForEach(front.builds) { b in card(b) }
                        }
                    }
                } else {
                    LoadingNote(what: "Opening the Workshop", rows: 2)
                }
            }
            .padding(20)
            .frame(maxWidth: 1100, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(Kit.page)
        .navigationTitle("Workshop")
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { making = true } label: { Label("New build", systemImage: "plus") }.accessibilityIdentifier("workshop-new")
                if let projects = front?.projects, !projects.isEmpty {
                    Menu {
                        SwiftUI.Section("Give a project its page") {
                            ForEach(projects) { p in Button(p.name) { Task { await start([("id", .string(p.id))]) } } }
                        }
                    } label: { Label("From a project", systemImage: "ellipsis.circle") }
                        .accessibilityIdentifier("workshop-from-project")
                }
            }
        }
        .task(id: store.snapshot.loadedAt) { await load() }
        .refreshable { await load() }
        .sheet(isPresented: $making) {
            NewBuildSheet { name, goal in Task { await start([("name", .string(name)), ("goal", .string(goal))]) } }
        }
    }

    private func load() async {
        do {
            front = Workshop.front(try await store.workshop("workshop"))
            problem = nil
        } catch {
            problem = NexusStore.words(error)
        }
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

    private func card(_ b: Workshop.Card) -> some View {
        let s = b.sum
        var facts: [String] = [s.stand]
        if b.made > 0 { facts.append(b.made == 1 ? "A changed part to look at" : "\(b.made) changed parts to look at") }
        if s.left > 0 { facts.append("\(Workshop.money(s.left, s.currency)) to buy") }
        if s.steps > 0 { facts.append("\(s.stepsDone) of \(Workshop.plural(s.steps, "step"))") }
        let last = b.lastLog.map { "Last logged \(Days.relative($0, today: store.today))" } ?? "Nothing logged yet"
        return Button { go(.workshop(b.id)) } label: {
            VStack(alignment: .leading, spacing: 0) {
                BuildCover(url: b.cover.map { store.folder.appendingPathComponent($0) }, at: b.coverAt)
                    .aspectRatio(1.6, contentMode: .fit)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text(b.name).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink).lineLimit(1)
                        if !b.stage.isEmpty { Chip(text: b.stage.prefix(1).uppercased() + b.stage.dropFirst()) }
                    }
                    if !b.goal.isEmpty { Text(b.goal).font(.nx(.subheadline)).foregroundStyle(Kit.muted).lineLimit(2) }
                    BuildBar(share: s.share)
                    Text(facts.joined(separator: ", ")).font(.nx(.footnote)).foregroundStyle(Kit.muted).monospacedDigit()
                    Text(b.next.isEmpty ? last : "Next: \(b.next)").font(.nx(.footnote)).foregroundStyle(Kit.faint).lineLimit(1)
                }
                .padding(14)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .kitSurface()
            .clipShape(RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
            .opacity(b.parked ? 0.6 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(([b.name] + facts).joined(separator: ", "))
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("workshop-card-\(b.id)")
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

/// a build's picture, read again when a new one was taken
private struct BuildCover: View {
    let url: URL?
    let at: Double
    @State private var image: UIImage?

    var body: some View {
        // the tone takes the size it is given; the picture fills it and never pushes it wider
        Kit.hover.overlay {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "cube").font(.system(size: 34, weight: .light)).foregroundStyle(Kit.faint)
            }
        }
        .clipped()
        .task(id: "\(url?.path ?? "") \(at)") {
            guard let url else { image = nil; return }
            image = await Task.detached(priority: .utility) { (try? Data(contentsOf: url)).flatMap { UIImage(data: $0) } }.value
        }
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
