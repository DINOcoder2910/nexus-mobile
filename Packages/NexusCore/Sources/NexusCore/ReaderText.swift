import Foundation

/// Reader's column, as the laptop's Reader shows it (nexus desktop/src/web/Reader.tsx `readerBlocks`, Dec 14 2026): a page's words
/// a line at a time, "## " a heading, "• " a list item, "> " a quote, `![caption](address)` a picture, else a paragraph; reference
/// marks like [1] or [citation needed] go. Read later keeps the words the same way (WebLists.keptText), so a kept copy reads alike.
public enum ReaderText {
    public enum Kind: String, Sendable { case heading, item, quote, paragraph, picture }

    public struct Block: Identifiable, Equatable, Sendable {
        public let id: Int
        public let kind: Kind
        public let text: String
        /// a picture's address
        public let src: String?
    }

    private static let refMark = try! NSRegularExpression(pattern: #"\[(\d+|[a-z]|citation needed|note \d+)\]"#, options: [.caseInsensitive])
    private static let picture = try! NSRegularExpression(pattern: #"^!\[([^\]]*)\]\((\S+)\)$"#)

    public static func blocks(_ text: String) -> [Block] {
        var out: [Block] = []
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("[cut:") { continue }
            let ns = line as NSString
            if let m = picture.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) {
                out.append(Block(id: out.count, kind: .picture, text: ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespaces), src: ns.substring(with: m.range(at: 2))))
                continue
            }
            let x = refMark.stringByReplacingMatches(in: line, range: NSRange(location: 0, length: ns.length), withTemplate: "").trimmingCharacters(in: .whitespaces)
            if x.isEmpty { continue }
            if x.hasPrefix("## ") { out.append(Block(id: out.count, kind: .heading, text: String(x.dropFirst(3)), src: nil)) }
            else if x.hasPrefix("• ") { out.append(Block(id: out.count, kind: .item, text: String(x.dropFirst(2)), src: nil)) }
            else if x.hasPrefix("> ") { out.append(Block(id: out.count, kind: .quote, text: String(x.dropFirst(2)), src: nil)) }
            else { out.append(Block(id: out.count, kind: .paragraph, text: x, src: nil)) }
        }
        return out
    }

    /// the words of the blocks (pictures left out)
    public static func words(_ blocks: some Sequence<Block>) -> Int {
        blocks.filter { $0.kind != .picture }.reduce(0) { $0 + $1.text.split(whereSeparator: { $0.isWhitespace }).count }
    }

    /// minutes to read, at 230 words a minute, at least 1 (the laptop's readMinutes)
    public static func minutes(words: Int) -> Int { max(1, Int((Double(words) / 230).rounded())) }

    /// how far through and the minutes left, with `top` the block at the top of the view ("45% · 2 min left"; "Done" at the end)
    public static func left(_ blocks: [Block], top: Int, atEnd: Bool) -> String {
        if atEnd || blocks.isEmpty { return "Done" }
        let all = max(1, words(blocks)), before = words(blocks.prefix(max(0, top)))
        let pct = Int((Double(before) / Double(all) * 100).rounded())
        let left = Int((Double(minutes(words: all)) * (1 - Double(before) / Double(all))).rounded(.up))
        return "\(min(100, pct))% · \(max(0, left)) min left"
    }

    /// (Dec 16 2026, Read later keeps his place on every device) how far through, 0-1 by words, and the minutes left, as the
    /// laptop keeps them on the page's Read later bookmark line (`read`, `left`); 1 at the end
    public static func place(_ blocks: [Block], top: Int, atEnd: Bool) -> (read: Double, left: Int) {
        if atEnd || blocks.isEmpty { return (1, 0) }
        let all = max(1, words(blocks)), before = words(blocks.prefix(max(0, top)))
        let read = Double(before) / Double(all)
        return (read, max(0, Int((Double(minutes(words: all)) * (1 - read)).rounded(.up))))
    }

    /// the block that far through (a place another device kept): the first whose words before reach it
    public static func block(at read: Double, _ blocks: [Block]) -> Int {
        let all = max(1, words(blocks))
        var before = 0
        for (i, b) in blocks.enumerated() {
            if Double(before) / Double(all) >= read { return i }
            if b.kind != .picture { before += b.text.split(whereSeparator: { $0.isWhitespace }).count }
        }
        return max(0, blocks.count - 1)
    }

    /// A title without its site ("Le Chatelier's principle - Wikipedia" → "Le Chatelier's principle"), as the laptop's bareTitle.
    public static func bareTitle(_ title: String, site: String) -> String {
        let t = title.trimmingCharacters(in: .whitespaces)
        for sep in [" - ", " | ", " – ", " — "] {
            guard let r = t.range(of: sep, options: .backwards) else { continue }
            let last = t[r.upperBound...].lowercased(), s = site.lowercased()
            if s.isEmpty || s.contains(last) || last.contains(s) || last.count < 30 { return String(t[..<r.lowerBound]) }
        }
        return t
    }

    /// The page's main column as Reader shows it, from the page itself (the laptop's src-tauri web.rs PAGE_JS `article`): headings,
    /// paragraphs, list items, quotes and pictures, without menus, buttons, boxes or reference lists. Returns the lines as one string.
    public static let articleJS = #"""
    (function(){ try {
      var root = document.querySelector('#mw-content-text .mw-parser-output, article, main, [role="main"], #content, .content') || document.body;
      var skip = 'nav, header, footer, aside, form, button, [role="navigation"], [role="banner"], [role="complementary"], [aria-hidden="true"], .navbox, .mw-editsection, .toc, #toc, .reflist, .references, .metadata, .infobox, .sidebar, .noprint, .mw-jump-link';
      var out = [];
      root.querySelectorAll('h1, h2, h3, h4, p, li, blockquote, pre, dd, img').forEach(function(el){
        if (el.closest(skip) || !el.getClientRects().length) return;
        if (el.tagName === 'IMG') {
          var src = el.currentSrc || el.src || '';
          if (!/^https?:/.test(src) || Math.max(el.naturalWidth || 0, el.width || 0) < 120) return;
          var fig = el.closest('figure, .thumb'), c = fig && fig.querySelector('figcaption, .thumbcaption');
          var cap = ((c && c.innerText) || el.alt || '').replace(/\s+/g, ' ').replace(/[\[\]()]/g, '').trim().slice(0, 300);
          out.push('![' + cap + '](' + src.replace(/[()\s]/g, function(x){ return '%' + ('0' + x.charCodeAt(0).toString(16).toUpperCase()).slice(-2); }) + ')');
          return;
        }
        if (el.tagName === 'LI' && el.querySelector('p, li')) return;
        if (el.tagName === 'P' && el.closest('li, blockquote')) return;
        var x = (el.innerText || '').replace(/\s+/g, ' ').trim();
        if (!x || (el.tagName === 'LI' && x.length < 3)) return;
        out.push(/^H[1-4]$/.test(el.tagName) ? '## ' + x : el.tagName === 'LI' ? '• ' + x : el.tagName === 'BLOCKQUOTE' ? '> ' + x : x);
      });
      var a = out.join('\n');
      return a.length > 200 ? a : ((document.body && document.body.innerText) || '');
    } catch (e) { return (document.body && document.body.innerText) || ''; } })()
    """#
}
