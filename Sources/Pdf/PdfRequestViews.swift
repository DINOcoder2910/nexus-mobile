import NexusCore
import SwiftUI
import UIKit

extension View {
    /// Send for others to sign, over Nexus PDF: its one sheet, and its bar at the foot (PdfAppView)
    func pdfRequestHost() -> some View { modifier(PdfRequestHost()) }
}

private struct PdfRequestHost: ViewModifier {
    @Environment(NexusStore.self) private var store
    @Environment(SyncService.self) private var sync
    @Bindable private var asks = PdfRequests.shared

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if !asks.shown {
                    VStack(spacing: 8) {
                        MailPendingBar { d in asks.reopen(d) }
                        PdfRequestFoot()
                    }
                }
            }
            .sheet(isPresented: $asks.shown, onDismiss: { asks.closed() }) { sheet }
            .task {
                asks.store = store
                asks.sync = sync
                asks.reload()
                // his mail is looked in while Nexus PDF is open and someone has a PDF to sign (more often in a test)
                while !Task.isCancelled {
                    await asks.look()
                    try? await Task.sleep(for: .seconds(MailService.test ? 4 : 60))
                }
            }
    }

    @ViewBuilder private var sheet: some View {
        switch asks.page {
        case .people(let tab, let d): PdfRequestPeople(tab: tab, draft: d)
        case .list: PdfRequestSheet(title: "Waiting for signatures", id: "pdf-sign-list") { PdfRequestList(mail: true) }
        case .hand(let h): PdfRequestSheet(title: "Write the email yourself", id: "pdf-request-hand") { PdfRequestHand(hand: h) }
        case .take(let t): PdfRequestTake(taking: t).id(t.id)
        case .email(let l): MailComposer(draft: l.draft, sent: { asks.sent() }).id(l.id)
        }
    }
}

/// what is being worked out, or what came of it (with Undo or Open), at the foot of the screen or the sheet
struct PdfRequestFoot: View {
    private let asks = PdfRequests.shared
    var body: some View {
        if let b = asks.busy {
            HStack(spacing: 8) { ProgressView(); Text(b).font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink) }
                .padding(.horizontal, 14).padding(.vertical, 9)
                .background(.regularMaterial, in: Capsule())
                .padding(.bottom, 10)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("pdf-request-busy")
        } else if let n = asks.note {
            HStack(spacing: 12) {
                Text(n.text).font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("pdf-request-note")
                if let label = n.label, let run = n.run {
                    Button(label) { asks.note = nil; run() }.font(.nx(.subheadline, .semibold)).foregroundStyle(Theme.accent).buttonStyle(.plain)
                        .accessibilityIdentifier("pdf-request-note-act")
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 9)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Kit.menuRadius))
            .frame(maxWidth: 520)
            .padding(.horizontal, 12).padding(.bottom, 10)
            .accessibilityElement(children: .contain)
            .task(id: n.id) {
                try? await Task.sleep(for: .seconds(n.label == nil ? 5 : 9))
                if asks.note?.id == n.id { withAnimation(Kit.snap) { asks.note = nil } }
            }
        }
    }
}

/// a page of the sheet with its name and Close
private struct PdfRequestSheet<Content: View>: View {
    let title: String
    let id: String
    @ViewBuilder let content: () -> Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                content().padding(20).frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Kit.rests)
            .accessibilityIdentifier(id)
            .safeAreaInset(edge: .bottom, spacing: 0) { PdfRequestFoot() }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("pdf-request-done") } }
        }
    }
}

// MARK: who signs

struct PdfRequestPeople: View {
    let tab: PdfTab
    @Bindable var draft: PdfAskDraft
    @AppStorage("pdfSignMyName") private var myName = ""
    @Environment(\.dismiss) private var dismiss
    @State private var problem: String?
    /// the line being typed in, and people from his mail for it
    @State private var hits: (id: String, list: [MailBox.Person]) = ("", [])

    private var many: Bool { draft.people.filter { $0.signs && !$0.me }.count > 1 }
    private var typed: Bool { draft.people.contains { !$0.name.isEmpty || !$0.email.isEmpty } }
    private let asks = PdfRequests.shared

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(draft.people) { p in row(p) }
                    Button { add() } label: { Label("Add a person", systemImage: "plus") }.accessibilityIdentifier("pdf-sign-add")
                    if !draft.people.contains(where: \.me) {
                        Button { add(me: true) } label: { Label("I sign too", systemImage: "plus") }.accessibilityIdentifier("pdf-sign-me")
                    }
                } header: { Text("Who signs") } footer: {
                    Text("\(PdfRequest.base(tab.url.lastPathComponent)). You place each person’s boxes, then Nexus writes the email with a copy attached. You read it and press Send."
                         + (tab.dataPath == nil || tab.unsaved ? " This PDF isn’t in your Nexus folder, so a copy of it goes in Drop." : ""))
                }
                Section {
                    Picker("Who gets it when", selection: $draft.allAtOnce) {
                        Text("In this order").tag(false)
                        Text("All at once").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .disabled(!many)
                    .accessibilityIdentifier("pdf-sign-order")
                    byRow
                } header: { Text("Who gets it when") }
                Section {
                    RichTextField(text: $draft.message, placeholder: "A line or two at the top of the email", minHeight: 70, size: 16, id: "pdf-sign-message")
                } header: { Text("Message (optional)") }
                if asks.live > 0 {
                    Section {
                        Button { asks.page = .list } label: { Label("Waiting for signatures (\(asks.live))", systemImage: "clock") }.accessibilityIdentifier("pdf-sign-waiting")
                    }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 0) {
                    if let problem {
                        Text(problem).font(.nx(.subheadline)).foregroundStyle(Theme.late).frame(maxWidth: .infinity).padding(10).background(Kit.page).accessibilityIdentifier("pdf-sign-err")
                    }
                    PdfRequestFoot()
                }
            }
            .navigationTitle(Device.isPhone ? "Send to sign" : "Send for others to sign")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.accessibilityIdentifier("pdf-sign-cancel") }
                ToolbarItem(placement: .confirmationAction) { Button(Device.isPhone ? "Place boxes" : "Place the boxes") { next() }.disabled(asks.busy != nil).accessibilityIdentifier("pdf-sign-next") }
            }
        }
        .interactiveDismissDisabled(typed)
    }

    private var day: Binding<Date> {
        Binding(get: { draft.by.flatMap { Self.days.date(from: $0) } ?? Date() }, set: { draft.by = Self.days.string(from: $0) })
    }
    private static let days: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
    @ViewBuilder private var byRow: some View {
        if draft.by == nil {
            Button("Signed by… (optional)") { draft.by = Self.days.string(from: Date().addingTimeInterval(7 * 86_400)) }.accessibilityIdentifier("pdf-sign-by")
        } else {
            HStack {
                DatePicker("Signed by", selection: day, in: Date()..., displayedComponents: .date)
                Button { draft.by = nil } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Kit.faint) }.buttonStyle(.plain).accessibilityLabel("No date")
            }
        }
    }

    private func binding(_ id: String) -> Binding<PdfRequest.Person> {
        Binding(get: { draft.people.first { $0.id == id } ?? PdfRequest.Person(id: id) },
                set: { p in
                    problem = nil
                    if let i = draft.people.firstIndex(where: { $0.id == id }) { draft.people[i] = p }
                })
    }

    private func row(_ p: PdfRequest.Person) -> some View {
        let b = binding(p.id)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                PdfAskDot(people: draft.people, id: p.id)
                TextField(p.me ? "Your name" : "Name", text: b.name).font(.nx(.body, .medium)).autocorrectionDisabled()
                    .accessibilityIdentifier("pdf-sign-name")
                if !p.me {
                    Menu {
                        Button("Signs") { b.wrappedValue.signs = true }
                        Button("Gets a copy") { b.wrappedValue.signs = false }
                    } label: { Text(p.signs ? "Signs" : "Gets a copy").font(.nx(.subheadline)) }
                    .accessibilityIdentifier("pdf-sign-role")
                }
                Button { draft.people.removeAll { $0.id == p.id } } label: { Image(systemName: "xmark").font(.nx(.caption, .semibold)).foregroundStyle(Kit.muted) }
                    .buttonStyle(.plain).accessibilityLabel("Take off")
            }
            if p.me {
                Text("You, signing first").font(.nx(.footnote)).foregroundStyle(Kit.muted)
            } else {
                TextField("Email", text: b.email).keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .accessibilityIdentifier("pdf-sign-email")
                    .onChange(of: p.email) { _, q in Task { await look(p.id, q) } }
                if hits.id == p.id { ForEach(hits.list) { h in hit(h, b) } }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .contain)
    }

    private func hit(_ h: MailBox.Person, _ b: Binding<PdfRequest.Person>) -> some View {
        Button {
            var p = b.wrappedValue
            if !h.name.isEmpty, h.name != h.addr { p.name = h.name } else if p.name.isEmpty { p.name = String(h.addr.prefix { $0 != "@" }) }
            p.email = h.addr
            b.wrappedValue = p
            hits = ("", [])
        } label: {
            HStack { Text(h.name.isEmpty ? h.addr : h.name).foregroundStyle(Kit.ink); Text(h.addr).foregroundStyle(Kit.faint); Spacer(minLength: 0) }
                .font(.nx(.footnote)).lineLimit(1).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("pdf-sign-suggest")
    }

    private func look(_ id: String, _ q: String) async {
        let q = q.trimmingCharacters(in: .whitespaces)
        guard q.count > 1, !PdfRequest.isAddress(q) else { hits = ("", []); return }
        let mail = MailService.shared
        guard let v = try? await mail.call("mailContacts", [("q", .string(q)), ("limit", .number(5))]) else { return }
        if draft.people.first(where: { $0.id == id })?.email.trimmingCharacters(in: .whitespaces) == q { hits = (id, MailBox.people(v)) }
    }

    private func add(me: Bool = false) {
        problem = nil
        let name = me ? (myName.isEmpty ? UserDefaults.standard.string(forKey: "pdfAuthor") ?? "" : myName) : ""
        draft.people = PdfRequest.meFirst(draft.people + [PdfRequest.newPerson(draft.people, name: name, me: me)])
    }

    private func next() {
        let c = PdfRequest.checked(draft.people)
        if let p = c.problem { problem = p; return }
        if let me = c.people.first(where: \.me) { myName = me.name }
        draft.people = c.people
        if !many { draft.allAtOnce = false }
        asks.place(tab, draft)
    }
}

// MARK: Waiting for signatures

struct PdfRequestList: View {
    /// his mail is looked in when it opens (the start page's part leaves that to the host)
    var mail = false
    private let asks = PdfRequests.shared
    @State private var all = false
    @State private var off: (r: PdfRequest, p: PdfRequest.Person)?
    @State private var early: PdfRequest?
    @State private var readdress: (r: PdfRequest, p: PdfRequest.Person)?
    @State private var address = ""

    private var today: String { String(PdfRequests.iso(Date().addingTimeInterval(TimeInterval(TimeZone.current.secondsFromGMT()))).prefix(10)) }
    private static func rank(_ r: PdfRequest) -> Int { r.state == "done" ? 1 : r.state == "off" ? 2 : 0 }
    private var list: [PdfRequest] {
        let sorted = asks.rows.enumerated().sorted { (Self.rank($0.element), $0.offset) < (Self.rank($1.element), $1.offset) }.map(\.element)
        let live = sorted.filter { Self.rank($0) == 0 }
        if all { return Array(sorted.prefix(200)) }
        return live.isEmpty ? Array(sorted.prefix(2)) : live
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if asks.rows.isEmpty {
                Text("Nothing is out for signing. “Send for others to sign” starts one.").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            }
            ForEach(list) { r in card(r) }
            if all || list.count < asks.rows.count {
                Button(all ? "Only the ones waiting" : "All \(asks.rows.count) requests") { all.toggle() }.font(.nx(.subheadline)).accessibilityIdentifier("pdf-request-all")
            }
        }
        .task { if mail { await asks.look() } }
        .alert("Take \(off?.p.name ?? "") off?", isPresented: Binding(get: { off != nil }, set: { if !$0 { off = nil } }), presenting: off) { o in
            Button("Take them off", role: .destructive) { takeOff(o.r, o.p) }
            Button("Cancel", role: .cancel) {}
        } message: { o in
            Text("They won’t be asked\(o.p.state == "sent" ? " again, but they have the PDF already: tell them if it matters" : "").\(!o.p.boxes.isEmpty && o.r.state == "open" ? " Their boxes stay in the PDF, empty." : "")")
        }
        .alert("Finish without everyone?", isPresented: Binding(get: { early != nil }, set: { if !$0 { early = nil } }), presenting: early) { r in
            Button("Finish it") { finish(r) }
            Button("Cancel", role: .cancel) {}
        } message: { r in
            let left = r.signers.filter { $0.state != "signed" }
            Text("\(left.map(\.name).joined(separator: ", ")) \(left.count > 1 ? "haven’t" : "hasn’t") signed. The finished PDF is made from what has been signed, and its record says who didn’t.")
        }
        .alert("\(readdress?.p.name ?? "")’s email address", isPresented: Binding(get: { readdress != nil }, set: { if !$0 { readdress = nil } }), presenting: readdress) { o in
            TextField("Email", text: $address).keyboardType(.emailAddress).textInputAutocapitalization(.never)
            Button("Save") {
                guard PdfRequest.isAddress(address) else { asks.say("That isn’t an email address"); return }
                let to = PdfRequest.address(address)
                asks.doing { try asks.save(o.r.id, person: .object([("id", .string(o.p.id)), ("email", .string(to))])) }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func finish(_ r: PdfRequest) { asks.doing("Putting the signed PDF together…") { try await asks.finish(r) } }
    private func write(_ r: PdfRequest, _ p: [PdfRequest.Person], _ kind: String) { asks.doing("Writing the email…") { try await asks.write(r, p, kind) } }
    private func takeOff(_ r: PdfRequest, _ p: PdfRequest.Person) {
        asks.doing {
            try asks.save(r.id, people: r.people.filter { $0.id != p.id })
            asks.say("\(p.name) is off this request", "Undo") { _ = try? asks.save(r.id, people: r.people) }
        }
    }

    private func card(_ r: PdfRequest) -> some View {
        let line = r.line(today: today)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "doc.richtext").foregroundStyle(Kit.muted)
                VStack(alignment: .leading, spacing: 2) {
                    Text(r.base).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink)
                    Text(line.words).font(.nx(.footnote)).foregroundStyle(line.late ? Theme.late : Kit.muted).fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("pdf-request-line")
                }
                Spacer(minLength: 4)
                menu(r)
            }
            main(r)
            ForEach(r.people) { p in person(r, p) }
        }
        .padding(14)
        .background(Kit.page, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius))
        .overlay(RoundedRectangle(cornerRadius: Kit.surfaceRadius).stroke(Kit.line))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("pdf-request-row")
    }

    /// what the whole request waits for
    @ViewBuilder private func main(_ r: PdfRequest) -> some View {
        if r.state == "draft" {
            Button("Carry on") { asks.carryOn(r) }.softButton().disabled(r.missing).accessibilityIdentifier("pdf-request-carry")
        } else if r.state == "open", r.allSigned {
            Button("Make the signed PDF") { finish(r) }.buttonStyle(.kitPrimary).accessibilityIdentifier("pdf-request-end")
        } else if r.state == "done", r.people.contains(where: { !$0.me }) {
            Button("Write to everyone…") { write(r, [], "final") }.softButton().accessibilityIdentifier("pdf-request-everyone")
        }
    }

    private func menu(_ r: PdfRequest) -> some View {
        Menu {
            Button { asks.open(r.final ?? r.latest ?? r.pdf) } label: { Label("Open the PDF", systemImage: "doc") }
            Button { PdfShare.present(URL(fileURLWithPath: r.final ?? r.latest ?? r.pdf)) } label: { Label("Share the PDF…", systemImage: "square.and.arrow.up") }.disabled(r.missing)
            if r.state == "open" {
                if r.signers.contains(where: { $0.state == "signed" }) {
                    Button { if r.allSigned { finish(r) } else { early = r } } label: { Label("Finish it now", systemImage: "checkmark") }.accessibilityIdentifier("pdf-request-finish")
                }
                Button { asks.change(r, [("state", .string("off"))], undo: [("state", .string("open"))], told: "Taken back. Whoever has the PDF still has it: “Tell them” writes to them") } label: {
                    Label("Take it back", systemImage: "arrow.uturn.backward")
                }
                .accessibilityIdentifier("pdf-request-back")
            }
            if r.state == "done" || r.state == "off" {
                Button { asks.doing { try asks.save(r.id, set: [("state", .string("open")), ("final", .null), ("record", .null)]) } } label: { Label("Open it again", systemImage: "arrow.uturn.backward") }
            }
            Divider()
            Button(role: .destructive) { asks.change(r, [("gone", .string(today))], undo: [("gone", .null)], told: "Deleted from the list. The PDFs stay where they are") } label: {
                Label("Delete from the list", systemImage: "trash")
            }
            .accessibilityIdentifier("pdf-request-delete")
        } label: { Image(systemName: "ellipsis.circle").font(.nx(.body)).frame(width: 32, height: 32) }
        .accessibilityLabel("More")
        .accessibilityIdentifier("pdf-request-more")
    }

    private func person(_ r: PdfRequest, _ p: PdfRequest.Person) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                PdfAskDot(people: r.people, id: p.id)
                VStack(alignment: .leading, spacing: 1) {
                    Text(p.me ? "\(p.name) (you)" : p.name).font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink)
                    Text(r.says(p)).font(.nx(.footnote)).foregroundStyle(p.reply != nil && r.state == "open" ? Theme.accent : Kit.muted).fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("pdf-request-says")
                }
                Spacer(minLength: 4)
                if r.state == "open" || p.file != nil { more(r, p) }
            }
            act(r, p)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("pdf-request-person")
    }

    /// the one thing to do next with them
    @ViewBuilder private func act(_ r: PdfRequest, _ p: PdfRequest.Person) -> some View {
        if r.state == "off", p.state == "sent" {
            Button("Tell them…") { write(r, [p], "off") }.softButton().accessibilityIdentifier("pdf-request-tell")
        } else if r.state == "open", p.signs, p.state != "signed", r.holders.contains(where: { $0.id == p.id }) {
            if p.me {
                HStack {
                    Button("Sign it") { asks.open(r.latest) }.accessibilityIdentifier("pdf-request-sign")
                    Button("I’ve signed") { asks.takeMine(r, p) }.accessibilityIdentifier("pdf-request-mine")
                }
                .softButton()
            } else if p.reply != nil {
                Button("Take it in…") { asks.takeReply(r, p) }.buttonStyle(.kitPrimary).accessibilityIdentifier("pdf-request-takein")
            } else if p.state == "sent" {
                Button("Write a reminder…") { write(r, [p], "remind") }.softButton().accessibilityIdentifier("pdf-request-remind")
            } else {
                Button("Write the email…") { write(r, [p], "ask") }.softButton().accessibilityIdentifier("pdf-request-write")
            }
        }
    }

    private func more(_ r: PdfRequest, _ p: PdfRequest.Person) -> some View {
        let turn = r.state == "open" && !p.me && r.holders.contains { $0.id == p.id }
        return Menu {
            if turn {
                Button { asks.takeFile(r, p) } label: { Label("Take in a signed copy…", systemImage: "doc.badge.plus") }.accessibilityIdentifier("pdf-request-file")
                if p.state != "sent" {
                    Button { asks.doing { try asks.said(r, p) } } label: { Label("I’ve sent it to them", systemImage: "checkmark") }.accessibilityIdentifier("pdf-request-sent")
                }
                Button { write(r, [p], "ask") } label: { Label("Write the first email again", systemImage: "envelope") }
            }
            if p.state == "signed", let f = p.file { Button { asks.open(f) } label: { Label("Open their copy", systemImage: "doc") } }
            if r.state == "open", !p.me, p.state != "signed" {
                Button { address = p.email; readdress = (r, p) } label: { Label("Change their address…", systemImage: "pencil") }
            }
            if r.state == "open", p.state != "signed", !p.signs || r.signers.count > 1 {
                Button(role: .destructive) { off = (r, p) } label: { Label("Take them off…", systemImage: "xmark") }.accessibilityIdentifier("pdf-request-off")
            }
        } label: { Image(systemName: "ellipsis").font(.nx(.subheadline)).foregroundStyle(Kit.muted).frame(width: 32, height: 28).contentShape(Rectangle()) }
        .accessibilityLabel("More for \(p.name)")
        .accessibilityIdentifier("pdf-request-pmore")
    }
}

/// the start page's part: only there when there is something in it
struct PdfRequestsHome: View {
    var body: some View {
        if !PdfRequests.shared.rows.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Waiting for signatures").font(.nx(.headline))
                PdfRequestList()
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("pdf-requests")
        }
    }
}

// MARK: a signed copy, looked at

/// What Nexus finds in it, said plainly; it counts only once he says so.
struct PdfRequestTake: View {
    let taking: PdfRequests.Taking
    private let asks = PdfRequests.shared
    @Environment(\.dismiss) private var dismiss
    @State private var look: PdfRequests.Look?
    @State private var problem: String?
    @State private var saving = false
    /// his copy beside the PDF, written once
    @State private var kept: String?

    private var good: Bool { look?.verdict == "good" }

    var body: some View {
        let p = taking.p
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(taking.r.base + (taking.at.map { " · came \(PdfRequest.short(ms: $0)) from \(taking.from ?? "")" } ?? "")).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                    if let look { found(look) } else if problem == nil {
                        HStack(spacing: 8) { ProgressView(); Text("Looking at the boxes and comparing it with what was sent…").font(.nx(.subheadline)).foregroundStyle(Kit.muted) }
                    }
                    if let problem { PdfTResult(text: problem, bad: true) }
                    buttons
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Kit.page)
            .navigationTitle(p.me ? "Check what you signed" : "\(p.name)’s signed copy")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() }.accessibilityIdentifier("pdf-request-take-close") } }
        }
        .task {
            if p.me { kept = taking.r.latest }
            do { look = try await asks.seen(taking) } catch { problem = PdfRequests.words(error) }
        }
    }

    @ViewBuilder private func found(_ l: PdfRequests.Look) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: good ? "checkmark.circle.fill" : l.verdict == "look" ? "questionmark.circle.fill" : "exclamationmark.triangle.fill").foregroundStyle(good ? Color.green : Color.orange)
            Text(l.head).font(.nx(.headline)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("pdf-request-verdict")
        }
        VStack(alignment: .leading, spacing: 8) { ForEach(l.lines) { x in line(x) } }
        if !taking.p.me, let from = taking.from, PdfRequest.address(from) != taking.p.email.lowercased() {
            Text("It came from \(from), not from \(taking.p.email).").font(.nx(.footnote)).foregroundStyle(Kit.muted)
        }
        Text("Nexus looks at the file, not at who held the pen. " + after).font(.nx(.footnote)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
    }
    private var after: String {
        taking.r.after(taking.p).first.map { "When you count it, the email to \($0.name) opens for you to send." } ?? "When everyone has signed, the finished PDF is made beside the original."
    }
    private func line(_ x: PdfRequests.Look.Line) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: x.ok == true ? "checkmark" : x.ok == false ? "exclamationmark.triangle" : "questionmark").font(.nx(.footnote, .semibold))
                .foregroundStyle(x.ok == true ? Color.green : x.ok == false ? Color.orange : Kit.muted).frame(width: 18)
            Text(x.text).font(.nx(.subheadline)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("pdf-request-found")
        }
    }

    private var buttons: some View {
        VStack(alignment: .leading, spacing: 10) {
            if look != nil {
                Button { work { try await asks.count(taking, look ?? PdfRequests.Look(verdict: "look", head: "", loose: true, lines: []), file: keep()) } } label: {
                    HStack(spacing: 8) { if saving { ProgressView() }; Text(good ? "Count it as signed" : "Count it as signed anyway") }.frame(maxWidth: .infinity)
                }
                .buttonStyle(.kitPrimary)
                .accessibilityIdentifier("pdf-request-count")
            }
            HStack {
                Button("Look at it") { work { asks.open(try keep()) } }.accessibilityIdentifier("pdf-request-look")
                if taking.message != nil {
                    Button("Not this one") { work { try asks.notThis(taking); asks.page = .list } }.accessibilityIdentifier("pdf-request-not")
                }
            }
            .softButton()
        }
        .disabled(saving)
    }

    private func keep() throws -> String {
        if let kept { return kept }
        let f = try asks.putBeside(taking.r, "signed by \(taking.p.name)", taking.data)
        kept = f
        return f
    }
    private func work(_ f: @escaping @MainActor () async throws -> Void) {
        saving = true
        Task { @MainActor in
            do { try await f() } catch {
                // (said here, or at the foot of the list once it is counted)
                problem = PdfRequests.words(error)
                asks.say(PdfRequests.words(error))
            }
            saving = false
        }
    }
}

// MARK: the words to paste

/// Mail can't write it, or the PDF is too big for an email: the words, the PDF to share, and his own word that it went.
private struct PdfRequestHand: View {
    let hand: PdfRequests.Hand
    private let asks = PdfRequests.shared
    @State private var said: Set<String> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(hand.why).font(.nx(.subheadline)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
            ForEach(Array(hand.emails.enumerated()), id: \.offset) { i, e in one(e, i < hand.people.count ? hand.people[i] : nil) }
            if let f = hand.asks ? hand.r.latest : hand.r.final ?? hand.r.record {
                Button { PdfShare.present(URL(fileURLWithPath: f)) } label: { Label("Share the PDF…", systemImage: "square.and.arrow.up") }.softButton()
            }
        }
    }

    private func one(_ e: PdfRequests.Email, _ p: PdfRequest.Person?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("To \(e.to) · \(e.subject)").font(.nx(.footnote, .medium)).foregroundStyle(Kit.muted)
            Text(e.body).font(.nx(.subheadline)).foregroundStyle(Kit.ink).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            HStack {
                Button("Copy the words") { UIPasteboard.general.string = e.body; asks.say("Words copied") }.accessibilityIdentifier("pdf-request-copy")
                Button("Copy the address") { UIPasteboard.general.string = e.to; asks.say("Address copied") }
            }
            .softButton()
            if hand.asks, let p {
                Button(said.contains(p.id) ? "Noted" : "I’ve sent it") { asks.doing { try asks.said(hand.r, p); said.insert(p.id) } }
                    .softButton().disabled(said.contains(p.id)).accessibilityIdentifier("pdf-request-said")
            }
        }
        .padding(14)
        .background(Kit.page, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius))
        .overlay(RoundedRectangle(cornerRadius: Kit.surfaceRadius).stroke(Kit.line))
        .accessibilityElement(children: .contain)
    }
}
