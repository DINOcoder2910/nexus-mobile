import Foundation

/// Undo of an Add in To confirm. What a mail or a chat asks waits in its own file (`suggest/pending/<kind>-<key>.json`, nexus
/// suggest.rs); Add takes the ask out of it as it makes the task, and the change log's Undo knows only the task. The asks an Add took
/// out go back in here, each where it stood; what else came into the file or left it since stays as it is now.
public enum AskBack {
    public static let folder = "suggest/pending"

    /// The file with the asks back in it. `before` and `after`: the file round the Add; `now`: as it is at the Undo (nil: no file).
    /// nil when there is nothing to put back.
    public static func file(before: String, after: String?, now: String?) -> String? {
        guard let old = try? JSONValue.parse(before) else { return nil }
        let was = asks(old), left = ids(after)
        let current: JSONValue
        if let now {
            // (a file that doesn't read is not written over)
            guard let v = try? JSONValue.parse(now), v.object != nil else { return nil }
            current = v
        } else { current = old.setting("suggestions", .array([])) }
        var list = asks(current)
        var here = Set(list.compactMap { $0["id"]?.string })
        var changed = false
        for (i, x) in was.enumerated() {
            guard let id = x["id"]?.string, !left.contains(id), !here.contains(id) else { continue }
            list.insert(x, at: min(i, list.count))
            here.insert(id)
            changed = true
        }
        return changed ? current.setting("suggestions", .array(list)).text + "\n" : nil
    }

    private static func asks(_ v: JSONValue) -> [JSONValue] { v["suggestions"]?.array ?? [] }
    private static func ids(_ text: String?) -> Set<String> {
        guard let text, let v = try? JSONValue.parse(text) else { return [] }
        return Set(asks(v).compactMap { $0["id"]?.string })
    }
}
