import Foundation
import NexusCore
import WebKit

/// What the screens that are a laptop page in a web view have in common (Learn, the LaTeX editor): the page and the data folder's files
/// under the screen's own address, a command answered by the shared Rust backend off the main thread, and the reply.
@MainActor
enum WebPageHost {
    /// Answers `task`: the page itself for one of `names` ("/learn.html", "/"), a file of the data folder for `/file/<path>`.
    static func serve(_ task: WKURLSchemeTask, names: Set<String>, folder: URL, page: () -> Data?) {
        guard let url = task.request.url else { return }
        let path = url.path
        var data: Data?
        var type = "text/html"
        if names.contains(path) {
            data = page()
        } else if path.hasPrefix("/file/") {
            let rel = String(path.dropFirst(6))
            let file = folder.appendingPathComponent(rel).standardizedFileURL
            // only what is inside the data folder
            if file.path.hasPrefix(folder.standardizedFileURL.path + "/") {
                data = try? Data(contentsOf: file)
                type = mime(file.pathExtension)
            }
        }
        guard let data else {
            task.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        let head = ["Content-Type": type, "Content-Length": String(data.count), "Access-Control-Allow-Origin": "*"]
        if let r = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: head) { task.didReceive(r) }
        task.didReceive(data)
        task.didFinish()
    }

    nonisolated static func mime(_ ext: String) -> String {
        switch ext.lowercased() {
        case "mp4", "m4v": return "video/mp4"
        case "mov": return "video/quicktime"
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "svg": return "image/svg+xml"
        case "webm": return "video/webm"
        case "pdf": return "application/pdf"
        default: return "application/octet-stream"
        }
    }

    /// A page's `{id, cmd, args}`; nil for anything else.
    static func ask(_ message: WKScriptMessage) -> (id: Int, cmd: String, args: JSONValue)? {
        guard let d = message.body as? [String: Any], let id = d["id"] as? Int, let cmd = d["cmd"] as? String else { return nil }
        var args = JSONValue.object([])
        if let a = d["args"], let data = try? JSONSerialization.data(withJSONObject: a), let v = try? JSONValue.parse(String(decoding: data, as: UTF8.self)), v.object != nil {
            args = v
        }
        return (id, cmd, args)
    }

    /// The JavaScript that hands the page its answer (`json` is JSON already).
    nonisolated static func reply(_ id: Int, _ json: String, _ err: String?) -> String {
        let e = err.map { JSONValue.string($0).text } ?? "undefined"
        return "window.__nexusReply && __nexusReply(\(id), \(json), \(e))"
    }

    nonisolated static func words(_ error: Error) -> String { (error as? SharedBackend.Failure)?.description ?? error.localizedDescription }
}

/// A page's messages without its content controller keeping the screen alive.
final class WeakPageMessages: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ t: WKScriptMessageHandler) { target = t }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) { target?.userContentController(c, didReceive: m) }
}
