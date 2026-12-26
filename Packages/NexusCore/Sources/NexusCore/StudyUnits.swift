import Foundation
import NexusRust
import Yams

/// The rest of a workstream's study/ folder, by the laptop's rules in the shared Rust core (nexus core/src/study/deck.rs): study/study.yaml (where the sheets are, the
/// language), study/units.yaml (the syllabus units, each linked to its sheets) and a deck's Practice classifying (its `practice:` list,
/// unscheduled: nothing is written and FSRS is untouched). Pure.
public enum StudyUnits {
    // MARK: study/study.yaml

    public struct Config: Equatable, Sendable {
        /// The practice sheets folder, inside the workstream (default files).
        public var sheets = "files"
        /// "spanish" turns on the Spanish tools.
        public var language = ""
        public init(sheets: String = "files", language: String = "") { self.sheets = sheets; self.language = language }
    }

    public static func parseConfig(_ text: String?) -> Config {
        let c = studyConfig(text: text ?? "")
        return Config(sheets: c.sheets, language: c.language)
    }

    // MARK: study/units.yaml

    public struct Unit: Equatable, Sendable, Identifiable {
        public var code: String
        public var title: String
        /// done | partial | not-yet
        public var status: String
        public var evidence: String
        public var notes: String
        /// Extra sheets (paths in the sheets folder, or titles).
        public var sheets: [String]
        public var id: String { code + "|" + title }
    }
    public struct Theme: Equatable, Sendable, Identifiable {
        public var code: String
        public var title: String
        public var units: [Unit]
        public var id: String { code }
        /// "Reactivity 1" and "What drives chemical reactions?" from "Reactivity 1 · What drives chemical reactions?".
        public var name: (main: String, sub: String?) {
            let p = title.components(separatedBy: " · ")
            return (p[0], p.count > 1 ? p[1...].joined(separator: " · ") : nil)
        }
    }

    public static let statuses: [(id: String, label: String)] = studyStatuses().map { ($0.id, $0.label) }
    public static func statusLabel(_ s: String) -> String { statuses.first { $0.id == s }?.label ?? "Not yet" }

    public enum Units: Equatable, Sendable {
        case ok([Unit])
        case failed(String)
    }

    public static func parseUnits(_ text: String) -> Units {
        let r = studyUnits(text: text)
        if let e = r.error { return .failed(e) }
        return .ok(r.units.map { Unit(code: $0.code, title: $0.title, status: $0.status, evidence: $0.evidence, notes: $0.notes, sheets: $0.sheets) })
    }

    /// Units grouped under their theme (the code before the first dot).
    public static func themesOf(_ units: [Unit]) -> [Theme] {
        if units.isEmpty { return [] }
        return studyThemes(codes: units.map(\.code)).map { t in Theme(code: t.code, title: t.title, units: t.units.map { units[Int($0)] }) }
    }

    /// The unit being studied now (the new look's "R3.2 · now", outlined in the subject's colour): the first unit after the last
    /// done one that isn't done yet. Nothing when no unit is done yet, or every unit after the last done one is done.
    public static func current(_ units: [Unit]) -> String? {
        guard let last = units.lastIndex(where: { $0.status == "done" }) else { return nil }
        return units[(last + 1)...].first { $0.status != "done" }?.code
    }

    // MARK: Practice classifying

    public static let levels: [(id: String, label: String, has: [String])] =
        [("all", "Everything"), ("common", "Required and common"), ("required", "Required only")].map { ($0.0, $0.1, studyLevels(level: $0.0)) }

    /// The answers to choose from: the option list the deck's cards share most (strong acid / weak acid / strong base / weak base), with
    /// every practice answer in it; else the practice answers themselves, in the order they first appear.
    public static func practiceOptions(_ deck: StudyDeck) -> [String] { deck.core.practiceOptions() }

    /// The items of a round: those of the chosen level (or the given ids), shuffled by `seed`.
    public static func practiceRound(_ deck: StudyDeck, level: String = "all", ids: [String]? = nil, seed: String = "") -> [String] {
        deck.core.practiceRound(level: level, ids: ids, seed: seed)
    }

    public static func ruleOf(_ deck: StudyDeck, _ item: StudyDeck.PracticeItem) -> StudyDeck.Card? { deck.cards.first { $0.id == item.rule } }

    /// A typed answer: the whole option ("weak base") or its initials ("wb"); "weak" alone is not enough.
    public static func practiceCheck(_ typed: String, _ item: StudyDeck.PracticeItem) -> StudyDeck.Verdict {
        StudyDeck.Verdict(studyPracticeCheck(typed: typed, answer: item.answer))
    }
}

/// YAML read as the laptop's `yaml` package reads it (the core schema): plain true / false, null / ~, integers and floats are those;
/// everything else (dates included) is a string. As JSONValue, maps keep their order.
enum YamlJS {
    static func parseThrowing(_ text: String) throws -> JSONValue? {
        guard let n = try Yams.compose(yaml: text) else { return nil }
        return value(n)
    }
    static func parse(_ text: String) -> JSONValue? { (try? parseThrowing(text)) ?? nil }

    static func value(_ n: Node) -> JSONValue {
        switch n {
        case .scalar(let s): return scalar(s)
        case .sequence(let seq): return .array(seq.map(value))
        case .mapping(let m):
            var out: [(String, JSONValue)] = []
            for (k, v) in m {
                let key = string(value(k))
                if let i = out.firstIndex(where: { $0.0 == key }) { out[i].1 = value(v) } else { out.append((key, value(v))) }
            }
            return .object(out)
        default: return .null
        }
    }

    static func scalar(_ s: Node.Scalar) -> JSONValue { s.style == .plain ? plain(s.string) : .string(s.string) }

    /// A plain (unquoted) scalar's value.
    static func plain(_ t: String) -> JSONValue {
        if ["", "~", "null", "Null", "NULL"].contains(t) { return .null }
        if ["true", "True", "TRUE"].contains(t) { return .bool(true) }
        if ["false", "False", "FALSE"].contains(t) { return .bool(false) }
        if RX.test("^[-+]?[0-9]+$", t), let d = Double(t) { return .number(d) }
        if RX.test("^0o[0-7]+$", t), let i = Int(t.dropFirst(2), radix: 8) { return .number(Double(i)) }
        if RX.test("^0x[0-9a-fA-F]+$", t), let i = Int(t.dropFirst(2), radix: 16) { return .number(Double(i)) }
        if RX.test(#"^[-+]?(\.[0-9]+|[0-9]+(\.[0-9]*)?)([eE][-+]?[0-9]+)?$"#, t), let d = Double(t) { return .number(d) }
        if RX.test(#"^[-+]?\.(inf|Inf|INF)$"#, t) { return .number(t.hasPrefix("-") ? -.infinity : .infinity) }
        if RX.test(#"^\.(nan|NaN|NAN)$"#, t) { return .number(.nan) }
        return .string(t)
    }

    /// JavaScript's truthiness.
    static func truthy(_ v: JSONValue?) -> Bool {
        switch v {
        case nil, .null?: return false
        case .bool(let b)?: return b
        case .number(let n)?: return n != 0 && !n.isNaN
        case .string(let s)?: return !s.isEmpty
        default: return true
        }
    }

    /// JavaScript's String(v) (undefined -> "undefined" is never wanted here: nil gives "").
    static func string(_ v: JSONValue?) -> String {
        switch v {
        case nil: return ""
        case .null?: return "null"
        case .bool(let b)?: return b ? "true" : "false"
        case .number(let n)?: return numberText(n)
        case .string(let s)?: return s
        case .array(let a)?: return a.map { x -> String in if case .null = x { return "" }; return string(x) }.joined(separator: ",")
        case .object?: return "[object Object]"
        }
    }

    static func numberText(_ n: Double) -> String {
        if n.isNaN { return "NaN" }
        if n.isInfinite { return n < 0 ? "-Infinity" : "Infinity" }
        if n == n.rounded(), abs(n) < 1e21 { return String(format: "%.0f", n) }
        return "\(n)"
    }
}
