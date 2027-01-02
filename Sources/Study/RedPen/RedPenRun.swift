import SwiftUI
import NexusCore

/// One answer being marked or looked at (the shared backend's redPenMark, markedGet, markedFix; NexusCore RedPen). The backend saves
/// the marks itself, so closing the sheet while Claude marks loses nothing.
@MainActor @Observable
final class RedPenRun: Identifiable {
    let workstreamId: String
    private(set) var record: RedPen.Record?
    /// what it is doing ("Marking your answer"); nil: nothing
    private(set) var busy: String?
    private(set) var failed: String?
    /// the mark he pressed (its place in `record.points`)
    var picked: Int?
    /// said after the marks come or change (the board draws them again)
    @ObservationIgnored var changed: () -> Void = {}
    /// said when the marking failed, in words (`failed` has them too, for whoever still shows this)
    @ObservationIgnored var stopped: (String) -> Void = { _ in }

    init(_ workstreamId: String, record: RedPen.Record? = nil) {
        self.workstreamId = workstreamId
        self.record = record
    }

    nonisolated static func call(_ cmd: String, _ args: [(String, JSONValue)], folder: URL) async throws -> JSONValue {
        try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call(cmd, args, folder: folder) }.value
    }

    /// A job followed to its end, with how far it is.
    nonisolated static func job(_ cmd: String, _ args: [(String, JSONValue)], folder: URL, progress: @escaping @MainActor (JSONValue) -> Void = { _ in }) async throws -> JSONValue {
        BackendClaude.install()
        let up = try await call(cmd, args, folder: folder)
        guard let id = up["job"] else { return up }
        while true {
            try await Task.sleep(for: .milliseconds(700))
            let v = try await call("claudeJob", [("job", id)], folder: folder)
            if v["done"]?.bool == true { return v["value"] ?? .null }
            if let p = v["progress"] { await progress(p) }
        }
    }

    func mark(_ store: NexusStore, _ args: [(String, JSONValue)]) {
        guard busy == nil else { return }
        busy = "Marking your answer"; failed = nil; picked = nil
        let folder = store.folder
        Task { @MainActor in
            do {
                let v = try await Self.job("redPenMark", [("id", .string(workstreamId))] + args, folder: folder)
                guard let r = RedPen.Record(v) else { throw ClaudeError("Claude's marks could not be read. Try again.") }
                record = r
                wrote(store)
                busy = nil
                changed()
            } catch {
                let words = Self.words(error)
                busy = nil
                failed = words
                stopped(words)
            }
        }
    }

    func load(_ store: NexusStore, key: String) async {
        failed = nil
        do {
            let v = try await Self.call("markedGet", [("id", .string(workstreamId)), ("key", .string(key))], folder: store.folder)
            // (markedGet knows nothing of how often a slip came; the list counts them)
            let slip = record?.key == key ? record?.slip : nil
            guard var r = RedPen.Record(v) else { throw ClaudeError("That marked answer isn't there any more.") }
            r.slip = slip ?? r.slip
            if r.slip == nil, let tag = r.points.first(where: { !$0.right && !$0.slip.isEmpty })?.slip { r.slip = await times(store, tag) }
            record = r
        } catch { failed = Self.words(error) }
    }

    private func times(_ store: NexusStore, _ tag: String) async -> RedPen.Slip? {
        let v = try? await Self.call("markedList", [("id", .string(workstreamId)), ("slip", .string(tag)), ("limit", .number(1))], folder: store.folder)
        let all: [RedPen.Slip] = (v?["slips"]?.array ?? []).compactMap { RedPen.Slip($0) }
        return all.first { $0.tag == tag }
    }

    /// He changes one mark Claude got wrong.
    func fix(_ store: NexusStore, point: Int, got: Double) {
        guard let r = record, busy == nil, r.points.indices.contains(point), r.points[point].got != got else { return }
        record = r.changed(point: point, got: got)
        changed()
        Task { @MainActor in
            do {
                let v = try await Self.call("markedFix", [("id", .string(workstreamId)), ("key", .string(r.key)), ("point", .number(Double(point))), ("got", .number(got))], folder: store.folder)
                record?.slip = RedPen.Slip(v["slip"])
                wrote(store)
                store.offerUndo(v) { [weak self] in self?.undone(store) }
            } catch {
                record = r
                changed()
                failed = Self.words(error)
            }
        }
    }

    /// The bar's Undo put the mark back: read again.
    private func undone(_ store: NexusStore) {
        guard let key = record?.key else { return }
        Task { @MainActor in
            record?.slip = nil
            await load(store, key: key)
            BankLibrary.shared.refresh(workstreamId, store: store)
            changed()
        }
    }

    private func wrote(_ store: NexusStore) { Self.wrote(store, workstreamId, record.map { [$0] } ?? []) }

    /// Sync hears of the files an answer's marks touched, and the bank's pages read again.
    static func wrote(_ store: NexusStore, _ id: String, _ records: [RedPen.Record]) {
        guard let w = store.snapshot.workstreams[id] else { return }
        var files: [String] = [w.folder + "/" + BankLibrary.marksFile, NexusStore.actionsFile]
        for r in records {
            files.append(w.folder + "/study/marked/" + r.key + ".yaml")
            files += r.pages().map { w.folder + "/study/" + $0 }.filter { FileManager.default.fileExists(atPath: store.folder.appendingPathComponent($0).path) }
        }
        store.didWrite(touched: files)
        BankLibrary.shared.refresh(id, store: store)
    }

    static func words(_ e: Error) -> String { (e as? ClaudeError)?.message ?? "\(e)".capitalizedFirst }
}
