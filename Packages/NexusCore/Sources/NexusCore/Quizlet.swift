import Foundation

/// A Quizlet set copied into Nexus flashcards (Dec 21 2026, Roadmap i85ysh7q): the laptop's `webQuizlet` (nexus
/// desktop/backend/src/webstudy.rs) for the iPad and iPhone Browser. The set's terms, word for word (no Claude, no tokens), go into
/// a deck of their own, `<subject folder>/study/decks/quizlet-<set id>.yaml`: a flip deck titled with the set's name and linked to
/// it. Copying the same set again adds only the terms the deck doesn't have yet. The terms come from the open page (`termsJS`, the
/// laptop's src-tauri web.rs TERMS_JS, word for word).
public enum Quizlet {
    /// the most terms one copy takes (Quizlet's biggest sets are about this size)
    public static let setMax = 1000

    public struct Term: Equatable, Sendable {
        public var term: String
        public var def: String
        public init(term: String, def: String) { self.term = term; self.def = def }
    }

    /// What the page script found: the page's address, its heading, the terms (or why it couldn't read them).
    public struct Page: Equatable, Sendable {
        public var url: String
        public var title: String
        public var terms: [Term]
        public var error: String?
        public init(url: String = "", title: String = "", terms: [Term] = [], error: String? = nil) {
            self.url = url; self.title = title; self.terms = terms; self.error = error
        }
    }

    /// A Quizlet set's page (quizlet.com/<id>/… or quizlet.com/<country>/<id>/…), where the bar offers Copy to flashcards.
    public static func isSet(_ url: String) -> Bool {
        url.range(of: #"^https://([a-z]+\.)?quizlet\.com/(?:[a-z]{2}/)?\d{3,}/"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// The page script's answer (a JSON string) read.
    public static func page(_ json: String) -> Page {
        guard let v = try? JSONValue.parse(json) else { return Page(error: "the page gave nothing back") }
        if let e = v["error"]?.string { return Page(error: e) }
        let terms: [Term] = (v["terms"]?.array ?? []).map { Term(term: $0["term"]?.string ?? "", def: $0["def"]?.string ?? "") }
        return Page(url: v["url"]?.string ?? "", title: v["title"]?.string ?? "", terms: terms)
    }

    /// A set's title without the site's words ("El cuerpo Flashcards | Quizlet" -> "El cuerpo").
    public static func setTitle(_ t: String) -> String {
        var t = t.trimmed
        for end in [" | Quizlet", " - Quizlet", " Flashcards", " flashcards"] where t.hasSuffix(end) { t = String(t.dropLast(end.count)).trimmed }
        return t.isEmpty ? "Quizlet set" : t
    }

    /// A set's id from its address, else its title as plain words.
    public static func setKey(url: String, title: String) -> String {
        let path = url.split(whereSeparator: { $0 == "?" || $0 == "#" }).first.map(String.init) ?? ""
        let parts = path.components(separatedBy: "/").dropFirst(3)
        if let d = parts.first(where: { p in p.count >= 3 && p.allSatisfy { c in c.isASCII && c.isNumber } }) { return d }
        var o = ""
        for c in title.lowercased() {
            if c.isASCII && (c.isLetter || c.isNumber) { o.append(c) } else if !o.isEmpty && !o.hasSuffix("-") { o.append("-") }
        }
        while o.hasSuffix("-") { o.removeLast() }
        let k = String(o.prefix(40))
        return k.isEmpty ? "set" : k
    }

    /// The set's deck in a subject's folder.
    public static func deckPath(folder: String, key: String) -> String {
        (folder.isEmpty ? "" : folder + "/") + "study/decks/quizlet-\(key).yaml"
    }

    /// An http(s) address short enough to keep (the laptop's keepable).
    static func keepable(_ u: String) -> Bool {
        let l = u.lowercased()
        return (l.hasPrefix("https://") || l.hasPrefix("http://")) && u.utf8.count < 2048
    }

    /// What one copy did: the deck's new text (nil: nothing to write), its path and title, and how many terms went in or were there.
    public struct Copy: Equatable, Sendable {
        public var text: String?
        public var path: String
        public var deck: String
        public var added: Int
        public var skipped: Int
    }

    public struct Failure: Error, LocalizedError, Equatable {
        public var message: String
        public var errorDescription: String? { message }
    }

    /// The set's terms into the deck's text as it is now (`before`, "" when there is no deck yet): the deck's heading the first time,
    /// then each term it doesn't have yet (by its words, any case and spacing), tagged `quizlet` and pointing at the set.
    public static func copy(_ terms: [Term], url: String, title: String, folder: String, before: String, day: String) throws -> Copy {
        func words(_ s: String) -> String { s.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        var pairs: [(front: String, back: String)] = []
        for t in terms where pairs.count < setMax {
            let front = words(t.term), back = t.def.trimmed
            if !front.isEmpty && !back.isEmpty { pairs.append((front: front, back: back)) }
        }
        if pairs.isEmpty {
            throw Failure(message: "No terms were found on this page: open the set itself (its page lists \"Terms in this set\") and try again.")
        }
        let name = setTitle(title)
        let key = setKey(url: url, title: name)
        let rel = deckPath(folder: folder, key: key)
        let link = keepable(url) ? url : ""
        var text = before
        if before.trimmed.isEmpty {
            let src = link.isEmpty ? "" : "sources:\n  - title: \(WebLists.json("Quizlet: " + name))\n    url: \(WebLists.json(link))\n"
            text = "id: quizlet-\(key)\ntitle: \(WebLists.json(name))\ndescription: Copied word for word from the Quizlet set.\n\(src)flip: true\ncards: []\n"
        }
        // the terms the deck has already (a set copied again adds only its new ones)
        var have = Set((StudyDeck.parse(text).deck?.cards ?? []).map { words($0.front).lowercased() })
        var fresh: [(front: String, back: String)] = []
        var skipped = 0
        for p in pairs {
            if have.insert(p.front.lowercased()).inserted { fresh.append(p) } else { skipped += 1 }
        }
        if fresh.isEmpty { return Copy(text: nil, path: rel, deck: name, added: 0, skipped: skipped) }
        do {
            let r = try SpanishCards.addPlainCards(text, fresh, tags: ["quizlet"], from: link, day: day)
            return Copy(text: r.text, path: rel, deck: name, added: fresh.count, skipped: skipped)
        } catch let e as SpanishRules.Failure {
            throw Failure(message: e.message)
        }
    }

    /// The page script: Quizlet keeps the whole set in the page's own data (each item's `cardSides`, the word and the definition),
    /// which holds the terms "See more" hides too; else the terms list on the page, each term's two sides.
    /// Answers JSON: {url, title (the set's heading), terms: [{term, def}]} or {error}.
    public static let termsJS = #"""
(() => { try {
  const seen = new Set(), terms = [];
  const add = (t, d) => { t = String(t || '').replace(/\s+/g, ' ').trim(); d = String(d || '').trim(); if (!t || !d) return; const k = t.toLowerCase() + '\u0000' + d.toLowerCase(); if (seen.has(k)) return; seen.add(k); terms.push({ term: t, def: d }); };
  const side = (x) => ((x && x.media) || []).map((m) => (m && (m.plainText || m.text)) || '').join(' ');
  const walk = (o, depth) => {
    if (!o || typeof o !== 'object' || depth > 40) return;
    if (Array.isArray(o.cardSides) && o.cardSides.length >= 2) {
      const w = o.cardSides.find((x) => x && x.label === 'word') || o.cardSides[0];
      const d = o.cardSides.find((x) => x && x.label === 'definition') || o.cardSides[1];
      add(side(w), side(d));
      return;
    }
    for (const k in o) {
      const v = o[k];
      if (typeof v === 'string') { if (v.length > 50 && v.includes('cardSides')) { try { walk(JSON.parse(v), depth + 1); } catch (e) { /* not JSON */ } } }
      else walk(v, depth + 1);
    }
  };
  document.querySelectorAll('script#__NEXT_DATA__, script[type="application/json"]').forEach((s) => { if ((s.textContent || '').includes('cardSides')) { try { walk(JSON.parse(s.textContent), 0); } catch (e) { /* not JSON */ } } });
  if (!terms.length) document.querySelectorAll('[data-testid="set-page-term-card"], .SetPageTerms-term, .SetPageTerm-content').forEach((el) => {
    const sides = el.querySelectorAll('[data-testid="set-page-term-card-side"], .SetPageTerm-side');
    const two = sides.length >= 2 ? [sides[0], sides[1]] : Array.from(el.querySelectorAll('.TermText')).slice(0, 2);
    if (two.length === 2) add(two[0].innerText, two[1].innerText);
  });
  const h = document.querySelector('h1');
  return JSON.stringify({ url: location.href, title: (h && h.innerText.trim()) || document.title, terms });
} catch (e) { return JSON.stringify({ error: String(e) }); } })()
"""#
}
