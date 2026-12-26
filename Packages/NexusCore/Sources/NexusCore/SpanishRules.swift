import Foundation
import NexusRust

/// The laptop's Spanish rules, asked by name in the shared Rust core (nexus desktop/backend/src/shared_spanish.rs lists the names, through
/// core/ffi/src/spanish.rs): their values cross as JSON, the way the laptop's own commands take them. Spanish*.swift only turns that
/// into the screens' types. Both apps answer dev/shared/spanish.
public enum SpanishRules {
    public struct Failure: Error, CustomStringConvertible { public var message: String; public var description: String { message } }

    public static func attempt(_ what: String, _ args: JSONValue) throws -> JSONValue {
        let r = spanishAsk(what: what, args: args.text)
        if let e = r.error { throw Failure(message: e) }
        return (try? JSONValue.parse(r.json)) ?? .null
    }
    static func ask(_ what: String, _ args: KeyValuePairs<String, JSONValue> = [:]) -> JSONValue {
        (try? attempt(what, .object(args.map { ($0.key, $0.value) }))) ?? .null
    }
    static func text(_ what: String, _ args: KeyValuePairs<String, JSONValue>) -> String { ask(what, args).string ?? "" }

    /// A small YAML file as its values (an empty one is null; one that doesn't parse throws), and values as the laptop's YAML writer writes them.
    static func yaml(_ text: String) throws -> JSONValue { try attempt("yamlRead", .object([("text", .string(text))])) }
    static func yamlText(_ v: JSONValue) -> String { text("yamlText", ["value": v]) }

    /// The skills, the groups, the profile's blocks, the criteria and the words Claude is told who it is: the same for every call.
    static let facts = ask("facts")
    static func pairs(_ key: String) -> [(String, String)] {
        (facts[key]?.array ?? []).compactMap { p in p.array.flatMap { $0.count >= 2 ? ($0[0].string ?? "", $0[1].string ?? "") : nil } }
    }
}

extension JSONValue {
    /// A field as text (a number as it is written), "" when it isn't there.
    func said(_ key: String) -> String { self[key]?.asText ?? "" }
    func saidAll(_ key: String) -> [String] { (self[key]?.array ?? []).map(\.asText) }
    func rows(_ key: String) -> [JSONValue] { self[key]?.array ?? [] }
    func int(_ key: String) -> Int? { self[key]?.number.map { Int($0.rounded()) } }
    var asText: String {
        switch self {
        case .string(let s): return s
        case .null: return ""
        default: return text
        }
    }
    static func texts(_ l: [String]) -> JSONValue { .array(l.map { .string($0) }) }
    static func int(_ n: Int) -> JSONValue { .number(Double(n)) }
    static func words(_ d: [String: String]) -> JSONValue { .object(d.sorted { $0.key < $1.key }.map { ($0.key, .string($0.value)) }) }
    /// an object of texts
    var asWords: [String: String] { Dictionary((object ?? []).map { ($0.0, $0.1.asText) }, uniquingKeysWith: { $1 }) }
}
