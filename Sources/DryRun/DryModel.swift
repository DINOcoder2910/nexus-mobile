import NexusCore
import SwiftUI
import WebKit

/// Where in the run he is. By itself, so ten times a second only what shows the time is drawn again.
@MainActor @Observable final class DryClock {
    var t = 0.0
    var playing = false
    var speed = 1.0
    var length = 0.0
}

/// A part to open a Dry run at: the build's page writes it as it goes there (WorkshopAsk is the way back).
@MainActor enum DryAsk { static var part: (build: String, part: String)? }

/// One open Dry run: the bench from the shared backend, and the page in the web view that draws it and does the sums (DryWeb). The page
/// holds what is being tried; only Keep and a changed setting are saved, each one change with one Undo, as on the laptop (useDry.ts).
@MainActor @Observable final class DryModel {
    @ObservationIgnored let id: String
    @ObservationIgnored let clock = DryClock()
    @ObservationIgnored weak var web: WKWebView?
    @ObservationIgnored var store: NexusStore?
    @ObservationIgnored private var ready = false
    @ObservationIgnored private var keepTrial = false
    @ObservationIgnored var dark = true

    private(set) var bench: DryRun.Bench?
    private(set) var problem: String?
    private(set) var result: DryRun.Result?
    /// the run without anything tried, for what a fix did away with
    private(set) var plain: DryRun.Result?
    private(set) var fail: String?
    private(set) var picked: DryRun.Picked?
    private(set) var kinds: [DryRun.Kind] = []
    private(set) var examples: [DryRun.Example] = []
    private(set) var broken: [DryRun.Broken] = []
    private(set) var brokenOf = 0
    private(set) var breaking = false
    private(set) var broke = false
    private(set) var choosing = false
    private(set) var busy = false
    /// the line of the picture he chose
    var track: String?

    init(id: String) { self.id = id }

    var there: Bool { bench?.parts.isEmpty == false }
    var shown: DryRun.Track? { result?.tracks.first { $0.id == track } ?? result?.track }
    /// presses made while it played, not saved
    var acts: Int { result?.acts.count ?? 0 }

    // MARK: the bench

    func load(_ store: NexusStore) async {
        self.store = store
        let id = id, folder = store.folder
        do {
            let b = try await Task.detached(priority: .userInitiated) { () -> DryRun.Bench? in
                let v = try SharedBackend.shared.call("benchGet", [("id", .string(id))], folder: folder)
                return DryRun.bench(v).map { DryRun.withCopy($0, root: folder) }
            }.value
            guard let b else { problem = "The bench's answer could not be read."; return }
            // a run noted in the file changes nothing of what was found
            let same = bench.map { $0.raw.text == b.raw.text && $0.files == b.files } ?? false
            if b != bench { bench = b }
            if !same { forget() }
            problem = nil
            tell()
        } catch {
            let words = NexusStore.words(error)
            problem = words.hasPrefix("unknown command") ? "This version of the app is older than Dry run. Update it, and it opens here." : words
        }
    }

    /// what was found to go wrong is about the bench as it was
    private func forget() {
        broken = []
        brokenOf = 0
        broke = false
        breaking = false
        if bench?.parts.isEmpty != false || bench?.files.isEmpty != false { result = nil; plain = nil }
    }

    private func tell() {
        guard ready, let bench else { return }
        send(DryRun.load(bench, dark: dark, keepTrial: keepTrial, edits: !Device.isPhone))
        keepTrial = false
        if let ask = DryAsk.part, ask.build == id {
            DryAsk.part = nil
            if let p = bench.parts.first(where: { $0.row == ask.part }) { pick(part: p.id) }
        }
    }

    /// Changes to the bench: written, told to sync, with Undo; the store's own reading again brings them to the page.
    @discardableResult
    func save(_ ops: [JSONValue], keepTrial: Bool = false) async -> Bool {
        guard let store, let file = bench?.file, !ops.isEmpty else { return false }
        self.keepTrial = keepTrial
        let done = await store.changeBuild("benchDo", [("id", .string(id)), ("ops", .array(ops))], file: file)
        if done { await load(store) }
        return done
    }

    func keep() {
        guard let result else { return }
        Task { await save(DryRun.kept(result)) }
    }

    /// A part's number: saved, or part of what is tried when the part is only there.
    func set(_ part: String, _ key: String, _ value: JSONValue) {
        let op = DryRun.set(part, key, value)
        if bench?.parts.contains(where: { $0.id == part }) == true {
            Task { await save([op], keepTrial: result?.trial != nil) }
        } else {
            send("also", [("ops", .array([op]))])
        }
    }

    // MARK: to the page

    func send(_ what: String, _ more: [(String, JSONValue)] = []) { send(.object([("do", .string(what))] + more)) }
    private func send(_ m: JSONValue) { web?.evaluateJavaScript("window.__dry && __dry(\(m.text))", completionHandler: nil) }

    func run() { fail = nil; send("run") }
    func toggle() { send("toggle") }
    func seek(_ t: Double) { clock.t = t; send("seek", [("t", .number(t))]) }
    func speed(_ x: Double) { send("speed", [("x", .number(x))]) }
    func attempt(_ t: DryRun.Trial?) { send("try", [("trial", t?.json ?? .null)]) }
    func choose(_ on: Bool) { choosing = on; send("choose", [("on", .bool(on))]) }
    func pull(_ wire: String) { send("pull", [("wire", .string(wire))]) }
    func about(_ on: [String]) { send("about", [("on", .array(on.map { .string($0) }))]) }
    func pick(part: String) { send("pick", [("part", .string(part))]) }
    func pick(wire: String) { send("pick", [("wire", .string(wire))]) }
    func unpick() { if picked != nil { picked = nil; send("pick") } }
    func dropActs() { send("dropActs") }
    func add(_ kind: String) { send("add", [("kind", .string(kind))]) }
    func act(_ part: String, _ a: DryRun.Act, _ phase: String, _ value: JSONValue? = nil) {
        send("act", [("part", .string(part)), ("key", .string(a.key)), ("phase", .string(phase))] + (value.map { [("value", $0)] } ?? []))
    }
    func breakAll() {
        broken = []
        brokenOf = 0
        broke = false
        breaking = true
        send("breaks")
    }
    func example(_ key: String) { busy = true; send("example", [("key", .string(key))]) }
    func theme(dark: Bool) {
        guard dark != self.dark else { return }
        self.dark = dark
        send("theme", [("theme", .string(dark ? "dark" : "light"))])
    }

    // MARK: from the page

    func heard(_ m: DryRun.Said) {
        switch m {
        case .ready(let k, let e):
            kinds = k
            examples = e
            ready = true
            tell()
        case .result(let r):
            fail = nil
            result = r
            if r.trial == nil && r.acts.isEmpty { plain = r }
            if r.pressed && r.trial == nil && r.acts.isEmpty { note(r) }
        case .time(let t, let playing, let speed, let length):
            clock.t = t
            if clock.playing != playing { clock.playing = playing }
            if clock.speed != speed { clock.speed = speed }
            if clock.length != length { clock.length = length }
        case .picked(let p): picked = p
        case .chose: choosing = false
        case .broken(let b, _, let of):
            guard breaking else { return }
            broken.append(b)
            brokenOf = of
        case .brokeAll(let of):
            brokenOf = of
            breaking = false
            broke = true
        case .edit(let ops): Task { await save(ops.array ?? []) }
        case .example(let stem, let sources, let ops): Task { await put(stem, sources, ops) }
        case .error(let words, let at):
            if at == "breaks" { breaking = false; broke = true }
            busy = false
            fail = words
        }
    }

    /// The web view's process was ended (iOS does that when memory is short): the page is read again and told where it stood.
    func lost() { ready = false; breaking = false; web?.reload() }

    /// The run he pressed is kept beside the bench, for the build's page and the laptop.
    private func note(_ r: DryRun.Result) {
        guard let store, let b = bench else { return }
        Task {
            guard (try? await store.workshop("benchRan", [("id", .string(id)), ("run", r.note(hash: b.hash))])) != nil else { return }
            store.reload()
            store.didWrite(touched: [b.file])
        }
    }

    /// An example's sketch in a folder of its own, as Arduino wants it (one started before keeps his changes), and its parts on the bench.
    private func put(_ stem: String, _ sources: [DryRun.Source], _ ops: JSONValue) async {
        defer { busy = false }
        guard let store, let b = bench, let first = sources.first else { return }
        let dir = "\(b.folder)/code/\(stem)", root = store.folder
        do {
            let made = try await Task.detached(priority: .userInitiated) { () -> [String] in
                let fm = FileManager.default, at = root.appendingPathComponent(dir, isDirectory: true)
                guard !fm.fileExists(atPath: at.appendingPathComponent(first.name).path) else { return [] }
                try fm.createDirectory(at: at, withIntermediateDirectories: true)
                for s in sources { try s.text.write(to: at.appendingPathComponent(s.name), atomically: true, encoding: .utf8) }
                return sources.map { dir + "/" + $0.name }
            }.value
            if !made.isEmpty { store.didWrite(listChanged: true, touched: made); SharedBackend.shared.changed(made) }
            await save(DryRun.example(ops, path: dir + "/" + first.name))
        } catch {
            store.toast = .init(message: "The example could not be put here: \(error.localizedDescription)")
        }
    }

    // MARK: with the rest of Nexus

    func makeTask(_ f: DryRun.Finding) {
        guard let store, let b = bench else { return }
        let title = f.fix?.text ?? f.title
        guard store.add(title: title, workstream: id) != nil else { return }
        if store.toast == nil { store.toast = .init(message: "“\(title)” is a task of \(b.name)") }
    }

    func log(_ f: DryRun.Finding?) {
        guard let store, let r = result else { return }
        let words = "Dry run: " + (f.map { $0.title + ". " + $0.words } ?? r.title + ".")
        guard let args = Projects.logArgs(project: id, kind: f?.level == .bad ? "blocker" : "progress", text: words, photos: []) else { return }
        Task {
            do {
                let a = try await store.workshop("projLog", args)
                store.reload()
                store.didWrite(listChanged: true)
                let undo = a["undo"]
                store.toast = .init(message: "Noted in the project’s log", action: undo.map { u in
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

    func askClaude(_ f: DryRun.Finding? = nil) {
        guard let b = bench else { return }
        let about = f.map { "the Dry run says: \($0.title). \($0.words) " } ?? ""
        ClaudeChatSession.open(looking: "the Dry run of \(b.name) (\(b.file), its sketch \(b.code ?? "not chosen yet"))", draft: "On the Dry run of my build “\(b.name)” (\(b.folder)/build): \(about)")
    }
    func askToWire() {
        guard let b = bench else { return }
        let sketch = b.code.map { " (\($0))" } ?? ""
        let draft = "Wire up the Dry run bench of my build “\(b.name)” (\(b.folder)/build). Read the build’s plan, its parts list and its sketch\(sketch) first. Then put the board, the parts and every wire on the bench, with what should happen, and run it to see whether it works. Tell me what you assumed."
        ClaudeChatSession.open(looking: "the Dry run of \(b.name) (\(b.file))", draft: draft)
    }
}
