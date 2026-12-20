import Foundation

/// Nexus PDF's forms on the iPad and iPhone (round 6, Dec 21 2026), the laptop's (nexus desktop/src/pdf/forms.ts): the fields a form
/// has, the JavaScript Acrobat writes for number, percent and date formats and for sums, finding the fields a page asks for (Prepare
/// form), working out sums while it is filled in, and the form's data out and in as XFDF, FDF, JSON and CSV.
public struct PdfField: Equatable, Sendable, Identifiable {
    public enum Kind: String, CaseIterable, Sendable {
        case text, check, radio, dropdown, list, date, signature, button
        public var label: String {
            switch self {
            case .text: return "Text"
            case .check: return "Check box"
            case .radio: return "Radio button"
            case .dropdown: return "Dropdown"
            case .list: return "List"
            case .date: return "Date"
            case .signature: return "Signature"
            case .button: return "Button"
            }
        }
        /// what Acrobat calls a new one ("Text1", "Check Box1" …)
        public var base: String {
            switch self {
            case .check: return "Check Box"
            case .radio: return "Group"
            case .dropdown: return "Dropdown"
            case .list: return "List Box"
            case .date: return "Date"
            case .signature: return "Signature"
            case .button: return "Button"
            case .text: return "Text"
            }
        }
        /// a new field's size in points when it is tapped in rather than drawn
        public var size: (Double, Double) {
            switch self {
            case .text: return (160, 20)
            case .date: return (96, 20)
            case .check, .radio: return (13, 13)
            case .dropdown: return (140, 20)
            case .list: return (140, 60)
            case .signature: return (180, 40)
            case .button: return (80, 22)
            }
        }
        /// fills its box (a check box or radio button keeps its square)
        public var full: Bool { self != .check && self != .radio }
    }
    public enum Format: Equatable, Sendable {
        case number(dec: Int, sep: Int, cur: String)
        case percent(dec: Int)
        case date(String)
    }
    public enum CalcOp: String, CaseIterable, Sendable {
        case SUM, PRD, AVG, MIN, MAX
        public var label: String {
            switch self { case .SUM: return "Sum"; case .PRD: return "Product"; case .AVG: return "Average"; case .MIN: return "Smallest"; case .MAX: return "Largest" }
        }
    }
    public struct Calc: Equatable, Sendable {
        public var op: CalcOp
        public var of: [String]
        public init(op: CalcOp, of: [String]) { self.op = op; self.of = of }
    }

    public var id: String
    public var kind: Kind
    /// its full name (dots make a family, as in Acrobat); radio buttons that share a name are one choice
    public var name: String
    /// from 0
    public var page: Int
    /// x1 y1 x2 y2 in page space (PDF points, y up)
    public var rect: [Double]
    public var tip = ""
    public var required = false
    public var readOnly = false
    public var border = false
    public var multiline = false
    /// most letters, 0 = any
    public var maxLen = 0
    /// letter size, 0 = fits the box
    public var size = 0.0
    /// a dropdown's or list's choices
    public var options: [String] = []
    /// a dropdown he can type his own answer in; a list where several can be picked
    public var editable = false
    public var multi = false
    /// a check box's or radio button's value when it is ticked
    public var on = "Yes"
    public var format: Format?
    public var calc: Calc?
    /// worked out by the form's own script, which Nexus leaves as it is
    public var script = false
    /// found by Find fields, not looked at yet
    public var found = false
    /// the words it was found beside (Find fields names it from them)
    public var label: String?

    public init(id: String = PdfMark.newId(), kind: Kind, name: String = "", page: Int, rect: [Double]) {
        self.id = id; self.kind = kind; self.name = name; self.page = page; self.rect = rect
        if kind == .date { format = .date(PdfForms.dateFormats[0]) }
    }
}

public enum PdfForms {
    public static let dateFormats = ["dd/mm/yyyy", "mm/dd/yyyy", "yyyy-mm-dd", "d mmm yyyy", "mmmm d, yyyy"]

    /// a name not used yet: "Text1", "Text2" … as Acrobat names them, or the label he gave it
    public static func freeName(_ base: String, used: Set<String>, numbered: Bool = false) -> String {
        var b = base.trimmingCharacters(in: .whitespaces)
        while b.hasSuffix(".") || b.hasSuffix(" ") { b.removeLast() }
        if b.isEmpty { b = "Field" }
        if !numbered && !used.contains(b) { return b }
        var i = 1
        while used.contains("\(b)\(i)") { i += 1 }
        return "\(b)\(i)"
    }

    // MARK: the JavaScript Acrobat writes

    public static func formatJs(_ f: PdfField.Format) -> (F: String, K: String) {
        switch f {
        case .date(let fmt): return ("AFDate_FormatEx(\"\(fmt)\");", "AFDate_KeystrokeEx(\"\(fmt)\");")
        case .percent(let dec): return ("AFPercent_Format(\(dec), 0);", "AFPercent_Keystroke(\(dec), 0);")
        case .number(let dec, let sep, let cur):
            let c = cur.replacingOccurrences(of: "\"", with: "").replacingOccurrences(of: "\\", with: "")
            return ("AFNumber_Format(\(dec), \(sep), 0, 0, \"\(c)\", true);", "AFNumber_Keystroke(\(dec), \(sep), 0, 0, \"\(c)\", true);")
        }
    }
    public static func calcJs(_ c: PdfField.Calc) -> String {
        let names = c.of.map { n -> String in
            let e = n.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
            return "\"\(e)\""
        }
        return "AFSimple_Calculate(\"\(c.op.rawValue)\", new Array(\(names.joined(separator: ", "))));"
    }

    static func groups(_ pattern: String, _ s: String) -> [String?]? {
        guard let re = try? NSRegularExpression(pattern: pattern), let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        return (0..<m.numberOfRanges).map { k in Range(m.range(at: k), in: s).map { String(s[$0]) } }
    }
    public static func parseFormat(_ js: String?) -> PdfField.Format? {
        guard let js, !js.isEmpty else { return nil }
        if let m = groups(#"AFNumber_Format\(\s*(\d+)\s*,\s*(\d+)\s*,[^,]*,[^,]*,\s*"([^"]*)""#, js) { return .number(dec: Int(m[1]!) ?? 2, sep: Int(m[2]!) ?? 0, cur: m[3] ?? "") }
        if let m = groups(#"AFPercent_Format\(\s*(\d+)"#, js) { return .percent(dec: Int(m[1]!) ?? 0) }
        if let m = groups(#"AFDate_FormatEx\(\s*"([^"]+)""#, js) { return .date(m[1]!) }
        if let m = groups(#"AFDate_Format\(\s*(\d+)"#, js) {
            let old = ["m/d", "m/d/yy", "mm/dd/yy", "mm/yy", "d-mmm", "d-mmm-yy", "dd-mmm-yy", "yy-mm-dd", "mmm-yy", "mmmm-yy", "mmm d, yyyy", "mmmm d, yyyy"]
            let k = Int(m[1]!) ?? -1
            return .date(k >= 0 && k < old.count ? old[k] : "mm/dd/yyyy")
        }
        return nil
    }
    public static func parseCalc(_ js: String?) -> PdfField.Calc? {
        guard let js, let m = groups(#"AFSimple_Calculate\(\s*"(SUM|PRD|AVG|MIN|MAX)"\s*,\s*(?:new\s+Array\s*\(([^)]*)\)|\[([^\]]*)\]|"([^"]*)")"#, js),
              let op = PdfField.CalcOp(rawValue: m[1]!) else { return nil }
        var of: [String] = []
        if let list = m[2] ?? m[3] {
            let re = try! NSRegularExpression(pattern: #""((?:[^"\\]|\\.)*)"|'((?:[^'\\]|\\.)*)'"#)
            for x in re.matches(in: list, range: NSRange(list.startIndex..., in: list)) {
                let r = x.range(at: 1).location != NSNotFound ? x.range(at: 1) : x.range(at: 2)
                if let rr = Range(r, in: list) { of.append(String(list[rr]).replacingOccurrences(of: "\\\"", with: "\"").replacingOccurrences(of: "\\\\", with: "\\")) }
            }
        } else {
            of = (m[4] ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        }
        return PdfField.Calc(op: op, of: of.filter { !$0.isEmpty })
    }

    /// a field's scripts as the file keeps them (a date field always has its date format)
    public static func script(_ f: PdfField) -> PdfFormPatch.Script {
        if f.script { return PdfFormPatch.Script() }
        let fmt = f.kind == .date ? (f.format.flatMap { if case .date = $0 { return $0 }; return nil } ?? .date(dateFormats[0])) : f.kind == .text ? f.format : nil
        let js = fmt.map(formatJs)
        let calc = f.kind == .text ? f.calc.flatMap { $0.of.isEmpty ? nil : calcJs($0) } : nil
        return PdfFormPatch.Script(F: js?.F, K: js?.K, C: calc)
    }
    /// the order sums are worked out in: one that others add up comes before them; Acrobat only runs a sum listed here
    public static func calcOrder(_ fields: [PdfField]) -> [String] {
        let calcs = fields.filter { ($0.calc?.of.isEmpty == false) || $0.script }
        var names: [String] = []
        for f in calcs where !names.contains(f.name) { names.append(f.name) }
        let ofs = Dictionary(calcs.map { ($0.name, Set($0.calc?.of ?? [])) }, uniquingKeysWith: { a, b in a.union(b) })
        // a sum goes after every sum it adds up (a few rounds settle chains)
        var out: [String] = []
        var left = names
        while !left.isEmpty {
            let ready = left.filter { n in (ofs[n] ?? []).allSatisfy { !left.contains($0) || $0 == n } }
            let take = ready.isEmpty ? [left[0]] : ready
            out += take
            left.removeAll { take.contains($0) }
        }
        return out
    }

    // MARK: names

    /// "1. Full name (as on passport):" -> "Full name"
    public static func labelName(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "_", with: " ")
        if let c = t.firstIndex(where: { $0 == ":" || $0 == "：" }) { t = String(t[..<c]) }
        t = t.replacingOccurrences(of: #"\(.*?\)"#, with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: #"^[\s\d.)(\-–•☐□▢❏❑]+"#, with: "", options: .regularExpression)
        t = String(t.unicodeScalars.map { ch -> Character in
            if CharacterSet.letters.contains(ch) || CharacterSet.decimalDigits.contains(ch) || " '’/&-".unicodeScalars.contains(ch) { return Character(ch) }
            return " "
        })
        t = t.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" }).prefix(8).joined(separator: " ")
        return String(t.prefix(48)).trimmingCharacters(in: .whitespaces)
    }
    /// names for fields that have none (or share one by chance): the label, else Text1, Check Box1 …
    public static func nameAll(_ fields: [PdfField], keep: [PdfField]) -> [PdfField] {
        var used = Set(keep.map(\.name))
        return fields.map { f in
            var g = f
            g.name = freeName(f.name.isEmpty ? f.kind.base : f.name, used: used, numbered: f.name.isEmpty)
            used.insert(g.name)
            return g
        }
    }

    // MARK: filling in

    /// a number as typed into a field written in that format ("$1,234.50", "1.234,5", "12 %")
    public static func number(_ s: String, sep: Int = 0) -> Double? {
        var t = s.filter { $0.isNumber || $0 == "." || $0 == "," || $0 == "-" }
        if sep >= 2 { t = t.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".") } else { t = t.replacingOccurrences(of: ",", with: "") }
        return t.isEmpty ? nil : Double(t)
    }
    /// a sum's answer from the values of the fields it adds up (empty ones count as nothing, as Acrobat's do)
    public static func calculate(_ c: PdfField.Calc, values: [String: String], sep: Int = 0) -> Double {
        // a name can be a family ("Item" adds up Item.0, Item.1 …)
        var nums: [Double] = []
        for n in c.of {
            let hits = values.filter { $0.key == n || $0.key.hasPrefix(n + ".") }.sorted { $0.key < $1.key }
            for (_, v) in hits { nums.append(number(v, sep: sep) ?? 0) }
        }
        guard !nums.isEmpty else { return 0 }
        switch c.op {
        case .SUM: return nums.reduce(0, +)
        case .PRD: return nums.reduce(1, *)
        case .AVG: return nums.reduce(0, +) / Double(nums.count)
        case .MIN: return nums.min() ?? 0
        case .MAX: return nums.max() ?? 0
        }
    }
    /// the answer as the field keeps it (its value; the format shows it with separators and money sign)
    public static func value(_ n: Double, _ f: PdfField.Format?) -> String {
        if case .number(let dec, _, _)? = f { return String(format: "%.\(dec)f", n) }
        if n == n.rounded(), abs(n) < 1e15 { return String(Int64(n)) }
        var s = String(format: "%.6f", n)
        while s.hasSuffix("0") { s.removeLast() }
        if s.hasSuffix(".") { s.removeLast() }
        return s
    }
    /// how the field shows a number in its format (as Acrobat's AFNumber_Format and AFPercent_Format do)
    public static func shown(_ n: Double, _ f: PdfField.Format?) -> String {
        switch f {
        case .number(let dec, let sep, let cur)?:
            let neg = n < 0
            let raw = String(format: "%.\(dec)f", abs(n))
            let parts = raw.split(separator: ".", omittingEmptySubsequences: false)
            var whole = String(parts[0])
            let group = sep == 0 ? "," : sep == 2 ? "." : ""
            if !group.isEmpty, whole.count > 3 {
                var out = ""
                for (k, ch) in whole.reversed().enumerated() { if k > 0 && k % 3 == 0 { out.append(contentsOf: group.reversed()) }; out.append(ch) }
                whole = String(out.reversed())
            }
            let point = sep >= 2 ? "," : "."
            let body = parts.count > 1 ? whole + point + parts[1] : whole
            return (neg ? "-" : "") + cur + body
        case .percent(let dec)?: return String(format: "%.\(dec)f%%", n * 100)
        default: return value(n, nil)
        }
    }

    static let months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
    /// a date written in one of Acrobat's formats ("dd/mm/yyyy", "d mmm yyyy", "mmmm d, yyyy" …)
    public static func date(year: Int, month: Int, day: Int, _ fmt: String) -> String {
        var out = ""
        var i = fmt.startIndex
        func run(_ c: Character) -> Int { var k = 0; var j = i; while j < fmt.endIndex, fmt[j] == c { k += 1; j = fmt.index(after: j) }; return k }
        while i < fmt.endIndex {
            let c = fmt[i]
            let n = run(c)
            switch c {
            case "y": out += n >= 4 ? String(format: "%04d", year) : String(format: "%02d", year % 100)
            case "m": out += n >= 4 ? months[month - 1] : n == 3 ? String(months[month - 1].prefix(3)) : n == 2 ? String(format: "%02d", month) : String(month)
            case "d": out += n >= 2 ? String(format: "%02d", day) : String(day)
            default: out += String(repeating: c, count: n)
            }
            i = fmt.index(i, offsetBy: n)
        }
        return out
    }

    // MARK: finding the fields on a page

    /// a run of words on the page, in page space (y = its baseline)
    public struct Item: Equatable, Sendable {
        public var str: String, x: Double, y: Double, w: Double, h: Double
        public init(str: String, x: Double, y: Double, w: Double, h: Double) { self.str = str; self.x = x; self.y = y; self.w = w; self.h = h }
    }
    /// a page drawn as dark (1) and light (0) pixels, `scale` pixels a point, with the page box's corner at (x0, y0) in page space
    public struct Ink: Sendable {
        public var dark: [UInt8], w: Int, h: Int, scale: Double, x0: Double, y0: Double
        public init(dark: [UInt8], w: Int, h: Int, scale: Double, x0: Double = 0, y0: Double = 0) { self.dark = dark; self.w = w; self.h = h; self.scale = scale; self.x0 = x0; self.y0 = y0 }
        func toPdf(_ x: Double, _ y: Double) -> (Double, Double) { (x0 + x / scale, y0 + (Double(h) - y) / scale) }
        func at(_ x: Int, _ y: Int) -> Bool { x >= 0 && y >= 0 && x < w && y < h && dark[y * w + x] == 1 }
    }

    /**
     The fields a page asks for, found as Acrobat's "Prepare a form" finds them: boxes and table cells left empty (a small square is a
     check box), lines to write on, runs of ____ and ☐ in its words; each named from the words beside or above it ("Name:" -> Name).
     Places `taken` already covers (fields there now) are left alone.
     */
    public static func findFields(_ ink: Ink, items: [Item], page: Int, taken: [[Double]]) -> [PdfField] {
        let S = ink.scale, W = ink.w, H = ink.h
        let isFill: (String) -> Bool = { $0.allSatisfy { $0 == "_" || $0 == "." || $0.isWhitespace } }
        func wordsIn(_ r: [Double]) -> [Item] {
            items.filter { t in !t.str.trimmingCharacters(in: .whitespaces).isEmpty && !isFill(t.str) && t.x + t.w > r[0] + 1 && t.x < r[2] - 1 && t.y + t.h * 0.6 > r[1] && t.y + t.h * 0.2 < r[3] }
        }
        // horizontal and upright lines, as runs of dark pixels (a thick line is one line)
        struct HL { var x1: Double, x2: Double, y: Double, used = false }
        var hs: [HL] = []
        let minH = Int(22 * S)
        for y in 0..<H {
            var run = -1
            for x in 0...W {
                let on = x < W && ink.dark[y * W + x] == 1
                if on && run < 0 { run = x }
                if !on && run >= 0 {
                    if x - run >= minH {
                        if let k = hs.lastIndex(where: { abs($0.y - Double(y)) <= 3 && abs($0.x1 - Double(run)) <= 3 && abs($0.x2 - Double(x)) <= 3 }) { hs[k].y = (hs[k].y + Double(y)) / 2 } else { hs.append(HL(x1: Double(run), x2: Double(x), y: Double(y))) }
                    }
                    run = -1
                }
            }
        }
        // a line of words (or a dotted fill) is not a line: keep runs that are thin
        var thin = hs.filter { l in
            let m = Int(((l.x1 + l.x2) / 2).rounded())
            var t = 0
            for y in Int(l.y.rounded()) - 6...Int(l.y.rounded()) + 6 where ink.at(m, y) { t += 1 }
            return t <= 7
        }
        struct VL { var x: Double, y1: Double, y2: Double }
        var vs: [VL] = []
        let minV = Int(8 * S)
        for x in 0..<W {
            var run = -1
            for y in 0...H {
                let on = y < H && ink.dark[y * W + x] == 1
                if on && run < 0 { run = y }
                if !on && run >= 0 {
                    if y - run >= minV {
                        if let k = vs.lastIndex(where: { abs($0.x - Double(x)) <= 3 && abs($0.y1 - Double(run)) <= 3 && abs($0.y2 - Double(y)) <= 3 }) { vs[k].x = (vs[k].x + Double(x)) / 2 } else { vs.append(VL(x: Double(x), y1: Double(run), y2: Double(y))) }
                    }
                    run = -1
                }
            }
        }

        var out: [PdfField] = []
        func overlaps(_ a: [Double], _ b: [Double]) -> Bool { min(a[2], b[2]) - max(a[0], b[0]) > 2 && min(a[3], b[3]) - max(a[1], b[1]) > 2 }
        func free(_ r: [Double]) -> Bool { !taken.contains { overlaps($0, r) } && !out.contains { overlaps($0.rect, r) } }
        func pdfRect(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) -> [Double] {
            let (a, b) = ink.toPdf(x1, y2), (c, d) = ink.toPdf(x2, y1)
            return [min(a, c), min(b, d), max(a, c), max(b, d)]
        }
        func add(_ kind: PdfField.Kind, _ r: [Double], multiline: Bool = false, label: String? = nil) {
            guard r[2] - r[0] >= 6, r[3] - r[1] >= 6, free(r) else { return }
            var f = PdfField(kind: kind, page: page, rect: r)
            f.found = true
            f.multiline = multiline
            f.label = label
            out.append(f)
        }

        // boxes and table cells: two lines one above the other, cut into cells by the upright lines that join them
        thin.sort { $0.y < $1.y }
        for i in thin.indices {
            let top = thin[i]
            for j in (i + 1)..<thin.count {
                let bot = thin[j]
                let gap = bot.y - top.y
                if gap < 9 * S { continue }
                if gap > 160 * S { break }
                let x1 = max(top.x1, bot.x1), x2 = min(top.x2, bot.x2)
                if x2 - x1 < 8 * S { continue }
                let sides = vs.filter { $0.x >= x1 - 3 && $0.x <= x2 + 3 && $0.y1 <= top.y + 3 && $0.y2 >= bot.y - 3 }.map(\.x).sorted()
                if sides.count < 2 { continue }
                var cells = 0
                for k in 0..<(sides.count - 1) {
                    let a = sides[k], b = sides[k + 1]
                    if b - a < 8 * S { continue }
                    cells += 1
                    let r = pdfRect(a + 2, top.y + 2, b - 2, bot.y - 2)
                    let words = wordsIn(r)
                    let w = r[2] - r[0], h = r[3] - r[1]
                    if words.isEmpty {
                        if w <= 22 && h <= 22 && abs(w - h) <= 4 { add(.check, r) } else { add(.text, r, multiline: h > 34) }
                    } else {
                        // words at its left ("Name: [      ]"): the field is the empty rest
                        let end = words.map { $0.x + $0.w }.max() ?? r[0]
                        if w > 150 && r[2] - end > w / 2 && words.allSatisfy({ $0.x < r[0] + w / 2 }) {
                            add(.text, [end + 4, r[1], r[2], r[1] + min(h, 24)], label: words.map(\.str).joined(separator: " "))
                        }
                    }
                }
                if cells > 0 { thin[i].used = true; thin[j].used = true; break }
            }
        }
        // check boxes drawn as small squares on their own (four short lines too short for the line search)
        for v in vs {
            let hgt = v.y2 - v.y1
            if hgt > 20 * S { continue }
            guard let twin = vs.first(where: { $0.x > v.x && abs($0.x - v.x - hgt) <= 3 * S && abs($0.y1 - v.y1) <= 2 && abs($0.y2 - v.y2) <= 2 }) else { continue }
            var top = 0, bot = 0
            let y1 = Int(v.y1), y2 = Int(v.y2)
            for x in Int(v.x.rounded())...Int(twin.x) {
                if ink.at(x, y1) || ink.at(x, y1 + 1) || ink.at(x, y1 + 2) { top += 1 }
                if ink.at(x, y2 - 1) || ink.at(x, y2 - 2) || ink.at(x, y2 - 3) { bot += 1 }
            }
            let span = twin.x - v.x + 1
            if Double(top) > span * 0.8 && Double(bot) > span * 0.8 {
                let r = pdfRect(v.x + 1, v.y1 + 1, twin.x - 1, v.y2 - 1)
                if wordsIn(r).isEmpty { add(.check, r) }
            }
        }
        // lines to write on (not a box's edge, not a page-wide rule with nothing beside it, not words' underline)
        let pageW = Double(W) / S
        for l in thin where !l.used {
            let (a, b) = ink.toPdf(l.x1, l.y), (c, _) = ink.toPdf(l.x2, l.y)
            let x1 = min(a, c), x2 = max(a, c), y = b
            let onIt = items.contains { t in
                let s = t.str.trimmingCharacters(in: .whitespaces)
                return !s.isEmpty && !s.allSatisfy({ $0 == "_" }) && t.x < x2 - 2 && t.x + t.w > x1 + 2 && t.y > y - 2 && t.y < y + 10
            }
            if onIt { continue }
            let label = items.first { t in !t.str.trimmingCharacters(in: .whitespaces).isEmpty && abs(t.y - y) < 8 && t.x + t.w <= x1 + 4 && x1 - (t.x + t.w) < 60 }
            if label == nil && (l.x2 - l.x1) / S > pageW * 0.75 { continue }
            let above = items.filter { !$0.str.trimmingCharacters(in: .whitespaces).isEmpty && $0.y > y + 2 && $0.x < x2 && $0.x + $0.w > x1 }.map(\.y).min()
            let hgt = max(10, min(18, (above ?? y + 30) - y - 3))
            add(.text, [x1, y + 1, x2, y + 1 + hgt])
        }
        // runs of ____ and the box signs ☐ □ in the words
        let boxSigns: Set<Character> = ["☐", "□", "▢", "❏", "❑"]
        for t in items {
            let chars = Array(t.str)
            let per = chars.isEmpty ? 0 : t.w / Double(chars.count)
            var k = 0
            while k < chars.count {
                if chars[k] == "_" {
                    var e = k
                    while e < chars.count, chars[e] == "_" { e += 1 }
                    if e - k >= 3 {
                        let x1 = t.x + per * Double(k), x2 = x1 + per * Double(e - k)
                        let before = labelName(String(chars[..<k]))
                        add(.text, [x1, t.y - 1, x2, t.y + max(10, t.h * 1.1)], label: before.isEmpty ? nil : before)
                    }
                    k = e
                    continue
                }
                if boxSigns.contains(chars[k]) {
                    let x1 = t.x + per * Double(k), s = max(8, t.h * 0.8)
                    add(.check, [x1, t.y - t.h * 0.1, x1 + s, t.y - t.h * 0.1 + s])
                }
                k += 1
            }
        }
        // each one named from its words: to its left on the same line, else just above it
        for k in out.indices {
            let f = out[k]
            let cy = (f.rect[1] + f.rect[3]) / 2
            let real: (Item) -> Bool = { !$0.str.trimmingCharacters(in: .whitespaces).isEmpty && !$0.str.allSatisfy({ $0 == "_" || $0.isWhitespace }) }
            let left = items.filter { t in real(t) && t.x + t.w <= f.rect[0] + 3 && f.rect[0] - (t.x + t.w) < 160 && t.y < f.rect[3] && t.y + t.h > f.rect[1] - 2 }
                .max { $0.x + $0.w < $1.x + $1.w }
            let right = f.kind == .check ? items.first { t in real(t) && t.x >= f.rect[2] - 2 && t.x - f.rect[2] < 30 && abs(t.y + t.h / 2 - cy) < 8 } : nil
            let up = items.filter { t in real(t) && t.y > f.rect[3] - 2 && t.y - f.rect[3] < 22 && t.x < f.rect[2] && t.x + t.w > f.rect[0] }.min { $0.y < $1.y }
            let words = f.label ?? (f.kind == .check ? (right ?? left ?? up)?.str : (left ?? up)?.str) ?? ""
            out[k].name = labelName(words)
            out[k].label = nil
        }
        return out
    }

    // MARK: the form's data

    public enum DataKind: String, CaseIterable, Sendable {
        case xfdf, fdf, json, csv
        public var label: String {
            switch self { case .xfdf: return "XFDF (Acrobat)"; case .fdf: return "FDF (Acrobat)"; case .json: return "JSON"; case .csv: return "CSV (spreadsheet)" }
        }
    }
    public enum Value: Equatable, Sendable {
        case one(String)
        case many([String])
        public var first: String { switch self { case .one(let s): return s; case .many(let a): return a.first ?? "" } }
        public var all: [String] { switch self { case .one(let s): return s.isEmpty ? [] : [s]; case .many(let a): return a } }
    }
    public struct FieldValue: Equatable, Sendable {
        public var name: String, kind: PdfField.Kind, value: Value
        public init(name: String, kind: PdfField.Kind, value: Value) { self.name = name; self.kind = kind; self.value = value }
    }

    static func xml(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }
    static func unxml(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">").replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&apos;", with: "'")
        if let re = try? NSRegularExpression(pattern: "&#(x?)([0-9a-fA-F]+);") {
            for m in re.matches(in: t, range: NSRange(t.startIndex..., in: t)).reversed() {
                guard let r = Range(m.range, in: t), let hx = Range(m.range(at: 1), in: t), let num = Range(m.range(at: 2), in: t) else { continue }
                if let v = UInt32(t[num], radix: t[hx].isEmpty ? 10 : 16), let u = Unicode.Scalar(v) { t.replaceSubrange(r, with: String(Character(u))) }
            }
        }
        return t.replacingOccurrences(of: "&amp;", with: "&")
    }
    static func csvCell(_ s: String) -> String {
        s.contains(where: { $0 == "\"" || $0 == "," || $0 == "\n" || $0 == "\r" }) ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s
    }

    /// the form's data as a file Acrobat (XFDF, FDF), a spreadsheet (CSV) or a program (JSON) reads
    public static func dataFile(_ kind: DataKind, _ vals: [FieldValue], pdfName: String) -> String {
        switch kind {
        case .json:
            var o: [String: Any] = [:]
            for v in vals { switch v.value { case .one(let s): o[v.name] = s; case .many(let a): o[v.name] = a } }
            let d = (try? JSONSerialization.data(withJSONObject: o, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])) ?? Data("{}".utf8)
            return String(decoding: d, as: UTF8.self) + "\n"
        case .csv:
            let names = vals.map { csvCell($0.name) }.joined(separator: ",")
            let values = vals.map { v -> String in if case .many(let a) = v.value { return csvCell(a.joined(separator: "; ")) }; return csvCell(v.value.first) }.joined(separator: ",")
            return names + "\r\n" + values + "\r\n"
        case .fdf:
            let fields = vals.map { v -> String in
                let val: String
                switch v.value {
                case .many(let a): val = "[" + a.map { PdfObj.text($0).write() }.joined(separator: " ") + "]"
                case .one(let s): val = v.kind == .check || v.kind == .radio ? PdfObj.name(s).write() : PdfObj.text(s).write()
                }
                return "<< /T \(PdfObj.text(v.name).write()) /V \(val) >>"
            }.joined(separator: "\n")
            return "%FDF-1.2\n%\u{e2}\u{e3}\u{cf}\u{d3}\n1 0 obj\n<< /FDF << /Fields [\n\(fields)\n] /F \(PdfObj.text(pdfName).write()) >> >>\nendobj\ntrailer\n<< /Root 1 0 R >>\n%%EOF\n"
        case .xfdf:
            // a dotted name is a family of fields, written nested as Acrobat does
            final class Node { var kids: [(String, Node)] = []; var value: Value? }
            let root = Node()
            for v in vals {
                var n = root
                for part in v.name.split(separator: ".", omittingEmptySubsequences: false).map(String.init) {
                    if let k = n.kids.first(where: { $0.0 == part }) { n = k.1 } else { let c = Node(); n.kids.append((part, c)); n = c }
                }
                n.value = v.value
            }
            func put(_ n: Node, _ pad: String) -> String {
                n.kids.map { k, c in
                    var s = "\(pad)<field name=\"\(xml(k))\">\n"
                    if let v = c.value {
                        let list: [String] = { if case .many(let a) = v { return a }; return [v.first] }()
                        for x in list { s += "\(pad)  <value>\(xml(x))</value>\n" }
                    }
                    return s + put(c, pad + "  ") + "\(pad)</field>\n"
                }.joined()
            }
            return "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<xfdf xmlns=\"http://ns.adobe.com/xfdf/\" xml:space=\"preserve\">\n  <f href=\"\(xml(pdfName))\"/>\n  <fields>\n\(put(root, "    "))  </fields>\n</xfdf>\n"
        }
    }

    public enum DataError: Error, Equatable { case notXml, noFdf, csvShort, unreadable }

    /// a data file read back: XFDF or XML, FDF, JSON, or CSV / tab-separated (names on the first row, values on the second)
    public static func readDataFile(_ text: String) throws -> [String: Value] {
        var t = text
        if t.hasPrefix("\u{FEFF}") { t.removeFirst() }
        t = t.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasPrefix("{") {
            guard let o = try? JSONSerialization.jsonObject(with: Data(t.utf8)) as? [String: Any] else { throw DataError.unreadable }
            var out: [String: Value] = [:]
            for (k, v) in o {
                if let a = v as? [Any] {
                    out[k] = .many(a.map { "\($0)" })
                } else if v is NSNull {
                    out[k] = .one("")
                } else if let s = v as? String {
                    out[k] = .one(s)
                } else if let n = v as? NSNumber {
                    // JSON's true and false come as numbers of the "c" kind
                    out[k] = .one(String(cString: n.objCType) == "c" ? (n.boolValue ? "Yes" : "Off") : n.stringValue)
                } else {
                    out[k] = .one("\(v)")
                }
            }
            return out
        }
        if t.hasPrefix("<") { return try readXfdf(t) }
        if t.hasPrefix("%FDF") { return try readFdf(t) }
        let first = t.split(whereSeparator: { $0 == "\n" || $0 == "\r\n" || $0 == "\r" }).first.map(String.init) ?? ""
        let rows = csvRows(t, sep: first.contains("\t") ? "\t" : ",")
        guard rows.count >= 2 else { throw DataError.csvShort }
        var out: [String: Value] = [:]
        for (k, name) in rows[0].enumerated() where !name.isEmpty { out[name] = .one(k < rows[1].count ? rows[1][k] : "") }
        return out
    }

    static func readXfdf(_ t: String) throws -> [String: Value] {
        // the <field name="…"> tags, nested, and their <value>s
        guard let re = try? NSRegularExpression(pattern: #"<(/?)([A-Za-z:_-]+)((?:\s+[A-Za-z:_-]+\s*=\s*"[^"]*")*)\s*(/?)>"#), t.contains("<fields") || t.contains("<field") else { throw DataError.notXml }
        let nameRe = try! NSRegularExpression(pattern: #"name\s*=\s*"([^"]*)""#)
        var out: [String: Value] = [:]
        var path: [String] = []
        var vals: [[String]] = []
        var valueStart: String.Index?
        let ns = NSRange(t.startIndex..., in: t)
        for m in re.matches(in: t, range: ns) {
            guard let r = Range(m.range, in: t), let tagR = Range(m.range(at: 2), in: t) else { continue }
            let closing = m.range(at: 1).length > 0, selfClosing = m.range(at: 4).length > 0
            let tag = t[tagR].split(separator: ":").last.map(String.init) ?? ""
            if tag == "field" {
                if closing {
                    if let v = vals.popLast(), !v.isEmpty { out[path.joined(separator: ".")] = v.count > 1 ? .many(v) : .one(v[0]) }
                    _ = path.popLast()
                } else {
                    let attrs = Range(m.range(at: 3), in: t).map { String(t[$0]) } ?? ""
                    let n = nameRe.firstMatch(in: attrs, range: NSRange(attrs.startIndex..., in: attrs)).flatMap { Range($0.range(at: 1), in: attrs) }.map { unxml(String(attrs[$0])) } ?? ""
                    if selfClosing { continue }
                    path.append(n)
                    vals.append([])
                }
            } else if tag == "value" || tag == "value-richtext" {
                if selfClosing { if !vals.isEmpty { vals[vals.count - 1].append("") }; continue }
                if closing { if let s = valueStart, !vals.isEmpty { vals[vals.count - 1].append(unxml(String(t[s..<r.lowerBound]))) }; valueStart = nil } else { valueStart = r.upperBound }
            }
        }
        return out
    }

    static func csvRows(_ t: String, sep: Character) -> [[String]] {
        var rows: [[String]] = [[]]
        var cell = "", q = false
        let cs = Array(t)
        var i = 0
        while i < cs.count {
            let c = cs[i]
            if q {
                if c == "\"" && i + 1 < cs.count && cs[i + 1] == "\"" { cell.append("\""); i += 1 } else if c == "\"" { q = false } else { cell.append(c) }
            } else if c == "\"" { q = true } else if c == sep { rows[rows.count - 1].append(cell); cell = "" } else if c == "\n" || c == "\r" || c == "\r\n" {
                rows[rows.count - 1].append(cell); cell = ""; rows.append([])
                if c == "\r", i + 1 < cs.count, cs[i + 1] == "\n" { i += 1 }
            } else { cell.append(c) }
            i += 1
        }
        rows[rows.count - 1].append(cell)
        return rows.filter { $0.contains { !$0.isEmpty } }
    }

    static func readFdf(_ t: String) throws -> [String: Value] {
        let bytes = Array(t.unicodeScalars.map { $0.value < 256 ? UInt8($0.value) : 0x3F })
        guard let at = PdfRawFile.lastIndex(of: Array("/FDF".utf8), in: bytes) else { throw DataError.noFdf }
        var p = PdfParser(bytes, at: at + 4)
        guard let fdf = p.value()?.dict else { throw DataError.noFdf }
        var out: [String: Value] = [:]
        func one(_ v: PdfObj) -> String {
            switch v {
            case .name(let n): return n
            case .str: return v.text ?? ""
            case .num(let n): return PdfObj.num(n).write()
            case .bool(let b): return b ? "true" : "false"
            default: return ""
            }
        }
        func walk(_ list: PdfObj?, _ path: [String]) {
            guard let a = list?.array else { return }
            for f in a {
                guard let d = f.dict else { continue }
                let p2 = d["T"].map { path + [one($0)] } ?? path
                if let v = d["V"] { out[p2.joined(separator: ".")] = v.array.map { .many($0.map(one)) } ?? .one(one(v)) }
                walk(d["Kids"], p2)
            }
        }
        walk(fdf["Fields"], [])
        return out
    }
}
