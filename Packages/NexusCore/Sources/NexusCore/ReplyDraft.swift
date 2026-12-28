import Foundation

/// A reply Claude drafted, open under what needs him on Claude › Today: may it be sent from here, and if not, why (the laptop's
/// claude/NeedDraft.tsx). Nothing goes without his press, and only exactly the words he was shown: a draft with nobody in To, with a
/// file in it, one a newer mail came after, one on its way or gone, or one that can't be read is sent from the mail instead. Asked
/// twice with the same rules: when the draft opens, and again at the press with what he was looking at as `shown`.
public enum ReplyDraft {
    public enum Verdict: Equatable, Sendable {
        case ready
        /// the draft isn't what he was shown any more: he reads it again, then sends
        case changed
        /// he wrote last: nothing to send
        case answered
        case no(String)
    }

    /// the message that holds the draft, when it is the conversation's last: what to read with `mailDraft`
    public static func message(_ c: MailBox.Conversation) -> String? {
        guard let last = c.messages.last, last.draft else { return nil }
        return last.id
    }

    /// `since`: when Claude drafted it (ms). `onWay`: a reply in this conversation waits in the outbox. `files`: how many files the
    /// draft's message holds, as the mail says it. `draft`: what `mailDraft` read, nil when it couldn't. `shown`: what he was looking
    /// at when he pressed Send, nil when it only opens.
    public static func verdict(_ c: MailBox.Conversation, since: Double, onWay: Bool, files: Int, draft: MailBox.Draft?, shown: MailBox.Draft? = nil) -> Verdict {
        if onWay { return .no("A reply is on its way already.") }
        guard let last = c.messages.last else { return .no("This mail has nothing in it to answer.") }
        if last.mine && !last.draft && last.at >= since { return .answered }
        let newer = "A newer mail came after this draft: read that first."
        guard last.draft else {
            return .no(c.messages.contains(where: \.draft) ? newer : "This draft isn’t waiting in Gmail any more.")
        }
        if c.messages.contains(where: { !$0.draft && $0.at > last.at }) { return .no(newer) }
        if files > 0 || !last.attachments.isEmpty { return .no("It has a file with it, so it is sent from the mail.") }
        // (without the draft's own id Gmail would keep the draft after sending its words)
        guard let d = draft, !d.draftId.isEmpty else { return .no("This draft can’t be read here, so it is sent from the mail.") }
        if !d.files.isEmpty { return .no("It has a file with it, so it is sent from the mail.") }
        if MailBox.addresses(d.to).isEmpty { return .no("Nobody is in To yet: add who it goes to in the mail.") }
        let everyone = MailBox.addresses(d.to) + MailBox.addresses(d.cc) + MailBox.addresses(d.bcc)
        if let bad = everyone.first(where: { !MailBox.isAddress($0) }) { return .no("\(bad) isn’t an email address: put it right in the mail.") }
        if words(d.body).isEmpty { return .no("There are no words in it yet: write them in the mail.") }
        if let shown, !same(shown, d) { return .changed }
        return .ready
    }

    public static func same(_ a: MailBox.Draft, _ b: MailBox.Draft) -> Bool {
        a.draftId == b.draftId && a.to == b.to && a.cc == b.cc && a.bcc == b.bcc && a.subject == b.subject && a.body == b.body
    }

    /// what he wrote, without the mail quoted under it
    public static func words(_ body: String) -> String {
        var s = body.replacingOccurrences(of: "\r\n", with: "\n")
        if let r = s.range(of: "(^|\\n)On [^\\n]+wrote:\\s*\\n>", options: .regularExpression) { s = String(s[..<r.lowerBound]) }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// "To Ms Rao (rao@school.example), cc …": by the name the conversation has for a bare address, and always the address too, so
    /// the wrong person is seen before Send
    public static func goesTo(_ d: MailBox.Draft, in c: MailBox.Conversation) -> String {
        func who(_ s: String) -> String {
            let a = MailBox.address(s)
            var n = MailBox.name(s)
            if n == a { n = c.messages.first { !$0.mine && $0.fromAddr.lowercased() == a && $0.from != $0.fromAddr }?.from ?? a }
            return n == a || n.isEmpty ? a : "\(n) (\(a))"
        }
        func line(_ s: String) -> String { MailBox.addresses(s).map(who).joined(separator: ", ") }
        var out = "To " + line(d.to)
        if !MailBox.addresses(d.cc).isEmpty { out += ", cc " + line(d.cc) }
        if !MailBox.addresses(d.bcc).isEmpty { out += ", bcc " + line(d.bcc) }
        return out
    }
}
