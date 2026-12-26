import Foundation
import NexusRust

/// An area of the laptop's rules, asked by name in the shared Rust core (nexus core/ffi/src/rules.rs; the backend's shared_<area>.rs lists
/// the names): their values cross as JSON, as the laptop's own commands take them. SpanishRules is the same for Spanish.
public struct SharedRules: Sendable {
    public struct Failure: Error, CustomStringConvertible { public var message: String; public var description: String { message } }
    let area: String
    public static let english = SharedRules(area: "english")
    /// a sheet uploaded, and a sheet's label (shared_upload.rs)
    public static let upload = SharedRules(area: "upload")

    public func attempt(_ what: String, _ args: JSONValue) throws -> JSONValue {
        let r = rulesAsk(area: area, what: what, args: args.text)
        if let e = r.error { throw Failure(message: e) }
        return (try? JSONValue.parse(r.json)) ?? .null
    }
    func ask(_ what: String, _ args: KeyValuePairs<String, JSONValue> = [:]) -> JSONValue {
        (try? attempt(what, .object(args.map { ($0.key, $0.value) }))) ?? .null
    }
    func text(_ what: String, _ args: KeyValuePairs<String, JSONValue>) -> String { ask(what, args).string ?? "" }
}
