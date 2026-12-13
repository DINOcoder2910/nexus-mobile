import Foundation

/// The coursebook's chapter PDFs in a class's files (nexus desktop/backend/src/econ.rs `ec_books` / `book_of`, and the Browser's
/// Textbook in a class space, desktop/src/web/Textbook.tsx, Dec 11 2026: his "open any part of the textbook but from the nexus
/// pdfs instead of the econ drive things"). A file named "Ch 08-09 Market failure, 246-296 - … .pdf" holds chapters 8 to 9,
/// book pages 246 to 296. Only a class with an Economics study (study/econ/questions.yaml) has them, as on the laptop.
public enum EconBooks {
    public struct Book: Equatable, Sendable {
        public var from: Int
        public var to: Int
        public var first: Int
        public var last: Int
        /// the PDF, relative to the data folder
        public var path: String
    }

    public struct Chapter: Equatable, Sendable {
        public var ch: Int
        public var name: String
        public var path: String
        /// "Ch 8 Overall economic activity"
        public var label: String { "Ch \(ch)" + (name.isEmpty ? "" : " " + name) }
    }

    /// the Cambridge coursebook's chapter names (nexus desktop/src/screens/study/econChapters.ts CHAPTERS)
    public static let names: [Int: String] = [
        1: "Foundations of economics", 2: "Demand and supply", 3: "Elasticities", 4: "Government intervention",
        5: "Common pool resources and negative externalities", 6: "Positive externalities, public goods, asymmetric information",
        7: "Market power", 8: "Overall economic activity", 9: "Aggregate demand and aggregate supply", 10: "Unemployment and inflation",
        11: "Economic growth and debt", 12: "Inequality and poverty", 13: "Demand-side and supply-side policies",
        14: "International trade I", 15: "International trade II", 16: "Exchange rates and the balance of payments",
        17: "Exchange rates and the balance of payments (HL)", 18: "Economic development", 19: "Barriers to growth and development",
        20: "Strategies for growth and development",
    ]

    /// A file name read as a chapter PDF: its chapters and book pages, or nil (the laptop's book_of).
    public static func book(_ name: String) -> (from: Int, to: Int, first: Int, last: Int)? {
        guard name.lowercased().hasSuffix(".pdf"), name.hasPrefix("Ch ") else { return nil }
        func num(_ t: Substring) -> (Int, Substring)? {
            let digits = t.prefix { $0.isASCII && $0.isNumber }
            guard !digits.isEmpty, let n = Int(digits) else { return nil }
            return (n, t.dropFirst(digits.count))
        }
        guard let head = num(name.dropFirst(3)) else { return nil }
        let from = head.0
        let to = head.1.hasPrefix("-") ? (num(head.1.dropFirst())?.0 ?? from) : from
        guard let r = name.range(of: ", ", options: .backwards), let pages = num(name[r.upperBound...]), pages.1.hasPrefix("-"),
              let end = num(pages.1.dropFirst()) else { return nil }
        let first = pages.0, last = end.0
        return first <= last && from <= to ? (from, to, first, last) : nil
    }

    /// The chapter PDFs under a class folder's files/, by first chapter; none for a class without an Economics study.
    public static func books(root: URL, folder: String) -> [Book] {
        let base = root.appendingPathComponent(folder)
        guard FileManager.default.fileExists(atPath: base.appendingPathComponent("study/econ/questions.yaml").path) else { return [] }
        let files = base.appendingPathComponent("files")
        guard let walk = FileManager.default.enumerator(at: files, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { return [] }
        var out: [Book] = []
        let top = files.resolvingSymlinksInPath().path
        for case let url as URL in walk {
            guard let b = book(url.lastPathComponent) else { continue }
            let full = url.resolvingSymlinksInPath().path
            guard full.hasPrefix(top + "/") else { continue }
            let rel = folder + "/files/" + String(full.dropFirst(top.count + 1))
            out.append(Book(from: b.from, to: b.to, first: b.first, last: b.last, path: rel))
        }
        return out.sorted { ($0.from, $0.path) < ($1.from, $1.path) }
    }

    /// The chapters the PDFs hold, in order: what the Textbook menu lists.
    public static func chapters(_ books: [Book]) -> [Chapter] {
        books.flatMap { b in (b.from...max(b.from, b.to)).map { Chapter(ch: $0, name: names[$0] ?? "", path: b.path) } }
    }
}
