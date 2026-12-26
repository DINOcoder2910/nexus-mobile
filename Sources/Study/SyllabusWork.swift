import SwiftUI
import NexusCore

/// The syllabus being read or checked (Sources/Study/SyllabusView.swift): kept here, so leaving the page loses nothing. Claude reads it
/// through the app's own way to Claude (BackendClaude), the shared backend does the rest: `syllabusRead` (a job), `syllabusMake`.
/// Nothing is written before Make the course.
@MainActor @Observable
final class SyllabusWork {
    static let shared = SyllabusWork()

    struct Source { var name = ""; var data = Data(); var text = "" }
    struct Same: Identifiable { let id: String; let name: String }

    private(set) var source: Source?
    private(set) var since: Date?
    private(set) var same: [Same] = []
    var form: SyllabusForm?
    var problem: String?
    private(set) var making = false
    @ObservationIgnored private var job: JSONValue?
    @ObservationIgnored private var run = 0
    @ObservationIgnored private var root: URL?

    var reading: Bool { since != nil }
    var readingName: String { source?.name.isEmpty == false ? source!.name : "the text" }

    func read(_ s: Source, folder: URL) {
        stop()
        run += 1
        let mine = run
        root = folder
        source = s; form = nil; same = []; problem = nil; since = Date()
        BackendClaude.install()
        let args: [(String, JSONValue)] = s.text.isEmpty ? [("name", .string(s.name)), ("data", .string(s.data.base64EncodedString()))] : [("text", .string(s.text))]
        Task {
            do {
                let up = try await Self.call("syllabusRead", args, folder)
                guard let id = up["job"] else { throw SharedBackend.Failure(description: "Claude couldn't be asked just now.") }
                guard mine == run else { _ = try? await Self.call("syllabusStop", [("job", id)], folder); return }
                job = id
                while true {
                    let v = try await Self.call("claudeJob", [("job", id)], folder)
                    guard mine == run else { return }
                    if v["done"]?.bool == true {
                        form = SyllabusForm(v["value"]?["form"] ?? .null)
                        same = (v["value"]?["same"]?.array ?? []).map { Same(id: CourseMarks.text($0["id"]), name: CourseMarks.text($0["name"])) }
                        break
                    }
                    try await Task.sleep(for: .milliseconds(700))
                }
            } catch { if mine == run { problem = NexusStore.words(error) } }
            if mine == run { since = nil; job = nil }
        }
    }

    func again(folder: URL) { if let source { read(source, folder: folder) } }

    func stop() {
        run += 1
        if let job, let root { Task { _ = try? await Self.call("syllabusStop", [("job", job)], root) } }
        job = nil; since = nil
    }

    func clear() { stop(); source = nil; form = nil; same = []; problem = nil }

    /// The course written: its subject's id, or nil with the reason in `problem`. Undo moves its folder to this device's bin and brings
    /// the page back as it was.
    func make(_ store: NexusStore) async -> String? {
        guard let f = form, !making else { return nil }
        making = true
        defer { making = false }
        problem = nil
        let kept = source, was = same
        var args: [(String, JSONValue)] = [("form", f.toMake)]
        if let kept, kept.text.isEmpty { args += [("name", .string(kept.name)), ("data", .string(kept.data.base64EncodedString()))] }
        do {
            let r = try await Self.call("syllabusMake", args, store.folder)
            guard let id = r["id"]?.string, let folder = r["folder"]?.string, !folder.isEmpty else { throw SharedBackend.Failure(description: "The course was not made.") }
            clear()
            store.didWrite(listChanged: true)
            store.reload()
            StudyLibrary.shared.load(store)
            let said = SyllabusForm.made(CourseMarks.text(r["name"]), tasks: Int(r["tasks"]?.number ?? 0), exams: Int(r["exams"]?.number ?? 0))
            store.toast = .init(message: said, action: .init(label: "Undo", testId: "toast-undo-action", run: { [self] in
                guard Self.bin(folder, store) else { return }
                source = kept; form = f; same = was
                if let u = URL(string: "nexus://syllabus") { UIApplication.shared.open(u) }
            }))
            return id
        } catch {
            problem = NexusStore.words(error)
            return nil
        }
    }

    /// The course's folder to this device's bin (.trash/<time>/<path>), as Files' Delete does: the backend has no Recycle Bin here.
    private static func bin(_ rel: String, _ store: NexusStore) -> Bool {
        let stamp = Date().formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false)).replacingOccurrences(of: ":", with: "")
        let to = store.folder.appendingPathComponent(".trash/\(stamp)", isDirectory: true).appendingPathComponent(rel)
        do {
            try FileManager.default.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: store.folder.appendingPathComponent(rel), to: to)
        } catch {
            store.problem = "Couldn't undo it: \(error.localizedDescription)"
            return false
        }
        SharedBackend.shared.changed(nil)
        store.didWrite(listChanged: true, touched: [rel])
        store.reload()
        StudyLibrary.shared.load(store)
        return true
    }

    private static func call(_ cmd: String, _ args: [(String, JSONValue)], _ folder: URL) async throws -> JSONValue {
        try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call(cmd, args, folder: folder) }.value
    }
}
