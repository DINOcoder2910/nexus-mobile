import SwiftUI
import NexusCore

/// One real-world example on Economics' Examples tab, as the laptop's Study › Economics › Examples card (Dec 10 2026): its
/// title, the line to learn and "This example shows …"; tapped, the full explanation as bullet points (The background, the
/// chain step by step, The numbers, Evaluate) and where it sits in the IB course (topics, ideas it uses, questions it helps
/// answer). Each key term of the terms deck is marked where it is first used in a part (tap it for its definition) and listed
/// under Key terms. The explanation comes from the shared backend (nexus econ.rs joins econ/explain.yaml to the core
/// examples); an example without one is cut into bullets from its own words, numbers and Evaluate line.
struct EconExampleRow: View {
    let x: JSONValue
    let n: Int
    let units: [(code: String, title: String)]
    let terms: [(term: String, def: String, unit: String)]
    /// the class's folder: an example's video (`video`, from the shared backend) is in its study/learn/clips/
    var folder = ""
    @Environment(NexusStore.self) private var store
    @State private var open = false
    @State private var playing: LessonVideos.Lesson?
    @State private var shown: EconTermMarks.Term?

    private func s(_ k: String) -> String { x[k]?.string ?? "" }

    /// its explainer video, played in Learn's player (the same file the laptop plays on the card)
    private var video: LessonVideos.Lesson? {
        let v = s("video")
        guard !v.isEmpty, !folder.isEmpty else { return nil }
        return LessonVideos.Lesson(id: v, unit: s("unit"), title: s("title"), order: 0, clip: "\(folder)/study/learn/clips/\(v)")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { withAnimation(.snappy(duration: 0.18)) { open.toggle() } } label: { head }
                .buttonStyle(.plain)
                .accessibilityIdentifier("econ-example-open")
            if let clip = video {
                Button { playing = clip } label: { Label("Watch the video", systemImage: "play.rectangle") }
                    .buttonStyle(KitButtonStyle(kind: .tone, small: true))
                    .accessibilityIdentifier("econ-example-watch")
            }
            if open { full(EconTermMarks.explain(x, terms: EconTermMarks.terms(terms))) }
        }
        .fullScreenCover(item: $playing) { lesson in LessonPlayerView(lesson: lesson, root: store.folder) }
        .padding(.vertical, 4)
        .environment(\.openURL, OpenURLAction { url in
            if url.scheme == "nexusterm", let t = EconTermMarks.term(url, in: terms) { shown = t }
            return .handled
        })
        .alert(shown?.term ?? "", isPresented: Binding(get: { shown != nil }, set: { if !$0 { shown = nil } })) {
            Button("OK", role: .cancel) { shown = nil }
        } message: { Text(shown?.def ?? "") }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("econ-example")
    }

    private var head: some View {
        HStack(alignment: .top, spacing: 10) {
            if n > 0 {
                Text("\(n)").font(.nx(.caption, .semibold)).foregroundStyle(.white)
                    .frame(minWidth: 22, minHeight: 22).background(Circle().fill(Theme.accent))
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(s("title")).font(.nx(.body, .semibold))
                let place = [s("country"), s("year")].filter { !$0.isEmpty }.joined(separator: " · ")
                if !place.isEmpty { Text(place).font(.nx(.caption)).foregroundStyle(Kit.muted) }
                if !s("hook").isEmpty {
                    Text(written: s("hook"), links: false).font(.nx(.subheadline, .semibold))
                        .padding(.horizontal, 8).padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Kit.accentWash))
                }
                let shows = EconTermMarks.shows(x)
                if !shows.isEmpty {
                    (Text("This example shows ").foregroundColor(Theme.accent).bold() + Text(written: shows, links: false).foregroundColor(Kit.muted))
                        .font(.nx(.subheadline))
                        .accessibilityIdentifier("econ-example-shows")
                }
                Text(open ? "Show less" : "Explain in full").font(.nx(.caption, .semibold)).foregroundStyle(Theme.accent)
            }
            Spacer(minLength: 4)
            Image(systemName: open ? "chevron.down" : "chevron.right").font(.nx(.caption)).foregroundStyle(Kit.faint)
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func full(_ e: EconTermMarks.Explained) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if !e.background.isEmpty {
                bullets("The background", e.background)
                    .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Kit.rests))
            }
            ForEach(Array(e.parts.enumerated()), id: \.offset) { _, p in bullets(p.head, p.points, evaluate: p.head == "Evaluate") }
            ib(e)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("econ-example-full")
    }

    private func bullets(_ head: String, _ points: [AttributedString], evaluate: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(head).font(.nx(.footnote, .semibold)).foregroundStyle(evaluate ? Theme.accent : Kit.ink)
            ForEach(Array(points.enumerated()), id: \.offset) { _, t in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("•").foregroundStyle(Kit.faint)
                    Text(t).font(.nx(.subheadline)).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func ib(_ e: EconTermMarks.Explained) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("In the IB course").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.ink)
            let topics = EconTermMarks.topics(x, units: units)
            if !topics.isEmpty { labelled("Topics", topics.joined(separator: " · ")) }
            let ideas = x["use"]?.array?.compactMap(\.string) ?? []
            if !ideas.isEmpty { labelled("Ideas it uses", ideas.joined(separator: " · ")) }
            let answers = x["answers"]?.array?.compactMap(\.string) ?? []
            if !answers.isEmpty {
                Text("Questions it helps answer").font(.nx(.caption)).foregroundStyle(Kit.muted)
                ForEach(answers, id: \.self) { q in
                    HStack(alignment: .firstTextBaseline, spacing: 6) { Text("•").foregroundStyle(Kit.faint); Text(q).font(.nx(.subheadline)).italic() }
                }
            }
            if !e.found.isEmpty {
                Text("Key terms it uses").font(.nx(.caption)).foregroundStyle(Kit.muted).padding(.top, 4)
                ForEach(e.found) { t in
                    (Text(t.term).bold() + Text("  ") + Text(t.def).foregroundColor(Kit.muted)).font(.nx(.footnote))
                        .accessibilityIdentifier("econ-example-term")
                }
            }
        }
        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.accent.opacity(0.35)))
    }

    private func labelled(_ k: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(k).font(.nx(.caption)).foregroundStyle(Kit.muted)
            Text(v).font(.nx(.subheadline))
        }
    }
}

/// The explanation of an example and its key terms marked (the laptop's Econ.tsx explainParts / termIndex / marked, in Swift).
enum EconTermMarks {
    struct Term: Identifiable, Hashable {
        var term: String
        var def: String
        /// its place in the deck's list, which its link names
        var at: Int
        var id: String { term }
    }
    struct Part {
        var head: String
        var points: [AttributedString]
    }
    struct Explained {
        var background: [AttributedString] = []
        var parts: [Part] = []
        var found: [Term] = []
    }

    static func terms(_ ts: [(term: String, def: String, unit: String)]) -> [Term] {
        var out: [Term] = []
        for (i, t) in ts.enumerated() { out.append(Term(term: t.term, def: t.def, at: i)) }
        return out
    }

    /// "This example shows …": its own line, else its first three ideas
    static func shows(_ x: JSONValue) -> String {
        if let s = x["shows"]?.string, !s.isEmpty { return s + "." }
        let ideas = x["use"]?.array?.compactMap(\.string) ?? []
        return ideas.prefix(3).joined(separator: ", ")
    }

    /// the IB units it answers, named ("3.5 Demand management: monetary policy")
    static func topics(_ x: JSONValue, units: [(code: String, title: String)]) -> [String] {
        var codes: [String] = []
        if let u = x["unit"]?.string, !u.isEmpty { codes.append(u) }
        for c in x["covers"]?.array?.compactMap(\.string) ?? [] where !codes.contains(c) { codes.append(c) }
        codes.sort()
        var out: [String] = []
        for c in codes {
            let title = units.first { $0.code == c }?.title ?? ""
            out.append(title.isEmpty ? c : "\(c) \(title)")
        }
        return out
    }

    /// the words a term is found by: its name, a name in brackets ("Deflationary (recessionary) gap" is both gaps) and its
    /// short form (GDP, SRAS; never one letter like the C of consumption)
    static func words(_ term: String) -> [(w: String, abbr: Bool)] {
        guard let open = term.firstIndex(of: "("), let close = term[open...].firstIndex(of: ")") else { return [(term.trimmingCharacters(in: .whitespaces), false)] }
        let before = String(term[..<open]).trimmingCharacters(in: .whitespaces)
        let inside = String(term[term.index(after: open)..<close]).trimmingCharacters(in: .whitespaces)
        let after = String(term[term.index(after: close)...]).trimmingCharacters(in: .whitespaces)
        func join(_ a: String, _ b: String) -> String { [a, b].filter { !$0.isEmpty }.joined(separator: " ") }
        var out: [(w: String, abbr: Bool)] = [(join(before, after), false)]
        if inside.range(of: "^[A-Z]{2,6}$", options: .regularExpression) != nil { out.append((inside, true)) }
        else if inside.range(of: "^[a-z][a-z-]+$", options: .regularExpression) != nil { out.append((after.isEmpty ? inside : join(inside, after), false)) }
        return out.filter { $0.w.count >= 2 }
    }

    /// the term a link (nexusterm://t/<its place in the deck>) opens
    static func term(_ url: URL, in ts: [(term: String, def: String, unit: String)]) -> Term? {
        guard let i = Int(url.lastPathComponent), i >= 0, i < ts.count else { return nil }
        return Term(term: ts[i].term, def: ts[i].def, at: i)
    }

    private struct Index {
        var ci: NSRegularExpression?
        var cs: NSRegularExpression?
        var by: [String: Term] = [:]
    }

    private static func index(_ ts: [Term]) -> Index {
        var ix = Index()
        var names: [String] = []
        var abbrs: [String] = []
        for t in ts {
            for k in words(t.term) {
                if !k.abbr && k.w.count < 4 { continue }
                ix.by[k.abbr ? k.w : k.w.lowercased()] = t
                if k.abbr { abbrs.append(k.w) } else { names.append(k.w) }
            }
        }
        func alt(_ xs: [String]) -> String {
            let sorted = Array(Set(xs)).sorted { a, b in a.count > b.count }
            return sorted.map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: "|")
        }
        if !names.isEmpty { ix.ci = try? NSRegularExpression(pattern: "(?<![\\w-])(?:\(alt(names)))(?:s|es)?(?![\\w-])", options: [.caseInsensitive]) }
        if !abbrs.isEmpty { ix.cs = try? NSRegularExpression(pattern: "(?<![\\w-])(?:\(alt(abbrs)))s?(?![\\w-])") }
        return ix
    }

    private static func termOf(_ ix: Index, _ word: String) -> Term? {
        var tries: [String] = [word]
        if word.hasSuffix("es") { tries.append(String(word.dropLast(2))) }
        if word.hasSuffix("s") { tries.append(String(word.dropLast())) }
        for w in tries {
            if let t = ix.by[w] ?? ix.by[w.lowercased()] { return t }
        }
        return nil
    }

    private struct Hit {
        var range: NSRange
        var term: Term
    }

    /// the hit that starts first, the longer of two that start together
    private static func earlier(_ a: Hit, _ b: Hit) -> Bool {
        let la: Int = a.range.location
        let lb: Int = b.range.location
        if la != lb { return la < lb }
        return a.range.length > b.range.length
    }

    /// the text with each term marked (accent, underlined, a link that shows its definition) where it is first used in this part
    private static func mark(_ text: String, _ ix: Index, seen: inout Set<String>, found: inout [Term]) -> AttributedString {
        let ns = text as NSString
        let whole = NSRange(location: 0, length: ns.length)
        var hits: [Hit] = []
        for re in [ix.ci, ix.cs].compactMap({ $0 }) {
            for m in re.matches(in: text, range: whole) {
                if let t = termOf(ix, ns.substring(with: m.range)) { hits.append(Hit(range: m.range, term: t)) }
            }
        }
        hits.sort(by: earlier)
        var out = AttributedString()
        var pos = 0
        for h in hits {
            let at: Int = h.range.location
            if at < pos || seen.contains(h.term.id) { continue }
            seen.insert(h.term.id)
            if !found.contains(h.term) { found.append(h.term) }
            out += AttributedString(ns.substring(with: NSRange(location: pos, length: at - pos)))
            var w = AttributedString(ns.substring(with: h.range))
            w.foregroundColor = Theme.accent
            w.underlineStyle = Text.LineStyle(pattern: .dot)
            w.link = URL(string: "nexusterm://t/\(h.term.at)")
            out += w
            pos = NSMaxRange(h.range)
        }
        out += AttributedString(ns.substring(from: pos))
        return out
    }

    private static func sentences(_ s: String) -> [String] {
        let marked = s.replacingOccurrences(of: "(?<=[.!?])\\s+(?=[A-Z'\"‘“(])", with: "\u{1F}", options: .regularExpression)
        return marked.split(separator: "\u{1F}").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// the example's background and parts with their terms marked; an example without its own parts is cut into bullets
    static func explain(_ x: JSONValue, terms: [Term]) -> Explained {
        let ix = index(terms)
        var e = Explained()
        var found: [Term] = []
        func marked(_ points: [String]) -> [AttributedString] {
            var seen = Set<String>()
            var out: [AttributedString] = []
            for p in points { out.append(mark(p, ix, seen: &seen, found: &found)) }
            return out
        }
        e.background = marked(x["background"]?.array?.compactMap(\.string) ?? [])
        var raw: [(String, [String])] = []
        for p in x["parts"]?.array ?? [] {
            let pts = p["points"]?.array?.compactMap(\.string) ?? []
            if !pts.isEmpty { raw.append((p["head"]?.string ?? "", pts)) }
        }
        if raw.isEmpty {
            let what = x["what"]?.string ?? ""
            let ev = what.range(of: "Evaluate:")
            let story = ev.map { String(what[..<$0.lowerBound]) } ?? what
            if !story.trimmingCharacters(in: .whitespaces).isEmpty { raw.append(("What happened", sentences(story))) }
            let nums = (x["numbers"]?.string ?? "").components(separatedBy: "; ").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            if !nums.isEmpty { raw.append(("The numbers", nums)) }
            if let ev { raw.append(("Evaluate", sentences(String(what[ev.upperBound...])))) }
        }
        for (head, pts) in raw { e.parts.append(Part(head: head, points: marked(pts))) }
        e.found = found
        return e
    }
}
