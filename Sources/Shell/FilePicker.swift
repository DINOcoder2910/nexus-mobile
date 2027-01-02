import UIKit
import UniformTypeIdentifiers

/// Choosing files from the Files app, for the SwiftUI screens (Drop, Files, Study's upload). SwiftUI's `.fileImporter` sometimes froze
/// the app or opened an empty black sheet on the iPad: asked from a menu or a sheet while it was still closing, or from a list that
/// redrew as it opened, and the picked files were then read on the main thread while iCloud fetched them. Here UIKit's own picker
/// opens from the topmost screen once nothing is mid-animation, and copies the files itself (`asCopy`, with its own progress) before
/// it answers, so the screen only ever gets local copies in the app's temporary folder.
@MainActor
final class FilePicker: NSObject, UIDocumentPickerDelegate {
    /// The picker open now (it is its own delegate's owner while it shows).
    private static var current: FilePicker?
    private var done: (([URL]) -> Void)?

    /// Opens the picker; `done` gets the local copies (none when cancelled), on the main thread.
    static func pick(_ types: [UTType], multiple: Bool = true, done: @escaping ([URL]) -> Void) {
        // -NexusTestPickFile (UI tests): no picker, a one-page PDF named "Picked paper" comes back as if chosen in Files, so a test
        // follows what each screen does with a picked file (the simulator's Files has nothing to pick); a sheet where sheets are asked for
        if ProcessInfo.processInfo.arguments.contains("-NexusTestPickFile") {
            let url = types.contains(.commaSeparatedText) ? testSheet() : testPDF()
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(300))
                done(url.map { [$0] } ?? [])
            }
            return
        }
        present(types, multiple: multiple, done: done, tries: 0)
    }

    /// A folder chosen in Files, where it is (iOS copies no folders): read it between `startAccessingSecurityScopedResource` and its
    /// stop. nil when cancelled.
    static func pickFolder(done: @escaping (URL?) -> Void) {
        present([.folder], multiple: false, copy: false, done: { done($0.first) }, tries: 0)
    }

    /// fourteen months of an invented tea shop's sales, as a CSV
    private static func testSheet() -> URL? {
        var text = "Month,Tea,Sales,Plan\n"
        for k in 0..<14 {
            let month = String(format: "%04d-%02d", 2025 + (8 + k) / 12, (8 + k) % 12 + 1)
            for (n, tea) in ["Assam", "Green", "Chai"].enumerated() {
                let plan: Int = 400_000 + n * 150_000 + k * 9_000
                let swing: Int = ((k * 7 + n * 5) % 9 - 4) * 11_000
                text += "\(month),\(tea),\(plan + swing),\(plan)\n"
            }
        }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("picked-" + UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("Tea shop.csv")
        return (try? Data(text.utf8).write(to: url)) != nil ? url : nil
    }

    private static func testPDF() -> URL? {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("picked-" + UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("Picked paper.pdf")
        let data = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 595, height: 842)).pdfData { c in
            c.beginPage()
            ("Picked paper: question 1" as NSString).draw(at: CGPoint(x: 72, y: 72), withAttributes: [.font: UIFont.systemFont(ofSize: 24)])
        }
        return (try? data.write(to: url)) != nil ? url : nil
    }

    private static func present(_ types: [UTType], multiple: Bool, copy: Bool = true, done: @escaping ([URL]) -> Void, tries: Int) {
        guard let top = topController() else { return }
        // a menu, sheet or alert still closing: presenting now gives the empty sheet, so wait for it (a second at most)
        if (top.isBeingDismissed || top.isBeingPresented || top.transitionCoordinator != nil), tries < 8 {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(150))
                present(types, multiple: multiple, copy: copy, done: done, tries: tries + 1)
            }
            return
        }
        let p = FilePicker()
        p.done = done
        current = p
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: copy)
        picker.allowsMultipleSelection = multiple
        picker.delegate = p
        top.present(picker, animated: true)
    }

    /// Files dragged in (from the Files app beside Nexus, or any app): the way in that doesn't need the picker, which on iPadOS 26
    /// sometimes opens with nothing in it (Apple's bug, forums 805004 and 838148). Each is copied to a temporary folder first, since
    /// a dragged file's URL lasts only for its callback; `done` gets the copies on the main thread. False when nothing came.
    nonisolated static func dropped(_ providers: [NSItemProvider], done: @escaping ([URL]) -> Void) -> Bool {
        guard !providers.isEmpty else { return false }
        let group = DispatchGroup()
        let lock = NSLock()
        var urls: [URL] = []
        for p in providers {
            let type = p.registeredTypeIdentifiers.first ?? UTType.data.identifier
            group.enter()
            p.loadFileRepresentation(forTypeIdentifier: type) { url, _ in
                defer { group.leave() }
                guard let url else { return }
                let fm = FileManager.default
                let dir = fm.temporaryDirectory.appendingPathComponent("dropped-" + UUID().uuidString, isDirectory: true)
                try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
                let to = dir.appendingPathComponent(url.lastPathComponent)
                guard (try? fm.copyItem(at: url, to: to)) != nil else { return }
                lock.lock()
                urls.append(to)
                lock.unlock()
            }
        }
        group.notify(queue: .main) { done(urls) }
        return true
    }

    /// Files pasted with a PasteButton (copied in the Files app: press and hold › Copy), the other way in with no picker: each PDF,
    /// picture or document written to a temporary folder under the name Files gave it. Words and links are left out.
    nonisolated static func pasted(_ providers: [NSItemProvider]) async -> [URL] {
        var out: [URL] = []
        for (k, p) in providers.enumerated() {
            guard let t = p.registeredContentTypes.first(where: { isPastedFile($0) }) else { continue }
            let data: Data? = await withCheckedContinuation { (c: CheckedContinuation<Data?, Never>) in
                _ = p.loadDataRepresentation(forTypeIdentifier: t.identifier) { d, _ in c.resume(returning: d) }
            }
            guard let data else { continue }
            let ext = t.preferredFilenameExtension ?? "dat"
            let given = (p.suggestedName ?? "").trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "/", with: "-")
            let stem = given.isEmpty ? "Pasted \(k + 1)" : given
            let name = (stem as NSString).pathExtension.isEmpty ? "\(stem).\(ext)" : stem
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pasted-" + UUID().uuidString, isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let to = dir.appendingPathComponent(name)
            if (try? data.write(to: to)) != nil { out.append(to) }
        }
        return out
    }

    /// a pasted file: a PDF, a picture or another document, never words or a link
    nonisolated static func isPastedFile(_ t: UTType) -> Bool {
        if t.conforms(to: .pdf) || t.conforms(to: .image) { return true }
        if t.conforms(to: .text) || t.conforms(to: .url) { return false }
        return t.conforms(to: .data) && t != .data
    }

    /// The screen on top: the key window's root, then whatever it presents (skipping one on its way out).
    static func topController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.first { $0.activationState == .foregroundActive }?.keyWindow ?? scenes.compactMap(\.keyWindow).first
        var top = window?.rootViewController
        while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
        return top
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { finish(urls) }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { finish([]) }

    private func finish(_ urls: [URL]) {
        let d = done
        done = nil
        if FilePicker.current === self { FilePicker.current = nil }
        d?(urls)
    }
}
