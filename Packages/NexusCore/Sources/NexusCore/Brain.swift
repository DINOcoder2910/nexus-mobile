import Foundation

/// The second brain (Dec 2026, laptop backend `brain.rs`, keep the two the same): one markdown file per kept thing in `brain/`,
/// a front matter block, then the words. Kept here from the Capture sheet's Keep, with no Claude: Claude on the G14 (the hub's
/// `nexusclaude.js`) gives it a title and its people and topics within a quarter of an hour; the laptop's Brain shows it.
public enum Brain {
    public static let dir = "brain"
    public static let filesDir = "brain/files"

    /// One kept thing: its path in the data folder and the file's text. `file`: a photo already written (under `brain/files/`);
    /// `exists` says whether a path is taken, so two keeps of the same words in a day get "… 2.md".
    public static func item(text: String, url: String? = nil, file: String? = nil, from: String, day: String, time: String, id: String,
                            exists: (String) -> Bool) -> (path: String, text: String) {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let link = (url ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let kind = file != nil ? "photo" : link.contains("youtube.com/") || link.contains("youtu.be/") ? "video" : link.isEmpty ? "note" : "link"
        let title = String(titleFrom(words, url: link, kind: kind, time: time).split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(90))
        var lines = ["---", "id: \(id)", "title: \(quote(title))", "added: \(quote("\(day)T\(time)"))", "from: \(quote(from))", "kind: \(kind)"]
        if !link.isEmpty { lines.append("url: \(quote(link))") }
        if let file { lines.append("file: \(quote(file))") }
        lines += ["---", ""]
        var body = words
        if let file { body = "![](\(file.hasPrefix(dir + "/") ? String(file.dropFirst(dir.count + 1)) : file))\n\n" + body }
        let base = String(title.filter { !"/\\:*?\"<>|.".contains($0) }.prefix(60)).trimmingCharacters(in: .whitespaces)
        var n = 1
        var path = "\(dir)/\(day) \(base).md"
        while exists(path) { n += 1; path = "\(dir)/\(day) \(base) \(n).md" }
        return (path, lines.joined(separator: "\n") + "\n" + body.trimmingCharacters(in: .whitespacesAndNewlines) + "\n")
    }

    /// a photo's place beside the items: `brain/files/<day> <id>.jpg`
    public static func photoPath(day: String, id: String) -> String { "\(filesDir)/\(day) \(id).jpg" }

    /// ten random hex digits, as brain.rs `new_id`
    public static func newID() -> String { (0..<5).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined() }

    static func titleFrom(_ text: String, url: String, kind: String, time: String) -> String {
        let words = text.split(whereSeparator: \.isWhitespace).prefix(9)
        if !words.isEmpty {
            var t = words.joined(separator: " ")
            while let c = t.last, ".,;:".contains(c) { t.removeLast() }
            return t
        }
        if let rest = url.components(separatedBy: "://").dropFirst().first, let host = rest.split(separator: "/").first {
            return host.hasPrefix("www.") ? String(host.dropFirst(4)) : String(host)
        }
        return kind == "photo" ? "Photo \(time)" : "Note \(time)"
    }

    /// brain.rs `quote`: in quotes only when the value needs them
    static func quote(_ v: String) -> String {
        let v = v.replacingOccurrences(of: "\r", with: " ").replacingOccurrences(of: "\n", with: " ")
        let needs = v.isEmpty || v.contains(where: { ":#,[]\"".contains($0) }) || v.hasPrefix(" ") || v.hasSuffix(" ")
        return needs ? "\"\(v.replacingOccurrences(of: "\"", with: "\\\""))\"" : v
    }
}

/// (a page can be opened on one: its id says which)
extension Brain.Item: Hashable {
    public func hash(into hasher: inout Hasher) { hasher.combine(id) }
}
