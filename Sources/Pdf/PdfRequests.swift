import NexusCore
import PDFKit
import SwiftUI
import UIKit

/// Send for others to sign (Dec 24 2026; the laptop's desktop/src/pdf/AskSign.tsx): what a request does, one step after another. The
/// requests are files in the data folder (NexusCore PdfRequest), so one started on the laptop carries on here and back. The words
/// of the emails, what his mail says and the PDFs are the laptop's own code (PdfEngine, tools/pdfedit/engine-request.js).
///
/// Every email opens in Mail's composer, filled in, and he presses Send there: nothing in the PdfRequest files may send one, and
/// a test reads them for it (PdfRequestTests, tools/pdfedit/test-request.mjs). Someone has it only once the message is seen in his
/// mail, or he says so.
@MainActor @Observable
final class PdfRequests {
    static let shared = PdfRequests()

    /// an email for the composer, and whose it is (nobody: the one to everyone)
    struct Letter: Identifiable {
        let id = UUID()
        var draft: MailBox.Draft
        var request: String
        var person: String?
    }
    /// an email as the laptop's code words it; `attach` names the request's PDFs
    struct Email {
        var to, subject, body, thread, inReplyTo, references: String
        var attach: [String]
        init(_ d: [String: Any]) {
            let s = { (k: String) in d[k] as? String ?? "" }
            to = s("to"); subject = s("subject"); body = s("body"); thread = s("thread"); inReplyTo = s("inReplyTo"); references = s("references")
            attach = d["attach"] as? [String] ?? []
        }
    }
    /// the emails' words to paste, when Mail can't write them
    struct Hand {
        var r: PdfRequest
        var people: [PdfRequest.Person]
        var asks: Bool
        var why: String
        var emails: [Email]
    }
    /// a signed copy on its way in
    struct Taking: Identifiable {
        let id = UUID()
        var r: PdfRequest
        var p: PdfRequest.Person
        var data: Data
        var from: String?
        var at: Double?
        var message: String?
    }
    /// what Nexus saw in it
    struct Look {
        struct Line: Identifiable { let id: Int; let ok: Bool?; let text: String }
        var verdict, head: String
        var loose: Bool
        var lines: [Line]
    }
    enum Page {
        case people(PdfTab, PdfAskDraft), list, hand(Hand), take(Taking), email(Letter)
        var isEmail: Bool { if case .email = self { return true }; return false }
    }
    struct Note: Identifiable {
        let id = UUID()
        var text: String
        var label: String?
        var run: (@MainActor () -> Void)?
    }

    /// the feature's one sheet over Nexus PDF, and what is on it
    var shown = false
    var page: Page = .list
    var rows: [PdfRequest] = []
    var note: Note?
    var busy: String?
    @ObservationIgnored weak var store: NexusStore?
    @ObservationIgnored weak var sync: SyncService?
    @ObservationIgnored private var queue: [Letter] = []
    /// he pressed Send in the composer that is closing
    @ObservationIgnored private var went = false
    @ObservationIgnored private var looking = false

    var live: Int { rows.filter { $0.state == "open" || $0.state == "draft" }.count }

    // MARK: the sheet

    /// another page on the sheet, or the sheet with it (a moment after one that is closing)
    func show(_ p: Page) {
        page = p
        if !shown { shown = true }
    }
    private func later(_ p: Page) {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.7))
            show(p)
        }
    }

    /// the sheet closed: after a sent email the next one opens; one that wasn't sent leaves the rest for the list
    func closed() {
        let sent = went, more = queue
        went = false
        guard page.isEmail else { return }
        if sent {
            if let next = more.first {
                queue.removeFirst()
                open(next, soon: true)
            } else {
                if note == nil { note = Note(text: "It shows as sent once the message is seen in your mail") }
            }
        } else {
            queue = []
            note = Note(text: "Not sent. It is kept under Waiting for signatures")
        }
        Task { @MainActor in await look() }
    }
    func sent() { went = true }
    /// Undo in the bar: the message is back, in the composer
    func reopen(_ d: MailBox.Draft) { later(.email(Letter(draft: d, request: "", person: nil))) }

    func say(_ text: String, _ label: String? = nil, _ run: (@MainActor () -> Void)? = nil) { note = Note(text: text, label: label, run: run) }

    /// a step that can fail, said where he is
    func doing(_ words: String? = nil, _ f: @escaping @MainActor () async throws -> Void) {
        guard busy == nil else { return }
        busy = words
        Task { @MainActor in
            defer { busy = nil }
            do { try await f() } catch { say(Self.words(error)) }
        }
    }
    static func words(_ e: Error) -> String { (e as? MailError)?.words ?? e.localizedDescription }

    // MARK: the files

    func reload() {
        guard let store else { return }
        rows = PdfRequest.all(root: store.folder)
    }

    @discardableResult
    func save(_ id: String?, set: [(String, JSONValue)] = [], person: JSONValue? = nil, people: [PdfRequest.Person]? = nil) throws -> PdfRequest {
        guard let store else { throw PdfRequest.Failure(words: "Nexus couldn’t keep the request.") }
        let r = try PdfRequest.save(root: store.folder, id: id, set: set, person: person, people: people, write: { try FolderAccess.write($0, $1) })
        tell([r.file])
        reload()
        return r.row
    }
    private func tell(_ files: [String], new: Bool = false) {
        store?.didWrite(listChanged: new, touched: files)
        sync?.wake(touched: files)
    }

    private func data(_ path: String?) throws -> Data {
        guard let path, let d = try? Data(contentsOf: URL(fileURLWithPath: path)) else {
            throw PdfRequest.Failure(words: "\((path.map { ($0.replacingOccurrences(of: "\\", with: "/") as NSString).lastPathComponent }) ?? "The PDF") isn’t on this \(Device.name)")
        }
        return d
    }

    /// a new PDF beside the original, under a name that is free; in Drop when the original's folder isn't on this device
    func putBeside(_ r: PdfRequest, _ words: String, _ d: Data) throws -> String {
        guard let store else { throw PdfRequest.Failure(words: "Nexus couldn’t keep the PDF.") }
        let fm = FileManager.default
        var dir = store.folder.appendingPathComponent("Drop", isDirectory: true)
        for p in [r.pdf, r.latest ?? ""] where p.hasPrefix("/") {
            let at = URL(fileURLWithPath: p).deletingLastPathComponent()
            if fm.fileExists(atPath: at.path), PdfRequest.kept(p, root: store.folder) != p { dir = at; break }
        }
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let u = PdfRequest.beside(dir, name: r.name, words: words)
        try FolderAccess.writeData(u, d)
        tell([PdfRequest.kept(u.path, root: store.folder)], new: true)
        return u.path
    }

    func open(_ path: String?) {
        guard let path, let store else { return }
        guard FileManager.default.fileExists(atPath: path) else { say("That PDF isn’t on this \(Device.name) yet"); return }
        shown = false
        NexusPdf.shared.open(URL(fileURLWithPath: path), root: store.folder)
    }

    // MARK: making a request

    /// All tools › Send for others to sign
    func start(_ tab: PdfTab) {
        reload()
        later(.people(tab, PdfAskDraft([PdfRequest.newPerson([])])))
    }
    func waiting() { later(.list) }

    /// a request not sent yet, carried on in its PDF
    func carryOn(_ r: PdfRequest) {
        open(r.pdf)
        guard let tab = NexusPdf.shared.active, tab.url.path == URL(fileURLWithPath: r.pdf).path || tab.url.lastPathComponent == URL(fileURLWithPath: r.pdf).lastPathComponent else { return }
        let d = PdfAskDraft(r)
        if d.people.contains(where: { !$0.boxes.isEmpty }) { place(tab, d) } else { later(.people(tab, d)) }
    }

    /// on to the boxes
    func place(_ tab: PdfTab, _ d: PdfAskDraft) {
        doing("Looking at the PDF…") { [self] in
            guard let pdf = tab.bytes() else { throw PdfError.write }
            let f = try await PdfEngine.shared.call("rqFields", [pdf.base64EncodedString()], within: 120)
            d.signed = f["signed"] as? Bool ?? false
            d.own = (f["own"] as? [[String: Any]] ?? []).map {
                PdfRequest.Box(kind: .sign, page: ($0["page"] as? NSNumber)?.intValue ?? 0, rect: ($0["rect"] as? [NSNumber] ?? []).map(\.doubleValue), field: $0["field"] as? String ?? "", own: true)
            }
            if !d.signers.contains(where: { $0.id == d.who }) { d.who = d.signers.first?.id ?? "" }
            shown = false
            tab.tool = .select
            tab.asking = d
        }
    }

    /// what he set up, kept as he goes
    @discardableResult
    func keep(_ tab: PdfTab, _ d: PdfAskDraft) throws -> PdfRequest {
        d.wait?.cancel()
        if d.pdf == nil {
            guard let store else { throw PdfRequest.Failure(words: "Nexus couldn’t keep the request.") }
            if tab.dataPath != nil, !tab.unsaved {
                d.pdf = tab.url.path
            } else {
                // (a PDF from elsewhere: the copies are kept beside one in the data folder, where the laptop has them too)
                guard let b = tab.bytes() else { throw PdfError.write }
                let dir = store.folder.appendingPathComponent("Drop", isDirectory: true)
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                let u = PdfTOut.free(dir, tab.url.lastPathComponent)
                try FolderAccess.writeData(u, b)
                tell([PdfRequest.kept(u.path, root: store.folder)], new: true)
                d.pdf = u.path
            }
        }
        let message = d.message.trimmingCharacters(in: .whitespacesAndNewlines)
        let r = try save(d.id, set: [("name", .string(tab.url.lastPathComponent)), ("pdf", .string(d.pdf ?? "")), ("state", .string("draft")),
                                     ("order", .string(d.allAtOnce ? "all" : "order")), ("message", Self.text(message.isEmpty ? nil : message)), ("by", Self.text(d.by))],
                         people: d.people)
        d.id = r.id
        return r
    }
    /// a box was put, moved or taken off: kept in a moment
    func touched(_ tab: PdfTab, _ d: PdfAskDraft) {
        d.wait?.cancel()
        d.wait = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(0.6))
            guard !Task.isCancelled, tab.asking === d else { return }
            _ = try? self?.keep(tab, d)
        }
    }
    func quit(_ tab: PdfTab, _ d: PdfAskDraft) {
        tab.asking = nil
        doing { [self] in
            try keep(tab, d)
            say("Kept under Waiting for signatures: carry on from there")
        }
    }

    /// the copy that goes out, and its first email
    func make(_ tab: PdfTab, _ d: PdfAskDraft) {
        doing("Making the copy to sign…") { [self] in
            guard let pdf = tab.bytes() else { throw PdfError.write }
            let kept = try keep(tab, d)
            let out = try await PdfEngine.shared.call("rqBoxes", [pdf.base64EncodedString(), kept.json.text], within: 180)
            guard let b = (out["pdf"] as? String).flatMap({ Data(base64Encoded: $0) }), let text = out["people"] as? String, let people = try JSONValue.parse(text).array else {
                throw PdfEngine.Failure(message: "Nexus couldn’t put the boxes in this PDF.")
            }
            let copy = try putBeside(kept, "to sign", b)
            let r = try save(kept.id, set: [("state", .string("open")), ("copy", .string(copy)), ("latest", .string(copy))], people: people.map(PdfRequest.Person.init(json:)))
            tab.asking = nil
            if r.holders.first?.me == true {
                open(copy)
                say("Sign your boxes here first, then press Next at the top")
            } else {
                try await write(r, r.holders, "ask")
            }
        }
    }

    // MARK: the emails, in the composer

    private func path(_ which: String, _ r: PdfRequest) -> String? {
        switch which {
        case "latest": return r.latest
        case "final": return r.final
        case "record": return r.record
        default: return r.people.first { $0.id == which }?.file
        }
    }

    /// `ask`, `remind`, `off` to these people, or `final` to everyone
    func write(_ r: PdfRequest, _ people: [PdfRequest.Person], _ kind: String) async throws {
        let answer = try await PdfEngine.shared.call("rqEmails", [r.json.text, people.map(\.id), kind])
        let emails = (answer["list"] as? [[String: Any]] ?? []).map(Email.init)
        guard let first = emails.first, !first.to.isEmpty else { return }
        // (everyone gets the same PDFs)
        var files: [MailBox.File] = [], size = 0
        for w in first.attach {
            guard let p = path(w, r), let d = try? data(p) else {
                throw PdfRequest.Failure(words: "The PDF isn’t on this \(Device.name): do this on the device it was made on, or once it has synced.")
            }
            size += d.count
            files.append(MailBox.File(name: URL(fileURLWithPath: p).lastPathComponent, type: "application/pdf", data: d))
        }
        let mail = MailService.shared
        await mail.refresh()
        var why: String?
        if !mail.status.connected || mail.status.reconnect || mail.problem != nil {
            why = mail.status.reconnect ? "Mail needs you to sign in to Gmail again on the laptop (Settings › Mail), so here are the words to paste into any email."
                : "Mail can’t be reached in Nexus just now, so here are the words to paste into any email."
        } else if size > MailBox.filesMax {
            why = "The PDF is \((size + 1_048_575) / 1_048_576) MB and an email carries 25 MB. Put it in a shared folder (Drive, OneDrive) and paste its link under these words."
        }
        if let why {
            queue = []
            turn(to: .hand(Hand(r: r, people: people, asks: kind == "ask", why: why, emails: emails)))
            return
        }
        let letters = emails.enumerated().map { i, e -> Letter in
            var d = MailBox.Draft(kind: e.thread.isEmpty ? .new : .reply)
            d.to = e.to; d.subject = e.subject; d.body = e.body
            d.threadId = e.thread; d.inReplyTo = e.inReplyTo; d.references = e.references
            d.files = files
            return Letter(draft: d, request: r.id, person: kind == "ask" && i < people.count ? people[i].id : nil)
        }
        queue = Array(letters.dropFirst())
        open(letters[0], soon: false)
    }
    /// the page now, or once a sheet that is closing has gone
    private func turn(to p: Page) { if shown { page = p } else { later(p) } }

    /// The composer on one email. Whoever it is for is noted as `ready`, so the sent message is looked for from then on.
    private func open(_ l: Letter, soon: Bool) {
        if let who = l.person, let r = rows.first(where: { $0.id == l.request }), let p = r.people.first(where: { $0.id == who }), p.state == "waiting" || p.state == "ready" {
            _ = try? save(r.id, person: .object([("id", .string(who)), ("state", .string("ready")), ("readyAt", .string(Self.iso(Date()))), ("sent", Self.text(r.latest))]))
        }
        if soon { later(.email(l)) } else { turn(to: .email(l)) }
    }

    /// words to keep, or a detail taken off
    private static func text(_ s: String?) -> JSONValue { s.map { JSONValue.string($0) } ?? JSONValue.null }

    static func iso(_ d: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.string(from: d)
    }

    /// his own word that it went
    func said(_ r: PdfRequest, _ p: PdfRequest.Person) throws {
        try save(r.id, person: .object([("id", .string(p.id)), ("state", .string("sent")), ("sentAt", .string(Self.iso(Date()))), ("sentHow", .string("said")),
                                        ("sent", Self.text(p.sent ?? r.latest))]))
    }

    // MARK: what his mail says

    /// looks in his mail for the requests that are out, one look at a time
    func look() async {
        reload()
        let out = rows.filter { r in r.state == "open" && r.holders.contains { !$0.me && ($0.state == "ready" || $0.state == "sent") } }
        guard !out.isEmpty, !looking else { return }
        looking = true
        defer { looking = false }
        let mail = MailService.shared
        if !mail.loaded || !mail.status.connected { await mail.refresh() }
        guard mail.status.connected, !mail.status.reconnect else { return }
        for r in out {
            for p in r.holders where !p.me && (p.state == "ready" || p.state == "sent") {
                let since = PdfRequest.date(p.sentAt ?? p.readyAt ?? r.made)?.timeIntervalSince1970 ?? 0
                let from = (since - 300) * 1000
                let got = try? await mail.call("mailPerson", [("addr", .string(p.email)), ("name", .string(p.name))])
                var ids = (got?["recent"]?.array ?? []).filter { ($0["at"]?.number ?? 0) >= from }.compactMap { $0["id"]?.string }
                if let t = p.thread, !ids.contains(t) { ids.append(t) }
                var threads: [String] = []
                for id in ids { if let t = try? await mail.call("mailThread", [("id", .string(id)), ("markRead", .bool(false))]) { threads.append(t.text) } }
                guard !threads.isEmpty else { continue }
                // (as it is by now: he may have changed it while the mail was read)
                guard let now = rows.first(where: { $0.id == r.id }), now.people.contains(where: { $0.id == p.id }),
                      let a = try? await PdfEngine.shared.call("rqMail", [now.json.text, p.id, threads]), let text = a["say"] as? String, let say = try? JSONValue.parse(text) else { continue }
                _ = try? save(r.id, person: say)
            }
        }
    }

    // MARK: a signed copy comes in

    func takeReply(_ r: PdfRequest, _ p: PdfRequest.Person) {
        guard let x = p.reply else { return }
        doing("Getting it from your mail…") { [self] in
            let mail = MailService.shared
            let v = try await mail.call("mailAttachment", [("message", .string(x.message)), ("id", .string(x.file)), ("name", .string(x.name)), ("open", .bool(false)), ("data", .bool(true))])
            guard let d = v["data"]?.string.flatMap({ Data(base64Encoded: $0) }) else { throw PdfRequest.Failure(words: "The attachment didn’t come.") }
            turn(to: .take(Taking(r: r, p: p, data: d, from: x.from, at: x.at, message: x.message)))
        }
    }
    func takeFile(_ r: PdfRequest, _ p: PdfRequest.Person) {
        FilePicker.pick([.pdf], multiple: false) { [self] urls in
            guard let u = urls.first else { return }
            guard let d = try? Data(contentsOf: u) else { say("That file couldn’t be read"); return }
            turn(to: .take(Taking(r: r, p: p, data: d)))
        }
    }
    /// his own boxes, in the copy that is out
    func takeMine(_ r: PdfRequest, _ p: PdfRequest.Person) {
        do { turn(to: .take(Taking(r: r, p: p, data: try data(r.latest)))) } catch { say(Self.words(error)) }
    }

    func seen(_ t: Taking) async throws -> Look {
        let before: Data? = t.p.me ? nil : try? data(t.p.sent ?? t.r.latest)
        let sent: Any = before.map { $0.base64EncodedString() } ?? NSNull()
        let a = try await PdfEngine.shared.call("rqLook", [t.r.json.text, t.p.id, t.data.base64EncodedString(), sent], within: 240)
        let lines = (a["lines"] as? [[String: Any]] ?? []).enumerated().map { i, l in Look.Line(id: i, ok: l["ok"] as? Bool, text: l["text"] as? String ?? "") }
        return Look(verdict: a["verdict"] as? String ?? "look", head: a["head"] as? String ?? "Check this one yourself", loose: a["loose"] as? Bool ?? false, lines: lines)
    }

    /// He counts it: their copy is `file`, kept beside the PDF. Then whoever is next, or the end.
    func count(_ t: Taking, _ l: Look, file: String) async throws {
        let others = t.r.signers.filter { !$0.me }
        let when = t.at.map { Date(timeIntervalSince1970: $0 / 1000) } ?? Date()
        let saw = l.head + "." + (l.verdict == "good" ? "" : " The sender counted it as signed after looking.")
        let person: JSONValue = .object([("id", .string(t.p.id)), ("state", .string("signed")), ("signedAt", .string(Self.iso(when))), ("from", Self.text(t.from)),
                                         ("file", .string(file)), ("saw", .string(saw)), ("loose", l.loose ? .bool(true) : .null), ("reply", .null)])
        let latest: [(String, JSONValue)] = t.p.me || !t.r.allAtOnce || others.count < 2 ? [("latest", .string(file))] : []
        let r = try save(t.r.id, set: latest, person: person)
        page = .list
        if r.allSigned {
            busy = "Putting the signed PDF together…"
            defer { busy = nil }
            try await finish(r)
        } else {
            let next = r.holders.filter { !$0.me && $0.state == "waiting" }
            if !next.isEmpty { try await write(r, next, "ask") }
        }
    }
    func notThis(_ t: Taking) throws {
        guard let m = t.message else { return }
        try save(t.r.id, person: .object([("id", .string(t.p.id)), ("reply", .null), ("passed", .array((t.p.passed + [m]).map { .string($0) }))]))
    }

    /// everyone's signatures in one PDF with the record of who signed and when, beside the original; then the email to everyone
    func finish(_ r: PdfRequest) async throws {
        var files: [String: String] = [:]
        for p in [r.latest] + r.signers.map(\.file) { if let p, let d = try? data(p) { files[p] = d.base64EncodedString() } }
        let a = try await PdfEngine.shared.call("rqFinish", [r.json.text, files], within: 240)
        let made = { (k: String) in (a[k] as? String).flatMap { Data(base64Encoded: $0) } }
        let final = try made("final").map { try putBeside(r, "signed", $0) }, record = try made("record").map { try putBeside(r, "signing record", $0) }
        let now = try save(r.id, set: [("state", .string("done")), ("final", Self.text(final)), ("record", Self.text(record))])
        let name = final.map { URL(fileURLWithPath: $0).lastPathComponent } ?? ""
        say(final == nil ? "The copies can’t go into one file without breaking a signature, so each stays its own, with a record of them"
            : "\(r.allSigned ? "Everyone has signed: " : "")\(name) is beside the original", "Open") { [weak self] in self?.open(final ?? record) }
        try await write(now, [], "final")
    }

    /// a detail changed from the list, with Undo in the bar
    func change(_ r: PdfRequest, _ to: [(String, JSONValue)], undo: [(String, JSONValue)], told: String) {
        do {
            try save(r.id, set: to)
            say(told, "Undo") { [weak self] in _ = try? self?.save(r.id, set: undo) }
        } catch { say(Self.words(error)) }
    }
}

/// A request being set up: who signs, and their boxes while they are put on the pages (`PdfTab.asking`).
@MainActor @Observable
final class PdfAskDraft {
    var id: String?
    var people: [PdfRequest.Person]
    var allAtOnce = false
    var message = ""
    var by: String?
    /// signature fields the PDF has already, and whether a digital ID signed it (then no box can be added)
    var own: [PdfRequest.Box] = []
    var signed = false
    /// whose box the next one is, and its kind
    var who = ""
    var kind: PdfRequest.BoxKind = .sign
    /// the original in the data folder
    @ObservationIgnored var pdf: String?
    @ObservationIgnored var wait: Task<Void, Never>?

    init(_ people: [PdfRequest.Person]) { self.people = people }
    init(_ r: PdfRequest) {
        id = r.id
        people = r.people
        allAtOnce = r.allAtOnce
        message = r.message
        by = r.by
        pdf = r.pdf.isEmpty ? nil : r.pdf
    }

    var signers: [PdfRequest.Person] { people.filter(\.signs) }
    var current: PdfRequest.Person? { people.first { $0.id == who } }

    func change(_ id: String, _ f: (inout [PdfRequest.Box]) -> Void) {
        guard let i = people.firstIndex(where: { $0.id == id }) else { return }
        var b = people[i].boxes
        f(&b)
        people[i].boxes = b
    }
}
