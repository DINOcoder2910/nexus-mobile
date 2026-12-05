import Foundation
import PDFKit
import Observation
import NexusCore

/// The words inside the data folder's PDFs, for Search boards (the laptop's pdftext.rs): each PDF read page by page with PDFKit
/// off the main thread, and kept in the app's caches by the file's size and time, so later only new and changed PDFs are read.
@MainActor
@Observable
final class PdfTextIndex {
    static let shared = PdfTextIndex()

    private(set) var docs: [String: PdfFind.Doc] = [:]
    private(set) var isReading = false
    private(set) var done = 0
    private(set) var total = 0
    private var root: URL?
    private var failed: Set<String> = []
    private var again = false

    /// Read what isn't read yet of `pdfs` (data-folder paths), and forget PDFs that are gone.
    func refresh(root: URL, pdfs: [String]) {
        if root != self.root { docs = [:]; failed = []; self.root = root }
        let here = Set(pdfs)
        docs = docs.filter { here.contains($0.key) }
        if isReading { again = true; return }
        let todo = pdfs.filter { docs[$0] == nil && !failed.contains($0) }
        guard !todo.isEmpty else { return }
        isReading = true; done = 0; total = todo.count
        let keep = PdfTextIndex.keepFolder(root)
        Task.detached(priority: .utility) { [weak self] in
            var batch: [PdfFind.Doc] = [], bad: [String] = []
            for (i, rel) in todo.enumerated() {
                if let pages = PdfTextIndex.pages(root: root, rel: rel, keep: keep) { batch.append(PdfFind.Doc(path: rel, pages: pages)) } else { bad.append(rel) }
                if batch.count + bad.count >= 20 || i == todo.count - 1 {
                    let b = batch, f = bad, n = i + 1
                    batch = []; bad = []
                    await self?.took(b, failed: f, done: n, root: root)
                }
            }
            await self?.finished(root: root, pdfs: pdfs)
        }
    }

    /// A PDF changed: read again when next refreshed.
    func forget(_ rel: String) { docs[rel] = nil; failed.remove(rel) }

    func search(_ q: String, skip: Set<String>) -> [PdfFind.Hit] { PdfFind.search(q, in: Array(docs.values), skip: skip) }

    /// The line around the words on a hit's page, as written.
    func snippet(_ hit: PdfFind.Hit, words: [String]) -> String {
        guard let root, let k = PdfTextIndex.kept(root: root, rel: hit.path, keep: PdfTextIndex.keepFolder(root)), hit.page < k.pages.count else { return "" }
        return PdfFind.snippet(k.pages[hit.page], words: words)
    }

    private func took(_ b: [PdfFind.Doc], failed f: [String], done n: Int, root: URL) {
        guard root == self.root else { return }
        for d in b { docs[d.path] = d }
        failed.formUnion(f)
        done = n
    }

    private func finished(root: URL, pdfs: [String]) {
        isReading = false
        if again, root == self.root { again = false; refresh(root: root, pdfs: pdfs) }
    }

    // MARK: reading and keeping (off the main thread)

    nonisolated static func keepFolder(_ root: URL) -> URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
        return caches.appendingPathComponent("PdfWords", isDirectory: true).appendingPathComponent(PdfFind.keepName(root.standardizedFileURL.path).replacingOccurrences(of: ".json", with: ""), isDirectory: true)
    }

    nonisolated static func sig(_ url: URL) -> (Int64, Double)? {
        guard let v = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]), let s = v.fileSize, let t = v.contentModificationDate else { return nil }
        return (Int64(s), t.timeIntervalSince1970.rounded())
    }

    nonisolated static func kept(root: URL, rel: String, keep: URL) -> PdfFind.Kept? {
        guard let s = sig(root.appendingPathComponent(rel)),
              let data = try? Data(contentsOf: keep.appendingPathComponent(PdfFind.keepName(rel))),
              let k = try? JSONDecoder().decode(PdfFind.Kept.self, from: data),
              k.path == rel, k.size == s.0, k.time == s.1 else { return nil }
        return k
    }

    /// A PDF's pages' words: kept, or read now and kept.
    nonisolated static func pages(root: URL, rel: String, keep: URL) -> [String]? {
        if let k = kept(root: root, rel: rel, keep: keep) { return k.pages }
        let url = root.appendingPathComponent(rel)
        guard let s = sig(url), let doc = PDFDocument(url: url) else { return nil }
        let (size, time) = s
        var pages: [String] = [], total = 0
        for i in 0..<min(doc.pageCount, PdfFind.maxPages) {
            if total > PdfFind.maxText { break }
            let t = autoreleasepool { doc.page(at: i)?.string ?? "" }
            total += t.utf8.count
            pages.append(t)
        }
        try? FileManager.default.createDirectory(at: keep, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(PdfFind.Kept(path: rel, size: size, time: time, pages: pages)) {
            try? data.write(to: keep.appendingPathComponent(PdfFind.keepName(rel)), options: .atomic)
        }
        return pages
    }
}
