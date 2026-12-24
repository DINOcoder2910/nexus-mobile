import SwiftUI
import UIKit
import NexusCore

/// Translate (Dec 24 2026, the laptop's screenshot editor's, desktop/src/shot/Translate.tsx): a picture's words, or words picked
/// anywhere, in another language (English, or Spanish when they are English already; the language picked is kept), a reply written
/// in yours and put into theirs, and for Spanish the words worth keeping ticked into a class's flashcards ("From screenshots", the
/// laptop's deck), with Undo. One sheet for all three ways in: a snip's scissors (SnipBar), the edit menu's Translate in Nexus
/// (ReadAloudAnywhere, BlockEditor) and Share to Nexus (ShareInSheet). Google Translate, only on a press: opening this is the press.
struct TranslateSheet: View {
    enum Source {
        case picture(UIImage)
        case words(String)
    }
    let source: Source

    private enum Part { case said, reply, words }
    private struct Pick: Identifiable {
        let id: Int
        var card: PhraseTranslation.Card
        var on = true
    }
    /// The last cards added: what it said, and the deck before and after for Undo.
    private struct Added {
        var text: String
        var undo: (path: String, before: String, after: String)?
    }

    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @AppStorage("translate.lang") private var lang = "en"
    /// the words to translate; nil while the picture is being read
    @State private var text: String?
    @State private var said: PhraseTranslation.Said?
    @State private var busy: Part?
    @State private var problem: (at: Part, text: String)?
    @State private var mine = ""
    @State private var reply: PhraseTranslation.Said?
    @State private var picks: [Pick]?
    @State private var added: Added?
    @State private var copied = ""
    /// (an older answer landing after a newer ask is dropped)
    @State private var asked = 0
    @State private var running: Task<Void, Never>?
    @FocusState private var typing: Bool

    /// Over whatever is open in `window` (a sheet too), from a menu that belongs to no SwiftUI view.
    @MainActor
    static func show(_ source: Source, in window: UIWindow?, store: NexusStore) {
        let window = window ?? UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
        guard var top = window?.rootViewController else { return }
        while let p = top.presentedViewController, !p.isBeingDismissed { top = p }
        top.present(UIHostingController(rootView: TranslateSheet(source: source).environment(store).tint(Theme.accent)), animated: true)
    }

    var body: some View {
        NavigationStack {
            List {
                original
                if let text, !text.isEmpty {
                    translation(text)
                    if let said {
                        if let es = PhraseTranslation.spanish(of: text, said) { cards(es) }
                        answer(said)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Translate")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("tr-done") }
            }
        }
        .task {
            guard text == nil else { return }
            switch source {
            case .words(let w): text = w.trimmingCharacters(in: .whitespacesAndNewlines)
            case .picture(let img): text = await GoogleTranslate.words(in: img).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if !Task.isCancelled { first() }
        }
        .onDisappear { running?.cancel() }
    }

    // MARK: the words as they are

    @ViewBuilder private var original: some View {
        Section {
            if case .picture(let img) = source {
                Image(uiImage: img).resizable().scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 160)
                    .accessibilityLabel("The picture")
            }
            if let text {
                if text.isEmpty {
                    Label(isPicture ? "There are no words in this picture." : "There are no words to translate.", systemImage: "text.magnifyingglass")
                        .foregroundStyle(Kit.muted)
                        .accessibilityIdentifier("tr-none")
                } else {
                    Text(text).textSelection(.enabled).lineLimit(8).accessibilityIdentifier("tr-original")
                }
            } else { waiting("Reading the picture") }
        } header: { SectionTitle(title: isPicture ? "Text in it" : "The words") }
    }

    private var isPicture: Bool { if case .picture = source { return true } else { return false } }

    // MARK: in the other language

    @ViewBuilder private func translation(_ text: String) -> some View {
        Section {
            if let said {
                HStack(spacing: 8) {
                    languages(said)
                    Spacer(minLength: 4)
                    copyButton("Copy", said.text, "tr-copy")
                }
                Text(said.text).textSelection(.enabled)
                    .opacity(busy == .said ? 0.45 : 1)
                    .accessibilityIdentifier("tr-text")
            } else if busy == .said {
                waiting("Translating")
            } else {
                Button { first() } label: { Label("Translate", systemImage: "character.bubble") }
                    .accessibilityIdentifier("tr-again")
            }
            wrong(.said)
        } header: {
            SectionTitle(title: said.map { "From \(PhraseTranslation.name($0.from))" } ?? "In another language")
        } footer: { Text("The words go to Google Translate.") }
    }

    private func languages(_ said: PhraseTranslation.Said) -> some View {
        Menu {
            ForEach(PhraseTranslation.languages.filter { $0 != said.from }, id: \.self) { l in
                Button { into(l) } label: {
                    if l == said.to { Label(PhraseTranslation.name(l), systemImage: "checkmark") } else { Text(PhraseTranslation.name(l)) }
                }
                .accessibilityIdentifier("tr-to-\(l)")
            }
        } label: {
            HStack(spacing: 4) {
                Text("To \(PhraseTranslation.name(said.to))")
                Image(systemName: "chevron.down").font(.nx(.caption))
            }
        }
        .softButton()
        .accessibilityLabel("To \(PhraseTranslation.name(said.to)), another language")
        .accessibilityIdentifier("tr-lang")
    }

    /// The first press: into the language kept, and the other way round when the words are in it already.
    private func first() {
        guard let text, !text.isEmpty else { return }
        let to = lang
        run(.said) { fresh(try await PhraseTranslation.translate(text, to: to, swap: true, ask: GoogleTranslate.ask)) }
    }

    private func into(_ to: String) {
        guard let text else { return }
        lang = to
        let from = said.map(\.from) ?? ""
        run(.said) { fresh(try await PhraseTranslation.translate(text, from: from.isEmpty ? "auto" : from, to: to, ask: GoogleTranslate.ask)) }
    }

    private func fresh(_ r: PhraseTranslation.Said) {
        guard !Task.isCancelled else { return }
        said = r
        reply = nil
        picks = nil
        added = nil
    }

    /// One ask at a time: a new one drops the one before it.
    private func run(_ part: Part, _ work: @escaping @MainActor () async throws -> Void) {
        running?.cancel()
        asked += 1
        let n = asked
        busy = part
        problem = nil
        running = Task { @MainActor in
            do { try await work() } catch {
                if n == asked, !(error is CancellationError) { problem = (at: part, text: error.localizedDescription) }
            }
            if n == asked { busy = nil }
        }
    }

    // MARK: Spanish words into flashcards

    @ViewBuilder private func cards(_ es: (text: String, to: String)) -> some View {
        Section {
            if let added {
                HStack(spacing: 8) {
                    Label(added.text, systemImage: "checkmark").accessibilityIdentifier("tr-added")
                    Spacer(minLength: 4)
                    if added.undo != nil { Button("Undo") { undo() }.softButton().accessibilityIdentifier("tr-undo") }
                }
            } else if busy == .words {
                waiting("Picking the words")
            } else if let picks {
                if picks.isEmpty {
                    Text("No words in it worth a card.").foregroundStyle(Kit.muted)
                } else { list(picks) }
            } else {
                Button { pick(es) } label: { Label("Save words to flashcards", systemImage: "rectangle.on.rectangle.angled") }
                    .accessibilityIdentifier("tr-words")
            }
            wrong(.words)
        } header: {
            HStack {
                SectionTitle(title: "Words to keep")
                Spacer()
                if let picks, !picks.isEmpty, added == nil {
                    let any = picks.contains(where: \.on)
                    Button(any ? "None" : "All") { tick(all: !any) }.font(.nx(.subheadline)).textCase(nil)
                        .accessibilityIdentifier("tr-words-all")
                }
            }
        }
    }

    @ViewBuilder private func list(_ picks: [Pick]) -> some View {
        ForEach(picks) { p in
            Button { tick(p.id) } label: {
                HStack(spacing: 10) {
                    Image(systemName: p.on ? "checkmark.circle.fill" : "circle").foregroundStyle(p.on ? Theme.accent : Kit.muted)
                    Text(p.card.front).foregroundStyle(Kit.ink)
                    Spacer(minLength: 8)
                    Text(p.card.back).foregroundStyle(Kit.muted).multilineTextAlignment(.trailing)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(p.on ? [.isButton, .isSelected] : .isButton)
            .accessibilityIdentifier("tr-word")
        }
        HStack(spacing: 8) {
            addButton(picks.filter(\.on).count)
            Button("Cancel") { self.picks = nil }.softButton()
        }
    }

    /// One Spanish class: straight into it; else a menu of the classes.
    @ViewBuilder private func addButton(_ n: Int) -> some View {
        let into = classes
        let title = "Add \(PhraseTranslation.count(n))"
        if into.count == 1 {
            Button(title) { add(to: into[0]) }.mainButton().disabled(n == 0).accessibilityIdentifier("tr-words-add")
        } else {
            Menu(title) {
                Section("Flashcards into") {
                    ForEach(into, id: \.id) { w in
                        Button(w.name) { add(to: w) }.accessibilityIdentifier("tr-words-to-\(w.id)")
                    }
                }
            }
            .mainButton().disabled(n == 0).accessibilityIdentifier("tr-words-add")
        }
    }

    private var classes: [Workstream] {
        let all: [Workstream] = store.snapshot.workstreams.values.filter { !$0.parked && !$0.finished && $0.id != "inbox" }.sorted { $0.name < $1.name }
        let own = all.filter { $0.folder.hasPrefix("classes/") }
        return PhraseTranslation.spanishFirst(own.isEmpty ? all : own, name: \.name)
    }

    private func pick(_ es: (text: String, to: String)) {
        run(.words) {
            let r = try await PhraseTranslation.cards(es.text, to: es.to, ask: GoogleTranslate.ask)
            guard !Task.isCancelled else { return }
            picks = r.enumerated().map { Pick(id: $0.offset, card: $0.element) }
        }
    }

    private func tick(_ id: Int) {
        guard let k = picks?.firstIndex(where: { $0.id == id }) else { return }
        picks?[k].on.toggle()
    }

    private func tick(all on: Bool) { picks = picks?.map { Pick(id: $0.id, card: $0.card, on: on) } }

    private func add(to w: Workstream) {
        problem = nil
        if let r = store.snapshot.readOnlyReason { problem = (at: .words, text: r); return }
        guard store.snapshot.isDataFolder else { problem = (at: .words, text: "Choose your Nexus folder first: the cards go in it."); return }
        let cards = (picks ?? []).filter(\.on).map(\.card)
        let rel = PhraseTranslation.deckPath(folder: w.folder)
        let file = store.folder.appendingPathComponent(rel)
        do {
            // (a deck that is there but can't be read is never written over)
            let before = FileManager.default.fileExists(atPath: file.path) ? try FolderAccess.read(file) : ""
            let r = try PhraseTranslation.add(cards, before: before, day: store.today)
            var done = Added(text: PhraseTranslation.addedWords(r, to: w.name))
            if let after = r.text {
                try FolderAccess.write(file, after)
                store.didWrite(touched: [rel])
                done.undo = (path: rel, before: before, after: after)
            }
            picks = nil
            added = done
        } catch { problem = (at: .words, text: "The cards weren't added: \(error.localizedDescription)") }
    }

    /// The deck as it was before (gone when these cards made it), unless it changed since.
    private func undo() {
        guard let u = added?.undo else { return }
        let file = store.folder.appendingPathComponent(u.path)
        guard (try? FolderAccess.read(file)) == u.after else { added = Added(text: "The deck changed since, so the cards stay"); return }
        do {
            if u.before.isEmpty { try FileManager.default.removeItem(at: file) } else { try FolderAccess.write(file, u.before) }
            store.didWrite(touched: [u.path])
            added = Added(text: "Took the cards out again")
        } catch { problem = (at: .words, text: "Couldn't take them out: \(error.localizedDescription)") }
    }

    // MARK: a reply

    private func answer(_ said: PhraseTranslation.Said) -> some View {
        let theirs = PhraseTranslation.name(said.from)
        return Section {
            TextField("In your language: it comes out in \(theirs)", text: $mine, axis: .vertical)
                .lineLimit(2...6)
                .focused($typing)
                .onChange(of: mine) { reply = nil }
                .accessibilityIdentifier("tr-reply")
            if let reply {
                Text(reply.text).textSelection(.enabled).accessibilityIdentifier("tr-reply-text")
                copyButton("Copy the reply", reply.text, "tr-reply-copy", main: true)
            } else if busy == .reply {
                waiting("Translating")
            } else {
                Button("Put it in \(theirs)") { putReply(said.from) }
                    .softButton()
                    .disabled(mine.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || said.from.isEmpty)
                    .accessibilityIdentifier("tr-reply-go")
            }
            wrong(.reply)
        } header: { SectionTitle(title: "Write a reply") }
    }

    private func putReply(_ to: String) {
        typing = false
        let words = mine
        run(.reply) {
            let r = try await PhraseTranslation.translate(words, to: to, ask: GoogleTranslate.ask)
            if !Task.isCancelled, words == mine { reply = r }
        }
    }

    // MARK: parts

    private func waiting(_ what: String) -> some View {
        HStack(spacing: 10) {
            ProgressView()
            Text("\(what)…").foregroundStyle(Kit.muted)
        }
    }

    @ViewBuilder private func wrong(_ part: Part) -> some View {
        if let problem, problem.at == part {
            Label(problem.text, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.soon).font(.nx(.callout))
                .accessibilityIdentifier("tr-problem")
        }
    }

    @ViewBuilder private func copyButton(_ title: String, _ words: String, _ id: String, main: Bool = false) -> some View {
        let b = Button {
            UIPasteboard.general.string = words
            copied = id
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(2))
                if copied == id { copied = "" }
            }
        } label: { Label(copied == id ? "Copied" : title, systemImage: copied == id ? "checkmark" : "doc.on.doc") }
        if main { b.mainButton().accessibilityIdentifier(id) } else { b.softButton().accessibilityIdentifier(id) }
    }
}

/// Share to Nexus's Translate, for a shared picture or shared words (not a link).
struct TranslateShareRow<L: View>: View {
    let picture: UIImage?
    let words: String?
    @ViewBuilder let label: () -> L
    @State private var open = false

    private var source: TranslateSheet.Source? {
        if let picture { return .picture(picture) }
        return words.map { .words($0) }
    }

    var body: some View {
        if let source {
            Button { open = true } label: { label() }
                .accessibilityIdentifier("share-translate")
                .sheet(isPresented: $open) { TranslateSheet(source: source) }
        }
    }
}
