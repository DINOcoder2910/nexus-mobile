import NexusCore
import SwiftUI

/// A client's Invitations (Codes and versions, where a code is the only way in), as the laptop's: who asks to come in, the links and codes
/// he gave out and where each stands, who came in, and the versions they start from. The client's key is on the laptop alone, so a change
/// made here is an ask the laptop carries out (ClientPresses), once this device is paired with it.
struct ClientAccessView: View {
    let client: String
    let pushed: Bool
    @Environment(NexusStore.self) private var store
    @State private var lib = ClientsLibrary.shared
    @State private var presses = ClientPresses.shared
    @State private var open: ClientAccessItem?
    @State private var problem: String?

    var body: some View {
        List {
            if let c = lib.list?[client] {
                PageHead(title: pushed ? nil : c.access.title, sub: "Who can use \(c.appName), and what each one gets").bareRow()
                if !presses.paired { Section { PressPairRow { open = .pair } } }
                if let problem { ProblemNote(what: problem).bareRow() }
                let failed = presses.failed(client)
                if !failed.isEmpty { Section("Didn't go through") { ForEach(failed) { PressFailedRow(press: $0) } } }
                asks(c)
                if c.access.versions.isEmpty {
                    EmptyNote(title: "Nobody can come in yet", detail: "A version says which features someone gets. Make the first one on your laptop.", icon: "person.2").bareRow()
                } else {
                    invites(c)
                    came(c)
                    versions(c.access)
                    ended(c)
                }
                Section("How they sign in") {
                    Text(ways(c.access)).font(.nx(.subheadline)).foregroundStyle(Kit.ink).accessibilityIdentifier("client-access-ways")
                }
                if presses.paired { Section { PressPairRow { open = .pair } } }
            } else {
                LoadingNote(what: "Reading who can come in", rows: 3).bareRow()
            }
        }
        .contentMargins(.bottom, 80, for: .scrollContent)
        .modifier(ClientBar(pushed: pushed, title: lib.list?[client]?.access.title ?? ""))
        .sheet(item: $open) { ClientAccessSheet(client: client, item: $0) }
    }

    // MARK: who asks

    @ViewBuilder private func asks(_ c: Client) -> some View {
        // (one he said not now to is gone from here once the laptop has it, as there)
        let all = c.access.asks.filter { p in presses.holding(p.id, client, c.access).map { $0.kind != .no || $0.state == .waiting } ?? true }
        if !all.isEmpty {
            Section {
                ForEach(all) { p in
                    VStack(alignment: .leading, spacing: 10) {
                        ask(p, c.look)
                        if presses.paired { answers(p, c.access) }
                    }
                }
            } header: {
                Text("Waiting for you")
            } footer: {
                if !presses.paired { Text("Let them in, or say not now, on your laptop.") }
            }
        }
    }

    @ViewBuilder private func answers(_ p: ClientAccessPerson, _ a: ClientAccess) -> some View {
        if let held = presses.holding(p.id, client, a) {
            PressWaits(press: held).padding(.leading, 52)
        } else {
            HStack(spacing: 10) {
                Button("Let in…") { open = .letIn(p.id) }.mainButton().disabled(a.versions.isEmpty).accessibilityIdentifier("client-access-let")
                Button("Not now") { press(.no(person: p.id), "Say not now to \(p.shown)") }.softButton().accessibilityIdentifier("client-access-no")
            }
            .disabled(presses.busy)
            .padding(.leading, 52).padding(.bottom, 4)
        }
    }

    private func press(_ act: ClientPress.Act, _ words: String) {
        problem = nil
        Task {
            do { try await presses.press(act, words, client: client, store) } catch { problem = error.localizedDescription }
        }
    }

    private func ask(_ p: ClientAccessPerson, _ look: ClientLook) -> some View {
        let who: [String] = [p.name == nil ? nil : p.email, p.username.map { "@\($0)" }].compactMap { $0 }
        return HStack(alignment: .top, spacing: 12) {
            ClientFace(name: p.shown, look: look)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(p.shown).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink)
                    Spacer(minLength: 4)
                    if let at = p.askedAt { Text(ClientWords.short(at)).font(.nx(.caption)).foregroundStyle(Kit.muted) }
                }
                if !who.isEmpty { Text(who.joined(separator: " · ")).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
                if let note = p.note { Text(note).font(.nx(.subheadline)).foregroundStyle(Kit.ink) }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("client-access-ask")
    }

    // MARK: the links and codes

    private func invites(_ c: Client) -> some View {
        let a = c.access, new = presses.new(client, a)
        return Section {
            if presses.paired { make(c) }
            ForEach(new) { n in newInvite(n, a) }
            if a.invites.isEmpty && new.isEmpty {
                Text(a.hasLinks ? "No links yet" : "No codes yet").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            }
            ForEach(a.inOrder) { i in invite(i, a) }
        } header: {
            Text(a.hasLinks ? "Links" : "Codes")
        } footer: {
            Text(presses.paired ? "One made here can be copied here. The others are on your laptop." : "Copy, make and turn them off on your laptop. The codes themselves are kept only there.")
        }
    }

    /// Invite someone; where people sign in with a code, whose code it is comes first.
    @ViewBuilder private func make(_ c: Client) -> some View {
        if c.access.byCode {
            Menu {
                ForEach(c.people) { p in Button(p.name) { open = .invite(p.id) } }
            } label: {
                Label("Make a code", systemImage: "plus").font(.nx(.body, .semibold)).foregroundStyle(Theme.accent)
            }
            .disabled(c.people.isEmpty)
            .accessibilityIdentifier("client-access-make")
        } else {
            Button { open = .invite(nil) } label: { Label("Invite someone", systemImage: "plus").font(.nx(.body, .semibold)).foregroundStyle(Theme.accent) }
                .accessibilityIdentifier("client-access-make")
        }
    }

    /// One made here that isn't in the laptop's file yet.
    private func newInvite(_ n: ClientPressed, _ a: ClientAccess) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: a.hasLinks && n.person == nil ? "link" : "lock").foregroundStyle(Kit.muted).frame(width: 40)
            VStack(alignment: .leading, spacing: 3) {
                Text(n.name ?? "").font(.nx(.body, .semibold)).foregroundStyle(Kit.ink)
                if let gets = n.gets { Text(gets).font(.nx(.subheadline)).foregroundStyle(Kit.muted) }
                PressWaits(press: n)
            }
            Spacer(minLength: 4)
            if let made = presses.made(n.about) { PressCopyButton(made: made, link: a.hasLinks && n.person == nil) }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("client-access-new")
    }

    private func invite(_ i: ClientInvite, _ a: ClientAccess) -> some View {
        HStack(alignment: .top, spacing: 12) {
            inviteWords(i, a)
            Spacer(minLength: 4)
            if i.state == .live, let made = presses.made(i.id) { PressCopyButton(made: made, link: a.isLink(i)) }
            if presses.paired && presses.holding(i.id, client, a) == nil { more(i, a) }
        }
    }

    private func more(_ i: ClientInvite, _ a: ClientAccess) -> some View {
        let name: String = i.id == a.main ? "the default link" : a.isLink(i) ? "\(i.name)'s link" : "\(i.name)'s code"
        return Menu {
            if let made = presses.made(i.id) {
                if a.isLink(i) { Button { UIPasteboard.general.string = ClientAccess.link(made.token) } label: { Label("Copy link", systemImage: "link") } }
                Button { UIPasteboard.general.string = made.code } label: { Label("Copy code", systemImage: "doc.on.doc") }
            }
            if i.state == .off {
                Button { press(.turn(invite: i.id, off: false, rev: i.rev), "Turn on \(name)") } label: { Label("Turn on again", systemImage: "checkmark") }
            } else {
                Button { press(.turn(invite: i.id, off: true, rev: i.rev), "Turn off \(name)") } label: { Label("Turn off", systemImage: "stop.circle") }
            }
        } label: {
            Image(systemName: "ellipsis.circle").font(.title3).foregroundStyle(Kit.muted).frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .disabled(presses.busy)
        .accessibilityLabel("More for \(i.name)")
        .accessibilityIdentifier("client-access-more-\(i.id)")
    }

    private func inviteWords(_ i: ClientInvite, _ a: ClientAccess) -> some View {
        let works: String = i.waiting ? "Waiting for your G14" : a.works(i)
        return HStack(alignment: .top, spacing: 12) {
            Image(systemName: a.isLink(i) ? "link" : "lock").foregroundStyle(Kit.muted).frame(width: 40)
            VStack(alignment: .leading, spacing: 3) {
                Text(i.id == a.main ? "Default link" : i.name).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink)
                Text(a.words(version: i.version, changes: i.changes)).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                Text(a.stands(i)).font(.nx(.footnote, .medium)).foregroundStyle(Kit.ink)
                    + Text(" · \(works)").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                if let held = presses.holding(i.id, client, a), held.kind != .invite { PressWaits(press: held) }
            }
        }
        .padding(.vertical, 4)
        .opacity(i.state == .live ? 1 : 0.55)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("client-access-invite")
    }

    // MARK: who came in

    @ViewBuilder private func came(_ c: Client) -> some View {
        let all = c.access.came
        Section(all.count > 1 ? "Who came in, \(all.count)" : "Who came in") {
            if all.isEmpty { Text("Nobody yet").font(.nx(.subheadline)).foregroundStyle(Kit.muted) }
            ForEach(all) { p in
                row("client-access-person-\(p.id)", { open = .person(p.id) }) {
                    ClientFace(name: p.shown, look: c.look)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(p.shown).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink)
                        Text(c.access.words(version: p.version, changes: p.changes)).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                        Text(seen(p)).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                    }
                }
            }
        }
    }

    private func seen(_ p: ClientAccessPerson) -> String {
        if p.waiting { return "Waiting for your G14" }
        return p.seen.map { "Last checked in \(MadeAgo.ago($0, now: Date()))" } ?? "Hasn't checked in yet"
    }

    @ViewBuilder private func ended(_ c: Client) -> some View {
        if !c.access.ended.isEmpty {
            Section {
                ForEach(c.access.ended) { p in
                    row("client-access-person-\(p.id)", { open = .person(p.id) }) {
                        ClientFace(name: p.shown, look: c.look)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(p.shown).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink)
                            if let mail = p.email { Text(mail).font(.nx(.subheadline)).foregroundStyle(Kit.muted) }
                        }
                    }
                }
            } header: {
                Text("Access ended")
            } footer: {
                Text("Their files are still theirs.")
            }
        }
    }

    // MARK: the versions

    private func versions(_ a: ClientAccess) -> some View {
        Section("Versions") {
            ForEach(a.versions) { v in
                row("client-access-version-\(v.id)", { open = .version(v.id) }) {
                    Image(systemName: "square.stack").foregroundStyle(Kit.muted).frame(width: 40)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(v.name).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink)
                        if !v.about.isEmpty { Text(v.about).font(.nx(.subheadline)).foregroundStyle(Kit.muted) }
                        Text(v.waiting ? "Waiting for your G14" : "\(a.words(v)) · \(people(v.people))").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                    }
                }
            }
        }
    }

    private func people(_ n: Int) -> String {
        n == 0 ? "Nobody yet" : n == 1 ? "1 person" : "\(n) people"
    }

    private func ways(_ a: ClientAccess) -> String {
        let names: [String] = a.signIn.map { w in
            switch w { case "google": return "Google"; case "microsoft": return "Microsoft"; case "github": return "GitHub"; default: return "a code you make for each person" }
        }
        let words: String = names.count > 1 ? names.dropLast().joined(separator: ", ") + " or " + (names.last ?? "") : names.first ?? ""
        return words.prefix(1).uppercased() + words.dropFirst()
    }

    private func row<Words: View>(_ id: String, _ press: @escaping () -> Void, @ViewBuilder words: () -> Words) -> some View {
        Button(action: press) {
            HStack(alignment: .center, spacing: 12) {
                words()
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.faint)
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }
}

/// What he asked for from here, until it is done and here to see.
struct PressWaits: View {
    let press: ClientPressed
    var body: some View {
        Label("\(said) · Waiting for your laptop", systemImage: "laptopcomputer").font(.nx(.footnote, .medium)).foregroundStyle(Theme.accent)
            .accessibilityElement(children: .ignore).accessibilityLabel("\(said), waiting for your laptop")
            .accessibilityIdentifier("client-press-waits")
    }
    private var said: String {
        switch press.kind {
        case .invite: return "New"
        case .on: return "Turning on"
        case .off: return "Turning off"
        case .set: return "Changing"
        case .end: return "Ending access"
        case .no: return "Not now"
        case .send: return "Sending"
        case .work:
            switch press.step {
            case .fix: return "Starting"
            case .more: return "Asking for a change"
            case .stop: return "Stopping"
            case .ship: return "Shipping"
            case .close: return "Setting aside"
            case .done: return "Marking it done"
            case .open, nil: return "Opening again"
            }
        case .tryout: return "Sending it to try"
        case .tryoutEnd: return "Ending the try-out"
        case .update: return "Sending the update"
        case .offer: return "Offering it"
        case .stop: return "Stopping the offer"
        case .post: return "Putting it on the board"
        case .drop: return "Taking it off the board"
        case .news: return "Sending the news"
        }
    }
}

/// What the sheet shows: what one person has, or what a version gives; and the sheets that ask the laptop for something.
enum ClientAccessItem: Hashable, Identifiable {
    case person(String)
    case version(String)
    case pair
    case invite(String?)
    case letIn(String)
    case change(String)
    var id: Self { self }
}

/// What one person has, or what a version gives, feature by feature.
struct ClientAccessSheet: View {
    let client: String
    let item: ClientAccessItem
    @Environment(NexusStore.self) private var store
    @State private var lib = ClientsLibrary.shared
    @State private var presses = ClientPresses.shared
    @State private var next: ClientAccessItem?
    @State private var ending = false
    @State private var problem: String?
    @State private var show = ClientFeatures.Show.all
    @State private var find = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                switch item {
                case .person, .version: read
                case .pair: PressPairView()
                case .invite(let p): give(.invite(person: p))
                case .letIn(let p): give(.letIn(p))
                case .change(let p): give(.change(p))
                }
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button(gives ? "Close" : "Done") { dismiss() }.accessibilityIdentifier("client-access-done") }
            }
        }
        .presentationDetents([.large])
        .sheet(item: $next) { ClientAccessSheet(client: client, item: $0) }
    }

    /// whether it is a sheet to fill in
    private var gives: Bool {
        switch item { case .invite, .letIn, .change: return true; case .person, .version, .pair: return false }
    }

    @ViewBuilder private func give(_ what: ClientGiveView.What) -> some View {
        if let c = lib.list?[client] { ClientGiveView(client: c, what: what) }
    }

    private var read: some View {
        List {
            if let c = lib.list?[client] {
                switch item {
                case .person(let id):
                    if let p = c.access.person(id) { person(p, c) } else { gone("They aren't in your clients any more") }
                case .version(let id):
                    if let v = c.access.version(id) { version(v, c.access) } else { gone("That version isn't there any more") }
                default: EmptyView()
                }
            }
        }
        .modifier(FindFeature(on: lists, words: $find))
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }

    /// whether there is a list of features to look in
    private var lists: Bool {
        guard case .person(let id) = item else { return true }
        return lib.list?[client]?.access.person(id)?.state == .in
    }

    private var title: String {
        guard let a = lib.list?[client]?.access else { return "" }
        switch item {
        case .person(let id): return a.person(id)?.shown ?? ""
        case .version(let id): return a.version(id)?.name ?? ""
        default: return ""
        }
    }

    private func gone(_ words: String) -> some View { EmptyNote(title: words, icon: "person.2").bareRow() }

    // MARK: a person

    @ViewBuilder private func person(_ p: ClientAccessPerson, _ c: Client) -> some View {
        let a = c.access
        let first = p.first, held = presses.holding(p.id, client, a)
        // a code of theirs made here and not in the laptop's file yet
        let new = presses.new(client, a, for: p.id).first
        if let problem { ProblemNote(what: problem).bareRow() }
        ForEach(presses.failed(client).filter { $0.about == p.id || $0.person == p.id }) { PressFailedRow(press: $0) }
        if p.state == .ended {
            EmptyNote(title: "\(first)'s access has ended", detail: "\(c.appName) still opens for them with the basics and all their files. \(presses.paired ? "Let them back in" : "Let them back in on your laptop"), and they get \(a.words(version: p.version, changes: p.changes)) again.", icon: "lock").bareRow()
            if presses.paired {
                acts(held) {
                    Button("Let \(first) back in") { back(p, a) }.mainButton().disabled(a.version(p.version) == nil).accessibilityIdentifier("client-access-back")
                }
            }
        } else if p.state == .in, let v = a.version(p.version) {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(a.words(version: v.id, changes: p.changes)).font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink).accessibilityIdentifier("client-access-has")
                    if p.waiting { Chip(text: "Waiting for your G14") }
                }
                .padding(.vertical, 4)
                if let held {
                    PressWaits(press: held)
                } else if presses.paired {
                    Button("Change what \(first) gets") { next = .change(p.id) }.accessibilityIdentifier("client-access-change")
                    if a.takesCodes && p.accounts.isEmpty {
                        Button("Make a code for another computer") { next = .invite(p.id) }.accessibilityIdentifier("client-access-code")
                    }
                    Button("End access", role: .destructive) { ending = true }.accessibilityIdentifier("client-access-end")
                    .confirmationDialog("End \(first)'s access?", isPresented: $ending, titleVisibility: .visible) {
                        Button("End access", role: .destructive) { press(.end(person: p.id, rev: p.rev), "End \(p.shown)'s access") }
                    } message: {
                        Text("At their next check-in the extra features go and updates stop. \(c.appName) still opens, and every file of theirs stays. You can let them back in any time.")
                    }
                }
            } footer: {
                if !presses.paired { Text("Change what they get, or end their access, on your laptop.") }
            }
            .disabled(presses.busy)
            if let new { newCode(new) }
        } else if let new {
            EmptyNote(title: "\(first)'s code is made", detail: "It starts to work once Nexus has been open on your laptop. They type it when \(c.appName) first opens.", icon: "lock").bareRow()
            newCode(new)
        } else if let code = a.codes(of: p.id).first {
            EmptyNote(title: "\(first)'s code isn't used yet", detail: "They type it when \(c.appName) first opens, and get \(a.words(version: code.version, changes: code.changes)). \(presses.made(code.id) == nil ? "The code is on your laptop." : "")", icon: "lock").bareRow()
            if let made = presses.made(code.id) { acts(nil) { PressCopyButton(made: made, link: false, main: true) } }
            if presses.paired { acts(nil) { Button("Make another code") { next = .invite(p.id) }.softButton().accessibilityIdentifier("client-access-code") } }
        } else {
            EmptyNote(title: "\(first) has no version yet", detail: "A version says which features they get.\(presses.paired ? "" : " Pick one on your laptop.")", icon: "lock").bareRow()
            if presses.paired {
                acts(held) {
                    if a.takesCodes {
                        Button("Make \(first)'s code") { next = .invite(p.id) }.mainButton().accessibilityIdentifier("client-access-code")
                    } else {
                        Button("Pick a version") { next = .change(p.id) }.mainButton().accessibilityIdentifier("client-access-change")
                    }
                }
            }
        }
        facts(p, a)
        if p.state == .in, let v = a.version(p.version) { features(a, { a.mode($0.id, for: p) }, base: v, changes: p.changes, mark: "just for \(first)") }
    }

    /// The buttons under a note, or that he pressed one and it waits.
    private func acts<Buttons: View>(_ held: ClientPressed?, @ViewBuilder _ buttons: () -> Buttons) -> some View {
        Group {
            if let held { PressWaits(press: held) } else { buttons().disabled(presses.busy) }
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 12)
        .bareRow()
    }

    private func newCode(_ n: ClientPressed) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("New code").font(.nx(.body, .semibold)).foregroundStyle(Kit.ink)
                PressWaits(press: n)
            }
            Spacer(minLength: 4)
            if let made = presses.made(n.about) { PressCopyButton(made: made, link: false) }
        }
        .padding(.vertical, 4)
    }

    private func back(_ p: ClientAccessPerson, _ a: ClientAccess) {
        guard let v = p.version else { return }
        press(.set(person: p.id, version: v, changes: p.changes, needs: a.allNeeds, rev: p.rev), "Let \(p.shown) back in, on \(a.words(version: v, changes: p.changes))")
    }

    private func press(_ act: ClientPress.Act, _ words: String) {
        problem = nil
        Task {
            do { try await presses.press(act, words, client: client, store) } catch { problem = error.localizedDescription }
        }
    }

    @ViewBuilder private func facts(_ p: ClientAccessPerson, _ a: ClientAccess) -> some View {
        let by = a.cameBy(p)
        if !p.accounts.isEmpty || p.username != nil || by != nil || p.state == .in {
            Section {
                ForEach(p.accounts) { x in
                    fact(x.name, x.email ?? "No address given", note: x.email != nil && !x.sure ? "Not checked by \(x.name)" : nil)
                }
                if let u = p.username { fact("Username", "@\(u)") }
                if let by { fact("Came in by", by) }
                if let d = p.joined { fact("Joined", ClientWords.short(d)) }
                if let d = p.seen { fact("Last checked in", ClientWords.short(d)) }
            }
        }
    }

    private func fact(_ name: String, _ words: String, note: String? = nil) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(name).foregroundStyle(Kit.muted)
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 1) {
                Text(words).foregroundStyle(Kit.ink).multilineTextAlignment(.trailing)
                if let note { Text(note).font(.nx(.caption)).foregroundStyle(Theme.soon) }
            }
        }
        .font(.nx(.subheadline))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("client-access-fact")
    }

    // MARK: a version

    @ViewBuilder private func version(_ v: ClientAccessVersion, _ a: ClientAccess) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 3) {
                Text(a.words(v)).font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink)
                if !v.about.isEmpty { Text(v.about).font(.nx(.subheadline)).foregroundStyle(Kit.muted) }
                if v.waiting { Chip(text: "Waiting for your G14") }
            }
            .padding(.vertical, 4)
        } footer: {
            Text("Change it on your laptop. Everyone on it gets the change the next time they check in.")
        }
        features(a, { a.mode($0.id, in: v) }, base: v, changes: [:], mark: "")
    }

    // MARK: the features

    @ViewBuilder private func features(_ a: ClientAccess, _ mode: @escaping (ClientFeature) -> ClientMode, base: ClientAccessVersion, changes: [String: ClientMode], mark: String) -> some View {
        if a.features.hasIncluded {
            Picker("Show", selection: $show) {
                ForEach(ClientFeatures.Show.allCases, id: \.self) { Text($0.word).tag($0) }
            }
            .pickerStyle(.segmented)
            .bareRow()
            .accessibilityIdentifier("client-access-show")
        }
        let groups = a.features.listed(show, find: find)
        if groups.isEmpty && !find.isEmpty {
            Text("No feature says “\(find)”").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
        }
        ForEach(groups) { g in
            Section(g.name) {
                ForEach(g.items) { f in
                    if f.always {
                        feature(f.name, f.about, mark: nil) { Chip(text: f.chip ?? "Included") }
                    } else {
                        given(f, a, mode(f), base: base, changes: changes, mark: mark)
                    }
                }
            }
        }
    }

    private func given(_ f: ClientFeature, _ a: ClientAccess, _ m: ClientMode, base: ClientAccessVersion, changes: [String: ClientMode], mark: String) -> some View {
        let own: ClientMode = changes[f.id] ?? base.features[f.id] ?? .hide
        let needs: String? = m == own ? nil : a.features.all.first { $0.id == f.needs }?.name
        let about: String = needs.map { "Comes with \($0)" } ?? f.about
        return feature(f.name, about, mark: changes[f.id] == nil ? nil : mark) { word(m) }
            .accessibilityIdentifier("client-access-feature-\(f.id)")
    }

    private func word(_ m: ClientMode) -> Chip {
        switch m {
        case .on: return Chip(text: m.word, color: Theme.accent)
        case .offer: return Chip(text: m.word, color: Theme.soon)
        case .hide: return Chip(text: m.word)
        }
    }

    private func feature<End: View>(_ name: String, _ about: String, mark: String?, @ViewBuilder end: () -> End) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.nx(.body, .medium)).foregroundStyle(Kit.ink)
                if !about.isEmpty { Text(about).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
                if let mark { Text(mark.prefix(1).uppercased() + mark.dropFirst()).font(.nx(.footnote, .medium)).foregroundStyle(Theme.accent) }
            }
            Spacer(minLength: 4)
            end()
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

/// A find over the features, where there are some.
private struct FindFeature: ViewModifier {
    let on: Bool
    @Binding var words: String
    func body(content: Content) -> some View {
        if on {
            content.searchable(text: $words, placement: .navigationBarDrawer(displayMode: .always), prompt: "Find a feature")
        } else {
            content
        }
    }
}
