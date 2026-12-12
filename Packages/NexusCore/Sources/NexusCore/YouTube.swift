import Foundation

/// YouTube in Nexus, as the laptop has it (nexus desktop/backend/src/youtube.rs, desktop/src/youtube/): youtube.com itself in a
/// web view, the video's transcript and description beside it, Snap saving the frame on screen onto the subject's Videos board
/// with a link back to its second, and picked transcript lines saved as one block. Nothing is downloaded. These are the parts
/// without UI: times, links, where an address goes, which pages the view may open, the board a video's things go on and the
/// items they become there.
public enum YouTube {
    public static let home = URL(string: "https://www.youtube.com/")!

    /// 75 -> "1:15", 3723 -> "1:02:03".
    public static func clock(_ t: Double) -> String {
        let s = Int(max(0, t.isFinite ? t : 0))
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }

    /// "1:02:03" or "2:15" -> seconds, nil when it isn't a time.
    public static func seconds(_ text: String) -> Double? {
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ":")
        guard (2...3).contains(parts.count) else { return nil }
        var total = 0.0
        for p in parts {
            guard let n = Int(p), n >= 0 else { return nil }
            total = total * 60 + Double(n)
        }
        return total
    }

    /// The video at a second: "https://www.youtube.com/watch?v=abc&t=754s" (no `t` at 0).
    public static func link(_ id: String, at t: Double) -> String {
        let s = Int(max(0, t.isFinite ? t : 0))
        return "https://www.youtube.com/watch?v=\(id)" + (s > 0 ? "&t=\(s)s" : "")
    }

    /// Words safe inside a markdown link's text: no brackets, one line.
    public static func mdText(_ s: String) -> String {
        s.replacingOccurrences(of: "[", with: "").replacingOccurrences(of: "]", with: "").replacingOccurrences(of: "\n", with: " ")
    }

    /// A file or board name from a title, as the laptop's safe_name: no \ / : * ? " < > |, spaces squeezed, at most 80 characters.
    public static func safeName(_ s: String) -> String {
        let bad: Set<Character> = Set("\\/:*?\"<>|")
        var t = ""
        for c in s {
            let control = c.isNewline || (c.asciiValue ?? 32) < 32
            t.append(bad.contains(c) || control ? " " : c)
        }
        let words = t.split(whereSeparator: { $0 == " " || $0 == "\t" })
        var out = String(words.joined(separator: " ").prefix(80))
        while out.hasSuffix(".") || out.hasSuffix(" ") { out.removeLast() }
        return out
    }

    /// What the search box opens: a YouTube address as it is (youtu.be/x as its watch page), anything else as a search.
    public static func target(_ text: String) -> URL {
        let q = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return home }
        if let u = URL(string: q.contains("://") ? q : "https://" + q), let host = u.host?.lowercased(), q.contains(".") {
            if host == "youtu.be" || host == "www.youtu.be" {
                let id = u.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                if !id.isEmpty {
                    var c = URLComponents(string: "https://www.youtube.com/watch")!
                    var items = [URLQueryItem(name: "v", value: id)]
                    if let t = URLComponents(url: u, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "t" })?.value { items.append(URLQueryItem(name: "t", value: t)) }
                    c.queryItems = items
                    return c.url ?? home
                }
            }
            if isYouTube(host) { return u }
        }
        var c = URLComponents(string: "https://www.youtube.com/results")!
        c.queryItems = [URLQueryItem(name: "search_query", value: q)]
        return c.url ?? home
    }

    /// Whether a page is one YouTube video (a watch page, a Short, a youtu.be link): the Browser shows it with its pane (Dec 12 2026)
    public static func isVideo(_ address: String) -> Bool {
        guard let c = URLComponents(string: address), let host = c.host?.lowercased(), isYouTube(host) else { return false }
        if host.hasSuffix("youtu.be") { return c.path.count > 1 }
        if c.path == "/watch" { return !(c.queryItems?.first(where: { $0.name == "v" })?.value ?? "").isEmpty }
        return c.path.hasPrefix("/shorts/") && c.path.count > 8
    }

    static func isYouTube(_ host: String) -> Bool {
        host == "youtube.com" || host.hasSuffix(".youtube.com") || host == "youtu.be" || host == "youtube-nocookie.com" || host.hasSuffix(".youtube-nocookie.com")
    }

    /// Whether the view opens this page itself (YouTube, Google's sign-in and consent pages, the page's own blobs); anything
    /// else (a link in a description) opens in Safari.
    public static func allowed(_ url: URL) -> Bool {
        let scheme = url.scheme?.lowercased() ?? ""
        if ["about", "blob", "data"].contains(scheme) { return true }
        guard scheme == "https" || scheme == "http", let host = url.host?.lowercased() else { return false }
        if isYouTube(host) || host.hasSuffix(".ytimg.com") || host.hasSuffix(".googlevideo.com") { return true }
        return host == "accounts.google.com" || host == "consent.google.com" || (host.hasPrefix("accounts.google.") || host.hasPrefix("consent.google."))
    }

    // MARK: the transcript

    public struct Line: Equatable, Sendable {
        public var t: Double
        public var text: String
        public init(t: Double, text: String) { self.t = t; self.text = text }
    }

    /// The page script's transcript answer: {id, title, lines: [{t, text}], from}.
    public static func lines(_ v: JSONValue?) -> [Line] {
        guard case .array(let a)? = v?["lines"] else { return [] }
        var out: [Line] = []
        for l in a {
            guard let text = l["text"]?.string, !text.isEmpty else { continue }
            out.append(Line(t: l["t"]?.number ?? 0, text: text))
        }
        return out
    }

    /// The line playing at `t`: the last one starting at or before it.
    public static func lineAt(_ lines: [Line], _ t: Double) -> Int? {
        var at: Int?
        for (i, l) in lines.enumerated() where l.t <= t + 0.25 { at = i }
        return at
    }

    /// The description's chapters: lines starting with a time, at least two, the first at 0:00.
    public static func chapters(_ description: String) -> [Line] {
        var out: [Line] = []
        for raw in description.split(separator: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard let sp = line.firstIndex(where: { $0 == " " || $0 == "\t" }), let t = seconds(String(line[..<sp])) else { continue }
            let title = line[sp...].trimmingCharacters(in: CharacterSet(charactersIn: " \t-–—:"))
            if !title.isEmpty { out.append(Line(t: t, text: title)) }
        }
        return out.count >= 2 && out[0].t == 0 ? out : []
    }

    // MARK: saving onto a board

    /// The board a video's frames and lines go on: the subject's notebook (its first, else notebooks/<name>), Videos, the title.
    /// Returns the board and the notebook (whose notebook.json may need writing).
    public static func videoBoard(subject id: String, title: String, _ s: WriteOnIt.Subjects) -> (board: String, notebook: String)? {
        guard let ws = s.workstreams[id] else { return nil }
        let nb = WriteOnIt.notebooks(of: id, s).first ?? BoardFormat.notebooks + "/" + safeName(ws.name)
        let name = safeName(title)
        return ("\(nb)/Videos/\(name.isEmpty ? "Video" : name).board", nb)
    }

    /// A frame snapped: its file in the board's folder, its size in pixels, the second it shows and a note.
    public struct Snap: Sendable {
        public var file: String
        public var width: Double
        public var height: Double
        public var t: Double
        public var note: String
        public init(file: String, width: Double, height: Double, t: Double, note: String = "") {
            self.file = file; self.width = width; self.height = height; self.t = t; self.note = note
        }
    }

    /// A frame's file name in the board: "files/<title> 4.05.jpg".
    public static func snapFile(title: String, t: Double, ext: String = "jpg") -> String {
        "files/\(String(safeName(title).prefix(50))) \(clock(t).replacingOccurrences(of: ":", with: ".")).\(ext)"
    }

    /// Where what is on a board ends: its left and its bottom (strokes and items), nil for an empty board.
    public static func bottomLeft(_ c: BoardContent) -> (x: Double, bottom: Double)? {
        var left = Double.infinity, bottom = -Double.infinity
        for s in c.strokes {
            for p in s.points where p.count >= 2 {
                left = min(left, p[0]); bottom = max(bottom, p[1])
            }
        }
        for it in c.items {
            left = min(left, it.x)
            let h: Double = it.h ?? 120
            bottom = max(bottom, it.y + h)
        }
        return left.isFinite && bottom.isFinite ? (left, bottom) : nil
    }

    /// The items and blocks' words a save adds, as the laptop's yt_save: each frame below what is on the board (at most 640 wide)
    /// with a block beside it linking back to its second, then the picked transcript lines as one block.
    public static func items(video id: String, title: String, channel: String, snaps: [Snap],
                             text: (from: Double, to: Double?, words: String)?, below: (x: Double, bottom: Double)?,
                             stamp: Int) -> (items: [BoardItem], texts: [String: String]) {
        let x0: Double = below.map { max($0.x, -100_000) } ?? 0
        var y: Double = below.map { $0.bottom + 80 } ?? 0
        var items: [BoardItem] = []
        var texts: [String: String] = [:]
        for (i, s) in snaps.enumerated() {
            let pw: Double = max(s.width, 1)
            let ph: Double = max(s.height, 1)
            let w: Double = min(pw, 640)
            let h: Double = (w * ph / pw).rounded()
            items.append(BoardItem(id: "yt\(stamp)i\(i)", type: "image", x: x0, y: y, fields: [("src", .string(s.file)), ("w", .number(w)), ("h", .number(h))]))
            let tid = "yt\(stamp)c\(i)"
            items.append(BoardItem(id: tid, type: "text", x: x0 + w + 24, y: y, fields: [("w", .number(360))]))
            var md = "**[\(clock(s.t))](\(link(id, at: s.t)))** · \(mdText(title))"
            if !channel.isEmpty { md += "  \n\(mdText(channel))" }
            let note = s.note.trimmingCharacters(in: .whitespacesAndNewlines)
            if !note.isEmpty { md += "\n\n\(note)" }
            texts[tid] = md + "\n"
            y += h + 40
        }
        if let text {
            let words = text.words.trimmingCharacters(in: .whitespacesAndNewlines)
            if !words.isEmpty {
                var span = clock(text.from)
                if let to = text.to, to > text.from { span += "–" + clock(to) }
                let tid = "yt\(stamp)t"
                items.append(BoardItem(id: tid, type: "text", x: x0, y: y, fields: [("w", .number(720))]))
                texts[tid] = "**[\(mdText(title))](\(link(id, at: text.from))) · \(span)**\n\n\(words)\n"
            }
        }
        return (items, texts)
    }

    /// Picked transcript lines as the block's words: one line each, with its time.
    public static func words(_ lines: [Line]) -> String {
        lines.map { "\(clock($0.t)) \($0.text)" }.joined(separator: "\n")
    }

    /// The board's meta for a new video board: board.json with where it came from.
    public static func boardMeta(url: String, created: Date = Date()) -> String {
        guard let meta = try? JSONValue.parse(BoardFormat.boardJSON(created: created)) else { return BoardFormat.boardJSON(created: created) }
        return BoardFormat.metaText(meta.setting("source", .object([("youtube", .string(url))])))
    }
}
