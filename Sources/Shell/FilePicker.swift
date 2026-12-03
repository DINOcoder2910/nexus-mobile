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
        present(types, multiple: multiple, done: done, tries: 0)
    }

    private static func present(_ types: [UTType], multiple: Bool, done: @escaping ([URL]) -> Void, tries: Int) {
        guard let top = topController() else { return }
        // a menu, sheet or alert still closing: presenting now gives the empty sheet, so wait for it (a second at most)
        if (top.isBeingDismissed || top.isBeingPresented || top.transitionCoordinator != nil), tries < 8 {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(150))
                present(types, multiple: multiple, done: done, tries: tries + 1)
            }
            return
        }
        let p = FilePicker()
        p.done = done
        current = p
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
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
