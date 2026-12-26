import Foundation

/// A research library paper (Dec 11 2026, the laptop's papers.rs + Library.tsx, Roadmap i5zfjxh8) and its reference in APA 7 or
/// MLA 9 as the laptop's papercite.ts writes it. Authors are kept as "Family, Given", so there is no name guessing here. BibTeX comes
/// from the backend (`paperBib`), as on the laptop.
public struct LibraryPaper: Identifiable, Hashable, Sendable {
    public var id: String
    public var type: String
    public var title: String
    public var authors: [String]
    public var year: String
    public var journal: String
    public var volume: String
    public var issue: String
    public var pages: String
    public var publisher: String
    public var doi: String
    public var url: String
    public var abstract: String
    public var tags: [String]
    public var forWhat: String
    public var notes: String
    public var read: String
    /// when it was added to the library ("2026-12-09", or with a time)
    public var added: String
    /// the day it was added
    public var day: String { String(added.prefix(10)) }

    public init(_ v: JSONValue) {
        func s(_ k: String) -> String {
            if let x = v[k]?.string { return x.trimmingCharacters(in: .whitespaces) }
            if let n = v[k]?.number { return String(Int(n)) }
            return ""
        }
        id = s("id"); type = s("type"); title = s("title"); year = s("year"); journal = s("journal"); volume = s("volume")
        issue = s("issue"); pages = s("pages"); publisher = s("publisher"); doi = s("doi"); url = s("url"); abstract = s("abstract")
        forWhat = s("for"); notes = s("notes"); read = s("read").isEmpty ? "to read" : s("read")
        added = s("added")
        authors = (v["authors"]?.array ?? []).compactMap(\.string)
        tags = (v["tags"]?.array ?? []).compactMap(\.string)
    }

    /// the doi.org link, else its own
    public var link: String { doi.isEmpty ? url : "https://doi.org/\(doi)" }
    /// the authors' family names
    public var families: [String] { authors.map { PaperCite.split($0).0 } }
    /// "Family, Family & Family" with the year, for the list
    public var byline: String {
        let fam = families
        let who = fam.count > 2 ? "\(fam[0]) et al." : fam.joined(separator: " & ")
        return [who, year, journal.isEmpty ? publisher : journal].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

public enum PaperCite {
    public static let reads = ["to read", "reading", "read"]

    static func words(_ x: String) -> String {
        x.lowercased().replacingOccurrences(of: "[^a-z0-9]+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
    }
    static func isEE(_ w: String) -> Bool {
        " \(w) ".contains(" ee ") || " \(w) ".contains(" extended essay ")
    }
    /// Is a paper "for" this page (an IA's or the EE's page lists its sources; nexus desktop/src/screens/PageSources.tsx
    /// sourceFor): the page's name holds what it's for, or the other way, or both are the EE.
    public static func sourceFor(page: String, forWhat: String) -> Bool {
        let a = words(page), b = words(forWhat)
        if a.isEmpty || b.isEmpty { return false }
        return " \(a) ".contains(" \(b) ") || " \(b) ".contains(" \(a) ") || (isEE(a) && isEE(b))
    }

    static func end(_ s: String) -> String {
        guard let c = s.last else { return s }
        return ".?!".contains(c) ? s : s + "."
    }
    static func split(_ a: String) -> (String, String) {
        let p = a.split(separator: ",", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        return (p.first ?? "", p.count > 1 ? p[1] : "")
    }
    static func initials(_ g: String) -> String {
        g.split(whereSeparator: { $0 == " " || $0 == "." }).map { part in
            part.split(separator: "-").compactMap { $0.first.map { "\(String($0).uppercased())." } }.joined(separator: "-")
        }.joined(separator: " ")
    }
    public static func given(_ a: String) -> String {
        let (f, g) = split(a)
        return [g, f].filter { !$0.isEmpty }.joined(separator: " ")
    }

    static func apaWho(_ authors: [String]) -> String {
        let n = authors.map { a -> String in let (f, g) = split(a); return g.isEmpty ? f : "\(f), \(initials(g))" }
        if n.count > 20 { return n.prefix(19).joined(separator: ", ") + ", . . . " + n[n.count - 1] }
        if n.count <= 1 { return n.first ?? "" }
        if n.count == 2 { return "\(n[0]), & \(n[1])" }
        return n.dropLast().joined(separator: ", ") + ", & " + n[n.count - 1]
    }

    public static func apa(_ p: LibraryPaper) -> String {
        let when = "(\(p.year.isEmpty ? "n.d." : p.year))"
        if p.type == "online" {
            // a web page: Author. (Year). Title. Site. URL
            let who = p.authors.map(given).joined(separator: ", ")
            let head = who.isEmpty ? "\(end(p.title)) \(when)." : "\(end(who)) \(when). \(end(p.title))"
            return [head, p.journal.isEmpty ? "" : end(p.journal), p.url].filter { !$0.isEmpty }.joined(separator: " ")
        }
        let who = apaWho(p.authors)
        let head = who.isEmpty ? "\(end(p.title)) \(when)." : "\(end(who)) \(when). \(end(p.title))"
        var whereIn = ""
        if p.type == "book" {
            whereIn = p.publisher.isEmpty ? "" : " " + end(p.publisher)
        } else if !p.journal.isEmpty {
            var w = p.journal
            if !p.volume.isEmpty { w += ", \(p.volume)" + (p.issue.isEmpty ? "" : "(\(p.issue))") }
            if !p.pages.isEmpty { w += ", \(p.pages)" }
            whereIn = " " + end(w)
        }
        return head + whereIn + (p.link.isEmpty ? "" : " \(p.link)")
    }

    public static func mla(_ p: LibraryPaper) -> String {
        let a = p.authors
        let first: String = a.first.map { x in let (f, g) = split(x); return g.isEmpty ? f : "\(f), \(g)" } ?? ""
        let who: String = a.isEmpty ? "" : a.count == 1 ? first : a.count == 2 ? "\(first), and \(given(a[1]))" : "\(first), et al"
        let book = p.type == "book"
        let title = book ? end(p.title) : "“\(end(p.title))”"
        var bits: [String] = []
        if book { if !p.publisher.isEmpty { bits.append(p.publisher) } } else if !p.journal.isEmpty { bits.append(p.journal) }
        if !p.volume.isEmpty { bits.append("vol. \(p.volume)") }
        if !p.issue.isEmpty { bits.append("no. \(p.issue)") }
        if !p.year.isEmpty { bits.append(p.year) }
        if !p.pages.isEmpty {
            let range = p.pages.contains("-") || p.pages.contains("–")
            bits.append("\(range ? "pp." : "p.") \(p.pages.replacingOccurrences(of: "–", with: "-"))")
        }
        var out = who.isEmpty ? "" : end(who) + " "
        out += title
        if !bits.isEmpty { out += " " + end(bits.joined(separator: ", ")) }
        if !p.link.isEmpty { out += " \(p.link)" }
        return out
    }
}
