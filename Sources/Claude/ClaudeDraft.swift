import SwiftUI
import NexusCore

/// The reply Claude drafted, open under what needs him on Claude › Today (Dec 28 2026, the laptop's desktop/src/claude/NeedDraft.tsx):
/// its words, who it goes to, Send, Change it, Not now. Only his press sends, and only the words shown: the draft is read again at the
/// press and Send stops if it changed; NexusCore's ReplyDraft says whether it may go from here, and why not. It goes Mail's own way
/// (MailService): it waits its few seconds on the G14 with Undo, then a reply's Needs reply comes off its conversation.
struct ClaudeMailDraft: View {
    let d: ClaudeNow.Did
    /// the mail's conversation (GmailLink)
    let thread: String
    let openMail: () -> Void
    let fold: () -> Void
    /// Send was pressed: it stays the open one, so no other Send comes up under his finger
    let sending: () -> Void
    let answered: () -> Void

    private struct Look: Equatable {
        let talk: MailBox.Conversation
        let draft: MailBox.Draft?
        let verdict: ReplyDraft.Verdict
    }
    private struct Change: Identifiable { let id = UUID(); let draft: MailBox.Draft }

    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space
    @State private var mail = MailService.shared
    @State private var look: Look?
    @State private var problem: String?
    @State private var busy = false
    @State private var change: Change?
    /// asked before it goes (a file mentioned, none attached), and the draft he pressed Send on
    @State private var worry: (words: String, draft: MailBox.Draft)?
    /// the composer closed: what waits in Gmail may be other words now
    @State private var again = 0

    /// this reply in its Undo seconds
    private var going: MailPending? { mail.pending.flatMap { $0.thread == thread ? $0 : nil } }

    private var ready: MailBox.Draft? {
        guard let look, problem == nil, look.verdict == .ready || look.verdict == .changed else { return nil }
        return look.draft
    }

    private var why: String? {
        if let problem { return problem }
        if case .no(let w) = look?.verdict { return w }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(ReplyDraft.words(look?.draft?.body ?? d.text))
                .font(.nx(.body)).foregroundStyle(Kit.ink)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("need-words")
            if let going { waits(going) } else { ways }
        }
        .claudeDraftCard()
        .task(id: "\(mail.version) \(again) \(going?.id ?? "")") {
            guard going == nil, !busy else { return }
            await read()
            if look?.verdict == .answered { answered() }
        }
        .sheet(item: $change, onDismiss: { again += 1 }) { c in MailComposer(draft: c.draft, sent: sending) }
        .confirmationDialog(worry?.words ?? "", isPresented: Binding(get: { worry != nil }, set: { if !$0 { worry = nil } }), titleVisibility: .visible) {
            if let w = worry { Button("Send anyway") { send(w.draft, sure: true) } }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func waits(_ p: MailPending) -> some View {
        HStack(spacing: 12) {
            Text(p.later ? "It goes " + MailTimes.label(p.at, now: Date()) : "Sending…").font(.nx(.callout, .medium)).foregroundStyle(Kit.muted)
            Button("Undo") { Task { await undo(p) } }.softButton().accessibilityIdentifier("need-undo")
        }
        .frame(minHeight: space.tap)
    }

    @ViewBuilder
    private var ways: some View {
        if let draft = ready, let talk = look?.talk {
            Text(ReplyDraft.goesTo(draft, in: talk))
                .font(.nx(.footnote)).foregroundStyle(Kit.muted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("need-to")
        }
        if let why {
            Text(why).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("need-why")
        }
        HStack(spacing: 10) {
            if let draft = ready {
                Button("Send") { send(draft) }.mainButton().tint(Theme.accent).disabled(busy).accessibilityIdentifier("need-send")
                Button("Change it") { change = Change(draft: draft) }.softButton().disabled(busy).accessibilityIdentifier("need-change")
            } else if why != nil {
                Button("Open the mail", action: openMail).softButton().accessibilityIdentifier("need-mail")
            } else {
                Text("Opening the draft…").font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
            ClaudeNotNow(fold: fold)
        }
    }

    // MARK: reading and sending

    /// what waits in Gmail now; `shown`: what he was looking at when he pressed Send
    @discardableResult
    private func read(shown: MailBox.Draft? = nil) async -> Look? {
        do {
            if !mail.loaded || !mail.status.connected { await mail.refresh() }
            guard mail.status.connected else { throw MailError(words: mail.problem ?? "Mail isn’t set up on this \(Device.name), so it can’t be sent from here.") }
            // (the outbox first: a reply that leaves it meanwhile is then seen in the conversation)
            let out = try await mail.call("mailOutbox")["items"]?.array ?? []
            let raw = try await mail.call("mailThread", [("id", .string(thread)), ("markRead", .bool(false))])
            guard let talk = MailBox.conversation(raw) else { throw MailError(words: "This mail can’t be read here.") }
            var draft: MailBox.Draft?
            if let m = ReplyDraft.message(talk) { draft = MailBox.draft(try await mail.call("mailDraft", [("message", .string(m))])) }
            let files: Int = raw["messages"]?.array?.last?["attachments"]?.array?.count ?? 0
            let verdict = ReplyDraft.verdict(talk, since: d.at, onWay: out.contains { $0["threadId"]?.string == thread }, files: files, draft: draft, shown: shown)
            try Task.checkCancellation()
            let l = Look(talk: talk, draft: draft, verdict: verdict)
            look = l
            problem = nil
            return l
        } catch is CancellationError {
            return nil
        } catch {
            if (error as? URLError)?.code == .cancelled { return nil }
            problem = (error as? MailError)?.words ?? error.localizedDescription
            return nil
        }
    }

    private func send(_ shown: MailBox.Draft, sure: Bool = false) {
        guard !busy else { return }
        busy = true
        Task {
            defer { busy = false }
            // it may have been changed or sent somewhere else since it was read: only what he sees here goes
            guard let now = await read(shown: shown) else { return }
            switch now.verdict {
            case .changed:
                store.toast = .init(message: "This draft was changed just now: read it again, then send.")
                return
            case .answered: answered(); return
            case .no: return
            case .ready: break
            }
            guard let draft = now.draft else { return }
            if !sure, let w = MailBox.sendWorry(kind: .draft, subject: draft.subject, body: draft.body, files: 0) { worry = (w, draft); return }
            do {
                let v = try await mail.call("mailSend", MailService.withHtml(draft) + [("undo", .bool(true))])
                sending()
                if let id = v["queued"]?.string {
                    mail.queued(MailPending(id: id, at: v["at"]?.number ?? 0, later: false, thread: thread))
                } else {
                    // (no Undo seconds set on the G14: it has gone)
                    store.toast = .init(message: "Sent")
                    await mail.answered(thread)
                }
            } catch {
                store.toast = .init(message: "Not sent: " + ((error as? MailError)?.words ?? error.localizedDescription))
            }
        }
    }

    /// back in the composer, with the words that were going (they may be his own, not Gmail's)
    private func undo(_ p: MailPending) async {
        do {
            change = Change(draft: try await mail.takeBack(p))
            store.toast = .init(message: "Not sent: back in the composer")
        } catch {
            again += 1
            store.toast = .init(message: (error as? MailError)?.words ?? error.localizedDescription)
        }
    }
}

/// A draft that is never sent from here (WhatsApp, or one whose mail can't be told): its words, and where it waits.
struct ClaudeOtherDraft: View {
    let words: String
    let openWords: String
    let canOpen: Bool
    let open: () -> Void
    let fold: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(words).font(.nx(.body)).foregroundStyle(Kit.ink)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("need-words")
            HStack(spacing: 10) {
                if canOpen { Button(openWords, action: open).softButton().accessibilityIdentifier("need-chat") }
                ClaudeNotNow(fold: fold)
            }
        }
        .claudeDraftCard()
    }
}

private struct ClaudeNotNow: View {
    let fold: () -> Void
    @Environment(\.space) private var space

    var body: some View {
        Button(action: fold) {
            Text("Not now").font(.nx(.callout)).foregroundStyle(Kit.muted)
                .padding(.horizontal, 8)
                .frame(minHeight: space.tap)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("need-fold")
    }
}

private extension View {
    func claudeDraftCard() -> some View {
        padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Kit.rests, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
    }
}
