import SwiftUI
import NexusCore

/// What stands beside a build's model (BuildPage): its parts, its print files, its steps and the project's own log.

/// a list's heading with what it adds up to at its right end
private struct GroupHead: View {
    let title: String
    let note: String

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink)
            Spacer(minLength: 8)
            Text(note).font(.nx(.footnote)).monospacedDigit().foregroundStyle(Kit.muted)
        }
        .textCase(nil)
        .accessibilityElement(children: .combine)
    }
}

/// a part's name and its line under it, pressed to pick it
private struct PartWords: View {
    let part: Workshop.Part
    let line: String
    let id: String
    let on: Bool
    let pick: () -> Void

    var body: some View {
        Button(action: pick) {
            VStack(alignment: .leading, spacing: 2) {
                Text(part.name).font(.nx(.callout)).foregroundStyle(Kit.ink).multilineTextAlignment(.leading)
                if !line.isEmpty { Text(line).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1).truncationMode(.middle) }
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// what the parts list is looked at with: the page keeps it, so another tab or the whole page for the model loses none of it
@MainActor @Observable final class PartsLook {
    var find = ""
    var filter = Workshop.Filter.all
    /// Ready open or folded, once that is settled
    var ready: Bool?
}

/// brings the picked row into view, once the part at the foot has taken its room
private struct FollowsPick: ViewModifier {
    let picked: String?
    var before: (String) -> Void = { _ in }

    func body(content: Content) -> some View {
        ScrollViewReader { to in
            content.task(id: picked) {
                guard let picked else { return }
                before(picked)
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled else { return }
                withAnimation(Kit.spring) { to.scrollTo(picked) }
            }
        }
    }
}

/// a row's ground: lit when it is the one picked
private struct RowGround: View {
    let on: Bool

    var body: some View {
        ZStack {
            Kit.page
            if on { RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous).fill(Kit.accentWash).padding(.horizontal, 6) }
        }
    }
}

struct BuildParts: View {
    @Environment(\.space) private var space
    let build: Workshop.Build
    @Bindable var look: PartsLook
    @Environment(\.horizontalSizeClass) private var across
    /// the iPhone's folds, kept as he left them
    @AppStorage(PhonePage.foldKey("build", "changes")) private var changesOpen = true
    @AppStorage(PhonePage.foldKey("build", "needed")) private var neededOpen = true
    private var phone: Bool { Device.isPhone && across == .compact }
    let printing: Workshop.Printing?
    let picked: String?
    /// pieces of the model the list doesn't have
    let unlisted: Int
    let pick: (Workshop.Part) -> Void
    let have: (Workshop.Part) -> Void
    let edit: (Workshop.Part) -> Void
    let queue: (Workshop.Part) -> Void
    let addFromModel: () -> Void
    let openChange: (Workshop.Change) -> Void

    var body: some View {
        if build.parts.isEmpty {
            VStack(spacing: 4) {
                EmptyNote(title: "No parts yet", detail: "Add them one by one, or ask Claude to read your parts list.", icon: "list.bullet")
                if unlisted > 0 { fromModel("Add the model’s \(Workshop.plural(unlisted, "part"))") }
            }
            .frame(maxHeight: .infinity, alignment: .top)
        } else {
            list
        }
    }

    private func fromModel(_ words: String) -> some View {
        Button(words, action: addFromModel).buttonStyle(KitButtonStyle(small: true)).accessibilityIdentifier("parts-from-model")
    }

    private var list: some View {
        let shown = Workshop.partLists(build, look.filter, find: look.find)
        let open = look.ready ?? !Workshop.partLists(build).startsFolded
        // what he looks for is never hidden in a fold
        let looking = !look.find.trimmingCharacters(in: .whitespaces).isEmpty
        return List(plain: true) {
            VStack(alignment: .leading, spacing: space.partGap - 4) {
                head
                HStack(spacing: 10) {
                    TextField("Find a part", text: $look.find).textFieldStyle(.kit).autocorrectionDisabled().accessibilityIdentifier("parts-find")
                    KitSwitch(items: Workshop.Filter.allCases.map { ($0, $0.words) }, selection: $look.filter).fixedSize()
                }
            }
            .padding(.horizontal, space.colPad)
            .padding(.top, 4)
            .bareRow()
            if !build.open.isEmpty {
                if phone {
                    fold("Changes", build.open.count, $changesOpen, held: false, id: "parts-changes").lone(space)
                } else {
                    heading("Changes", build.open.count).lone(space)
                }
                if !phone || changesOpen { ForEach(build.open) { c in changeRow(c) } }
            }
            if !shown.needed.isEmpty {
                if phone {
                    fold("Still needed", shown.neededCount, $neededOpen, held: looking, id: "parts-needed").lone(space)
                } else {
                    heading("Still needed", shown.neededCount).accessibilityIdentifier("parts-needed").lone(space)
                }
                if !phone || neededOpen || looking { groups(shown.needed) }
            }
            if !shown.ready.isEmpty {
                Button { if !looking { withAnimation(Kit.snap) { look.ready = !open } } } label: {
                    HStack(spacing: 8) {
                        heading("Ready", shown.readyCount)
                        if !looking { Image(systemName: open ? "chevron.down" : "chevron.right").font(.nx(.caption, .semibold)).foregroundStyle(Kit.muted) }
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 44, alignment: .bottom)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(open || looking ? "Open" : "Folded")
                .accessibilityIdentifier("parts-ready-fold")
                .lone(space)
                if open || looking { groups(shown.ready) }
            }
            if shown.needed.isEmpty && shown.ready.isEmpty { Text("No part matches.").font(.nx(.callout)).foregroundStyle(Kit.muted).lone(space) }
            if unlisted > 0 || (build.sum.unpriced > 0 && build.sum.cost > 0) {
                VStack(alignment: .leading, spacing: 8) {
                    if build.sum.unpriced > 0 && build.sum.cost > 0 {
                        Text("\(Workshop.plural(build.sum.unpriced, "part")) without a price yet, so the total is low.").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                    }
                    if unlisted > 0 { fromModel("Add \(unlisted) more from the model") }
                }
                .lone(space)
            }
        }
        .listStyle(.plain)
        .environment(\.defaultMinListRowHeight, 10)
        .onAppear { if look.ready == nil { look.ready = open } }
        .modifier(FollowsPick(picked: picked, before: show))
    }

    /// a part picked in the model may be folded away or not among those looked for
    private func show(_ id: String) {
        guard let p = build.part(id) else { return }
        if !Workshop.partLists(build, look.filter, find: look.find).has(id) { look.find = ""; look.filter = .all }
        if p.status == .ready && look.ready != true { look.ready = true }
        if p.status != .ready && !neededOpen { neededOpen = true }
    }

    /// a heading that folds what is under it; `held`: he looks for something, so it stays open
    private func fold(_ title: String, _ n: Int, _ open: Binding<Bool>, held: Bool, id: String) -> some View {
        Button { if !held { withAnimation(Kit.snap) { open.wrappedValue.toggle() } } } label: {
            HStack(spacing: 8) {
                heading(title, n)
                if !held { Image(systemName: open.wrappedValue ? "chevron.down" : "chevron.right").font(.nx(.caption, .semibold)).foregroundStyle(Kit.muted) }
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44, alignment: .bottom)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(open.wrappedValue || held ? "Open" : "Closed")
        .accessibilityIdentifier(id)
    }

    private func heading(_ title: String, _ n: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink)
            Text("\(n)").font(.nx(.callout)).monospacedDigit().foregroundStyle(Kit.muted)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func groups(_ of: [Workshop.Group<Workshop.Part>]) -> some View {
        ForEach(of) { g in
            if !g.title.isEmpty {
                HStack(alignment: .firstTextBaseline) {
                    Text(g.title)
                    Spacer(minLength: 8)
                    Text(g.note).monospacedDigit()
                }
                .font(.nx(.footnote)).foregroundStyle(Kit.muted)
                .accessibilityElement(children: .combine)
                .listRowInsets(EdgeInsets(top: 8, leading: space.colPad, bottom: 2, trailing: space.colPad))
                .listRowSeparator(.hidden)
            }
            ForEach(g.rows) { p in
                row(p).listRowSeparator(.hidden, edges: p.id == g.rows.last?.id ? .all : .top)
            }
        }
    }

    private func changeRow(_ c: Workshop.Change) -> some View {
        Button { openChange(c) } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(c.name).font(.nx(.callout)).foregroundStyle(Kit.ink)
                    Text(c.ask).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1)
                }
                Spacer(minLength: 8)
                Text(c.state == .made ? "Ready to look at" : "Asked").font(.nx(.footnote, .medium)).foregroundStyle(c.state == .made ? Theme.accent : Kit.muted)
            }
            .frame(minHeight: space.tap)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowInsets(EdgeInsets(top: 6, leading: space.colPad, bottom: 6, trailing: space.colPad))
        .accessibilityIdentifier("change-row-\(c.id)")
    }

    private var head: some View {
        let s = build.sum
        return VStack(alignment: .leading, spacing: 8) {
            Text(s.stand).font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink)
            GeometryReader { g in
                Capsule().fill(Kit.hover).overlay(alignment: .leading) { Capsule().fill(Theme.accent).frame(width: g.size.width * s.share) }
            }
            .frame(height: 4)
            if s.left > 0 {
                Text("\(Workshop.money(s.left, s.currency)) of \(Workshop.money(s.cost, s.currency)) left to buy")
                    .font(.nx(.footnote)).monospacedDigit().foregroundStyle(Kit.muted)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("build-sum")
    }

    private func row(_ p: Workshop.Part) -> some View {
        let on = picked == p.id
        return HStack(spacing: 2) {
            Button { have(p) } label: { PartDot(status: p.status).frame(width: 44, height: 44).contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .disabled(p.how == .kit)
                .accessibilityLabel(p.status == .ready ? "\(p.name) is ready" : "I have \(p.name)")
                .accessibilityAddTraits(p.status == .ready ? .isSelected : [])
                .accessibilityIdentifier("part-have-\(p.id)")
            PartWords(part: p, line: Workshop.line(p, printing, currency: build.sum.currency), id: "part-row-\(p.id)", on: on) { pick(p) }
            Text(p.count).font(.nx(.subheadline)).monospacedDigit().foregroundStyle(Kit.muted)
        }
        .frame(minHeight: space.row2)
        // (the ring's room to press is wider than the ring: it still stands under the headings' first letter)
        .listRowInsets(EdgeInsets(top: 0, leading: space.colPad - 13, bottom: 0, trailing: space.colPad))
        .alignmentGuide(.listRowSeparatorLeading) { _ in 46 }
        .listRowBackground(RowGround(on: on))
        .id(p.id)
        .contextMenu {
            Button { edit(p) } label: { Label("Change this part", systemImage: "pencil") }
            if p.how == .print && p.status == .missing { Button { queue(p) } label: { Label("Queue the print", systemImage: "printer") } }
        }
    }
}

private extension View {
    /// a row of the parts list that is no part: a heading, a note
    func lone(_ space: LayoutSpace) -> some View {
        listRowInsets(EdgeInsets(top: space.partGap - 6, leading: space.colPad, bottom: 2, trailing: space.colPad)).listRowSeparator(.hidden)
    }
}

struct BuildPrints: View {
    let build: Workshop.Build
    let picked: String?
    let pick: (Workshop.Part) -> Void
    let queue: (Workshop.Part) -> Void
    let open: (Workshop.File) -> Void
    let addFiles: () -> Void

    var body: some View {
        let groups = Workshop.printGroups(build)
        List(plain: true) {
            if groups.isEmpty && build.loose.isEmpty {
                EmptyNote(title: "No printed parts yet", detail: "Add .3mf or .stl files. A file named after a part joins it by itself.", icon: "printer").bareRow()
            }
            ForEach(groups) { g in
                Section { ForEach(g.rows) { p in row(p) } } header: { GroupHead(title: g.title, note: g.note) }
            }
            if !build.loose.isEmpty {
                Section {
                    ForEach(build.loose) { f in
                        Button { open(f) } label: { Label(f.name, systemImage: "doc").font(.nx(.callout)).foregroundStyle(Kit.ink).lineLimit(1).truncationMode(.middle) }
                            .buttonStyle(.plain)
                    }
                } header: { GroupHead(title: "Not matched to a part", note: "\(build.loose.count)") }
            }
            Button(action: addFiles) { Label("Add files", systemImage: "square.and.arrow.down") }
                .buttonStyle(KitButtonStyle(small: true)).listRowSeparator(.hidden).accessibilityIdentifier("prints-add-files")
        }
        .listStyle(.plain)
        .modifier(FollowsPick(picked: picked))
    }

    private func line(_ p: Workshop.Part) -> String {
        guard let f = p.printFile else { return "No print file yet" }
        return p.printFiles > 1 ? "\(f.name), \(p.printFiles) versions" : f.name
    }

    private func row(_ p: Workshop.Part) -> some View {
        let on = picked == p.id
        return HStack(spacing: 10) {
            PartDot(status: p.status)
            PartWords(part: p, line: line(p), id: "print-row-\(p.id)", on: on) { pick(p) }
            if p.status == .missing {
                Button("Queue") { queue(p) }.buttonStyle(KitButtonStyle(small: true))
                    .accessibilityLabel("Queue \(p.name)")
                    .accessibilityHint("Adds it to the print queue. You start the print yourself.")
                    .accessibilityIdentifier("print-queue-\(p.id)")
            } else if p.status == .queued {
                Text("Queued").font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
            Text(p.count).font(.nx(.callout)).monospacedDigit().foregroundStyle(Kit.muted)
        }
        .frame(minHeight: 44)
        .listRowBackground(RowGround(on: on))
        .id(p.id)
        .contextMenu {
            if let f = p.printFile { Button { open(f) } label: { Label("Open the print file", systemImage: "doc") } }
        }
    }
}

struct BuildSteps: View {
    let build: Workshop.Build
    @Binding var open: String?
    let today: String
    let change: ([(String, JSONValue)]) -> Void
    @State private var title = ""

    var body: some View {
        let groups = Workshop.stepGroups(build)
        ScrollViewReader { to in
            List(plain: true) {
                if build.steps.isEmpty {
                    EmptyNote(title: "No steps yet", detail: "Write them in the order you’ll do them. Each can show the parts it uses in the model.", icon: "list.number").bareRow()
                }
                ForEach(Array(groups.enumerated()), id: \.offset) { _, g in
                    if g.title.isEmpty {
                        ForEach(g.rows) { s in row(s) }
                    } else {
                        Section { ForEach(g.rows) { s in row(s) } } header: { GroupHead(title: g.title, note: g.note) }
                    }
                }
                HStack(spacing: 8) {
                    TextField(build.steps.isEmpty ? "The first step" : "Add the next step", text: $title).textFieldStyle(.kit).onSubmit(add).accessibilityIdentifier("step-new")
                    Button("Add", action: add).buttonStyle(KitButtonStyle(small: true)).disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .listRowSeparator(.hidden)
            }
            .listStyle(.plain)
            .onChange(of: open) { _, id in if let id { withAnimation(Kit.spring) { to.scrollTo(id, anchor: .center) } } }
        }
    }

    private func at(_ s: Workshop.Step) -> Int { build.steps.firstIndex { $0.id == s.id } ?? 0 }
    private func set(_ s: Workshop.Step, _ row: [(String, JSONValue)], to: Int? = nil) {
        var args: [(String, JSONValue)] = [("step", .object([("id", .string(s.id))] + row))]
        if let to { args.append(("to", .number(Double(to)))) }
        change(args)
    }
    private func add() {
        let t = title.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        title = ""
        change([("step", .object([("title", .string(t))]))])
    }
    private func drop(_ part: String, from s: Workshop.Step) {
        let left: [JSONValue] = s.parts.filter { $0 != part }.map { JSONValue.string($0) }
        set(s, [("parts", .array(left))])
    }
    private func remove(_ s: Workshop.Step) {
        if open == s.id { open = nil }
        change([("step", .object([("id", .string(s.id))])), ("remove", .bool(true))])
    }

    private func row(_ s: Workshop.Step) -> some View {
        let i = at(s), on = open == s.id, done = s.done != nil
        let waits = build.waits(s)
        return HStack(alignment: .top, spacing: 8) {
            Button { set(s, [("done", .string(done ? "" : today))]) } label: {
                ZStack {
                    Circle().fill(done ? Theme.accent : build.next?.id == s.id ? Kit.accentWash : Kit.hover)
                    if done { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Kit.onAccent) } else { Text("\(i + 1)").font(.nx(.caption, .semibold)).monospacedDigit().foregroundStyle(Kit.ink) }
                }
                .frame(width: 26, height: 26)
                .frame(width: 40, height: 40)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(s.title): \(done ? "done" : "not done")")
            .accessibilityIdentifier("step-tick-\(s.id)")
            VStack(alignment: .leading, spacing: 6) {
                Button { withAnimation(Kit.snap) { open = on ? nil : s.id } } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s.title).font(.nx(.callout, on ? .semibold : .regular)).foregroundStyle(done ? Kit.muted : Kit.ink).multilineTextAlignment(.leading)
                        if !on, let first = waits.first {
                            Text("Waits for \(waits.count == 1 ? first.name : Workshop.plural(waits.count, "part"))").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("step-row-\(s.id)")
                if on { opened(s, i) }
            }
        }
        .listRowInsets(EdgeInsets(top: 4, leading: 6, bottom: 4, trailing: 16))
        .listRowBackground(on ? Kit.accentWash : Kit.page)
        .id(s.id)
        .swipeActions(edge: .trailing) { Button("Take away", role: .destructive) { remove(s) } }
        .contextMenu {
            if i > 0 { Button { set(s, [], to: i - 1) } label: { Label("Move up", systemImage: "arrow.up") } }
            if i < build.steps.count - 1 { Button { set(s, [], to: i + 1) } label: { Label("Move down", systemImage: "arrow.down") } }
            Button(role: .destructive) { remove(s) } label: { Label("Take this step away", systemImage: "trash") }
        }
    }

    @ViewBuilder private func opened(_ s: Workshop.Step, _ i: Int) -> some View {
        if !s.text.isEmpty { Text(s.text).font(.nx(.callout)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true) }
        if s.parts.isEmpty {
            Text("Tap a part in the model to add it to this step.").font(.nx(.footnote)).foregroundStyle(Kit.muted)
        } else {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(s.parts, id: \.self) { x in
                    HStack(spacing: 8) {
                        if let p = build.part(x) { PartDot(status: p.status) }
                        Text(build.part(x)?.name ?? x.replacingOccurrences(of: "_", with: " ")).font(.nx(.footnote)).foregroundStyle(Kit.ink)
                        Spacer(minLength: 4)
                        Button { drop(x, from: s) } label: {
                            Image(systemName: "xmark").font(.system(size: 11, weight: .medium)).foregroundStyle(Kit.muted).frame(width: 32, height: 28).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Take \(build.part(x)?.name ?? x) off this step")
                    }
                }
            }
        }
        HStack(spacing: 8) {
            Button("Back") { go(i - 1) }.buttonStyle(KitButtonStyle(small: true)).disabled(i == 0)
            Button("Next") { go(i + 1) }.buttonStyle(KitButtonStyle(small: true)).disabled(i == build.steps.count - 1).accessibilityIdentifier("step-next")
        }
        .padding(.top, 2)
    }

    private func go(_ n: Int) {
        guard build.steps.indices.contains(n) else { return }
        withAnimation(Kit.snap) { open = build.steps[n].id }
    }
}

/// The project's own log (its dated notes), with a line to add to it.
struct BuildLog: View {
    @Environment(NexusStore.self) private var store
    let build: Workshop.Build
    @State private var log: [Projects.LogEntry]?
    @State private var text = ""
    @State private var kind = "progress"
    @FocusState private var typing: Bool
    /// photos to go with the line, not saved yet
    @State private var photos: [UIImage] = TestHooks.logPhotos
    @State private var saving = false

    private var ready: Bool { !saving && !(photos.isEmpty && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) }

    var body: some View {
        List(plain: true) {
            VStack(alignment: .leading, spacing: 8) {
                TextField("Log a step", text: $text, axis: .vertical).lineLimit(1...4).textFieldStyle(.kit).focused($typing).accessibilityIdentifier("build-log-box")
                if !photos.isEmpty { PhotosWaiting(photos: $photos) }
                HStack {
                    Picker("What kind of entry", selection: $kind) {
                        ForEach(["progress", "blocker", "idea", "decision"], id: \.self) { Text(Projects.kindName($0)).tag($0) }
                    }
                    .labelsHidden()
                    Spacer()
                    AddPhotos(photos: $photos)
                    Button("Log it", action: save).buttonStyle(KitButtonStyle(small: true))
                        .disabled(!ready)
                        .accessibilityIdentifier("build-log-save")
                }
            }
            .listRowSeparator(.hidden)
            if let log {
                if !Projects.photoStrip(log).isEmpty { LogPhotoStrip(log: log).listRowSeparator(.hidden) }
                if log.isEmpty { Text("Nothing logged yet.").font(.nx(.callout)).foregroundStyle(Kit.muted) }
                ForEach(log.prefix(30)) { l in ProjectLogRow(entry: l) }
            } else {
                LoadingNote(what: "Reading the log", rows: 3).bareRow()
            }
        }
        .listStyle(.plain)
        .task(id: store.snapshot.loadedAt) { await load() }
    }

    private func load() async {
        let folder = store.folder, at = build.folder
        log = await Task.detached(priority: .userInitiated) {
            Projects.log(folder: at, files: DataFolder.files(folder, in: at).map { $0.path }) { DataFolder.text(folder, $0) }
        }.value
    }

    private func save() {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines), waiting = photos
        guard ready else { return }
        saving = true
        Task {
            defer { saving = false }
            let id = build.id, kind = kind
            // upright and at most 2048 px, off the main thread: a camera's photo takes a moment
            let args = await Task.detached(priority: .userInitiated) {
                Projects.logArgs(project: id, kind: kind, text: words, photos: waiting.compactMap(NotebookEntrySheet.jpeg))
            }.value
            guard let args else { store.toast = .init(message: "Couldn’t read the photo. Take it again or choose another."); return }
            do {
                let r = try await store.workshop("projLog", args)
                text = ""
                photos = []
                // the keyboard stood over what was just logged
                typing = false
                store.reload()
                store.didWrite(listChanged: true)
                let undo = r["undo"]
                store.toast = .init(message: "Logged “\(r["title"]?.string ?? words)”", action: undo.map { u in
                    NexusStore.ToastAction(label: "Undo", testId: "toast-undo-log", run: {
                        Task { @MainActor in
                            _ = try? await store.workshop("projLog", [("undo", u)])
                            store.reload()
                            store.didWrite(listChanged: true)
                        }
                    })
                })
            } catch {
                store.toast = .init(message: NexusStore.words(error))
            }
        }
    }
}
