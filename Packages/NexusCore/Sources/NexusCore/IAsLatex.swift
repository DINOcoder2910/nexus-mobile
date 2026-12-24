import Foundation
import PDFKit

extension IA {
    /// Its LaTeX project; nil when it has none, or this build's core can't read one yet. It reads every file of the draft, so call it
    /// off the main thread.
    public static func latex(_ root: URL, _ w: Workstream) -> Latex? {
        let at = root.appendingPathComponent(w.folder)
        guard ["latex", "latex.yaml"].contains(where: { FileManager.default.fileExists(atPath: at.appendingPathComponent($0).path) }) else { return nil }
        guard let v = try? SharedBackend.shared.call("ia", [("id", .string(w.id))], folder: root) else { return nil }
        return latex(v["latex"], yaml: DataFolder.text(root, w.folder + "/latex.yaml"), pages: PDFDocument(url: at.appendingPathComponent("latex.pdf"))?.pageCount)
    }
}
