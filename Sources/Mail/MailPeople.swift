import SwiftUI
import UIKit
import NexusCore

// The people in your mail (the laptop's desktop/src/mail/People.tsx): the To, Cc and Bcc lines with each person a chip, the card a
// chip or a sender's face opens (who they are, what is open between them, their latest mail, their page), and a row of Mail's People.
// The laptop joins an address to someone's page by itself (backend mailpeople.rs); "Whose address is this?" says it by hand.

/// Someone a card is about: their name as the mail has it, and their address.
struct MailWho: Identifiable, Equatable {
    var id: String { addr }
    let name: String
    let addr: String
    init(name: String, addr: String) { self.name = name; self.addr = addr }
    /// one entry of a line ("Ms Rao <ms.rao@…>")
    init(_ text: String) { self.init(name: MailBox.name(text), addr: MailBox.address(text)) }
}

// MARK: a line

/// Chips one after another, the box you type in taking what is left of the last row (or a row of its own when little is left).
private struct ChipFlow: Layout {
    var spacing: CGFloat = 6
    var least: CGFloat = 110

    private func frames(_ width: CGFloat, _ subviews: Subviews) -> [CGRect] {
        var out: [CGRect] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var row: CGFloat = 0
        for (i, v) in subviews.enumerated() {
            let typing: Bool = i == subviews.count - 1
            var s: CGSize = v.sizeThatFits(.unspecified)
            s.width = typing ? least : min(s.width, width)
            if x > 0 && x + s.width > width { y += row + spacing; x = 0; row = 0 }
            if typing { s.width = max(least, width - x) }
            out.append(CGRect(x: x, y: y, width: s.width, height: s.height))
            x += s.width + spacing
            row = max(row, s.height)
        }
        return out
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w: CGFloat = proposal.width ?? 320
        var h: CGFloat = 0
        for f in frames(w, subviews) { h = max(h, f.maxY) }
        return CGSize(width: w, height: h)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (f, v) in zip(frames(bounds.width, subviews), subviews) {
            v.place(at: CGPoint(x: bounds.minX + f.minX, y: bounds.minY + f.minY), proposal: ProposedViewSize(f.size))
        }
    }
}

/// The box a name is typed in: a UITextField, because SwiftUI's doesn't say when Backspace is pressed in an empty box.
private struct AddressBox: UIViewRepresentable {
    @Binding var text: String
    let id: String
    let label: String
    var empty: () -> Void
    var enter: () -> Void
    var focus: (Bool) -> Void

    final class Box: UITextField {
        var empty: (() -> Void)?
        override func deleteBackward() {
            let was: Bool = (text ?? "").isEmpty
            super.deleteBackward()
            if was { empty?() }
        }
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: AddressBox
        init(_ p: AddressBox) { parent = p }
        @objc func changed(_ f: UITextField) { parent.text = f.text ?? "" }
        func textFieldShouldReturn(_ f: UITextField) -> Bool { parent.enter(); return false }
        func textFieldDidBeginEditing(_ f: UITextField) { parent.focus(true) }
        func textFieldDidEndEditing(_ f: UITextField) { parent.focus(false) }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> Box {
        let f = Box()
        f.font = UIFontMetrics(forTextStyle: .body).scaledFont(for: UIFont.nx(17))
        f.adjustsFontForContentSizeCategory = true
        f.textColor = Kit.ui.ink
        f.keyboardType = .emailAddress
        f.autocorrectionType = .no
        f.autocapitalizationType = .none
        f.spellCheckingType = .no
        f.returnKeyType = .next
        f.delegate = context.coordinator
        f.accessibilityIdentifier = id
        f.accessibilityLabel = label
        f.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)
        f.setContentHuggingPriority(.defaultLow, for: .horizontal)
        f.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return f
    }

    func updateUIView(_ f: Box, context: Context) {
        context.coordinator.parent = self
        f.empty = empty
        if (f.text ?? "") != text { f.text = text }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: Box, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 110, height: 32)
    }
}

/// A To, Cc or Bcc line: each person a chip, people from your mail as you type. Return picks the first one shown; a whole address
/// becomes a chip at a comma, a space, Return or when you leave the line. Backspace picks the last chip, then takes it off.
struct MailPeopleLine: View {
    let label: String
    @Binding var line: String
    let id: String
    /// put someone on another line ("To", "Cc", "Bcc")
    let move: (String, String) -> Void
    /// To's own way to the Cc and Bcc lines (in the bar it pushed Send off the end on the iPhone, into its ⋯)
    var more: (() -> Void)?
    @State private var mail = MailService.shared
    @State private var typing = false
    @State private var picked: Int?
    @State private var hits: [MailBox.Person] = []
    /// who is on the line, as the laptop knows them (their role shows on the chip)
    @State private var known: [String: MailBox.Person] = [:]
    @State private var card: MailWho?

    var body: some View {
        let parts = MailBox.splitLine(line, typing: typing)
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(label).font(.nx(.subheadline)).foregroundStyle(Kit.faint).lineLimit(1).minimumScaleFactor(0.7).frame(width: 62, alignment: .leading)
                ChipFlow {
                    ForEach(Array(parts.chips.enumerated()), id: \.offset) { i, c in chip(c, i) }
                    AddressBox(text: Binding(get: { parts.tail }, set: { type($0) }), id: id, label: label,
                               empty: { backspace() }, enter: { enter() }, focus: { on in if !on { leave() } })
                        .frame(height: 32)
                }
                if let more {
                    Button("Cc Bcc", action: more).font(.nx(.subheadline)).foregroundStyle(Theme.accent).buttonStyle(.plain)
                        .accessibilityIdentifier("mail-show-cc")
                }
            }
            .padding(.vertical, 7)
            if !hits.isEmpty { suggestions }
        }
        .overlay(alignment: .bottom) { Rectangle().fill(Kit.line).frame(height: 1) }
        .task(id: parts.chips) { await learn(parts.chips) }
        .sheet(item: $card) { w in MailPersonSheet(who: w, writing: true) }
    }

    private func chip(_ text: String, _ i: Int) -> some View {
        let addr: String = MailBox.address(text)
        let ok: Bool = MailBox.isAddress(text)
        let who: MailBox.Person? = known[addr]
        let given: String = MailBox.name(text)
        let name: String = given == addr && !(who?.name ?? "").isEmpty ? (who?.name ?? addr) : given
        let role: String = who?.role ?? ""
        return HStack(spacing: 0) {
            Button { if ok { card = MailWho(name: name, addr: addr) } } label: {
                HStack(spacing: 6) {
                    if ok { MailAvatar(name: name, size: 24) } else { Image(systemName: "exclamationmark.circle").foregroundStyle(Theme.late).padding(.leading, 6) }
                    Text(name).font(.nx(.subheadline, .medium)).foregroundStyle(ok ? Kit.ink : Theme.late).lineLimit(1)
                    if !role.isEmpty { Text(MailBox.roleWords(role)).font(.nx(.caption)).foregroundStyle(Kit.muted).lineLimit(1) }
                }
                .padding(.leading, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(ok ? "\(name), \(addr)" : "\(name), not an email address")
            .accessibilityIdentifier(id + "-chip")
            Button { take(i) } label: {
                Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)).foregroundStyle(Kit.muted)
                    .frame(width: 28, height: 32).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Take \(name) off")
            .accessibilityIdentifier(id + "-chip-x")
        }
        .frame(height: 32)
        .background(picked == i ? Kit.selected : ok ? Kit.rests : Kit.lateWash, in: Capsule())
        .contextMenu {
            ForEach(["To", "Cc", "Bcc"].filter { $0 != label }, id: \.self) { l in
                Button { take(i); move(text, l) } label: { Label("Move to \(l)", systemImage: "arrow.turn.right.down") }
            }
            Button { change(i) } label: { Label("Change the address", systemImage: "pencil") }
            Button { UIPasteboard.general.string = addr } label: { Label("Copy the address", systemImage: "doc.on.doc") }
            Button(role: .destructive) { take(i) } label: { Label("Take off", systemImage: "xmark") }
        }
    }

    private var suggestions: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(hits) { p in
                Button { pick(p) } label: {
                    HStack(spacing: 10) {
                        MailAvatar(name: p.name.isEmpty ? p.addr : p.name, size: 30)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(p.name.isEmpty ? p.addr : p.name).font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink).lineLimit(1)
                            if !p.name.isEmpty { Text(p.addr).font(.nx(.caption)).foregroundStyle(Kit.faint).lineLimit(1) }
                        }
                        Spacer(minLength: 8)
                        if !p.role.isEmpty { MailRole(role: p.role) }
                    }
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("mail-addr-hit")
            }
        }
        .padding(.leading, 74)
        .padding(.bottom, 6)
    }

    // what is typed
    private func type(_ tail: String) {
        typing = true
        picked = nil
        let chips: [String] = MailBox.splitLine(line, typing: true).chips
        // a space after a whole address ends it, as a comma does
        if tail.hasSuffix(" "), MailBox.isAddress(tail) {
            line = MailBox.joinLine(chips + [tail.trimmingCharacters(in: .whitespaces)], "")
            hits = []
            return
        }
        line = MailBox.joinLine(chips, tail)
        Task { await look() }
    }
    private func pick(_ p: MailBox.Person) {
        known[p.addr] = p
        withAnimation(Kit.snap) { line = MailBox.pick(line, p); hits = [] }
    }
    private func enter() {
        if let first = hits.first { pick(first) } else { commit() }
    }
    private func commit() {
        let parts = MailBox.splitLine(line, typing: true)
        guard MailBox.isAddress(parts.tail) else { return }
        line = MailBox.joinLine(parts.chips + [parts.tail.trimmingCharacters(in: .whitespaces)], "")
        hits = []
    }
    private func leave() {
        commit()
        typing = false
        picked = nil
        hits = []
    }
    private func backspace() {
        let n: Int = MailBox.splitLine(line, typing: typing).chips.count
        guard n > 0 else { return }
        if picked == n - 1 { take(n - 1) } else { picked = n - 1 }
    }
    private func take(_ i: Int) {
        picked = nil
        withAnimation(Kit.snap) { line = MailBox.without(line, chip: i, typing: typing) }
    }
    private func change(_ i: Int) {
        var chips: [String] = MailBox.splitLine(line, typing: typing).chips
        guard chips.indices.contains(i) else { return }
        let was: String = chips.remove(at: i)
        typing = true
        line = MailBox.joinLine(chips, MailBox.address(was))
    }

    /// what is typed after the last chip, asked of the people in your mail
    private func look() async {
        let q: String = MailBox.typed(line)
        guard !q.isEmpty else { hits = []; return }
        let v = try? await mail.call("mailContacts", [("q", .string(q)), ("limit", .number(5))])
        guard typing, MailBox.typed(line) == q else { return }
        let have = Set(MailBox.splitLine(line, typing: true).chips.map { MailBox.address($0) })
        hits = MailBox.people(v ?? .null).filter { !have.contains($0.addr.lowercased()) }
    }
    private func learn(_ chips: [String]) async {
        for c in chips {
            let a: String = MailBox.address(c)
            guard known[a] == nil, MailBox.isAddress(c) else { continue }
            guard let v = try? await mail.call("mailContacts", [("q", .string(a)), ("limit", .number(3))]) else { return }
            known[a] = MailBox.people(v).first { $0.addr.lowercased() == a } ?? MailBox.Person(name: "", addr: a)
        }
    }
}

/// Someone's role on their page ("Counsellor"), a small quiet chip.
struct MailRole: View {
    let role: String
    var body: some View {
        Text(MailBox.roleWords(role)).font(.nx(.caption, .medium)).foregroundStyle(Kit.muted).lineLimit(1)
            .padding(.horizontal, 8).padding(.vertical, 3).background(Kit.hover, in: Capsule())
    }
}

// MARK: Mail's People

/// Everyone you write with (Mail › People): their name, role and the last mail with them.
struct MailPersonRow: View {
    let person: MailBox.Person
    var body: some View {
        let name: String = person.name.isEmpty ? person.addr : person.name
        HStack(spacing: 12) {
            MailAvatar(name: name)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(name).font(.nx(.subheadline, .medium)).foregroundStyle(Kit.ink).lineLimit(1)
                    if !person.role.isEmpty { MailRole(role: person.role) }
                    Spacer(minLength: 4)
                    Text(MailBox.when(person.at, now: Date())).font(.nx(.caption)).foregroundStyle(Kit.faint)
                }
                Text(person.subject.isEmpty ? person.addr : person.subject).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(1)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 9)
        .contentShape(Rectangle())
    }
}

// MARK: their card

/// Someone's card: who they are, what is open between them, your latest mail with them, their page. `writing`: opened from the
/// composer, so a mail is read inside the card and nothing leads away from what you are writing.
struct MailPersonSheet: View {
    let who: MailWho
    var writing = false
    /// Write: a new mail to them, once the card is gone
    var write: ((MailBox.Draft) -> Void)?
    @State private var mail = MailService.shared
    @State private var info: MailBox.PersonInfo?
    @State private var error: String?
    @State private var names: [String] = []
    @State private var home: Workstream?
    @State private var brain: Brain.Page?
    @State private var pages: [MailBox.PersonPageRef] = []
    @State private var linking = false
    @State private var keeping = false
    @State private var keepName = ""
    @State private var after: (() -> Void)?
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    private var person: MailBox.Person { info?.person ?? MailBox.Person(name: who.name == who.addr ? "" : who.name, addr: who.addr) }
    private var name: String { person.name.isEmpty ? who.name : person.name }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    top
                    open
                    latest
                    if info != nil { foot }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Kit.page)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("mail-person-done") } }
            .navigationDestination(for: String.self) { id in MailPeek(id: id) }
        }
        .presentationDetents([.medium, .large])
        .task { await load() }
        .onDisappear { after?() }
        .confirmationDialog("Whose address is this?", isPresented: $linking, titleVisibility: .visible) {
            ForEach(pages) { p in Button(p.name) { Task { await link(p) } } }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Keep a page for them", isPresented: $keeping) {
            TextField("Their name", text: $keepName)
            Button("Keep a page") { Task { await link(MailBox.PersonPageRef(name: keepName.trimmingCharacters(in: .whitespaces), ws: nil)) } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("What you owe each other, your meetings, mail and notes about them, in one place.") }
    }

    private var top: some View {
        HStack(alignment: .top, spacing: 14) {
            MailAvatar(name: name, size: 54)
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink).accessibilityIdentifier("mail-person-name")
                Button { UIPasteboard.general.string = who.addr; store.toast = .init(message: "Copied") } label: {
                    Text(who.addr).font(.nx(.subheadline)).foregroundStyle(Kit.muted).lineLimit(1)
                }
                .buttonStyle(.plain).accessibilityIdentifier("mail-person-addr")
                if !line.isEmpty { Text(line).font(.nx(.subheadline)).foregroundStyle(Kit.muted).accessibilityIdentifier("mail-person-line") }
                if !others.isEmpty { Text("Also " + others.joined(separator: ", ")).font(.nx(.footnote)).foregroundStyle(Kit.faint).lineLimit(2) }
            }
        }
    }
    private var others: [String] { Array(person.addrs.filter { $0 != who.addr }.prefix(3)) }
    private var line: String {
        var out: [String] = []
        if !person.role.isEmpty { out.append(MailBox.roleWords(person.role)) }
        let last: Double = info?.recent.first?.at ?? person.at
        if last > 0 { out.append((out.isEmpty ? "Last mail " : "last mail ") + MailBox.when(last, now: Date())) }
        return out.joined(separator: " · ")
    }

    /// what you owe them (their page's open tasks) and what waits on them
    @ViewBuilder private var open: some View {
        let they: [NexusTask] = names.isEmpty ? [] : PersonPage.theyOwe(Array(store.snapshot.tasks.values), names: names)
        let you: [NexusTask] = yours(they)
        if !they.isEmpty || !you.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(you.prefix(3), id: \.id) { t in task(t, t.due.map { "due " + $0 } ?? "you owe them", "circle") }
                ForEach(they.prefix(2), id: \.id) { t in task(t, "waiting on them", "clock") }
            }
            .padding(.horizontal, 14).padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .kitSurface(Kit.rests)
        }
    }
    private func yours(_ they: [NexusTask]) -> [NexusTask] {
        guard let h = home else { return [] }
        let skip = Set(they.map(\.id))
        var out: [NexusTask] = []
        for t in store.snapshot.tasks.values where t.workstream == h.id && !t.done && !t.isQuietAsk && !skip.contains(t.id) { out.append(t) }
        out.sort { ($0.due ?? "9999", $0.title) < ($1.due ?? "9999", $1.title) }
        return out
    }
    private func task(_ t: NexusTask, _ note: String, _ icon: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 13)).foregroundStyle(Kit.muted)
            Text(t.title).font(.nx(.subheadline)).foregroundStyle(Kit.ink).lineLimit(1)
            Spacer(minLength: 8)
            Text(note).font(.nx(.caption)).foregroundStyle(Kit.faint).lineLimit(1)
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("mail-person-open")
    }

    private var latest: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Latest mail").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.faint).padding(.bottom, 4)
            if let i = info {
                if i.recent.isEmpty {
                    Text(i.offline ? "Gmail is out of reach, so their mail is not here." : "No mail with them yet.").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                }
                ForEach(i.recent.prefix(5)) { r in
                    if writing {
                        NavigationLink(value: r.id) { mailRow(r) }.buttonStyle(.plain).accessibilityIdentifier("mail-person-mail")
                    } else {
                        Button { leave { mail.openNext = r.id } } label: { mailRow(r) }.buttonStyle(.plain).accessibilityIdentifier("mail-person-mail")
                    }
                }
            } else if let e = error {
                Text(e).font(.nx(.subheadline)).foregroundStyle(Theme.soon)
            } else {
                ProgressView().padding(.vertical, 8)
            }
        }
    }
    private func mailRow(_ r: MailBox.Row) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "envelope").font(.system(size: 13)).foregroundStyle(Kit.muted)
            Text(r.subject.isEmpty ? "(no subject)" : r.subject).font(.nx(.subheadline)).foregroundStyle(Kit.ink).lineLimit(1)
            Spacer(minLength: 8)
            Text(MailBox.when(r.at, now: Date())).font(.nx(.caption)).foregroundStyle(Kit.faint)
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }

    private var foot: some View {
        FlowRow(spacing: 8) {
            if let h = home {
                if !writing {
                    Button { leave { WindowRouter.shared.link = URL(string: "nexus://subject/" + h.id) } } label: { Label(h.name == name ? "Their page" : "\(h.name)'s page", systemImage: "person.crop.circle") }
                        .buttonStyle(KitButtonStyle(kind: .tone, small: true)).accessibilityIdentifier("mail-person-page")
                }
            } else if let b = brain {
                NavigationLink { BrainTopicPage(name: b.name, pages: [b], items: []) } label: { Label(b.name == name ? "Their page" : "\(b.name)'s page", systemImage: "person.crop.circle") }
                    .buttonStyle(KitButtonStyle(kind: .tone, small: true)).accessibilityIdentifier("mail-person-page")
            } else if person.page.isEmpty {
                Button { keepName = name == who.addr ? "" : name; keeping = true } label: { Label("Keep a page", systemImage: "plus") }
                    .buttonStyle(KitButtonStyle(kind: .tone, small: true)).accessibilityIdentifier("mail-person-keep")
                if !pages.isEmpty {
                    Button("Link to a page…") { linking = true }
                        .buttonStyle(KitButtonStyle(kind: .plain, small: true)).accessibilityIdentifier("mail-person-link")
                }
            }
            if !writing {
                if let w = write {
                    Button { leave { w(newMail()) } } label: { Label("Write", systemImage: "square.and.pencil") }
                        .buttonStyle(KitButtonStyle(kind: .plain, small: true)).accessibilityIdentifier("mail-person-write")
                }
                if let q = info?.q, !q.isEmpty, !(info?.recent.isEmpty ?? true) {
                    Button { leave { mail.searchNext = q } } label: { Label("All mail", systemImage: "magnifyingglass") }
                        .buttonStyle(KitButtonStyle(kind: .plain, small: true)).accessibilityIdentifier("mail-person-all")
                }
            }
        }
    }
    private func newMail() -> MailBox.Draft {
        var d = MailBox.Draft(kind: .new)
        d.to = MailBox.joinLine([MailBox.person(name == who.addr ? "" : name, who.addr)], "")
        return d
    }

    /// what comes next waits until the card has gone (one sheet at a time)
    private func leave(_ then: @escaping () -> Void) { after = then; dismiss() }

    private func load() async {
        let given: String = who.name == who.addr ? "" : who.name
        do {
            info = MailBox.personInfo(try await mail.call("mailPerson", [("addr", .string(who.addr)), ("name", .string(given))]))
        } catch {
            // a G14 from before people: their mail by a plain search
            let q: String = "{from:\(who.addr) to:\(who.addr)}"
            if let v = try? await mail.call("mailList", [("view", .string("all")), ("q", .string(q))]) {
                info = MailBox.PersonInfo(person: MailBox.Person(name: given, addr: who.addr), recent: MailBox.rows(v), q: q, offline: false)
            } else { self.error = (error as? MailError)?.words ?? error.localizedDescription }
        }
        findPage()
        if home == nil && brain == nil, let v = try? await mail.call("mailPeople", [("q", .string(who.addr))]) { pages = MailBox.personPages(v) }
    }

    /// their page in this folder: a People page by its name, else a Brain page
    private func findPage() {
        home = nil
        brain = nil
        names = []
        let page: String = person.page
        guard !page.isEmpty else { return }
        for w in store.snapshot.workstreams.values where w.name == page || w.aliases.contains(page) {
            let kind: String = store.snapshot.groups.first(where: { $0.id == w.group })?.kind ?? w.kind ?? ""
            if kind == "person" { home = w; names = [w.name] + w.aliases + person.addrs; return }
        }
        let path: String = Brain.topicsDir + "/" + page + ".md"
        if let t = try? FolderAccess.read(store.folder.appendingPathComponent(path)) {
            let b: Brain.Page = Brain.parsePage(name: page, text: t)
            brain = b
            names = [b.name] + b.aliases + person.addrs
        }
    }

    /// this address onto someone's page: a People page's `people:`, else their Brain page's other names (made when there is none)
    private func link(_ p: MailBox.PersonPageRef) async {
        guard !p.name.isEmpty else { return }
        guard store.snapshot.isDataFolder, store.snapshot.readOnlyReason == nil else { store.toast = .init(message: "Your data folder can't be written here."); return }
        let folder: URL = store.folder
        var more: [String] = [who.addr]
        for a in others { more.append(a) }
        let cmd: String
        let file: String
        let args: [(String, JSONValue)]
        if let ws = p.ws, let w = store.workstream(ws) {
            let yaml = (try? FolderAccess.read(folder.appendingPathComponent(w.folder + "/workstream.yaml"))).flatMap { try? TaskFile.settings($0) }
            let have: [String] = TaskFile.list(yaml?["people"])
            cmd = "wsPeople"
            file = w.folder + "/workstream.yaml"
            args = [("id", .string(ws)), ("people", .array(joined(have, more)))]
        } else {
            file = Brain.topicsDir + "/" + p.name + ".md"
            let have: [String] = (try? FolderAccess.read(folder.appendingPathComponent(file))).map { Brain.parsePage(name: p.name, text: $0).aliases } ?? []
            cmd = "brainNote"
            args = [("topic", .string(p.name)), ("kind", .string("person")), ("aliases", .array(joined(have, more)))]
        }
        do {
            _ = try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call(cmd, args, folder: folder) }.value
            store.reload()
            store.didWrite(touched: [file])
            var i = info
            i?.person.page = p.name
            info = i
            findPage()
            store.toast = .init(message: "\(p.name) has this address now")
        } catch { self.error = error.localizedDescription; store.toast = .init(message: error.localizedDescription) }
    }
    private func joined(_ have: [String], _ more: [String]) -> [JSONValue] {
        var out: [JSONValue] = have.map { JSONValue.string($0) }
        let low = Set(have.map { $0.lowercased() })
        for a in more where !low.contains(a) { out.append(.string(a)) }
        return out
    }
}

/// A conversation to read inside someone's card, while you write: its messages, nothing to press.
private struct MailPeek: View {
    let id: String
    @State private var convo: MailBox.Conversation?
    @State private var error: String?
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let c = convo {
                    Text(c.subject.isEmpty ? "(no subject)" : c.subject).font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink)
                    ForEach(c.messages) { m in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(m.mine ? "Me" : m.from).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink)
                                Spacer(minLength: 8)
                                Text(MailBox.when(m.at, now: Date())).font(.nx(.caption)).foregroundStyle(Kit.faint)
                            }
                            Text(m.text).font(.nx(.callout)).foregroundStyle(Kit.ink).textSelection(.enabled)
                        }
                        .padding(14).frame(maxWidth: .infinity, alignment: .leading).kitSurface(Kit.rests)
                    }
                } else if let e = error { Text(e).font(.nx(.subheadline)).foregroundStyle(Theme.soon) } else { ProgressView().frame(maxWidth: .infinity) }
            }
            .padding(20)
        }
        .background(Kit.page)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            do { convo = MailBox.conversation(try await MailService.shared.call("mailThread", [("id", .string(id)), ("markRead", .bool(false))])) } catch { self.error = (error as? MailError)?.words ?? error.localizedDescription }
        }
    }
}
