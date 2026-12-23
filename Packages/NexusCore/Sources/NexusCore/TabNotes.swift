import Foundation

/// (Dec 21 2026, his "put short notes or comments on tabs, like on the UC Irvine tab: there's the social security sign-in
/// issue") short notes on browser tabs and pinned sites, by address, as the laptop keeps them (its webfiles.rs TAB_NOTES):
/// `nexus-tab-notes.yaml`, one a line, newest first, `- {"url":…,"note":…,"title":…,"at":ms}`, so the hub's line merge joins
/// the two devices. The iPad shows a pin's note under it and its hold menu adds, edits or removes one.
public extension WebLists {
    static let tabNotesFile = "nexus-tab-notes.yaml"
    static let tabNotesHead = "# Nexus Browser notes on tabs and pins: one a line, newest first (url = the pin's or the tab's page, note, title, at)\nformat: nexus-tab-notes/1\nitems:\n"
    /// a note's longest, as the laptop cuts it
    static let tabNoteMax = 500

    struct TabNote: Equatable, Sendable, Identifiable {
        public var url: String
        public var note: String
        public var title: String
        public var at: Int64
        public var id: String { url }
        public init(url: String, note: String, title: String = "", at: Int64 = 0) { self.url = url; self.note = note; self.title = title; self.at = at }
    }

    /// the notes in the file's words (a line that isn't one, or has no words, is skipped)
    static func parseTabNotes(_ text: String?) -> [TabNote] {
        guard let text else { return [] }
        var out: [TabNote] = []
        for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
            let t = line.drop(while: { $0 == " " || $0 == "\t" })
            guard t.hasPrefix("- {"), let d = String(t.dropFirst(2)).trimmingCharacters(in: .whitespacesAndNewlines).data(using: .utf8),
                  let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any],
                  let url = o["url"] as? String, !url.trimmingCharacters(in: .whitespaces).isEmpty,
                  let note = o["note"] as? String, !note.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
            out.append(TabNote(url: url, note: note, title: o["title"] as? String ?? "", at: (o["at"] as? NSNumber)?.int64Value ?? 0))
        }
        return out
    }

    /// the file's words, as the laptop writes them (each address once, the first kept; a note on one line, cut at tabNoteMax)
    static func tabNotesText(_ items: [TabNote]) -> String {
        var seen = Set<String>()
        var t = tabNotesHead
        for n in items {
            let url = oneLine(n.url), note = String(oneLine(n.note).prefix(tabNoteMax))
            guard !url.isEmpty, !note.isEmpty, seen.insert(url).inserted else { continue }
            var parts = ["\"url\":\(json(url))", "\"note\":\(json(note))"]
            let title = oneLine(n.title)
            if !title.isEmpty { parts.append("\"title\":\(json(title))") }
            parts.append("\"at\":\(max(0, n.at))")
            t += "- {" + parts.joined(separator: ",") + "}\n"
        }
        return t
    }

    /// a note put on an address, newest first (empty words take it away; the title stays when none is given)
    static func noted(_ items: [TabNote], url: String, note: String, title: String, now: Int64) -> [TabNote] {
        let words = oneLine(note)
        let was = items.first { $0.url == url }
        var v = items.filter { $0.url != url }
        if !words.isEmpty { v.insert(TabNote(url: url, note: words, title: oneLine(title).isEmpty ? (was?.title ?? "") : oneLine(title), at: now), at: 0) }
        return v
    }
}
