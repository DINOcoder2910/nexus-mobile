import SwiftUI
import UIKit
import ImageIO
import NexusCore

/// A project's test log on the page (TestLogSection) and in its sheets: what the shared backend answers for `trials` and
/// `trialGet`, read again after each change. The counting is the backend's, so every device says the same numbers.
@MainActor @Observable
final class TestLogModel {
    /// The project's tests, the latest tried first; nil while they are read, or on a core without the commands (nothing shows).
    var tests: [TestLog.Summary]?
    var detail: TestLog.Detail?
    /// the test he picked from the title's menu (nil: the latest tried)
    var picked: String?
    @ObservationIgnored private var asked = 0
    @ObservationIgnored private var before: Task<Void, Never>?
    @ObservationIgnored private(set) var project = ""

    func load(_ store: NexusStore, project: String) async {
        self.project = project
        await load(store)
    }

    func load(_ store: NexusStore) async {
        let folder = store.folder, project = self.project, want = picked
        asked += 1
        let mine = asked
        let got = await Task.detached(priority: .userInitiated) { () -> ([TestLog.Summary], TestLog.Detail?)? in
            guard let v = try? SharedBackend.shared.call("trials", [("id", .string(project))], folder: folder),
                  let tests = TestLog.summaries(v) else { return nil }
            guard let test = tests.first(where: { $0.test == want }) ?? tests.first else { return (tests, nil) }
            let d = try? SharedBackend.shared.call("trialGet", [("id", .string(project)), ("test", .string(test.test))], folder: folder)
            return (tests, d.flatMap(TestLog.detail))
        }.value
        guard mine == asked else { return } // a later read is on its way
        tests = got?.0
        detail = got?.1
        // a pick stays on the test it started with, whichever was tried last
        if picked == nil { picked = detail?.test }
    }

    /// One change, after the ones before it (taps come faster than files are written), told to sync. `args` go after the project's
    /// id and the open test.
    @discardableResult
    func send(_ cmd: String, _ args: [(String, JSONValue)], store: NexusStore, photos: Bool = false) async throws -> JSONValue {
        var all: [(String, JSONValue)] = [("id", .string(project))]
        if let t = detail?.test { all.append(("test", .string(t))) }
        return try await run(cmd, all + args, store: store, touched: photos ? nil : detail?.path)
    }

    /// A command with all its arguments; `touched` the one file it writes besides Actions (nil: anything may have changed).
    @discardableResult
    func run(_ cmd: String, _ args: [(String, JSONValue)], store: NexusStore, touched: String? = nil) async throws -> JSONValue {
        let folder = store.folder, last = before
        let job = Task.detached(priority: .userInitiated) { () throws -> JSONValue in
            await last?.value
            return try SharedBackend.shared.call(cmd, args, folder: folder)
        }
        before = Task { _ = try? await job.value }
        let v = try await job.value
        store.didWrite(touched: touched.map { [$0, NexusStore.actionsFile] })
        return v
    }

    /// The window's bar for one or more logged changes: `words`, with one Undo for them all.
    func offerUndo(_ answers: [JSONValue], words: String? = nil, store: NexusStore) {
        let ids = answers.compactMap { $0["action"]?["id"]?.string }
        guard let last = answers.last?["action"]?["words"]?.string, !ids.isEmpty else { return }
        store.toast = NexusStore.Toast(message: words ?? last, action: NexusStore.ToastAction(label: "Undo", testId: "toast-undo-action", run: { [weak self] in
            Task { @MainActor in
                for id in ids.reversed() { await store.undoAction(id) }
                await self?.load(store)
            }
        }))
    }

    static func words(_ error: Error) -> String { (error as? SharedBackend.Failure)?.description ?? error.localizedDescription }
}

/// Photos for a try: whatever the camera or the library gives (HEIC too) as an upright JPEG, at most 2400 px on its long side.
enum TestLogPhotos {
    nonisolated static func jpeg(_ img: UIImage, most: CGFloat = 2400) -> Data? {
        let w: CGFloat = img.size.width * img.scale, h: CGFloat = img.size.height * img.scale
        let side: CGFloat = Swift.max(w, h)
        guard side > 0 else { return nil }
        let k: CGFloat = side > most ? most / side : 1
        let size = CGSize(width: (w * k).rounded(), height: (h * k).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let out = UIGraphicsImageRenderer(size: size, format: format).image { _ in img.draw(in: CGRect(origin: .zero, size: size)) }
        return out.jpegData(compressionQuality: 0.82)
    }

    /// A small picture of a file, read without opening the whole photo.
    nonisolated static func thumbnail(_ url: URL, side: CGFloat) -> UIImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let o: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                  kCGImageSourceThumbnailMaxPixelSize: Int(side)]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, o as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }
}
