import Foundation

/// Hand in a problem set (the laptop's board/handin.tsx over nexus `handin.rs`): a board's pages matched to the questions, as Gradescope
/// asks for them. The laptop's backend cuts the pages, finds the questions and keeps the matching (`handInPlan`, `handInKeep`); this is
/// what the sheet does with them. Pages are numbered from 1 everywhere; the numbers a person sees are the saved PDF's, where a page
/// left out isn't counted. The iPad draws the PDF itself (Sources/Boards/HandInPages.swift), so the list to tick is made here too.
public struct HandIn: Equatable {
    public enum Paper: String, CaseIterable, Sendable { case letter, a4 }

    /// A page of the board, in board units.
    public struct Page: Equatable, Sendable {
        public var x0, y0, x1, y1: Double
        public var width: Double { x1 - x0 }
        public var height: Double { y1 - y0 }
    }

    public struct Question: Equatable, Identifiable, Sendable {
        public var id: Int
        public var name: String
        public var pages: [Int]
        /// The board named it (a heading, a section, a printout's number): said, so it is checked.
        public var found = false
    }

    /// A line of the list to follow on Gradescope: its pages in the saved PDF.
    public struct Line: Equatable, Identifiable, Sendable {
        public var id: Int
        public var name: String
        public var pages: [Int]
        public var text: String { HandIn.pagesText(pages) }
    }

    public var paper: Paper
    /// The paper in points.
    public var size: (w: Double, h: Double)
    public var pages: [Page]
    public var wide: Bool
    public private(set) var questions: [Question] = []
    public private(set) var left: [Int]
    /// Named on the board since the matching was kept: offered, not put in.
    private var more: [Question] = []
    /// The question the pages are tapped for.
    public var picked: Int?
    private var ids = 0

    public static func == (a: HandIn, b: HandIn) -> Bool {
        a.paper == b.paper && a.size == b.size && a.pages == b.pages && a.wide == b.wide && a.questions == b.questions && a.left == b.left && a.more == b.more && a.picked == b.picked
    }

    /// What `handInPlan` answered; nil when it isn't one. `foundBefore`: the names that were found when the sheet changed its paper.
    public init?(_ v: JSONValue, foundBefore: Set<String> = []) {
        guard let paper = v["paper"]?.string.flatMap(Paper.init(rawValue:)), let size = v["size"]?.array?.compactMap(\.number), size.count == 2,
              size[0] > 0, size[1] > 0, let pages = v["pages"]?.array else { return nil }
        self.paper = paper
        self.size = (size[0], size[1])
        self.pages = []
        for p in pages {
            guard let b = p.array?.compactMap(\.number), b.count == 4, b[2] > b[0], b[3] > b[1] else { return nil }
            self.pages.append(Page(x0: b[0], y0: b[1], x1: b[2], y1: b[3]))
        }
        wide = v["wide"]?.bool ?? false
        let count = self.pages.count
        left = Self.numbers(v["left"], count)
        func read(_ v: JSONValue?) -> [Question] {
            (v?.array ?? []).compactMap { q in
                guard let name = q["name"]?.string else { return nil }
                return Question(id: 0, name: name, pages: Self.numbers(q["pages"], count), found: q["found"]?.bool == true || foundBefore.contains(name))
            }
        }
        more = read(v["more"])
        for q in read(v["questions"]) { put(q) }
        picked = (questions.first { $0.pages.isEmpty } ?? questions.first)?.id
    }

    private static func numbers(_ v: JSONValue?, _ count: Int) -> [Int] {
        Set((v?.array ?? []).compactMap(\.number).filter { $0 >= 1 && $0 <= Double(count) }.map { Int($0) }).sorted()
    }

    @discardableResult private mutating func put(_ q: Question) -> Int {
        ids += 1
        var q = q
        q.id = ids
        questions.append(q)
        return ids
    }

    // MARK: changes

    public var current: Question? { questions.first { $0.id == picked } }

    /// A page tapped: the picked question's, or not its any more. One left out comes back.
    public mutating func press(_ page: Int) {
        guard pages.indices.contains(page - 1), let i = questions.firstIndex(where: { $0.id == picked }) else { return }
        if let k = questions[i].pages.firstIndex(of: page) { questions[i].pages.remove(at: k) } else { questions[i].pages = (questions[i].pages + [page]).sorted() }
        left.removeAll { $0 == page }
    }

    /// A page left out of the PDF (it answers nothing then), or put back.
    public mutating func leave(_ page: Int) {
        guard pages.indices.contains(page - 1) else { return }
        if left.contains(page) { left.removeAll { $0 == page }; return }
        for i in questions.indices { questions[i].pages.removeAll { $0 == page } }
        left = (left + [page]).sorted()
    }

    public mutating func rename(_ id: Int, _ name: String) {
        guard let i = questions.firstIndex(where: { $0.id == id }) else { return }
        questions[i].name = String(name.prefix(80))
    }

    public mutating func remove(_ id: Int) {
        guard let i = questions.firstIndex(where: { $0.id == id }) else { return }
        questions.remove(at: i)
        if picked == id { picked = questions.isEmpty ? nil : questions[min(i, questions.count - 1)].id }
    }

    /// One more, with the first number no question has.
    public mutating func add() {
        var n = questions.count + 1
        while questions.contains(where: { $0.name == "Question \(n)" }) { n += 1 }
        picked = put(Question(id: 0, name: "Question \(n)", pages: []))
    }

    /// The list made from how many there are.
    public mutating func start(_ count: Int) {
        guard questions.isEmpty, count >= 1 else { return }
        for n in 1...min(60, count) { put(Question(id: 0, name: "Question \(n)", pages: [])) }
        picked = questions.first?.id
    }

    /// What the board names that isn't in the list.
    public var offered: [Question] { more.filter { m in !questions.contains { $0.name.lowercased() == m.name.lowercased() } } }

    public mutating func take(_ name: String) {
        guard let q = offered.first(where: { $0.name == name }) else { return }
        picked = put(Question(id: 0, name: q.name, pages: q.pages.filter { !left.contains($0) }, found: true))
    }

    // MARK: what is said

    /// The page's number in the PDF: nil for one left out.
    public func number(_ page: Int) -> Int? { left.contains(page) ? nil : page - left.filter { $0 < page }.count }

    public func said(_ q: Question) -> String {
        let n = q.pages.compactMap(number)
        return n.isEmpty ? "No page yet" : (n.count > 1 ? "Pages " : "Page ") + n.map(String.init).joined(separator: ", ")
    }

    public func answers(on page: Int) -> [Question] { questions.filter { $0.pages.contains(page) } }

    /// The questions with no page, by name.
    public var without: [String] { questions.filter(\.pages.isEmpty).map { Self.clean($0.name).isEmpty ? "A question with no name" : $0.name } }
    /// The pages with no question, by their numbers in the PDF.
    public var loose: [Int] { pages.indices.map { $0 + 1 }.filter { p in !left.contains(p) && answers(on: p).isEmpty }.compactMap(number) }
    public var nameless: Bool { questions.contains { Self.clean($0.name).isEmpty } }
    public var canSave: Bool { !pages.isEmpty && left.count < pages.count && !nameless }

    /// "a, b and c", "a, b, c and 4 more".
    public static func few(_ l: [String]) -> String {
        if l.count > 3 { return l.prefix(3).joined(separator: ", ") + " and \(l.count - 3) more" }
        return l.count > 1 ? l.dropLast().joined(separator: ", ") + " and " + l[l.count - 1] : l.first ?? ""
    }

    /// A name as it is kept (nexus handin.rs `name_of`).
    static func clean(_ s: String) -> String { String(s.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(80)) }

    /// "page 3", "pages 1–2, 5" (nexus handin.rs `pages_text`).
    public static func pagesText(_ p: [Int]) -> String {
        var runs: [(Int, Int)] = []
        for n in p { if let l = runs.last, n == l.1 + 1 { runs[runs.count - 1].1 = n } else { runs.append((n, n)) } }
        let t = runs.map { $0.0 == $0.1 ? "\($0.0)" : "\($0.0)–\($0.1)" }.joined(separator: ", ")
        return p.isEmpty ? "no page" : (p.count == 1 ? "page " : "pages ") + t
    }

    /// The list to follow while the pages are marked on Gradescope.
    public var list: [Line] {
        questions.compactMap { q in
            let name = Self.clean(q.name)
            return name.isEmpty ? nil : Line(id: q.id, name: name, pages: q.pages.compactMap(number))
        }
    }
    public static func text(_ list: [Line]) -> String { list.map { "\($0.name): \($0.text)" }.joined(separator: "\n") }

    /// The pages the PDF holds, in order.
    public var kept: [Page] { pages.enumerated().filter { !left.contains($0.offset + 1) }.map(\.element) }

    /// Where a page's picture goes on the paper: its width, or all of it a little smaller when it is taller than the paper (centred),
    /// as nexus boardpdf.rs `pdf_with`. `k`: points per board unit.
    public func place(_ p: Page) -> (x: Double, width: Double, height: Double, k: Double) {
        var k = size.w / p.width
        if p.height * k > size.h * 1.01 { k = size.h / p.height }
        return ((size.w - p.width * k) / 2, p.width * k, p.height * k, k)
    }

    /// What `handInKeep` takes, for the board at `path`.
    public func args(_ path: String) -> [(String, JSONValue)] {
        func n(_ l: [Int]) -> JSONValue { .array(l.map { .number(Double($0)) }) }
        return [("path", .string(path)), ("paper", .string(paper.rawValue)),
                ("questions", .array(questions.map { .object([("name", .string($0.name)), ("pages", n($0.pages))]) })), ("left", n(left))]
    }
}
