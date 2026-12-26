import Foundation
import NexusCore
import UIKit
import WebKit

/// What the screens that are a laptop page in a web view have in common (Learn, the LaTeX editor, a book): the page and the data folder's files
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

    /// Hears what other screens and sync wrote (`changed`: the paths, nil when not known) and the app going to the background (`leave`).
    static func listen(changed: @escaping @MainActor ([String]?) -> Void, leave: @escaping @MainActor () -> Void) -> [NSObjectProtocol] {
        let nc = NotificationCenter.default
        var out: [NSObjectProtocol] = []
        for name in [NexusStore.wrote, NexusStore.readAgain] {
            // no queue: heard while a page's `telling` still says whose it is
            out.append(nc.addObserver(forName: name, object: nil, queue: nil) { n in
                let touched = n.userInfo?["touched"] as? [String]
                if Thread.isMainThread {
                    MainActor.assumeIsolated { changed(touched) }
                } else {
                    Task { @MainActor in changed(touched) }
                }
            })
        }
        for name in [UIApplication.willResignActiveNotification, UIApplication.didEnterBackgroundNotification] {
            out.append(nc.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { leave() }
            })
        }
        return out
    }

    /// Runs `js`, with which a page saves what was typed or read last: done when it has, or after 5 s. iOS is asked for the time at once,
    /// before the app is in the background.
    static func lastWords(_ web: WKWebView, _ js: String, name: String) -> Task<Void, Never> {
        let app = UIApplication.shared
        var id = UIBackgroundTaskIdentifier.invalid
        id = app.beginBackgroundTask(withName: name) {
            MainActor.assumeIsolated {
                app.endBackgroundTask(id)
                id = .invalid
            }
        }
        return Task { @MainActor in
            await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) -> Void in
                var open = true
                func finish() {
                    guard open else { return }
                    open = false
                    done.resume()
                }
                Task { @MainActor in
                    _ = try? await web.callAsyncJavaScript(js, arguments: [:], in: nil, contentWorld: .page)
                    finish()
                }
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(5))
                    finish()
                }
            }
            if id != .invalid { app.endBackgroundTask(id); id = .invalid }
        }
    }

    nonisolated static func words(_ error: Error) -> String { (error as? SharedBackend.Failure)?.description ?? error.localizedDescription }
}

/// A page's messages without its content controller keeping the screen alive.
final class WeakPageMessages: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ t: WKScriptMessageHandler) { target = t }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) { target?.userContentController(c, didReceive: m) }
}
