import Foundation

/// The browser's lists, as files of the data folder the laptop's Nexus Browser keeps too (nexus desktop/backend/src/webfiles.rs,
/// docs/data-format.md "The layout"), so the iPad and iPhone have the same bookmarks, class spaces and Read later:
/// - `nexus-bookmarks.yaml`: one bookmark a line, newest first, each a JSON object `- {"url","title","folder","subject","from","at"}`
///   (`subject` = pinned to that class's space). Written byte for byte as the laptop writes it, so the hub's line merge joins
///   two devices' changes and nothing else moves.
/// - `Read later/<title>.md`: front matter url, title, at; then the page's words as kept.
/// - `Web highlights/<title>.md`: front matter url, title, subject; each highlight a bullet `- words <!-- id at -->`.
public enum WebLists {
    public static let bookmarksFile = "nexus-bookmarks.yaml"
    public static let readLaterDir = "Read later"
    public static let highlightsDir = "Web highlights"
    static let head = "# Nexus bookmarks: one a line, newest first (url, title, folder, subject = pinned to that class's space, at)\nformat: nexus-bookmarks/1\nitems:\n"

    public struct Bookmark: Equatable, Sendable, Identifiable {
        public var url: String
        public var title: String
        public var folder: String
        /// the workstream whose class space it is pinned to ("" = none)
        public var subject: String
        /// the browser it was imported from ("" = added in Nexus)
        public var from: String
        /// ms since 1970
        public var at: Int64
        /// (kept as the laptop wrote them, Dec 15 2026) an icon at the top of its Browser side bar (true), taken off the top
        /// (false) or never set (nil), and the spaces that icon shows in (empty: every space). The iPad doesn't show them yet; it
        /// writes them back so saving a bookmark here never loses his top icons.
        public var top: Bool?
        public var spaces: [String]
        /// (Dec 16 2026) his place in a Read later page, from any device: how far through (0-1) and the minutes left
        public var read: Double?
        public var left: Int?
        public var id: String { url }
        public init(url: String, title: String, folder: String = "", subject: String = "", from: String = "", at: Int64 = 0, top: Bool? = nil, spaces: [String] = []) {
            self.url = url; self.title = title; self.folder = folder; self.subject = subject; self.from = from; self.at = at
            self.top = top; self.spaces = spaces
        }
        /// "6 min left" (or "40% read") when a device kept his place in it
        public var placeWords: String? {
            guard let r = read, r > 0 else { return nil }
            if let l = left, l > 0 { return "\(l) min left" }
            return "\(Int((r * 100).rounded()))% read"
        }
        /// what to show for it: its title, else its site
        public var name: String { title.isEmpty || title == url ? WebLists.site(url) : title }
    }

    // MARK: bookmarks

    public static func parseBookmarks(_ text: String?) -> [Bookmark] {
        guard let text else { return [] }
        var out: [Bookmark] = []
        for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
            let t = line.drop(while: { $0 == " " || $0 == "\t" })
            guard t.hasPrefix("- {"), let d = String(t.dropFirst(2)).trimmingCharacters(in: .whitespacesAndNewlines).data(using: .utf8),
                  let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any],
                  let url = o["url"] as? String, !url.isEmpty else { continue }
            let at = (o["at"] as? NSNumber)?.int64Value ?? 0
            out.append(Bookmark(url: url, title: o["title"] as? String ?? "", folder: o["folder"] as? String ?? "",
                                subject: o["subject"] as? String ?? "", from: o["from"] as? String ?? "", at: at,
                                top: (o["top"] as? Bool) ?? (o["top"] as? NSNumber)?.boolValue,
                                spaces: (o["spaces"] as? [Any])?.compactMap { $0 as? String } ?? []))
            if let r = (o["read"] as? NSNumber)?.doubleValue { out[out.count - 1].read = r; out[out.count - 1].left = (o["left"] as? NSNumber)?.intValue ?? 0 }
        }
        return out
    }

    /// The file's words, as the laptop writes them (each address once, the first kept).
    public static func bookmarksText(_ items: [Bookmark]) -> String {
        var seen = Set<String>()
        var t = head
        for b in items {
            let url = oneLine(b.url)
            guard !url.isEmpty, seen.insert(url).inserted else { continue }
            var parts = ["\"url\":\(json(url))", "\"title\":\(json(oneLine(b.title)))"]
            if !b.folder.isEmpty { parts.append("\"folder\":\(json(oneLine(b.folder)))") }
            if !b.subject.isEmpty { parts.append("\"subject\":\(json(oneLine(b.subject)))") }
            if !b.from.isEmpty { parts.append("\"from\":\(json(oneLine(b.from)))") }
            parts.append("\"at\":\(max(0, b.at))")
            if let top = b.top { parts.append("\"top\":\(top)") }
            if !b.spaces.isEmpty { parts.append("\"spaces\":[" + b.spaces.map { json(oneLine($0)) }.joined(separator: ",") + "]") }
            if let r = b.read { parts.append("\"read\":\(num(r)),\"left\":\(max(0, b.left ?? 0))") }
            t += "- {" + parts.joined(separator: ",") + "}\n"
        }
        return t
    }

    /// A number as serde_json writes an f64 (0.5, 0.43, 1.0)
    static func num(_ d: Double) -> String { d == d.rounded() ? String(format: "%.1f", d) : "\(d)" }

    /// his place in a Read later page (0-1 and the minutes left) on its line; at the start or the end, taken off (the laptop's
    /// webBookmark `read`)
    public static func placed(_ items: [Bookmark], url: String, read: Double, left: Int) -> [Bookmark] {
        var v = items
        guard let i = v.firstIndex(where: { $0.url == url }) else { return v }
        if read >= 0.02 && read < 0.995 { v[i].read = (read * 100).rounded() / 100; v[i].left = left } else { v[i].read = nil; v[i].left = nil }
        return v
    }

    /// A string as serde_json writes it (no `\/`, other characters as they are).
    public static func json(_ s: String) -> String {
        var o = "\""
        for u in s.unicodeScalars {
            switch u {
            case "\"": o += "\\\""
            case "\\": o += "\\\\"
            case "\n": o += "\\n"
            case "\r": o += "\\r"
            case "\t": o += "\\t"
            case "\u{08}": o += "\\b"
            case "\u{0C}": o += "\\f"
            default:
                if u.value < 0x20 { o += String(format: "\\u%04x", u.value) } else { o.unicodeScalars.append(u) }
            }
        }
        return o + "\""
    }

    static func oneLine(_ s: String) -> String {
        s.replacingOccurrences(of: "\r", with: " ").replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
    }

    /// Adds (newest first) or takes away a bookmark; `subject` set pins it to that space ("" unpins), as the laptop's webBookmark.
    public static func toggled(_ items: [Bookmark], url: String, title: String, on: Bool, now: Int64) -> [Bookmark] {
        var v = items
        if !on { v.removeAll { $0.url == url } } else if !v.contains(where: { $0.url == url }) {
            v.insert(Bookmark(url: url, title: title.isEmpty ? url : title, at: now), at: 0)
        }
        return v
    }

    /// (Dec 17 2026, the laptop's pin Rename…: its webBookmarkEdit `title`) a bookmark's name changed; an empty name changes nothing
    public static func renamed(_ items: [Bookmark], url: String, title: String) -> [Bookmark] {
        let t = oneLine(title)
        guard !t.isEmpty else { return items }
        return items.map { b in var b = b; if b.url == url { b.title = t }; return b }
    }

    public static func pinned(_ items: [Bookmark], url: String, title: String, subject: String, now: Int64) -> [Bookmark] {
        var v = toggled(items, url: url, title: title, on: true, now: now)
        if let i = v.firstIndex(where: { $0.url == url }) { v[i].subject = subject }
        return v
    }

    /// a space's pinned sites by folder (Dec 14 2026, the laptop's folders of pinned sites): the loose ones, then each top folder
    /// in the order its first site comes, its sites with the path inside it ("" in the folder itself, "Coursera › Arduino" deeper).
    /// "Outer › Inner" is a folder inside a folder; Read later is a list of its own, never a folder here.
    public struct PinFolder: Equatable, Sendable, Identifiable {
        public var name: String
        public var items: [(path: String, bookmark: Bookmark)]
        public var id: String { name }
        public static func == (a: PinFolder, b: PinFolder) -> Bool { a.name == b.name && a.items.map(\.path) == b.items.map(\.path) && a.items.map(\.bookmark) == b.items.map(\.bookmark) }
    }
    public static let folderSep = " › "
    public static func pinFolders(_ pins: [Bookmark]) -> (loose: [Bookmark], folders: [PinFolder]) {
        var loose: [Bookmark] = []
        var folders: [PinFolder] = []
        for b in pins {
            let f = b.folder == "Read later" ? "" : b.folder
            if f.isEmpty { loose.append(b); continue }
            let parts = f.components(separatedBy: folderSep)
            let top = parts[0]
            let rest = parts.dropFirst().joined(separator: folderSep)
            if let i = folders.firstIndex(where: { $0.name == top }) { folders[i].items.append((rest, b)) }
            else { folders.append(PinFolder(name: top, items: [(rest, b)])) }
        }
        // (inside a folder: its own sites first, then each folder inside it together)
        for i in folders.indices {
            let all = folders[i].items
            var order: [String] = all.contains { $0.path.isEmpty } ? [""] : []
            for x in all where !order.contains(x.path) { order.append(x.path) }
            folders[i].items = order.flatMap { p in all.filter { $0.path == p } }
        }
        return (loose, folders)
    }

    /// (Dec 17 2026, his "I can't drag around folders within pin or move them out of pin"; the laptop's BrowserSide moveFolder) a
    /// space's pin folder `f` and all it holds, moved inside `to` ("" for the top of the pins, out of any folder), just before the
    /// bookmark `before` (nil or one not found: the end). The order is the bookmarks file's, so the folder shows where its first
    /// site now sits. Unchanged when `to` is the folder itself or inside it, or `before` is one of its own sites.
    public static func movedFolder(_ items: [Bookmark], subject: String, folder f: String, to: String, before: String?) -> [Bookmark] {
        guard !f.isEmpty, to != f, !to.hasPrefix(f + folderSep) else { return items }
        let isIn = { (b: Bookmark) in b.subject == subject && (b.folder == f || b.folder.hasPrefix(f + folderSep)) }
        let name = f.components(separatedBy: folderSep).last ?? f
        let nf = (to.isEmpty ? "" : to + folderSep) + name
        let moving = items.filter(isIn).map { b -> Bookmark in var c = b; c.folder = nf + String(b.folder.dropFirst(f.count)); return c }
        guard !moving.isEmpty, !moving.contains(where: { $0.url == before }) else { return items }
        let rest = items.filter { !isIn($0) }
        let i = before.flatMap { u in rest.firstIndex { $0.url == u } } ?? rest.count
        return Array(rest[..<i]) + moving + Array(rest[i...])
    }

    /// a space's pin folder taken off the pins (the laptop drags one below its line): its sites stay bookmarks, in their folder
    public static func unpinnedFolder(_ items: [Bookmark], subject: String, folder f: String) -> [Bookmark] {
        items.map { b in
            guard b.subject == subject, b.folder == f || b.folder.hasPrefix(f + folderSep) else { return b }
            var c = b; c.subject = ""; if c.top == nil { c.top = false }; return c
        }
    }

    // MARK: Read later and highlights (markdown files, front matter first)

    public struct Kept: Equatable, Sendable, Identifiable {
        public var url: String
        public var title: String
        public var text: String
        public var at: Int64
        /// its file, from the data folder's top ("Read later/A page.md")
        public var file: String
        public var id: String { file }
    }

    public struct Highlight: Equatable, Sendable, Identifiable {
        public var url: String
        public var title: String
        public var subject: String
        public var text: String
        public var at: Int64
        public var file: String
        public var id: String { file + "\n" + text }
    }

    /// a file's front matter (`key: value` lines between `---`) and what follows it
    static func split(_ t: String) -> ([String: String], String) {
        var s = t
        if s.hasPrefix("\u{feff}") { s.removeFirst() }
        s = s.replacingOccurrences(of: "\r\n", with: "\n")
        guard s.hasPrefix("---\n") else { return ([:], s) }
        let rest = s.dropFirst(4)
        guard let end = rest.range(of: "\n---") else { return ([:], s) }
        var kv: [String: String] = [:]
        for l in rest[..<end.lowerBound].split(separator: "\n") {
            guard let c = l.firstIndex(of: ":") else { continue }
            let k = l[..<c].trimmingCharacters(in: .whitespaces)
            if kv[k] == nil { kv[k] = l[l.index(after: c)...].trimmingCharacters(in: .whitespaces) }
        }
        let body = String(rest[end.upperBound...]).drop(while: { $0 == "\n" || $0 == "\r" })
        return (kv, String(body))
    }

    public static func parseKept(_ text: String, file: String) -> Kept? {
        let (kv, body) = split(text)
        guard let url = kv["url"], !url.isEmpty else { return nil }
        var b = body
        while b.last == "\n" || b.last == " " { b.removeLast() }
        return Kept(url: url, title: kv["title"] ?? "", text: b, at: Int64(kv["at"] ?? "") ?? 0, file: file)
    }

    /// a Read later file's words, as the laptop writes them
    public static func keptText(url: String, title: String, at: Int64, text: String) -> String {
        var b = text
        while b.last == "\n" || b.last == " " || b.last == "\t" || b.last == "\r" { b.removeLast() }
        return "---\nurl: \(oneLine(url))\ntitle: \(oneLine(title))\nat: \(at)\n---\n\(b)\n"
    }

    public static func parseHighlights(_ text: String, file: String) -> [Highlight] {
        let (kv, body) = split(text)
        guard let url = kv["url"], !url.isEmpty else { return [] }
        var out: [Highlight] = []
        for line in body.split(separator: "\n") {
            let l = line.drop(while: { $0 == " " })
            guard l.hasPrefix("- ") else { continue }
            var item = String(l.dropFirst(2)).trimmingCharacters(in: .whitespaces)
            var at: Int64 = 0
            if item.hasSuffix("-->"), let i = item.range(of: "<!--", options: .backwards) {
                let meta = item[i.upperBound...].dropLast(3).split(separator: " ")
                if meta.count > 1 { at = Int64(meta[1]) ?? 0 }
                item = String(item[..<i.lowerBound]).trimmingCharacters(in: .whitespaces)
            }
            if item.isEmpty { continue }
            out.append(Highlight(url: url, title: kv["title"] ?? "", subject: kv["subject"] ?? "", text: item, at: at, file: file))
        }
        return out
    }

    /// a file name for a page as the laptop picks it (schoology.rs safe_name), without its folder or `.md`
    public static func safeName(_ s: String) -> String {
        let bad = Set("\\/:*?\"<>|")
        let t = String(s.map { bad.contains($0) || $0.unicodeScalars.allSatisfy({ CharacterSet.controlCharacters.contains($0) }) ? " " : $0 })
        var r = String(t.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ").prefix(80))
        while r.last == "." || r.last == " " { r.removeLast() }
        return r
    }

    /// a free `<folder>/<name>.md` for a page (`taken` says whether a path is used)
    public static func freeName(folder: String, title: String, url: String, taken: (String) -> Bool) -> String {
        var stem = safeName(title)
        if stem.isEmpty { stem = safeName(site(url)) }
        if stem.isEmpty { stem = "Web page" }
        var rel = "\(folder)/\(stem).md"
        var k = 2
        while taken(rel) && k < 500 { rel = "\(folder)/\(stem) (\(k)).md"; k += 1 }
        return rel
    }

    // MARK: addresses and spaces

    /// an address's site as the lists keep it: its host, lower case, without www.
    public static func site(_ u: String) -> String {
        let rest = u.range(of: "://").map { String(u[$0.upperBound...]) } ?? u
        var h = String(rest.split(whereSeparator: { "/?#".contains($0) }).first ?? "")
        if let at = h.lastIndex(of: "@") { h = String(h[h.index(after: at)...]) }
        h = String(h.split(separator: ":").first ?? "").lowercased()
        return h.hasPrefix("www.") ? String(h.dropFirst(4)) : h
    }

    /// Whether a page's link is one to an app (claude://, adskidmgr:), which the Browser opens after asking; the same kinds as the
    /// laptop (nexus desktop/backend web.rs `app_link`). Email links have their own way (EmailLink).
    public static func opensApp(_ url: URL) -> Bool {
        guard let s = url.scheme?.lowercased(), !s.isEmpty else { return false }
        return !notApps.contains(s)
    }
    private static let notApps: Set<String> = [
        "http", "https", "about", "blob", "data", "file", "filesystem", "ftp", "javascript", "vbscript", "ws", "wss", "view-source",
        "chrome", "edge", "devtools", "chrome-extension", "extension", "webkit-extension", "applewebdata", "nexus", "mailto",
    ]

    /// What the address bar goes to: an address as it is (https:// added), else a Google search.
    public static func target(_ typed: String) -> URL? {
        let t = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return nil }
        let lower = t.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") { return URL(string: t) }
        if !t.contains(" "), t.contains("."), let dot = t.split(separator: "/").first, dot.contains("."), !dot.hasSuffix("."),
           let u = URL(string: "https://" + t) { return u }
        var c = URLComponents(string: "https://www.google.com/search")!
        c.queryItems = [URLQueryItem(name: "q", value: t)]
        return c.url
    }

    static func norm(_ s: String) -> String {
        var t = " " + s.lowercased() + " "
        for w in ["hl", "sl", "ab initio", "class", "lesson"] {
            t = t.replacingOccurrences(of: "(?<![a-z0-9])\(w)(?![a-z0-9])", with: " ", options: .regularExpression)
        }
        t = t.replacingOccurrences(of: "[^a-z0-9]+", with: " ", options: .regularExpression)
        return t.trimmingCharacters(in: .whitespaces)
    }

    /// the subject a timetable period is (as the laptop's web/spaces.ts): the same name, or one name inside the other
    public static func subjectOf(_ title: String, _ subjects: [(id: String, name: String)]) -> String? {
        let t = norm(title)
        if t.isEmpty { return nil }
        if let s = subjects.first(where: { norm($0.name) == t }) { return s.id }
        return subjects.first(where: { let n = norm($0.name); return !n.isEmpty && (t.contains(n) || n.contains(t)) })?.id
    }

    /// The spaces as he arranged them on the laptop (Dec 12 2026, its webfiles.rs `nexus-spaces.yaml`: one JSON line a space, in
    /// his order, `{"id", "name"?, "color"?, "hidden"?}`; an `own-…` id is a space of his own and needs a name).
    public static let spacesFile = "nexus-spaces.yaml"
    public struct SpacePref: Equatable, Sendable {
        public var id: String
        public var name: String
        public var color: String
        public var hidden: Bool
        /// (Dec 16 2026) an emoji for the space, and its new tab background (tint, dusk, sea, forest, sand; "" none)
        public var icon: String
        public var wall: String
        public init(id: String, name: String = "", color: String = "", hidden: Bool = false, icon: String = "", wall: String = "") {
            self.id = id; self.name = name; self.color = color; self.hidden = hidden; self.icon = icon; self.wall = wall
        }
    }

    /// the new tab backgrounds the laptop's Edit spaces offers (its SpacesEdit.tsx WALLS)
    public static let walls: Set<String> = ["tint", "dusk", "sea", "forest", "sand"]

    /// a link without its trackers (Dec 16 2026, the laptop's web/tabbits.ts `cleanUrl`): utm_*, fbclid, gclid and the like,
    /// and `si` on YouTube and Spotify; anything else is kept as it was
    /// (Dec 17 2026, the laptop's sameAddress) two tabs on the same page: the same address once trackers, the #part and a last
    /// slash are left out, letters case aside
    public static func sameAddress(_ url: String) -> String {
        var u = cleanURL(url)
        if let h = u.firstIndex(of: "#") { u = String(u[..<h]) }
        if u.hasSuffix("/") { u.removeLast() }
        return u.lowercased()
    }

    /// the ones among `urls` (in order, the one to keep first) that show a page an earlier one already shows: their indexes
    public static func repeats(_ urls: [String]) -> [Int] {
        var seen = Set<String>()
        return urls.indices.filter { !seen.insert(sameAddress(urls[$0])).inserted }
    }

    public static func cleanURL(_ url: String) -> String {
        guard var c = URLComponents(string: url), let items = c.queryItems, !items.isEmpty else { return url }
        let host: String = (c.host ?? "").lowercased()
        let siSite: Bool = ["youtube.com", "youtu.be", "spotify.com"].contains { host == $0 || host.hasSuffix("." + $0) }
        let drop: Set<String> = ["fbclid", "gclid", "dclid", "gbraid", "wbraid", "msclkid", "mc_eid", "mc_cid", "igshid", "igsh", "yclid",
                                 "_hsenc", "_hsmi", "mkt_tok", "srsltid", "ref_src", "ref_url", "trk", "trkcampaign"]
        let kept = items.filter { q in
            let k = q.name.lowercased()
            return !(k.hasPrefix("utm_") || drop.contains(k) || (siSite && k == "si"))
        }
        if kept.count == items.count { return url }
        c.queryItems = kept.isEmpty ? nil : kept
        return c.string ?? url
    }

    /// `[title](link)` for notes and chats, the link without trackers (the laptop's tabbits.ts `mdLink`)
    public static func markdownLink(title: String, url: String) -> String {
        let t = (title.isEmpty ? url : title).replacingOccurrences(of: "[", with: "\\[").replacingOccurrences(of: "]", with: "\\]")
            .trimmingCharacters(in: .whitespaces)
        return "[\(t)](\(cleanURL(url).replacingOccurrences(of: ")", with: "%29")))"
    }

    /// how many unread a page says it has in its title ("(3) Inbox", "Inbox (12) - … - Gmail"); "" when none, "999+" past three digits
    /// (the laptop's tabbits.ts `unreadOf`)
    public static func unread(_ title: String) -> String {
        let pats = [#"^\((\d{1,5}\+?)\)\s"#, #"^(?:[Ii]nbox|[Pp]rimary) \((\d{1,5}\+?)\)"#]
        for p in pats {
            guard let re = try? NSRegularExpression(pattern: p),
                  let m = re.firstMatch(in: title, range: NSRange(title.startIndex..., in: title)),
                  let r = Range(m.range(at: 1), in: title) else { continue }
            let n = String(title[r])
            if n == "0" { return "" }
            return n.count > 3 ? "999+" : n
        }
        return ""
    }

    public static func parseSpaces(_ text: String?) -> [SpacePref] {
        var out: [SpacePref] = []
        for raw in (text ?? "").split(separator: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("- {"), let data = String(line.dropFirst(2)).data(using: .utf8),
                  let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let id = (o["id"] as? String)?.trimmingCharacters(in: .whitespaces), !id.isEmpty,
                  !out.contains(where: { $0.id == id }) else { continue }
            let name: String = ((o["name"] as? String) ?? "").trimmingCharacters(in: .whitespaces)
            if id.hasPrefix("own-") && name.isEmpty { continue }
            let icon: String = String(((o["icon"] as? String) ?? "").trimmingCharacters(in: .whitespaces).prefix(8))
            let wall: String = (o["wall"] as? String).flatMap { walls.contains($0) ? $0 : nil } ?? ""
            out.append(SpacePref(id: id, name: name, color: (o["color"] as? String) ?? "", hidden: (o["hidden"] as? Bool) ?? false,
                                 icon: icon, wall: wall))
        }
        return out
    }

    /// The timetable's spaces (`base`) as he arranged them, as the laptop's spaces.ts `arrange`: his listed ones first in his
    /// order (a class, a subject or project by id, or his own space), hidden ones left out, then the base ones he hasn't listed.
    /// Each with the name he gave it ("" = the subject's own).
    public static func arrange(_ base: [String], _ prefs: [SpacePref], subjects: Set<String>) -> [(id: String, name: String)] {
        var out: [(id: String, name: String)] = []
        for p in prefs {
            let known: Bool = base.contains(p.id) || subjects.contains(p.id) || p.id.hasPrefix("own-")
            if p.hidden || !known { continue }
            out.append((id: p.id, name: p.name))
        }
        for b in base where !prefs.contains(where: { $0.id == b }) { out.append((id: b, name: "")) }
        return out
    }

    // MARK: translate in place (Dec 12 2026, the laptop's web/store.ts translateUrl/originalUrl)

    /// the languages a page can be turned into, English first (code, name)
    public static let translateTo: [(String, String)] = [("en", "English"), ("es", "Spanish"), ("hi", "Hindi"), ("ur", "Urdu"), ("ar", "Arabic"),
                                                         ("fr", "French"), ("de", "German"), ("zh-CN", "Chinese")]
    static let tr = ".translate.goog"

    /// is this page Google's translation of another (the site's address with .translate.goog after it)?
    public static func isTranslated(_ u: String) -> Bool { URLComponents(string: u)?.host?.hasSuffix(tr) ?? false }

    /// the page translated where it is: Google's copy at the site's own address on translate.goog (a dash in the host doubles,
    /// each dot becomes a dash), so its links stay translated too
    public static func translateURL(_ u: String, to lang: String = "en") -> String {
        let from: String = isTranslated(u) ? originalURL(u) : u
        guard let c = URLComponents(string: from), let scheme = c.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = c.host, !host.isEmpty else { return u }
        var t = URLComponents()
        t.scheme = "https"
        t.host = host.replacingOccurrences(of: "-", with: "--").replacingOccurrences(of: ".", with: "-") + tr
        t.percentEncodedPath = c.percentEncodedPath
        var q: [URLQueryItem] = (c.queryItems ?? []).filter { !$0.name.hasPrefix("_x_tr_") }
        q.append(URLQueryItem(name: "_x_tr_sl", value: "auto"))
        q.append(URLQueryItem(name: "_x_tr_tl", value: lang))
        q.append(URLQueryItem(name: "_x_tr_hl", value: lang))
        t.queryItems = q
        t.percentEncodedFragment = c.percentEncodedFragment
        return t.string ?? u
    }

    /// back to the page itself from Google's translation
    public static func originalURL(_ u: String) -> String {
        guard var c = URLComponents(string: u), let host = c.host, host.hasSuffix(tr) else { return u }
        let bare: String = String(host.dropLast(tr.count))
        c.host = bare.replacingOccurrences(of: "--", with: "\u{0}").replacingOccurrences(of: "-", with: ".").replacingOccurrences(of: "\u{0}", with: "-")
        c.scheme = "https"
        let q: [URLQueryItem] = (c.queryItems ?? []).filter { !$0.name.hasPrefix("_x_tr_") }
        c.queryItems = q.isEmpty ? nil : q
        return c.string ?? u
    }

    /// The class spaces, as the laptop's: the timetable's classes in its order, else the Classes group (at most 8).
    public static func spaces(_ timetable: Timetable?, _ subjects: [(id: String, name: String, isClass: Bool)]) -> [String] {
        var out: [String] = []
        let pairs = subjects.map { (id: $0.id, name: $0.name) }
        for s in timetable?.slots ?? [] {
            if let id = subjectOf(s.title, pairs), !out.contains(id) { out.append(id) }
        }
        if out.isEmpty { out = Array(subjects.filter { $0.isClass }.map { $0.id }.prefix(8)) }
        return out
    }
}
