import NexusCore
import SwiftUI

/// What Mail's Needs you holds (NexusCore MailNeeds), gathered as the laptop's NeedsMail.tsx does: from the lists the G14 keeps, then
/// from Gmail itself when the counts changed, else at most once a minute.
@MainActor
@Observable
final class MailNeedsLook {
    /// nil until the first look
    private(set) var needs: [MailNeeds.Need]?
    /// drafts too old or empty to wait for him: a count that opens Drafts
    private(set) var older = 0
    /// why nothing could be asked, while there is nothing to show
    private(set) var problem: String?

    @ObservationIgnored private var askedAt = Date.distantPast
    @ObservationIgnored private var askedFor = ""
    @ObservationIgnored private var lost: String?
    @ObservationIgnored private var inbox: [MailBox.Row] = []
    /// whose turn it was in a conversation as it stood: read once for each state of it
    @ObservationIgnored private var turns: [String: MailNeeds.Need] = [:]
    private var mail: MailService { MailService.shared }

    /// `inbox`: the Inbox's rows when the list shows them (nil: another list, the last ones hold)
    func look(reads: [String: MailBox.Read], inbox rows: [MailBox.Row]?) async {
        guard mail.status.connected else { return }
        if let rows { inbox = rows }
        let s = mail.status
        let counts = "\(s.email) \(s.flagged) \(mail.version) " + s.duetLabels.map { "\($0.id):\($0.count)" }.joined(separator: ",")
        if let kept = await lists("mailCached") { await show(kept, reads) }
        guard !Task.isCancelled, askedFor != counts || Date().timeIntervalSince(askedAt) > 60 else { return }
        let fresh = await lists("mailList")
        guard !Task.isCancelled else { return }
        if let fresh {
            askedAt = Date()
            askedFor = counts
            problem = nil
            await show(fresh, reads)
        } else if needs?.isEmpty ?? true {
            problem = lost ?? "Mail couldn\u{2019}t be read."
        }
    }

    private func lists(_ cmd: String) async -> MailNeeds.Lists? {
        let s = mail.status
        var out = MailNeeds.Lists()
        guard let flagged = await rows(cmd, "flagged"), let drafts = await rows(cmd, "drafts") else { return nil }
        out.flagged = flagged
        out.drafts = drafts
        if let id = MailNeeds.label(s, "deadline") {
            guard let due = await rows(cmd, "label:" + id) else { return nil }
            out.due = due
        }
        if let id = MailNeeds.label(s, "waiting on them") {
            guard let waiting = await rows(cmd, "label:" + id) else { return nil }
            out.waiting = waiting
        }
        if s.snoozed > 0, let v = try? await mail.call("mailSnoozed") { out.waiting += MailBox.rows(v).filter(\.nudge) }
        if inbox.isEmpty, let first = await rows("mailCached", "inbox") { inbox = first }
        out.inbox = inbox
        return out
    }

    private func rows(_ cmd: String, _ view: String) async -> [MailBox.Row]? {
        do { return MailBox.rows(try await mail.call(cmd, [("view", .string(view))])) } catch {
            let said: String = (error as? MailError)?.words ?? error.localizedDescription
            lost = MailBox.isSlow(said) ? MailBox.slowWords : said
            return nil
        }
    }

    private func show(_ lists: MailNeeds.Lists, _ reads: [String: MailBox.Read]) async {
        let now: Double = Date().timeIntervalSince1970 * 1000
        let found = MailNeeds.gather(lists, reads: reads, today: Days.today(), now: now)
        older = MailNeeds.older(lists, now: now)
        if needs == nil && !Task.isCancelled { needs = found }
        var exact: [MailNeeds.Need] = []
        for n in found { exact.append(await turn(n)) }
        guard !Task.isCancelled else { return }
        let next = MailNeeds.sorted(exact)
        if next != needs { withAnimation(Kit.snap) { needs = next } }
    }

    /// the conversation read for when they last wrote (never marking it read)
    private func turn(_ n: MailNeeds.Need) async -> MailNeeds.Need {
        guard n.kind == .wait || (n.kind == .reply && n.row.count > 1) else { return n }
        let key = "\(n.id) \(n.row.at) \(n.row.count)"
        var out = n
        if let t = turns[key] {
            out.row.at = t.row.at
            out.row.from = t.row.from
            return out
        }
        guard !Task.isCancelled, let v = try? await mail.call("mailThread", [("id", .string(n.row.id)), ("markRead", .bool(false))]),
              let c = MailBox.conversation(v) else { return n }
        out = MailNeeds.turn(n, in: c)
        turns[key] = out
        return out
    }
}
