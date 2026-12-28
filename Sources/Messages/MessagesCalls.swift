import Foundation
import NexusCore

/// Who is in a group call (a voice room): a device that hasn't said `here` for a minute has gone (the laptop's msg.rs `presence`).
struct LivePerson: Equatable {
    var id: String
    var name: String
    var at: Double
}
struct LiveCall: Equatable {
    var call: String
    var video: Bool
    var since: Double
    var devs: [String: LivePerson]
}

/// Calls on the iPad and iPhone: the laptop's call page (Resources/Tools/calls.html, CallWeb.swift) asks for these by name, the
/// same commands the laptop's backend answers (msg.rs): the status, waiting for a change, the signals that came in, sending one,
/// the relay's ICE servers, the call's line in the chat, and the chat inside a call.
extension MessagesService {
    private func nowMs() -> Double { Date().timeIntervalSince1970 * 1000 }

    /// a call signal that came in (sealed like a message, never kept)
    func signal(conv: String, from: String, dev: String, body: JSONValue) {
        let call = body["call"]?.string ?? ""
        let kind = body["kind"]?.string ?? ""
        presence(conv: conv, call: call, kind: kind, who: from, dev: dev, video: body["video"]?.bool == true)
        if kind == "ring" && from != me {
            var title = ""
            if let c = convs.first(where: { $0.id == conv }) { title = self.title(c) }
            ring = .object([("call", .string(call)), ("conv", .string(conv)), ("from", .string(from)), ("name", .string(name(from))),
                            ("video", .bool(body["video"]?.bool == true)), ("at", .number(nowMs())), ("group", .bool(body["group"]?.bool == true)), ("title", .string(title))])
        } else if ring?["call"]?.string == call {
            let mine = from == me && (kind == "answer" || kind == "decline" || kind == "join")
            let empty = kind == "leave" && live[conv] == nil
            if mine || kind == "end" || empty { ring = nil }
        }
        sig += 1
        var b = body
        b = b.setting("n", .number(Double(sig)))
        b = b.setting("conv", .string(conv))
        b = b.setting("from", .string(from))
        b = b.setting("dev", .string(dev))
        b = b.setting("name", .string(name(from)))
        signals.append(b)
        if signals.count > 100 { signals.removeFirst(signals.count - 100) }
        bump()
    }

    /// the call going on in a chat, while someone in it was heard in the last minute
    func callGoing(_ conv: String) -> LiveCall? {
        guard let e = live[conv] else { return nil }
        let now = nowMs()
        return e.devs.values.contains { now - $0.at <= 60_000 } ? e : nil
    }

    enum StudyRoomState { case none, open, mine }
    /// a study group's room: nobody in it, someone, or this device too
    func studyRoom(_ conv: String) -> StudyRoomState {
        guard let e = callGoing(conv) else { return .none }
        return e.devs[account?.device ?? ""] == nil ? .open : .mine
    }

    func presence(conv: String, call: String, kind: String, who: String, dev: String, video: Bool) {
        let now = nowMs()
        switch kind {
        case "ring", "join", "here":
            var e = live[conv] ?? LiveCall(call: call, video: video, since: now, devs: [:])
            if e.call != call {
                var gone = true
                for (_, p) in e.devs where now - p.at <= 60_000 { gone = false }
                if !gone { return }
                e = LiveCall(call: call, video: video, since: now, devs: [:])
            }
            e.devs[dev] = LivePerson(id: who, name: name(who), at: now)
            live[conv] = e
        case "leave":
            guard var e = live[conv], e.call == call else { return }
            e.devs[dev] = nil
            live[conv] = e.devs.isEmpty ? nil : e
        case "end":
            if live[conv]?.call == call { live[conv] = nil }
        default:
            break
        }
    }

    private func ringing() -> JSONValue {
        guard let r = ring else { return .null }
        let at: Double = r["at"]?.number ?? 0
        return nowMs() - at < 45_000 ? r : .null
    }
    private func calls() -> JSONValue {
        let now = nowMs()
        var out: [JSONValue] = []
        for (conv, e) in live {
            var people: [JSONValue] = []
            for (dev, p) in e.devs where now - p.at < 60_000 {
                people.append(.object([("dev", .string(dev)), ("id", .string(p.id)), ("name", .string(p.name))]))
            }
            if people.isEmpty { continue }
            out.append(.object([("conv", .string(conv)), ("call", .string(e.call)), ("video", .bool(e.video)), ("since", .number(e.since)), ("people", .array(people))]))
        }
        return .array(out)
    }

    /// grapherSheets and pictureToBoard through the shared core, off the main thread; with no such command, no boards.
    private func boardCall(_ cmd: String, _ a: JSONValue) async throws -> JSONValue {
        let store = AppServices.store
        let folder = store.folder
        let args: [(String, JSONValue)] = a.object ?? []
        let can: Bool = await Task.detached(priority: .utility) { SharedBackend.shared.knows(cmd, folder: folder) }.value
        guard can else {
            if cmd == "grapherSheets" { return .object([("boards", .array([]))]) }
            throw Failure(words: "This \(NexusMobile.Device.name)'s Nexus puts pictures on boards once the app is updated.")
        }
        let v: JSONValue = try await Task.detached(priority: .userInitiated) { () throws -> JSONValue in
            try SharedBackend.shared.call(cmd, args, folder: folder)
        }.value
        if cmd == "pictureToBoard" {
            store.reload()
            store.boardsChanged()
        }
        return v
    }

    /// what the calls page asks for, by the laptop's command names
    func command(_ cmd: String, _ a: JSONValue) async throws -> JSONValue {
        let conv = a["conv"]?.string ?? ""
        switch cmd {
        case "msgStatus":
            guard let acct = account else { return .object([("setup", .bool(false)), ("rev", .number(Double(version)))]) }
            var rows: [JSONValue] = []
            for r in self.rows {
                rows.append(.object([("id", .string(r.id)), ("kind", .string(r.kind)), ("title", .string(r.title)), ("unread", .number(Double(r.unread))), ("at", .number(r.at)), ("members", .number(0)), ("last", .null)]))
            }
            return .object([("setup", .bool(true)), ("rev", .number(Double(version))), ("device", .string(acct.device)),
                            ("me", .object([("id", .string(acct.account)), ("name", .string(name(acct.account))), ("admin", .bool(acct.admin))])),
                            ("convs", .array(rows)), ("unread", .number(Double(unread))), ("ring", ringing()), ("sig", .number(Double(sig))), ("calls", calls())])
        case "msgWait":
            let since = Int(a["rev"]?.number ?? 0)
            let wait: Double = min(a["wait"]?.number ?? 20_000, 25_000)
            let until = Date().addingTimeInterval(wait / 1000)
            while version == since && Date() < until { try? await Task.sleep(for: .milliseconds(150)) }
            return .object([("rev", .number(Double(version)))])
        case "msgSignals":
            let after = Int(a["after"]?.number ?? 0)
            var list: [JSONValue] = []
            for x in signals where Int(x["n"]?.number ?? 0) > after { list.append(x) }
            return .object([("sig", .number(Double(sig))), ("list", .array(list))])
        case "msgCall":
            guard let acct = account, var b = a["sig"], b.object != nil else { throw Failure(words: "No call signal.") }
            let kind = b["kind"]?.string ?? ""
            let call = b["call"]?.string ?? ""
            b = b.setting("t", .string("call"))
            let clears = kind == "answer" || kind == "decline" || kind == "join" || kind == "leave"
            if clears && ring?["call"]?.string == call { ring = nil }
            presence(conv: conv, call: call, kind: kind, who: acct.account, dev: acct.device, video: b["video"]?.bool == true)
            bump()
            _ = try await post(conv, b, eph: true)
            return .object([("ok", .bool(true))])
        case "msgIce":
            if let r = try? await ask("GET", "ice", timeout: 8), r["iceServers"] != nil { return r }
            return .object([("iceServers", .array([.object([("urls", .array([.string("stun:stun.cloudflare.com:3478")]))])]))])
        case "msgCallLog":
            let body: JSONValue = .object([("t", .string("calllog")), ("video", .bool(a["video"]?.bool == true)), ("secs", .number(a["secs"]?.number ?? 0)), ("missed", .bool(a["missed"]?.bool == true))])
            _ = try await post(conv, body)
            return .object([("ok", .bool(true))])
        case "msgOpen":
            var out: [JSONValue] = []
            for m in messages(conv) {
                out.append(.object([("id", .string(m.id)), ("name", .string(m.name)), ("mine", .bool(m.mine)), ("system", .bool(m.system)), ("deleted", .bool(m.deleted)),
                                    ("text", .string(m.text)), ("gist", .string(m.gist))]))
            }
            return .object([("id", .string(conv)), ("messages", .array(out))])
        case "msgSend":
            try await send(conv, a["text"]?.string ?? "", reply: nil)
            return .object([("ok", .bool(true))])
        case "msgRead":
            await markRead(conv)
            return .object([("ok", .bool(true))])
        case "msgSendFile":
            // the call's whiteboard saved as a picture (calls.tsx saveBoard), then its words
            guard let b64 = a["data"]?.string, let data = Data(base64Encoded: b64) else { throw Failure(words: "No file to send.") }
            let name: String = a["name"]?.string ?? "Picture.png"
            let mime: String = a["mime"]?.string ?? "application/octet-stream"
            try await sendFile(conv, data: data, name: name, mime: mime, voice: a["voice"]?.bool == true, dur: a["dur"]?.number ?? 0)
            let words: String = (a["text"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !words.isEmpty { try await send(conv, words, reply: nil) }
            return .object([("ok", .bool(true))])
        case "grapherSheets", "pictureToBoard":
            // Put it on a board too: the boards used last, and the picture under what is on one, by the shared core (boardstudy.rs);
            // a core without them lists no boards, so the page offers none
            return try await boardCall(cmd, a)
        default:
            throw Failure(words: "Not on this device: \(cmd)")
        }
    }
}
