import SwiftUI
import UIKit
import NexusCore

/// One person who wrote to a project (QueriesCard): their words, how to reach them, and a follow-up drafted for each way they left, to
/// change in place. He sends every one himself: Send sends the email to them from the project's mailbox, with Undo (Open in Mail is
/// the same email in the composer, for files, other people or later); Open in Messages and Open in WhatsApp only open those apps
/// with the words in them. Nexus can't see texts, so he says "I sent it" and "They replied" here; each can be undone from the bar
/// at the foot.
struct QueryPersonView: View {
    let project: String
    let id: String
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var phase
    @State private var model = QueriesModel.shared
    @State private var mail = MailService.shared
    @State private var picked: Queries.Channel?
    /// Write to them again: the drafts shown though they were already followed up
    @State private var more = false
    @State private var earlier = false
    /// a call he made, being put in the log
    @State private var logging = false
    @State private var callMissed = false
    @State private var callDay = Date()
    @State private var callMinutes = ""
    @State private var callNote = ""
    @State private var busy = false
    @State private var note: Note?
    @State private var compose: MailCompose?
    /// an email on its way: no second Send until their page has caught up
    @State private var going = false
    /// before Send: a gap left in the words, a file mentioned, no subject
    @State private var worry: String?
    @State private var askCountry = false
    @State private var country = ""
    @FocusState private var writing: Bool

    /// the bar at the foot: what just happened, with Undo, or "I sent it" after an app was opened with the words
    struct Note: Identifiable {
        let id = UUID()
        var words: String
        var undo: JSONValue?
        var sent: Queries.Channel?
        /// the link that was opened (for the UI tests, which open nothing)
        var link = ""
    }

    var body: some View {
        NavigationStack {
            Group {
                if let p = model.person(project, id) {
                    ScrollView { content(p) }
                        .scrollDismissesKeyboard(.interactively)
                } else {
                    ContentUnavailableView("They aren't in this project's queries any more", systemImage: "person.crop.circle.badge.questionmark")
                }
            }
            .background(Kit.page)
            .navigationTitle(model.person(project, id)?.who ?? "Query")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("query-done")
                }
            }
            .safeAreaInset(edge: .bottom) { foot }
        }
        .sheet(item: $compose) { c in MailComposer(draft: c.draft).environment(store) }
        .alert("Which country is this number from?", isPresented: $askCountry) {
            TextField("Country code, like 91", text: $country).keyboardType(.phonePad)
            Button("Use it") { useCountry() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("It came without its country code. This \(Device.name) uses the code for this project's other numbers written that way.")
        }
        .alert(worry ?? "", isPresented: Binding(get: { worry != nil }, set: { if !$0 { worry = nil } })) {
            Button("Send anyway") { send(sure: true) }
            Button("Go back", role: .cancel) {}
        }
        .onChange(of: writing) { _, on in if !on { keep() } }
        .onChange(of: phase) { _, now in if now != .active { keep() } }
        .onDisappear { keep() }
        // a mail sent from here: the page says so once the G14 has seen it in Sent
        .onChange(of: mail.version) { _, _ in Task { await model.load(project); if mail.pending == nil { going = false } } }
        .task(id: note?.id) {
            guard let n = note, n.sent == nil else { return }
            try? await Task.sleep(for: .seconds(15))
            if !Task.isCancelled, note?.id == n.id { note = nil }
        }
    }

    // MARK: the page

    private func content(_ p: Queries.Person) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 6) {
                QueryStatusChip(person: p, words: Queries.statusWords(p, now: Date()))
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("query-status")
                if !p.ask.isEmpty { Text(p.ask).font(.nx(.body, .medium)).foregroundStyle(Kit.ink) }
            }
            Text(Queries.lastWords(p, now: Date())).font(.nx(.callout, .medium)).foregroundStyle(Kit.ink)
                .accessibilityIdentifier("query-last")
            said(p)
            reach(p)
            if p.needsYou || more, !p.channels.isEmpty { followUp(p) }
            if logging { callForm }
            actions(p)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
    }

    private func said(_ p: Queries.Person) -> some View {
        let all = p.lines
        let shown: [Queries.Line] = earlier ? all : Array(all.suffix(4))
        return VStack(alignment: .leading, spacing: 10) {
            if shown.count < all.count {
                Button("\(all.count - shown.count) earlier") { withAnimation(Kit.spring) { earlier = true } }
                    .font(.nx(.subheadline, .medium)).accessibilityIdentifier("query-earlier")
            }
            ForEach(shown) { l in
                if l.call != nil {
                    callLine(l)
                } else if l.mark {
                    Text(Queries.markWords(l, now: Date())).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                        .accessibilityIdentifier("query-mark")
                } else {
                    message(l, p)
                }
            }
        }
    }

    private func callLine(_ l: Queries.Line) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(Queries.callWords(l, now: Date()), systemImage: "phone").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            if !l.words.isEmpty { Text(l.words).font(.nx(.body)).foregroundStyle(Kit.ink).textSelection(.enabled) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("query-call")
    }

    /// Log a call: whether they spoke, the day, how long and what came of it.
    private var callForm: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Log a call").font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink)
            KitSwitch(items: [(false, "We spoke"), (true, "No answer")], selection: $callMissed)
            DatePicker("Day", selection: $callDay, in: ...Date(), displayedComponents: .date)
                .font(.nx(.body)).frame(minHeight: 44).accessibilityIdentifier("query-call-day")
            if !callMissed {
                TextField("Minutes", text: $callMinutes).keyboardType(.numberPad).focused($writing)
                    .font(.nx(.body)).padding(.horizontal, 12).frame(minHeight: 44)
                    .background(Kit.rests, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                    .accessibilityIdentifier("query-call-minutes")
            }
            TextField("What came of it (optional)", text: $callNote, axis: .vertical).lineLimit(2...6).focused($writing)
                .font(.nx(.body)).padding(12)
                .background(Kit.rests, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                .accessibilityIdentifier("query-call-note")
            FlowRow(spacing: 8) {
                Button("Add to the log") { logCall() }.buttonStyle(KitButtonStyle(kind: .primary)).disabled(busy).accessibilityIdentifier("query-call-save")
                Button("Cancel") { logging = false }.buttonStyle(.kit).accessibilityIdentifier("query-call-cancel")
            }
        }
    }

    private func logCall() {
        var x: [(String, JSONValue)] = [("answered", .bool(!callMissed))]
        // (another day's call: that day at noon, so it falls in the right place among the mails)
        if !Calendar.current.isDateInToday(callDay), let noon = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: callDay) {
            x.append(("at", .number((noon.timeIntervalSince1970 * 1000).rounded())))
        }
        if !callMissed, let m = Double(callMinutes), m > 0 { x.append(("minutes", .number(m))) }
        let words = callNote.trimmingCharacters(in: .whitespacesAndNewlines)
        if !words.isEmpty { x.append(("note", .string(words))) }
        act("called", nil, x)
    }

    private func message(_ l: Queries.Line, _ p: Queries.Person) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text((l.mine ? "You" : p.who) + ", by email, " + Queries.day(l.at, now: Date())).font(.nx(.caption)).foregroundStyle(Kit.muted)
            Text(l.words).font(.nx(.body)).foregroundStyle(Kit.ink).textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .kitSurface(l.mine ? Kit.accentWash : Kit.rests)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("query-message")
    }

    /// Their address, number and whatever else they left: a tap copies it.
    private func reach(_ p: Queries.Person) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("How to reach them").font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink)
                if !p.prefersWords.isEmpty {
                    Text(p.prefersWords).font(.nx(.subheadline)).foregroundStyle(Kit.muted).accessibilityIdentifier("query-prefers")
                }
            }
            VStack(spacing: 0) {
                if !p.email.isEmpty { contact("envelope", "Email", p.email, id: "query-copy-email") }
                if !p.phone.isEmpty { contact("phone", "Number", p.phone, id: "query-copy-phone") }
                ForEach(Array(p.contacts.enumerated()), id: \.offset) { i, c in
                    contact("person.text.rectangle", c.what, c.value, id: "query-copy-\(i)")
                }
            }
            .kitSurface()
        }
    }

    private func contact(_ icon: String, _ what: String, _ value: String, id: String) -> some View {
        Button {
            UIPasteboard.general.string = value
            note = Note(words: "Copied " + value)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: icon).foregroundStyle(Kit.muted).frame(width: 22)
                Text(value).font(.nx(.callout)).foregroundStyle(Kit.ink).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 8)
                Image(systemName: "doc.on.doc").imageScale(.small).foregroundStyle(Kit.faint)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(what + ", " + value)
        .accessibilityHint("Copies it")
        .accessibilityIdentifier(id)
    }

    // MARK: the follow-up

    private func channel(_ p: Queries.Person) -> Queries.Channel {
        if let c = picked, p.channels.contains(c) { return c }
        return p.firstChannel
    }

    private func followUp(_ p: Queries.Person) -> some View {
        let c = channel(p)
        let connected = model.pages[project]?.mailbox?.connected ?? false
        let tabs: [(Queries.Channel, String)] = p.channels.map { ($0, $0.label) }
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text("Follow up").font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink)
                Spacer(minLength: 8)
                if p.drafting {
                    Text("Claude is writing…").font(.nx(.subheadline)).foregroundStyle(Kit.muted).accessibilityIdentifier("query-drafting")
                } else {
                    Button { act("redraft") } label: { Label("Write again", systemImage: "sparkles") }
                        .buttonStyle(KitButtonStyle(kind: .claude, small: true))
                        .disabled(busy || !connected)
                        .accessibilityHint("Claude writes all of them again. What you changed is replaced.")
                        .accessibilityIdentifier("query-redraft")
                }
            }
            if tabs.count > 1 {
                KitSwitch(items: tabs, selection: Binding(get: { c }, set: { keep(); picked = $0 }))
            }
            words(p, c)
            sendButtons(p, c, connected: connected)
        }
    }

    private func words(_ p: Queries.Person, _ c: Queries.Channel) -> some View {
        let d = model.draft(project, p, c)
        let subject = Binding<String>(get: { model.draft(project, p, c).subject }, set: { v in
            var x = model.draft(project, p, c)
            x.subject = v
            model.edit(project, p, c, x)
        })
        let text = Binding<String>(get: { model.draft(project, p, c).body }, set: { v in
            var x = model.draft(project, p, c)
            x.body = v
            model.edit(project, p, c, x)
        })
        return VStack(alignment: .leading, spacing: 8) {
            if c == .email {
                HStack(spacing: 8) {
                    Text("To").foregroundStyle(Kit.muted)
                    Text(Queries.toLine(p)).foregroundStyle(Kit.ink).lineLimit(1).truncationMode(.middle)
                }
                .font(.nx(.subheadline))
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("query-to")
                TextField("Subject", text: subject)
                    .font(.nx(.body, .medium))
                    .focused($writing)
                    .padding(.horizontal, 12).frame(minHeight: 44)
                    .background(Kit.rests, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                    .accessibilityIdentifier("query-subject")
            }
            TextEditor(text: text)
                .font(.nx(.body))
                .focused($writing)
                .scrollContentBackground(.hidden)
                .frame(height: c == .email ? 240 : 150)
                .padding(8)
                .background(Kit.rests, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                .accessibilityLabel(c.label + " draft")
                .accessibilityIdentifier("query-words")
            if model.unsaved(project, p.id, c) {
                Text("Not saved yet").font(.nx(.caption)).foregroundStyle(Kit.muted).accessibilityIdentifier("query-unsaved")
            }
        }
        // saved a moment after he stops writing (and when he leaves the box, the page or the app)
        .task(id: d) {
            guard model.unsaved(project, p.id, c) else { return }
            try? await Task.sleep(for: .milliseconds(1200))
            if !Task.isCancelled { keep() }
        }
    }

    @ViewBuilder
    private func sendButtons(_ p: Queries.Person, _ c: Queries.Channel, connected: Bool) -> some View {
        let empty = model.draft(project, p, c).body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        FlowRow(spacing: 8) {
            switch c {
            case .email:
                if connected {
                    Button { send() } label: { Label(going ? "Sending…" : "Send", systemImage: "paperplane") }
                        .buttonStyle(.kitPrimary)
                        .disabled(busy || empty || going)
                        .accessibilityHint("Sends it from the project's mailbox. You can undo it for a few seconds.")
                        .accessibilityIdentifier("query-send")
                    Button { email() } label: { Label("Open in Mail", systemImage: "envelope") }
                        .buttonStyle(.kit)
                        .disabled(busy || empty || going)
                        .accessibilityHint("The same email in the composer, to add files or people or send it later.")
                        .accessibilityIdentifier("query-email")
                }
            case .sms:
                Button { sms(p) } label: { Label("Open in Messages", systemImage: "message") }
                    .buttonStyle(.kitPrimary)
                    .disabled(busy || empty)
                    .accessibilityHint("Messages opens with their number and these words. You press Send.")
                    .accessibilityIdentifier("query-sms")
            case .whatsapp:
                Button { whatsapp(p) } label: { Label("Open in WhatsApp", systemImage: "bubble.left.and.bubble.right") }
                    .buttonStyle(.kitPrimary)
                    .disabled(busy || empty)
                    .accessibilityHint("Their chat opens with these words in its box. You press Send.")
                    .accessibilityIdentifier("query-whatsapp")
            }
            Button {
                UIPasteboard.general.string = model.draft(project, p, c).body
                note = Note(words: "Copied the words")
            } label: { Label("Copy", systemImage: "doc.on.doc") }
                .buttonStyle(.kit)
                .disabled(empty)
                .accessibilityIdentifier("query-copy-words")
            // an email from the project's mailbox is seen in its Sent; a text isn't
            if c != .email || !connected {
                Button { act("sent", c) } label: { Label("I sent it", systemImage: "checkmark") }
                    .buttonStyle(.kit)
                    .disabled(busy)
                    .accessibilityIdentifier("query-sent")
            }
        }
    }

    private func actions(_ p: Queries.Person) -> some View {
        FlowRow(spacing: 8) {
            if !logging {
                Button { openCallForm() } label: { Label("Log a call", systemImage: "phone") }
                    .buttonStyle(.kit).accessibilityIdentifier("query-log-call")
            }
            if !p.needsYou && !more && !p.channels.isEmpty {
                Button { withAnimation(Kit.spring) { more = true } } label: { Label("Write to them again", systemImage: "square.and.pencil") }
                    .buttonStyle(.kit).accessibilityIdentifier("query-more")
            }
            if p.status == .followed, let by = p.followedBy ?? (p.phone.isEmpty ? nil : Queries.Channel.sms), by != .email {
                Button { act("replied", by) } label: { Label("They replied", systemImage: "arrowshape.turn.up.left") }
                    .buttonStyle(.kit).disabled(busy).accessibilityIdentifier("query-replied")
            }
            if p.status == .closed {
                Button("Open again") { act("reopen") }.buttonStyle(.kit).disabled(busy).accessibilityIdentifier("query-reopen")
            } else {
                Button("Close") { act("close") }.buttonStyle(.kit).disabled(busy)
                    .accessibilityHint("Nothing more to do. It opens again by itself if they write.")
                    .accessibilityIdentifier("query-close")
            }
        }
    }

    private func openCallForm() {
        callMissed = false
        callDay = Date()
        callMinutes = ""
        callNote = ""
        withAnimation(Kit.spring) { logging = true }
    }

    // MARK: the bar at the foot

    @ViewBuilder
    private var foot: some View {
        if mail.pending != nil {
            MailPendingBar(reopen: { d in
                going = false
                var back = d
                back.from = model.pages[project]?.mailbox?.address ?? ""
                compose = MailCompose(draft: back)
            }, foot: 12)
        } else if let n = note {
            HStack(spacing: 12) {
                Text(n.words).font(.nx(.subheadline)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
                    .accessibilityValue(n.link)
                    .accessibilityIdentifier("query-note")
                Spacer(minLength: 8)
                if let u = n.undo {
                    Button { undo(u) } label: { barLabel("Undo") }.accessibilityIdentifier("query-undo")
                }
                if let c = n.sent {
                    Button { note = nil; act("sent", c) } label: { barLabel("I sent it") }.accessibilityIdentifier("query-note-sent")
                    Button { note = nil } label: { Image(systemName: "xmark").frame(minWidth: 36, minHeight: 36).contentShape(Rectangle()) }
                        .accessibilityLabel("Not sent").accessibilityIdentifier("query-note-close")
                }
            }
            .font(.nx(.subheadline, .semibold))
            .foregroundStyle(.white)
            .buttonStyle(.plain)
            .padding(.horizontal, 16).padding(.vertical, 6)
            .background(Color.black.opacity(0.85), in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
            .padding(.horizontal, 16).padding(.bottom, 12)
        }
    }

    /// a button's words in the bar, tall enough to press
    private func barLabel(_ words: String) -> some View {
        Text(words).lineLimit(1).fixedSize().frame(minHeight: 36).contentShape(Rectangle())
    }

    // MARK: what the buttons do

    /// Saves every changed draft of theirs; what goes wrong is said at the foot and the words stay.
    private func keep() {
        let model = self.model, project = self.project, id = self.id
        for c in Queries.Channel.allCases where model.unsaved(project, id, c) {
            Task { @MainActor in
                do { try await model.save(project, id, c) } catch { note = Note(words: "Could not save the draft: " + QueriesModel.words(error)) }
            }
        }
    }

    private func act(_ what: String, _ c: Queries.Channel? = nil, _ more: [(String, JSONValue)] = []) {
        writing = false
        busy = true
        Task { @MainActor in
            defer { busy = false }
            do {
                let r = try await model.act(project, id, what, c, more: more)
                if what == "called" { logging = false }
                if what == "sent" { self.more = false }
                note = Note(words: r.words, undo: r.undo)
                // Claude is writing: look again until it has finished
                if what == "redraft" { await waitForDrafts() }
            } catch { note = Note(words: QueriesModel.words(error)) }
        }
    }

    private func waitForDrafts() async {
        busy = false
        for _ in 0..<30 {
            guard model.person(project, id)?.drafting == true else { return }
            try? await Task.sleep(for: .seconds(3))
            await model.load(project)
        }
    }

    private func undo(_ token: JSONValue) {
        note = nil
        Task { @MainActor in
            do { note = Note(words: try await model.undo(project, token)) } catch { note = Note(words: QueriesModel.words(error)) }
        }
    }

    /// Send, right here: his words saved first, then the email to them from the project's mailbox.
    private func send(sure: Bool = false) {
        writing = false
        busy = true
        Task { @MainActor in
            defer { busy = false }
            do {
                try await model.save(project, id, .email)
                let d = try await model.mail(project, id)
                if !sure {
                    if let g = Queries.gap(d.body) { worry = "There is still a gap to fill: \(g)"; return }
                    if let w = MailBox.sendWorry(kind: d.kind, subject: d.subject, body: d.body, files: 0) { worry = w; return }
                }
                note = nil
                going = true
                try await model.send(d)
            } catch {
                going = false
                note = Note(words: "Not sent: " + QueriesModel.words(error))
            }
        }
    }

    /// The same email in the composer, for files, other people or a later time.
    private func email() {
        writing = false
        busy = true
        Task { @MainActor in
            defer { busy = false }
            do {
                try await model.save(project, id, .email)
                let d = try await model.mail(project, id)
                note = nil
                compose = MailCompose(draft: d)
            } catch { note = Note(words: QueriesModel.words(error)) }
        }
    }

    private func sms(_ p: Queries.Person) {
        var q = p
        q.wa = model.number(project, p)
        openOut(.sms, Queries.smsLink(q, text: model.draft(project, p, .sms).body), "Messages opens with the words in it. Press Send there.")
    }

    private func whatsapp(_ p: Queries.Person) {
        guard let number = model.number(project, p) else {
            country = ""
            askCountry = true
            return
        }
        openOut(.whatsapp, Queries.waLink(number, text: model.draft(project, p, .whatsapp).body), "Their chat opens with the words in it. Press Send there.")
    }

    private func useCountry() {
        guard let code = Queries.countryCode(country), let p = model.person(project, id), Queries.waNumber(p.phone, country: code) != nil else {
            note = Note(words: "That isn't a country code for \(model.person(project, id)?.phone ?? "their number"). It is 1 to 4 digits, like 91.")
            return
        }
        model.setCountry(project, code)
        whatsapp(p)
    }

    /// Opens another app with the words in it: he sends it there, then says so here.
    private func openOut(_ c: Queries.Channel, _ url: URL?, _ words: String) {
        writing = false
        keep()
        guard let url else {
            note = Note(words: "Their number can't be opened in \(c == .sms ? "Messages" : "WhatsApp"). Copy the words instead.")
            return
        }
        let said = Note(words: words, sent: c, link: QueriesFake.on ? url.absoluteString : "")
        if QueriesFake.on { note = said; return }
        openURL(url) { accepted in
            note = accepted ? said : Note(words: "\(c == .sms ? "Messages" : "WhatsApp") didn't open on this \(Device.name). Copy the words instead.")
        }
    }
}
