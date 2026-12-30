import Foundation
import NexusCore

/// The Wallet in a conversation (nexus docs/wallet.md "Claude, and everything else that reads"). A secret Claude was given stands on the
/// screen while the Wallet is open; in everything kept, and everywhere once it closes, it is dots.
extension ClaudeConversation {
    // MARK: the tools

    /// He talks with it: what it says is read aloud.
    var aloud: Bool { (TalkSession.shared.phase != .off && TalkSession.shared.key == key) || (key == "main" && LiveSession.shared.on) }

    /// One of the Wallet's tools. Closed: a line with a button that opens it, and nothing is tried again by itself.
    func wallet(_ tool: String, _ json: String) async -> (text: String, did: String?) {
        if aloud { return (WalletClaude.aloud, nil) }
        let w = WalletModel.shared
        guard w.isOpen else { return (door(), nil) }
        if let no = await ClaudeClient.keepsAsk() { return (no, nil) }
        // from here on whoever answers keeps no record of this conversation
        quiet = true
        sessionId = nil
        do {
            let i = try ClaudeDo.input(json)
            let chat = hidden.cover(title)
            switch tool {
            case "wallet_find":
                let t = try await w.claudeFind(i, chat: chat)
                looked(tool)
                return (t, nil)
            case "wallet_read":
                let r = try await w.claudeItem(i)
                guard let field = try WalletClaude.secret(r, i) else {
                    let t = try w.claudeRead(r, chat: chat)
                    looked(tool)
                    return (t, nil)
                }
                if outside {
                    guard await ask(WalletClaude.question(r, field)) else { return (w.isOpen ? WalletClaude.notNow : door(), nil) }
                }
                let t = try await w.claudeSecret(r, field, chat: chat) { v in
                    self.hidden.add(v)
                    self.holdsSecret = true
                }
                if !outside { looked(tool) }
                return (t, nil)
            default:
                let done = try await w.claudeChange(i)
                if let c = done.card {
                    var item = ChatItem(kind: .did, text: c.words, state: .accepted)
                    item.area = c.area; item.undo = c.undo
                    items.append(item)
                }
                bump(); save()
                return (done.text, done.card?.words)
            }
        } catch is WalletModel.ClosedToClaude {
            return (door(), nil)
        } catch {
            return ("It didn't work: \(error)", nil)
        }
    }

    private func looked(_ tool: String) {
        items.append(ChatItem(kind: .lookup, text: ClaudeDo.line(tool, "")))
        bump(); save()
    }
    private func door() -> String {
        if items.last(where: { $0.kind == .user || $0.door == true })?.door != true {
            var item = ChatItem(kind: .note, text: "The Wallet is closed. Claude can look once it is open.")
            item.door = true
            items.append(item)
            bump(); save()
        }
        return WalletClaude.closed
    }

    // MARK: "Give Claude the PIN of …?"

    /// Waits for his press. Stop, Not now and a closed Wallet all mean no.
    private func ask(_ words: String) async -> Bool {
        guard !Task.isCancelled, giving == nil else { return false }
        var item = ChatItem(kind: .did, text: words, state: .pending)
        item.area = "Wallet"; item.tool = ChatItem.give
        items.append(item)
        status = "Waiting for you"
        bump(); save()
        let yes = await withCheckedContinuation { giving = (item.id, $0) }
        status = "Thinking"
        return yes && WalletModel.shared.isOpen && !Task.isCancelled
    }
    func answerGive(_ yes: Bool) {
        guard let g = giving else { return }
        giving = nil
        if let i = items.firstIndex(where: { $0.id == g.id }) { items[i].state = yes ? .accepted : .rejected }
        bump(); save()
        g.answer.resume(returning: yes)
    }

    /// A web page is the one way out of here that nobody presses: while a secret is in the conversation, Claude opens and fetches none.
    func carriesSecret(_ tool: String, _ json: String) -> String? {
        guard !hidden.isEmpty else { return nil }
        let link = tool == "capture" && !((try? ClaudeDo.input(json))?["url"]?.string ?? "").isEmpty
        return tool == "web_tabs_do" || link ? "Not in a conversation that holds a secret from the Wallet: put the link in your reply and he opens it himself." : nil
    }

    // MARK: dots

    var closedNow: Bool { !hidden.isEmpty && !WalletModel.shared.isOpen }
    /// `t` as the conversation may keep it now.
    func kept(_ t: String) -> String { closedNow ? hidden.cover(t) : t }

    /// The Wallet closed: dots everywhere at once. The values go now, or with the answer that is still coming.
    func walletClosed() {
        answerGive(false)
        for i in items.indices { items[i] = withoutUndo(items[i]) }
        coverIfClosed()
        if !busy { forgetWallet() }
        bump(); save()
    }
    func turnEnded() {
        guard !WalletModel.shared.isOpen else { return }
        coverIfClosed()
        for i in items.indices { items[i] = withoutUndo(items[i]) }
        forgetWallet()
    }
    func forgetWallet() { hidden = WalletDots(); holdsSecret = false }

    func coverIfClosed() {
        guard closedNow else { return }
        items = items.map(covered)
        history = history.map { m in
            ClaudeMessage(role: m.role, content: m.content.map { b in
                if case .text(let t) = b { return .text(hidden.cover(t)) }
                return b
            })
        }
        streaming = hidden.cover(raw, streaming: true)
        unread = hidden.cover(unread)
        if let l = lastPrompt { lastPrompt = (hidden.cover(l.shown), hidden.cover(l.prompt)) }
        accepted = accepted.map { hidden.cover($0) }
        rejected = rejected.map { hidden.cover($0) }
        failed = failed.map { hidden.cover($0) }
        undone = undone.map { hidden.cover($0) }
    }

    /// An item as the file on the device has it: dots, no way back for a change in the Wallet, and no question left open.
    func forFile(_ it: ChatItem) -> ChatItem {
        var x = withoutUndo(covered(it))
        if x.gives, x.state == .pending { x.state = .rejected }
        return x
    }

    private func withoutUndo(_ it: ChatItem) -> ChatItem {
        guard it.undo?.wallet != nil else { return it }
        var x = it
        x.undo = nil
        if x.state == .accepted { x.problem = WalletModel.changeItThere }
        return x
    }

    private func covered(_ it: ChatItem) -> ChatItem {
        guard !hidden.isEmpty else { return it }
        var x = it
        x.text = hidden.cover(it.text)
        x.problem = it.problem.map { hidden.cover($0) }
        x.old = it.old.map { hidden.cover($0) }
        x.new = it.new.map { hidden.cover($0) }
        x.rows = it.rows?.map { hidden.cover($0) }
        x.input = it.input.map { hidden.cover($0) }
        x.before = it.before.map { hidden.cover($0) }
        x.after = it.after.map { hidden.cover($0) }
        // dots are never written into a file or a calendar: a change that held a secret can't be accepted or taken back from here any more
        if x.before != it.before || x.after != it.after || x.new != it.new || x.input != it.input {
            x.before = nil; x.after = nil
            if it.state == .pending || it.state == .accepted {
                x.problem = it.state == .pending ? "It held a secret from the Wallet, which has closed. Ask Claude again." : "Saved. It holds a secret from the Wallet, so it can’t be taken back from here any more."
                x.state = it.state == .pending ? .stale : .failed
            }
        }
        if let u = it.undo, let d = try? JSONEncoder().encode(u), hidden.holds(String(decoding: d, as: UTF8.self)) { x.undo = nil }
        return x
    }
}
