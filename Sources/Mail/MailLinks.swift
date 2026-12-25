import SwiftUI
import NexusCore

/// Every email opens in Mail (Dec 21 2026: a task's From, To confirm, a notice, Claude's memory, a link in a chat opened Gmail on the
/// web while Home's Needs reply opened Mail). Every link the app opens goes through `open` first (RootView's openURL), as on the
/// laptop (desktop/src/api.ts openUrl); Gmail on the web only when Mail isn't set up, or doesn't have that conversation (MailReader).
@MainActor
enum MailLinks {
    /// the web link each conversation was opened from, for Mail's fallback to Gmail on the web
    private static var webOf: [String: String] = [:]

    /// a Gmail link's conversation in Mail, a shared design in the app (StudioDesignBox); false when it is neither, or Mail isn't set
    /// up here (Gmail on the web has it then)
    @discardableResult
    static func open(_ url: URL) -> Bool {
        if StudioDesignBox.open(url) { return true }
        if EmailLink.isOne(url.absoluteString) { return write(url) }
        guard let id = GmailLink.thread(url.absoluteString) else { return false }
        let mail = MailService.shared
        guard !mail.loaded || mail.status.connected else { return false }
        webOf[id] = url.absoluteString
        mail.openNext = id
        WindowRouter.shared.link = URL(string: "nexus://mail")
        return true
    }

    /// an email link (mailto:): a new email in Mail, filled in from it (he sends it); false when Mail isn't set up here, and the
    /// iPad's own mail app has it then. Only links pressed inside Nexus: iOS gives other apps' links to Nexus only with Apple's
    /// default-mail-app entitlement, which the free signing can't have
    private static func write(_ url: URL) -> Bool {
        let mail = MailService.shared
        guard !mail.loaded || mail.status.connected else { return false }
        mail.writeNext = url
        WindowRouter.shared.link = URL(string: "nexus://mail")
        return true
    }

    /// a conversation's id to Mail (a To confirm row, a reply someone sent): its Gmail link kept for the fallback
    static func open(id: String) {
        MailService.shared.openNext = id
        WindowRouter.shared.link = URL(string: "nexus://mail")
    }

    /// Gmail on the web at a conversation Mail can't show
    static func web(_ id: String) -> URL? { GmailLink.web(id, from: webOf[id]) }

    /// a link a UIKit view or a web page opens (they don't come through RootView's openURL): Mail first, else the system
    static func follow(_ url: URL) { if !open(url) { outside(url) } }

    /// the system's own way, past the override (Mail's "Open in Gmail", the fallback)
    static func outside(_ url: URL) { UIApplication.shared.open(url) }
}
