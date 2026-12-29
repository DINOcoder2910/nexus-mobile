import SwiftUI
import NexusCore

// The print queue, one for the whole app (Dec 28 2026; the laptop's desktop/src/printer/PrintQueue.tsx; the rules: NexusCore Printer):
// the Workshop's printer part (PrinterPart.swift) and the printer's own page (PrinterScreen.swift) show these rows. A row is the print,
// what it is for and its filament; its number ticks it, its grip moves it, the rest is in its menu. Nexus never starts a print.

/// The queue and what the printer does now, read again from the data folder every few seconds while a screen shows them.
@MainActor @Observable final class PrintQueueModel {
    private(set) var queue: Printer.Queue?
    private(set) var now: Printer.Now?
    private(set) var trouble = ""
    private(set) var problem: String?
    /// the files as they were when the queue was last asked for
    @ObservationIgnored private var seen = ""
    @ObservationIgnored private var writing = false

    nonisolated static let file = "printer/queue.yaml"

    /// what prints now; a report too old to go by isn't one
    var live: Printer.Now? { now.flatMap { $0.busy && !Printer.stale($0, at: Date()) ? $0 : nil } }
    var running: Printer.Queued? { queue?.running(live) }
    var waiting: [Printer.Queued] { queue?.waiting(without: running?.id) ?? [] }

    /// `always`: ask for the queue even when its files look the same (a finished print is in another file)
    func read(_ store: NexusStore, always: Bool = false) async {
        guard !writing else { return }
        let root = store.folder
        let files = await Task.detached(priority: .utility) { () -> (now: Printer.Now?, spot: Bool, stamp: String) in
            let text = try? Data(contentsOf: root.appendingPathComponent("printer/settings.json"))
            let stamps = [Self.file, "printer/now.json"].map { (rel: String) -> String in
                let at = try? FileManager.default.attributesOfItem(atPath: root.appendingPathComponent(rel).path)[.modificationDate] as? Date
                return "\(at?.timeIntervalSince1970 ?? 0)"
            }
            return (Printer.now(root: root), Printer.spotOn(text.map { String(decoding: $0, as: UTF8.self) }), stamps.joined(separator: " "))
        }.value
        if files.now != now { now = files.now }
        let wrong = Printer.trouble(files.now, spot: files.spot)
        if wrong != trouble { trouble = wrong }
        guard always || files.stamp != seen else { return }
        do {
            let q = Printer.queue(try await store.workshop("printer", [("glance", .bool(true))]))
            guard !writing else { return }
            seen = files.stamp
            if q != queue { queue = q }
            problem = nil
        } catch {
            problem = NexusStore.words(error)
        }
    }

    /// reads until the screen goes
    func watch(_ store: NexusStore) async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(5))
            if Task.isCancelled { return }
            await read(store)
        }
    }

    @discardableResult
    private func write(_ store: NexusStore, _ cmd: String, _ args: [(String, JSONValue)]) async -> Bool {
        writing = true
        let ok = await store.changeBuild(cmd, args, file: Self.file)
        writing = false
        await read(store, always: true)
        return ok
    }

    func add(_ store: NexusStore, _ args: [(String, JSONValue)]) async -> Bool { await write(store, "printerQueueAdd", args) }

    func tick(_ store: NexusStore, _ q: Printer.Queued) {
        let done = !q.over
        Task {
            guard await write(store, "printerQueueEdit", [("id", .string(q.id)), ("done", .bool(done))]) else { return }
            offer(store, done ? "\(q.name) is printed" : "\(q.name) waits again") {
                Task { await self.write(store, "printerQueueEdit", [("id", .string(q.id)), ("done", .bool(!done))]) }
            }
        }
    }

    func move(_ store: NexusStore, _ id: String, to: Int) {
        // (shown at once: a dropped row never springs back while the file is written)
        queue = queue?.moved(id, to: to)
        Task { await write(store, "printerQueueMove", [("id", .string(id)), ("to", .number(Double(to)))]) }
    }

    func remove(_ store: NexusStore, _ q: Printer.Queued) {
        let at = queue?.ids.firstIndex(of: q.id) ?? 0
        Task {
            guard await write(store, "printerQueueEdit", [("id", .string(q.id)), ("remove", .bool(true))]) else { return }
            offer(store, "\(q.name) is off the list") { Task { await self.putBack(store, q, at: at) } }
        }
    }

    /// the queue's commands keep no Undo of their own: the print is added again, where it stood
    private func putBack(_ store: NexusStore, _ q: Printer.Queued, at: Int) async {
        let args: [(String, JSONValue)] = [("name", .string(q.name)), ("project", .string(q.project)), ("part", .string(q.part)),
                                           ("material", .string(q.material)), ("note", .string(q.note)), ("link", .string(q.link))]
        let before = Set(queue?.ids ?? [])
        guard await write(store, "printerQueueAdd", args), let new = queue?.ids.last(where: { !before.contains($0) }) else { return }
        await write(store, "printerQueueMove", [("id", .string(new)), ("to", .number(Double(at)))])
        if !q.done.isEmpty { await write(store, "printerQueueEdit", [("id", .string(new)), ("done", .bool(true))]) }
    }

    private func offer(_ store: NexusStore, _ words: String, undo: @escaping @MainActor () -> Void) {
        store.toast = .init(message: words, action: NexusStore.ToastAction(label: "Undo", testId: "toast-undo-action", run: undo))
    }
}

struct PrintQueueList: View {
    let model: PrintQueueModel
    /// nil: no way to a project's page from here
    var go: ((Screen) -> Void)?
    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    @State private var all = false
    @State private var heights: [String: CGFloat] = [:]
    @GestureState private var drag: Drag?

    private struct Drag: Equatable { var id: String; var by: CGFloat }

    var body: some View {
        let wait = model.waiting, done = model.queue?.done ?? []
        VStack(alignment: .leading, spacing: 0) {
            if !wait.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(wait.enumerated()), id: \.element.id) { i, q in
                        waitingRow(q, i, wait)
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("printer-q-rows")
            }
            if !done.isEmpty {
                Button { withAnimation(Kit.snap) { all.toggle() } } label: {
                    HStack(spacing: 6) {
                        Text("\(done.count) printed")
                        Image(systemName: all ? "chevron.up" : "chevron.down").imageScale(.small)
                    }
                    .font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                    .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("printer-q-printed")
                if all {
                    ForEach(done) { q in
                        PrintQueueRow(q: q, number: nil, model: model, go: go, earlier: nil, later: nil) { EmptyView() }
                    }
                }
            }
        }
    }

    private func waitingRow(_ q: Printer.Queued, _ i: Int, _ wait: [Printer.Queued]) -> some View {
        let shift = offset(i, wait), held = drag?.id == q.id
        let up: (() -> Void)? = i > 0 ? { place(q.id, at: wait[i - 1].id) } : nil
        let down: (() -> Void)? = i + 1 < wait.count ? { place(q.id, at: wait[i + 1].id) } : nil
        return PrintQueueRow(q: q, number: i + (model.live == nil ? 1 : 2), model: model, go: go, earlier: up, later: down) {
            Image(systemName: "line.3.horizontal")
                .font(.nx(.footnote)).foregroundStyle(Kit.faint)
                .frame(width: 44, height: 44).contentShape(Rectangle())
                .highPriorityGesture(dragging(q.id, wait))
                .accessibilityHidden(true)
        }
        .overlay(alignment: .top) { if i > 0 && !held { Rectangle().fill(Kit.line).frame(height: 1) } }
        .background {
            if held { RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous).fill(Kit.hover) }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { heights[q.id] = $0 }
        .offset(y: shift)
        // (the held row follows the finger; at the drop the rows already stand where they were shown)
        .animation(drag == nil || held ? nil : Kit.snap, value: shift)
        .zIndex(held ? 1 : 0)
    }

    private func sizes(_ wait: [Printer.Queued]) -> [Double] { wait.map { Double(heights[$0.id] ?? space.row2) } }

    private func offset(_ i: Int, _ wait: [Printer.Queued]) -> CGFloat {
        guard let drag, let from = wait.firstIndex(where: { $0.id == drag.id }) else { return 0 }
        if i == from { return drag.by }
        let tall = sizes(wait)
        let to = Printer.dropRow(from: from, by: Double(drag.by), heights: tall)
        if i > from && i <= to { return -CGFloat(tall[from]) }
        if i < from && i >= to { return CGFloat(tall[from]) }
        return 0
    }

    private func dragging(_ id: String, _ wait: [Printer.Queued]) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .global)
            .updating($drag) { v, state, _ in state = Drag(id: id, by: v.translation.height) }
            .onEnded { v in
                guard let from = wait.firstIndex(where: { $0.id == id }) else { return }
                let to = Printer.dropRow(from: from, by: Double(v.translation.height), heights: sizes(wait))
                if to != from { place(id, at: wait[to].id) }
            }
    }

    /// moves a print to where another stands now, in the whole queue
    private func place(_ id: String, at other: String) {
        guard let q = model.queue, let to = q.ids.firstIndex(of: other), let m = Printer.movedTo(q.ids, q.moved(id, to: to).ids) else { return }
        model.move(store, m.id, to: m.to)
    }
}

private struct PrintQueueRow<Grip: View>: View {
    let q: Printer.Queued
    /// nil: it is printed
    let number: Int?
    let model: PrintQueueModel
    let go: ((Screen) -> Void)?
    let earlier: (() -> Void)?
    let later: (() -> Void)?
    @ViewBuilder let grip: () -> Grip
    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    @Environment(\.openURL) private var openURL
    @Environment(\.horizontalSizeClass) private var across

    /// a print the printer itself finished can't be put back by hand
    private var canTick: Bool { number != nil || !q.done.isEmpty }
    private var slim: Bool { Device.isPhone || across == .compact }

    private var line: String {
        guard number == nil else { return q.line }
        let day = "printed " + Days.past(q.overDay, today: store.today)
        return q.line.isEmpty ? day : q.line + ", " + day
    }

    var body: some View {
        HStack(spacing: 4) {
            Button { model.tick(store, q) } label: {
                Group {
                    if let number { Text("\(number)").monospacedDigit() } else { Image(systemName: "checkmark") }
                }
                .font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                .frame(width: 32, height: 32)
                .overlay { if number != nil { Circle().strokeBorder(Kit.line) } }
                .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canTick)
            .accessibilityLabel(number == nil ? "\(q.name): not printed yet" : "\(q.name): printed")
            .accessibilityIdentifier("printer-q-tick-\(q.id)")
            words
            if !slim { chip }
            Menu { actions } label: {
                Image(systemName: "ellipsis").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("More for \(q.name)")
            .accessibilityIdentifier("printer-q-more-\(q.id)")
            grip()
        }
        .frame(minHeight: space.row2)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("printer-q-\(q.id)")
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(q.name).font(.nx(.body)).foregroundStyle(number == nil ? Kit.muted : Kit.ink).lineLimit(2)
                .accessibilityIdentifier("printer-q-name-\(q.id)")
            if !line.isEmpty { Text(line).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(2) }
            if slim { chip }
        }
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .contextMenu { actions }
    }

    @ViewBuilder private var chip: some View {
        if q.needsLoad && number != nil && !q.material.isEmpty { Chip(text: "Load \(q.material)", color: Theme.soon) }
    }

    @ViewBuilder private var actions: some View {
        if canTick {
            Button { model.tick(store, q) } label: { Label(number == nil ? "Not printed yet" : "Printed", systemImage: number == nil ? "arrow.uturn.backward" : "checkmark") }
        }
        if let earlier { Button(action: earlier) { Label("Earlier", systemImage: "chevron.up") } }
        if let later { Button(action: later) { Label("Later", systemImage: "chevron.down") } }
        if let url = URL(string: q.link), !q.link.isEmpty {
            Button { openURL(url) } label: { Label("Open the model", systemImage: "link") }
        }
        if let go, !q.project.isEmpty {
            Button { go(.subject(q.project)) } label: { Label("Open \(q.projectName)", systemImage: "folder") }
        }
        Button(role: .destructive) { model.remove(store, q) } label: { Label("Take it off the list", systemImage: "xmark") }
    }
}

/// What to print next: its name is enough.
struct QueuePrintSheet: View {
    let model: PrintQueueModel
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var project = ""
    @State private var part = ""
    @State private var material = ""
    @State private var note = ""
    @State private var link = ""
    @State private var parts: [Workshop.Part] = []
    @State private var saving = false
    @FocusState private var typing: Bool

    private var ready: Bool { !saving && !name.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("What to print", text: $name).focused($typing).accessibilityIdentifier("printer-q-name")
                    Picker("For", selection: $project) {
                        Text("Not for a project").tag("")
                        ForEach(model.queue?.projects ?? []) { p in Text(p.name).tag(p.id) }
                    }
                    .accessibilityIdentifier("printer-q-project")
                    if !parts.isEmpty {
                        Picker("Part", selection: $part) {
                            Text("No part").tag("")
                            ForEach(parts) { p in Text(p.name).tag(p.id) }
                        }
                        .accessibilityIdentifier("printer-q-part")
                    }
                    TextField("Filament (PETG, PLA…)", text: $material).autocorrectionDisabled().accessibilityIdentifier("printer-q-material")
                    WrittenField(text: $note, placeholder: "Settings, a note…", id: "printer-q-note")
                    TextField("Link to the model", text: $link).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                }
            }
            .navigationTitle("Queue a print")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { add() }.disabled(!ready).accessibilityIdentifier("printer-q-add")
                }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear { typing = true }
        .task(id: project) { await readParts() }
        .onChange(of: part) { _, id in
            guard let p = parts.first(where: { $0.id == id }) else { return }
            if name.isEmpty { name = p.name }
            if material.isEmpty { material = p.material }
        }
    }

    /// the project's parts, when it has a page in the Workshop
    private func readParts() async {
        part = ""
        parts = []
        guard !project.isEmpty, let v = try? await store.workshop("workshopGet", [("id", .string(project))]), !Task.isCancelled else { return }
        parts = (Workshop.build(v)?.parts ?? []).filter { $0.how == .print }
    }

    private func add() {
        saving = true
        let args: [(String, JSONValue)] = [("name", .string(name)), ("project", .string(project)), ("part", .string(part)),
                                           ("material", .string(material)), ("note", .string(note)), ("link", .string(link))]
        Task {
            // (it stays open with his words when it could not be written)
            if await model.add(store, args) { dismiss() } else { saving = false }
        }
    }
}
