import Foundation
#if canImport(PDFKit)
import PDFKit
#endif

extension IA {
    /// Its LaTeX project; nil when it has none, or this build's core can't read one yet. It reads every file of the draft, so call it
    /// off the main thread.
    public static func latex(_ root: URL, _ w: Workstream) -> Latex? {
        let at = root.appendingPathComponent(w.folder)
        guard ["latex", "latex.yaml"].contains(where: { FileManager.default.fileExists(atPath: at.appendingPathComponent($0).path) }) else { return nil }
        guard let v = try? SharedBackend.shared.call("ia", [("id", .string(w.id))], folder: root) else { return nil }
        // (no PDFKit where NexusCore is tested without a Mac: the page count is left out there)
        #if canImport(PDFKit)
        let pages: Int? = PDFDocument(url: at.appendingPathComponent("latex.pdf"))?.pageCount
        #else
        let pages: Int? = nil
        #endif
        return latex(v["latex"], yaml: DataFolder.text(root, w.folder + "/latex.yaml"), pages: pages)
    }
}
