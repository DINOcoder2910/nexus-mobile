import NexusCore
import SwiftUI

// What the pages of a client share for sending and shipping from a paired device (ClientPresses): the buttons, who gets it, and the sheets
// for an update, a try-out and a post on the board. Each ends in one press that asks for Face ID and says before it what will happen.

/// A press's button, 44 points high.
struct PressButton: View {
    enum Kind { case main, soft, plain }
    let title: String
    let kind: Kind
    let icon: String?
    let id: String
    let action: () -> Void

    init(_ title: String, _ kind: Kind = .soft, icon: String? = nil, id: String, action: @escaping () -> Void) {
        (self.title, self.kind, self.icon, self.id, self.action) = (title, kind, icon, id, action)
    }

    var body: some View {
        switch kind {
        case .main: button(32).mainButton().accessibilityIdentifier(id)
        case .soft: button(44).buttonStyle(.kit).accessibilityIdentifier(id)
        case .plain: button(44).buttonStyle(KitButtonStyle(kind: .plain)).accessibilityIdentifier(id)
        }
    }

    // (a Label's icon column in a list leaves no room for its words)
    private func button(_ high: CGFloat) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon { Image(systemName: icon).accessibilityHidden(true) }
                Text(title)
            }
            .frame(minHeight: high)
        }
    }
}

/// The other choices of a row, behind one button.
struct PressMore<Choices: View>: View {
    var title = "More"
    let id: String
    @ViewBuilder let choices: () -> Choices

    var body: some View {
        Menu { choices() } label: {
            HStack(spacing: 6) {
                Text(title)
                Image(systemName: "chevron.down").imageScale(.small).accessibilityHidden(true)
            }
            .font(.nx(.callout, .medium)).foregroundStyle(Kit.ink)
            .padding(.horizontal, 14).frame(minHeight: 44)
            .background(Kit.hover, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .accessibilityLabel(title)
        .accessibilityIdentifier(id)
    }
}

/// Where the device isn't paired: what the laptop is needed for, and the way to do it from here.
struct PressPairHere: View {
    let client: String
    var words: String?
    @State private var presses = ClientPresses.shared
    @State private var open = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let words { Text(words).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            PressButton(presses.pairing?.state == .asked ? "Pairing this \(Device.name)" : "Pair this \(Device.name)", icon: "qrcode.viewfinder", id: "client-press-pair-here") { open = true }
                .sheet(isPresented: $open) { ClientAccessSheet(client: client, item: .pair) }
        }
    }
}

/// Who gets something: everyone, or the people he picks.
struct PressPeople: View {
    let people: [ClientPerson]
    /// "Everyone with Northgate Orders"; nil when it can't go to everyone
    let everyone: String?
    @Binding var all: Bool
    @Binding var who: Set<String>

    var body: some View {
        if let everyone { line(everyone, on: all, id: "client-to-everyone") { all.toggle() } }
        if !all {
            ForEach(people) { p in
                line(p.name, on: who.contains(p.id), id: "client-to-\(p.id)") { if who.remove(p.id) == nil { who.insert(p.id) } }
            }
        }
    }

    private func line(_ name: String, on: Bool, id: String, _ press: @escaping () -> Void) -> some View {
        Button(action: press) {
            HStack(spacing: 12) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle").foregroundStyle(on ? Theme.accent : Kit.faint).accessibilityHidden(true)
                Text(name).font(.nx(.body)).foregroundStyle(Kit.ink)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier(id)
    }
}

extension Client {
    /// Who something can go to: everyone who isn't off the app.
    var reachable: [ClientPerson] { people.filter { !$0.off } }
    /// The laptop's name for the Community's people who get beta updates.
    static let beta = "+beta"
    /// The Community's app is called Nexus, like his own, so its name says which is meant.
    var everyone: String { "everyone with \(id == "community" ? name : appName)" }
    /// "everyone with Northgate Orders", "Asha and Ravi"
    func to(_ who: [String]) -> String {
        who.contains("*") ? everyone : ClientWords.names(who.map { p in p == Self.beta ? "people with beta updates" : people.first { $0.id == p }?.name ?? p })
    }
}

/// The end of a sheet that sends: what will happen, what went wrong, and the one press.
struct PressFoot: View {
    let does: String
    let summary: String
    let problem: String?
    let can: Bool
    let go: () async -> Void
    @State private var presses = ClientPresses.shared

    var body: some View {
        VStack(spacing: 8) {
            if let problem {
                Label(problem, systemImage: "exclamationmark.triangle").font(.nx(.subheadline)).foregroundStyle(Theme.soon).accessibilityIdentifier("client-send-problem")
            }
            Text(summary).font(.nx(.subheadline)).foregroundStyle(Kit.muted).multilineTextAlignment(.center).accessibilityIdentifier("client-send-summary")
            Button { Task { await go() } } label: {
                Label(does, systemImage: PressKey.icon).frame(maxWidth: .infinity)
            }
            .mainButton()
            .controlSize(.large)
            .disabled(!can || presses.busy)
            .accessibilityIdentifier("client-send-go")
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
        .background(.bar)
    }
}

/// The frame of the sheets below.
private struct PressForm<Fields: View>: View {
    let title: String
    let foot: PressFoot
    @ViewBuilder let fields: () -> Fields
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List { fields() }
                .scrollDismissesKeyboard(.interactively)
                .safeAreaInset(edge: .bottom, spacing: 0) { foot }
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() }.accessibilityIdentifier("client-send-close") }
                }
        }
        .presentationDetents([.large])
    }
}

private func trimmed(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }

/// Sends a version that lies ready on the laptop.
struct ClientSendUpdateSheet: View {
    let client: Client
    let build: ClientReady.Build
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var note: String
    @State private var systems: Set<ClientOS>
    @State private var all: Bool
    @State private var who: Set<String>
    @State private var problem: String?

    init(client: Client, build: ClientReady.Build) {
        self.client = client
        self.build = build
        let was = ClientPresses.shared.refused(.update, build.version, client.id)
        _title = State(initialValue: was?.title ?? build.title)
        _note = State(initialValue: was?.text ?? build.note)
        _systems = State(initialValue: Set(build.files.map(\.os)))
        let last = client.lastPeople
        _all = State(initialValue: last == ["*"])
        _who = State(initialValue: last == ["*"] ? [] : Set(last))
    }

    private var picked: [ClientReady.File] { build.files.filter { systems.contains($0.os) } }
    private var to: [String] { all ? ["*"] : client.reachable.map(\.id).filter { who.contains($0) } }
    private var can: Bool { !picked.isEmpty && !to.isEmpty && !trimmed(title).isEmpty }
    private var what: String { "\(client.versionName(build.version)) for \(picked.map(\.os.word).joined(separator: " and "))" }
    private var summary: String {
        if picked.isEmpty { return "Pick Mac or Windows." }
        if to.isEmpty { return "Pick who gets it." }
        return trimmed(title).isEmpty ? "Give it a title." : "\(what) goes to \(client.to(to))."
    }

    var body: some View {
        PressForm(title: "Send \(client.versionName(build.version))", foot: PressFoot(does: "Send the update", summary: summary, problem: problem, can: can, go: go)) {
            Section("What is new") {
                TextField("Title", text: $title).accessibilityIdentifier("client-send-title")
                TextField("Note", text: $note, axis: .vertical).lineLimit(3...).accessibilityIdentifier("client-send-note")
            }
            Section("Who gets it") {
                PressPeople(people: client.reachable, everyone: "Everyone with \(client.id == "community" ? client.name : client.appName)", all: $all, who: $who)
            }
            if build.files.count > 1 {
                Section("For") {
                    ForEach(build.files) { f in
                        Toggle(f.os.word, isOn: Binding(get: { systems.contains(f.os) }, set: { on in if on { systems.insert(f.os) } else { systems.remove(f.os) } }))
                            .accessibilityIdentifier("client-send-for-\(f.os.rawValue)")
                    }
                }
            }
        }
    }

    private func go() async {
        problem = nil
        let files: [ClientOS: String] = Dictionary(uniqueKeysWithValues: picked.map { ($0.os, $0.sha256) })
        let act = ClientPress.Act.update(version: build.version, files: files, who: to, title: trimmed(title), note: trimmed(note))
        do {
            if try await ClientPresses.shared.press(act, "Send \(what) to \(client.to(to))", seen: ClientPressed.seen(.update, build.version, client), client: client.id, store) { dismiss() }
        } catch {
            problem = error.localizedDescription
        }
    }
}

/// Offers a version that went out to more people.
struct ClientOfferSheet: View {
    let client: Client
    let update: ClientUpdate
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var all = false
    @State private var who: Set<String> = []
    @State private var problem: String?

    private var others: [ClientPerson] { client.reachable.filter { !update.isFor($0.id) } }
    private var to: [String] { all ? ["*"] : others.map(\.id).filter { who.contains($0) } }
    private var what: String { "\(client.versionName(update.version)) for \(update.os?.word ?? update.system)" }

    var body: some View {
        PressForm(title: "Offer \(client.versionName(update.version))", foot: PressFoot(does: "Offer it", summary: to.isEmpty ? "Pick who gets it too." : "\(what) goes to \(client.to(to)) too.", problem: problem, can: !to.isEmpty, go: go)) {
            Section {
                PressPeople(people: others, everyone: "Everyone with \(client.id == "community" ? client.name : client.appName)", all: $all, who: $who)
            } header: {
                Text("Who gets it too")
            } footer: {
                Text("Now for \(client.to(update.people)).")
            }
        }
    }

    private func go() async {
        guard let os = update.os, let sha = update.sha256 else { return }
        problem = nil
        do {
            let act = ClientPress.Act.offer(version: update.version, os, sha256: sha, who: to)
            if try await ClientPresses.shared.press(act, "Offer \(what) to \(client.to(to))", seen: ClientPressed.seen(.offer, update.id, client), client: client.id, store) { dismiss() }
        } catch {
            problem = error.localizedDescription
        }
    }
}

/// Lets people try a fix before it goes live. Who can is the laptop's to say: it answers with why when someone can't yet.
struct ClientTryoutSheet: View {
    let client: Client
    let request: ClientRequest
    let commit: String
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var note: String
    @State private var none = false
    @State private var who: Set<String>
    @State private var problem: String?

    init(client: Client, request: ClientRequest, commit: String) {
        self.client = client
        self.request = request
        self.commit = commit
        let was = ClientPresses.shared.refused(.tryout, request.id, client.id)
        _title = State(initialValue: was?.title ?? request.fix.map(\.title).flatMap { $0.isEmpty ? nil : $0 } ?? request.title)
        _note = State(initialValue: was?.text ?? request.fix?.reply ?? "")
        _who = State(initialValue: Set(request.people.map(\.id)))
    }

    /// the ones who asked first
    private var people: [ClientPerson] {
        let asked = Set(request.people.map(\.id)), all = client.reachable
        return all.filter { asked.contains($0.id) } + all.filter { !asked.contains($0.id) }
    }
    private var to: [String] { people.map(\.id).filter { who.contains($0) } }

    var body: some View {
        PressForm(title: "Let them try it", foot: PressFoot(does: "Send it to try", summary: to.isEmpty ? "Pick who tries it." : "\(client.to(to)) can try it on a copy of their own data. Nothing goes live.",
                                                            problem: problem, can: !to.isEmpty && !trimmed(title).isEmpty, go: go)) {
            Section("Who tries it") { PressPeople(people: people, everyone: nil, all: $none, who: $who) }
            Section("What it is") {
                TextField("Title", text: $title).accessibilityIdentifier("client-send-title")
                TextField("What to look at when they try it", text: $note, axis: .vertical).lineLimit(3...).accessibilityIdentifier("client-send-note")
            }
        }
    }

    private func go() async {
        problem = nil
        do {
            let act = ClientPress.Act.tryout(id: request.id, commit: commit, who: to, title: trimmed(title), note: trimmed(note))
            let seen = ClientPressed.seen(.tryout, request.id, client, request)
            if try await ClientPresses.shared.press(act, "Let \(client.to(to)) try “\(trimmed(title))”", seen: seen, client: client.id, store) { dismiss() }
        } catch {
            problem = error.localizedDescription
        }
    }
}

/// A request on the board for everyone to vote on: a new one, or one that is there.
struct ClientPostSheet: View {
    let client: Client
    let work: String
    /// the one on the board
    let post: String?
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var text: String
    @State private var note: String
    @State private var problem: String?

    init(client: Client, request: ClientRequest) {
        self.init(client, request.id, nil, request.title, request.what, "")
    }
    init(client: Client, ask: ClientAsk) {
        self.init(client, ask.work, ask.id, ask.title, ask.text, ask.note ?? "")
    }
    private init(_ client: Client, _ work: String, _ post: String?, _ title: String, _ text: String, _ note: String) {
        self.client = client
        self.work = work
        self.post = post
        let was = ClientPresses.shared.refused(.post, post ?? work, client.id)
        _title = State(initialValue: was?.title ?? title)
        _text = State(initialValue: was?.text ?? text)
        _note = State(initialValue: was?.note ?? note)
    }

    private var can: Bool { !trimmed(title).isEmpty && !trimmed(text).isEmpty }

    var body: some View {
        PressForm(title: post == nil ? "Put on the board" : "Change the post",
                  foot: PressFoot(does: post == nil ? "Put it up" : "Save the change", summary: can ? "Everyone on \(client.name) sees it and can vote." : "Write a title and what it is about.", problem: problem, can: can, go: go)) {
            Section("Title") { TextField("In a few words", text: $title).accessibilityIdentifier("client-post-title") }
            Section {
                TextField("What it is about", text: $text, axis: .vertical).lineLimit(4...).accessibilityIdentifier("client-post-text")
            } header: {
                Text("What it is about")
            } footer: {
                Text("Leave out names and anything private.")
            }
            Section("Your note") { TextField("Planned for January", text: $note, axis: .vertical).accessibilityIdentifier("client-post-note") }
        }
    }

    private func go() async {
        problem = nil
        do {
            let act = ClientPress.Act.post(work: work, post: post, title: trimmed(title), text: trimmed(text), note: trimmed(note))
            let words = post == nil ? "Put “\(trimmed(title))” on the board" : "Change “\(trimmed(title))” on the board"
            if try await ClientPresses.shared.press(act, words, seen: ClientPressed.seen(.post, post ?? work, client), client: client.id, store) { dismiss() }
        } catch {
            problem = error.localizedDescription
        }
    }
}
