import NexusCore
import SwiftUI

/// A client's Invitations (Codes and versions, where a code is the only way in), as the laptop's: who asks to come in, the links and codes
/// he gave out and where each stands, who came in, and the versions they start from. It all shows here and nothing changes here: every change
/// is signed with the client's key, and a code is kept with that key, on the laptop alone.
struct ClientAccessView: View {
    let client: String
    let pushed: Bool
    @State private var lib = ClientsLibrary.shared
    @State private var open: ClientAccessItem?

    var body: some View {
        List {
            if let c = lib.list?[client] {
                PageHead(title: pushed ? nil : c.access.title, sub: "Who can use \(c.appName), and what each one gets").bareRow()
                asks(c)
                if c.access.versions.isEmpty {
                    EmptyNote(title: "Nobody can come in yet", detail: "A version says which features someone gets. Make the first one on your laptop.", icon: "person.2").bareRow()
                } else {
                    invites(c.access)
                    came(c)
                    versions(c.access)
                    ended(c)
                }
                Section("How they sign in") {
                    Text(ways(c.access)).font(.nx(.subheadline)).foregroundStyle(Kit.ink).accessibilityIdentifier("client-access-ways")
                }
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
        if !c.access.asks.isEmpty {
            Section {
                ForEach(c.access.asks) { p in ask(p, c.look) }
            } header: {
                Text("Waiting for you")
            } footer: {
                Text("Let them in, or say not now, on your laptop.")
            }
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

    private func invites(_ a: ClientAccess) -> some View {
        Section {
            if a.invites.isEmpty {
                Text(a.hasLinks ? "No links yet" : "No codes yet").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            }
            ForEach(a.inOrder) { i in invite(i, a) }
        } header: {
            Text(a.hasLinks ? "Links" : "Codes")
        } footer: {
            Text("Copy, make and turn them off on your laptop. The codes themselves are kept only there.")
        }
    }

    private func invite(_ i: ClientInvite, _ a: ClientAccess) -> some View {
        let works: String = i.waiting ? "Waiting for your G14" : a.works(i)
        return HStack(alignment: .top, spacing: 12) {
            Image(systemName: a.isLink(i) ? "link" : "lock").foregroundStyle(Kit.muted).frame(width: 40)
            VStack(alignment: .leading, spacing: 3) {
                Text(i.id == a.main ? "Default link" : i.name).font(.nx(.body, .semibold)).foregroundStyle(Kit.ink)
                Text(a.words(version: i.version, changes: i.changes)).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                Text(a.stands(i)).font(.nx(.footnote, .medium)).foregroundStyle(Kit.ink)
                    + Text(" · \(works)").font(.nx(.footnote)).foregroundStyle(Kit.muted)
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

/// What the sheet shows: what one person has, or what a version gives.
enum ClientAccessItem: Hashable, Identifiable {
    case person(String)
    case version(String)
    var id: Self { self }
}

/// What one person has, or what a version gives, feature by feature.
struct ClientAccessSheet: View {
    let client: String
    let item: ClientAccessItem
    @State private var lib = ClientsLibrary.shared
    @State private var show = ClientFeatures.Show.all
    @State private var find = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if let c = lib.list?[client] {
                    switch item {
                    case .person(let id):
                        if let p = c.access.person(id) { person(p, c) } else { gone("They aren't in your clients any more") }
                    case .version(let id):
                        if let v = c.access.version(id) { version(v, c.access) } else { gone("That version isn't there any more") }
                    }
                }
            }
            .modifier(FindFeature(on: lists, words: $find))
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("client-access-done") }
            }
        }
        .presentationDetents([.large])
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
        }
    }

    private func gone(_ words: String) -> some View { EmptyNote(title: words, icon: "person.2").bareRow() }

    // MARK: a person

    @ViewBuilder private func person(_ p: ClientAccessPerson, _ c: Client) -> some View {
        let a = c.access
        let first: String = p.shown.components(separatedBy: " ").first ?? p.shown
        if p.state == .ended {
            EmptyNote(title: "\(first)'s access has ended", detail: "\(c.appName) still opens for them with the basics and all their files. Let them back in on your laptop, and they get \(a.words(version: p.version, changes: p.changes)) again.", icon: "lock").bareRow()
        } else if p.state == .in, let v = a.version(p.version) {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(a.words(version: v.id, changes: p.changes)).font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink).accessibilityIdentifier("client-access-has")
                    if p.waiting { Chip(text: "Waiting for your G14") }
                }
                .padding(.vertical, 4)
            } footer: {
                Text("Change what they get, or end their access, on your laptop.")
            }
        } else if let code = a.codes(of: p.id).first {
            EmptyNote(title: "\(first)'s code isn't used yet", detail: "They type it when \(c.appName) first opens, and get \(a.words(version: code.version, changes: code.changes)). Copy the code on your laptop.", icon: "lock").bareRow()
        } else {
            EmptyNote(title: "\(first) has no version yet", detail: "A version says which features they get. Pick one on your laptop.", icon: "lock").bareRow()
        }
        facts(p, a)
        if p.state == .in, let v = a.version(p.version) { features(a, { a.mode($0.id, for: p) }, base: v, changes: p.changes, mark: "just for \(first)") }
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
