import Foundation
import NexusCore
import Observation

/// His own tools on this device (nexus backend mytools.rs through SharedBackend; the laptop's desktop/src/mytools/make.ts and known.ts):
/// the list, the calls a tool's page makes, and Claude making or changing one: write it, keep it, draw it once out of sight on his real
/// data, and when it stops there have Claude put it right before he sees it. Kept here, not in the screen, so it goes on while he is
/// elsewhere in Nexus.
@MainActor
@Observable
final class MyTools {
    static let shared = MyTools()

    struct Making: Equatable {
        /// the tool being changed, nil for a new one
        var of: String?
        var ask: String
        var since = Date()
        var step: String
        /// what stopped it
        var error: String?
        var going: Bool { error == nil }
    }

    private(set) var list: [MyTool] = []
    private(set) var loaded = false
    private(set) var problem: String?
    /// one more each time his data changed: the screens read again
    private(set) var version = 0
    private(set) var making: Making?
    /// the Your tools place while it is on screen: opens what was just made
    @ObservationIgnored var onMade: ((String) -> Void)?
    @ObservationIgnored private var run = 0
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    init() {
        // the backend is told what sync or another screen wrote, then the open tool draws again
        for name in [NexusStore.wrote, NexusStore.readAgain] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { n in
                let touched = n.userInfo?["touched"] as? [String]
                MainActor.assumeIsolated {
                    SharedBackend.shared.changed(touched)
                    MyTools.shared.version += 1
                }
            })
        }
    }

    // MARK: the backend

    nonisolated static func words(_ e: Error) -> String {
        if let f = e as? SharedBackend.Failure { return f.description }
        if let c = e as? ClaudeError { return c.message }
        return e.localizedDescription
    }

    nonisolated static func call(_ cmd: String, _ args: [(String, JSONValue)], folder: URL) async throws -> JSONValue {
        try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call(cmd, args, folder: folder) }.value
    }

    /// What a tool asked to read: only what it was made to (the backend checks its tool.json).
    nonisolated static func read(_ id: String, _ what: String, _ with: JSONValue, folder: URL) async -> Result<JSONValue, Error> {
        do { return .success(try await call("myToolRead", [("id", .string(id)), ("what", .string(what)), ("with", with)], folder: folder)) }
        catch { return .failure(error) }
    }

    func load(_ store: NexusStore) async {
        do {
            let v = try await Self.call("myTools", [], folder: store.folder)
            let got = (v["tools"]?.array ?? []).compactMap(MyTool.init)
            if got != list { list = got }
            problem = nil
        } catch { problem = Self.words(error) }
        loaded = true
    }

    /// A rename, a removal, an earlier version again: one action in History, said in the bar with Undo.
    @discardableResult
    func set(_ store: NexusStore, _ id: String, _ cmd: String, _ args: [(String, JSONValue)]) async -> Bool {
        do {
            let r = try await Self.call(cmd, [("id", .string(id))] + args, folder: store.folder)
            store.didWrite(touched: ["Tools/\(id)", NexusStore.actionsFile])
            store.offerUndo(r)
            return true
        } catch {
            store.toast = .init(message: Self.words(error))
            return false
        }
    }

    // MARK: Claude makes one

    /// he read what went wrong
    func clear() { if making?.going == false { making = nil } }

    func stop() {
        run += 1
        making = nil
        MyToolTurn.shared.stop()
    }

    /// Make a tool (`id` nil) or change one. `fix`: it stopped with this error, and is put right without counting as a new version.
    func make(_ store: NexusStore, of id: String?, ask: String, fix: (error: String, page: String)? = nil) {
        if making?.going == true {
            store.toast = .init(message: "Claude is still making a tool. It can do one at a time.")
            return
        }
        run += 1
        let mine = run
        making = Making(of: id, ask: ask, step: fix != nil ? "Claude is putting it right" : id == nil ? "Claude is working out your tool" : "Claude is working on your change")
        BackendClaude.install()
        Task { @MainActor in
            do {
                try await write(store, id, ask, fix, mine)
            } catch {
                if run == mine { making?.error = Self.words(error) }
            }
        }
    }

    private func step(_ words: String, _ mine: Int) { if run == mine, making?.step != words { making?.step = words } }

    private func write(_ store: NexusStore, _ id: String?, _ ask: String, _ fix: (error: String, page: String)?, _ mine: Int) async throws {
        let folder = store.folder
        var args: [(String, JSONValue)] = [("ask", .string(ask))]
        if let id { args.append(("id", .string(id))) }
        var first = args
        if let fix { first += [("page", .string(fix.page)), ("error", .string(fix.error))] }
        let draft = try await claude(first, folder, mine) { name in
            if fix != nil { return "Claude is putting it right" }
            if id == nil, let name { return "Claude is writing “\(name)”" }
            return "Claude is writing it"
        }
        guard run == mine else { return }
        var keep = args + [("draft", draft)]
        if fix != nil { keep.append(("quiet", .bool(true))) }
        let saved = try await Self.call("myToolSave", keep, folder: folder)
        guard let made = saved["id"]?.string else { throw SharedBackend.Failure(description: "that tool wasn't kept") }
        let name = saved["name"]?.string ?? "Your tool"
        store.didWrite(touched: ["Tools/\(made)", NexusStore.actionsFile])
        await load(store)
        step("Trying it on your data", mine)
        if let error = await MyToolTry.run(name: name, page: draft["page"]?.string ?? "", id: made, store: store), run == mine {
            // it is kept already: when this fails too, the tool opens and says itself that it stopped, with Fix it
            let was = JSONValue.object([("name", draft["name"] ?? .null), ("about", draft["about"] ?? .null)])
            let again: [(String, JSONValue)] = [("ask", .string(ask)), ("id", .string(made)), ("draft", was), ("page", draft["page"] ?? .null), ("error", .string(error))]
            if let better = try? await claude(again, folder, mine, says: { _ in "It stopped on your data. Claude is putting it right" }), run == mine {
                _ = try? await Self.call("myToolSave", [("id", .string(made)), ("draft", better), ("ask", .string(ask)), ("quiet", .bool(true))], folder: folder)
                store.didWrite(touched: ["Tools/\(made)", NexusStore.actionsFile])
            }
        }
        guard run == mine else { return }
        making = nil
        if id == nil {
            if let onMade { onMade(made); return }
            store.toast = .init(message: "Your tool “\(name)” is ready", action: .init(label: "Open", testId: "toast-mytool-open") {
                WindowRouter.shared.link = URL(string: "nexus://mytools/\(made)")
            })
        } else if fix == nil, let action = saved["action"]?["id"]?.string {
            store.toast = .init(message: "Changed “\(name)”", action: .init(label: "Undo", testId: "toast-undo-action") {
                Task { @MainActor in await store.undoAction(action) }
            })
        }
    }

    /// One turn of Claude (a job in the backend), saying how far it is while it goes.
    private func claude(_ args: [(String, JSONValue)], _ folder: URL, _ mine: Int, says: @escaping (String?) -> String) async throws -> JSONValue {
        MyToolTurn.shared.reset()
        let watch = Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(700))
                let h = MyToolTurn.shared.heard
                if h.any, !Task.isCancelled { step(says(h.name), mine) }
            }
        }
        defer { watch.cancel() }
        return try await SharedBackend.shared.job("myToolMake", args, folder: folder)
    }
}
