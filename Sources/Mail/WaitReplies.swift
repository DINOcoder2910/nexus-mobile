import Foundation
import NexusCore

/// "They replied" on the iPad and iPhone (Dec 4 2026, the laptop's waitreply.rs `waitReplies`): a task waiting on someone whose
/// answer came, by mail or in a followed WhatsApp chat. Asked through the hub like Mail (MailService), so it needs Mail set up on
/// the G14; read only, nothing is sent. The task panel says who replied, with Open it and Stop waiting; Tasks' cards say it too.
@MainActor
@Observable
final class WaitReplies {
    static let shared = WaitReplies()

    struct Reply: Equatable {
        var from: String
        var kind: String
        var line: String
        /// the mail conversation to open, when the answer came by mail
        var thread: String?
    }

    /// The answers by task id.
    private(set) var byTask: [String: Reply] = [:]
    @ObservationIgnored private var lastLook = Date.distantPast

    /// Asks again at most every two minutes (each screen that shows waiting tasks asks when it appears).
    func look(force: Bool = false) async {
        if !force && Date().timeIntervalSince(lastLook) < 120 { return }
        lastLook = Date()
        let mail = MailService.shared
        if !mail.loaded { await mail.refresh() }
        guard mail.status.connected else { return }
        guard let v = try? await mail.call("waitReplies") else { return }
        var out: [String: Reply] = [:]
        for it in v["items"]?.array ?? [] {
            guard let id = it["id"]?.string else { continue }
            let open: JSONValue? = it["open"]
            let place: String = open?["place"]?.string ?? ""
            let thread: String? = place == "mail" ? open?["at"]?.string : nil
            out[id] = Reply(from: it["from"]?.string ?? "", kind: it["kind"]?.string ?? "mail", line: it["line"]?.string ?? "", thread: thread)
        }
        byTask = out
    }

    /// Stop waiting: the answer is no longer shown.
    func forget(_ id: String) { byTask[id] = nil }
}
