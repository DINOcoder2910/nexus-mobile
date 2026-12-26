import SwiftUI
import UIKit
import NexusCore

/// My writing voice (the laptop's desktop/src/writing/MyVoice.tsx; Settings › My writing voice, or Go anywhere): how he writes, learned
/// from writing he ticks, one part per tone and a Never list, each his to change; Claude writes in it, marks what reads as AI in a
/// draft and makes it sound human. It is for sounding like himself, never for passing Claude's words off as his own work: the page
/// says so where it writes. What it does is in VoiceModel.
struct MyVoiceView: View {
    @Environment(NexusStore.self) private var store
    @State private var voice = VoiceModel.shared
    @State private var editing: ToneEdit?
    @State private var newNever = ""

    /// the tone's sheet: one of his, or a new one (nil)
    struct ToneEdit: Identifiable {
        let id = UUID()
        var tone: WritingVoice.Tone?
    }

    /// the page shows what to learn from: no voice yet, or Learn again
    private var learnShown: Bool {
        guard let page = voice.page else { return false }
        return !page.ready || voice.learnAgain || voice.learning != nil
    }

    var body: some View {
        Form {
            if let page = voice.page {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("What you send reads like you, not like AI, to whoever gets it.").font(.nx(.body, .semibold)).foregroundStyle(Kit.ink)
                        Text("How you write is learned from your own writing: Claude writes in it for you and checks drafts against it.")
                            .font(.nx(.callout)).foregroundStyle(Kit.muted)
                        if page.ready {
                            Text(page.learnedLine).font(.nx(.footnote)).foregroundStyle(Kit.muted).padding(.top, 2)
                                .accessibilityIdentifier("voice-learned")
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    if let t = voice.pageTrouble { ProblemNote(what: t.what, details: t.details, id: "voice-problem") }
                    if page.ready, !voice.learnAgain {
                        Button { voice.learnAgain = true } label: { Label("Learn again", systemImage: "arrow.clockwise") }
                            .accessibilityIdentifier("voice-learn-again")
                    }
                    if voice.canGoBack {
                        Button { Task { await voice.bringBack(store) } } label: { Label("Bring back the last version", systemImage: "arrow.uturn.backward") }
                            .accessibilityIdentifier("voice-restore")
                    }
                } footer: {
                    if page.ready { Text("Kept as your page \(WritingVoice.file), a file of your own.") }
                }
                if learnShown {
                    learnSections(again: page.ready)
                } else {
                    VoiceWriteSection(voice: voice, page: page)
                    tones(page)
                    never(page)
                }
            } else if let t = voice.pageTrouble {
                ProblemNote(what: t.what, details: t.details, id: "voice-problem") { Task { await voice.load(store) } }.bareRow()
            } else {
                LoadingNote(what: "Opening your voice", rows: 3).bareRow()
            }
        }
        .navigationTitle("My writing voice")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: store.snapshot.loadedAt) { await voice.load(store) }
        .task(id: learnShown) { if learnShown { await voice.findPieces(store) } }
        .sheet(item: $editing) { e in ToneSheet(voice: voice, tone: e.tone) }
    }

    // MARK: his tones

    @ViewBuilder
    private func tones(_ page: WritingVoice.Page) -> some View {
        if !page.intro.isEmpty { Section("Your voice") { Text(page.intro).font(.nx(.callout)).foregroundStyle(Kit.ink) } }
        ForEach(page.tones) { t in
            Section {
                ForEach(Array(t.lines.enumerated()), id: \.offset) { _, l in toneLine(l) }
                Button { editing = ToneEdit(tone: t) } label: { Label("Change \(t.name)", systemImage: "pencil") }
                    .accessibilityIdentifier("voice-edit-\(t.name)")
            } header: { Text(t.name).accessibilityIdentifier("voice-tone-\(t.name)") }
        }
        Section {
            Button { editing = ToneEdit(tone: nil) } label: { Label("Add a tone", systemImage: "plus") }
                .accessibilityIdentifier("voice-add-tone")
        }
    }

    @ViewBuilder
    private func toneLine(_ l: WritingVoice.Tone.Line) -> some View {
        switch l {
        case .plain(let s): Text(s).font(.nx(.callout)).foregroundStyle(Kit.muted)
        case .bullet(let s): Text(s).font(.nx(.callout)).foregroundStyle(Kit.ink)
        case .quote(let s): Text("“\(s)”").font(.nx(.callout)).italic().foregroundStyle(Kit.muted)
        }
    }

    // MARK: Never

    private func never(_ page: WritingVoice.Page) -> some View {
        Section {
            ForEach(Array(page.never.enumerated()), id: \.offset) { i, w in
                HStack {
                    Text(w).font(.nx(.callout)).foregroundStyle(Kit.ink)
                    Spacer(minLength: 8)
                    Button {
                        var list = page.never
                        list.remove(at: i)
                        saveNever(page, list, "Took “\(w)” off Never")
                    } label: { Image(systemName: "xmark").frame(width: 32, height: 32).contentShape(Rectangle()) }
                        .buttonStyle(.plain).foregroundStyle(Kit.muted)
                        .accessibilityLabel("Take \(w) off Never").accessibilityIdentifier("voice-never-off-\(i)")
                }
            }
            HStack(spacing: 8) {
                TextField("A word or phrase you never use", text: $newNever).font(.nx(.callout))
                    .onSubmit { addNever(page) }
                    .accessibilityIdentifier("voice-never-field")
                Button("Add") { addNever(page) }.softButton()
                    .disabled(newNever.trimmingCharacters(in: .whitespaces).isEmpty)
                    .accessibilityIdentifier("voice-never-add")
            }
        } header: { Text("Never").accessibilityIdentifier("voice-never") } footer: {
            Text("Claude leaves these out when it writes for you, and Check marks them.")
        }
    }

    private func addNever(_ page: WritingVoice.Page) {
        let w = newNever.trimmingCharacters(in: CharacterSet(charactersIn: " \n\t\"“”"))
        guard !w.isEmpty else { return }
        newNever = ""
        guard !page.never.contains(where: { $0.lowercased() == w.lowercased() }) else { return }
        saveNever(page, page.never + [w], "Added “\(w)” to Never")
    }

    private func saveNever(_ page: WritingVoice.Page, _ list: [String], _ said: String) {
        let text = WritingVoice.setNever(page.text, list)
        Task { await voice.save(text, said, store) }
    }

    // MARK: learning it

    @ViewBuilder
    private func learnSections(again: Bool) -> some View {
        Section {
            Text("Tick writing that is yours alone. Claude reads it once and writes your page; nothing else is kept.")
                .font(.nx(.callout)).foregroundStyle(Kit.muted)
            if let w = voice.learning {
                LoadingNote(what: w.words, claude: true, since: w.since, onStop: { voice.stopLearning() }, now: true)
            } else {
                if let t = voice.learnTrouble { ProblemNote(what: t.what, safe: "Nothing was changed.", details: t.details, id: "voice-learn-problem") { voice.learn(store) } }
                HStack(spacing: 10) {
                    Button { voice.learn(store) } label: { Label("Learn from \(ticked) \(ticked == 1 ? "piece" : "pieces")", systemImage: "sparkle") }
                        .mainButton().disabled(ticked == 0)
                        .accessibilityIdentifier("voice-learn-go")
                    if again { Button("Cancel") { voice.learnAgain = false }.softButton().accessibilityIdentifier("voice-learn-cancel") }
                }
            }
        } header: { Text(again ? "Learn again" : "Learn how you write").accessibilityIdentifier("voice-learn") }
        if voice.pieces == nil { Section { LoadingNote(what: "Looking for your writing", rows: 2) } }
        if let why = voice.mailNote { Section("Emails you sent") { Text(why).font(.nx(.callout)).foregroundStyle(Kit.muted).accessibilityIdentifier("voice-mail-note") } }
        pieces("Emails you sent", [.email])
        pieces("Your essays and notes", [.essay, .note])
        pieces("Text on your boards", [.board])
        if let p = voice.pieces, p.isEmpty {
            Section { Text("No writing of yours is here yet. Notes and essays of 60 words or more show up once they are in the data folder.").font(.nx(.callout)).foregroundStyle(Kit.muted) }
        }
    }

    private var ticked: Int { (voice.pieces ?? []).filter { voice.ticked.contains($0.id) }.count }

    @ViewBuilder
    private func pieces(_ name: String, _ kinds: [WritingVoice.Piece.Kind]) -> some View {
        let list = (voice.pieces ?? []).filter { kinds.contains($0.kind) }
        if !list.isEmpty {
            Section("\(name) · \(list.filter { voice.ticked.contains($0.id) }.count) of \(list.count)") {
                ForEach(list) { p in pieceRow(p) }
            }
        }
    }

    private func pieceRow(_ p: WritingVoice.Piece) -> some View {
        let on = voice.ticked.contains(p.id)
        return Button {
            if on { voice.ticked.remove(p.id) } else { voice.ticked.insert(p.id) }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle").foregroundStyle(on ? Theme.accent : Kit.faint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.title).font(.nx(.callout, .medium)).foregroundStyle(Kit.ink).lineLimit(1)
                    Text(p.sub).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(voice.learning != nil)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("voice-piece-\(p.title)")
    }
}

/// Write in my voice, and his own drafts: Check marks what reads as AI, Make it sound human rewrites it.
private struct VoiceWriteSection: View {
    @FocusState private var asking: Bool
    @Environment(NexusStore.self) private var store
    @Bindable var voice: VoiceModel
    let page: WritingVoice.Page

    private var hasText: Bool { !voice.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var busy: Bool { voice.writing != nil }

    var body: some View {
        Section {
            Picker("Tone", selection: $voice.tone) { ForEach(page.tones) { Text($0.name).tag($0.name) } }
                .accessibilityIdentifier("voice-tone-pick")
            TextField("What should it say? Who it's for, what about (e.g. ask Ms Rao for one more day on the lab report)", text: $voice.ask, axis: .vertical)
                .lineLimit(2...6).font(.nx(.callout)).focused($asking).accessibilityIdentifier("voice-ask")
            // (the keyboard goes: on an iPad it covered the draft that comes under it)
            Button { asking = false; voice.write(store) } label: { Label("Write", systemImage: "sparkle") }
                .mainButton().disabled(busy || voice.ask.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityIdentifier("voice-write-go")
        } header: { Text("Write in my voice").accessibilityIdentifier("voice-write") } footer: {
            Text("For messages and emails that should sound like you. Where a teacher or form asks for your own work, write it yourself and check your draft here.")
        }
        Section {
            TextField("Claude's draft shows here. Or paste a draft of your own and press Check.", text: $voice.text, axis: .vertical)
                .lineLimit(5...16).font(.nx(.callout)).disabled(busy).accessibilityIdentifier("voice-text")
            if let w = voice.writing {
                LoadingNote(what: w.words, claude: true, since: w.since, onStop: { voice.stopWriting() }, now: true)
            } else {
                FlowRow(spacing: 8) {
                    Button { Task { await voice.checkIt(store) } } label: { Label("Check it sounds like me", systemImage: "checkmark") }
                        .softButton().disabled(!hasText).accessibilityIdentifier("voice-check")
                    if hasText {
                        Button { voice.soundHuman(store) } label: { Label("Make it sound human", systemImage: "sparkle") }
                            .softButton().accessibilityIdentifier("voice-fix")
                        Button {
                            UIPasteboard.general.string = voice.text
                            store.toast = .init(message: "Copied")
                        } label: { Label("Copy", systemImage: "doc.on.doc") }
                            .softButton().accessibilityIdentifier("voice-copy")
                    }
                }
            }
            if let t = voice.writeTrouble { ProblemNote(what: t.what, details: t.details, id: "voice-write-problem") }
            if let c = voice.check { found(c) }
        } header: { Text("Your draft") } footer: {
            Text("Check marks what reads as AI to whoever gets it; Make it sound human rewrites it in your voice.")
        }
    }

    @ViewBuilder
    private func found(_ c: WritingVoice.Check) -> some View {
        if c.fits {
            Label("Reads like you, not like AI: no stock phrases, no “not X but Y”, no threes or dashes everywhere, nothing from your Never list.", systemImage: "checkmark.circle")
                .font(.nx(.callout)).foregroundStyle(Theme.accent)
                .accessibilityElement(children: .combine).accessibilityIdentifier("voice-fits")
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text(c.line).font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink).accessibilityIdentifier("voice-summary")
                Text(Self.shown(voice.text, c.flags)).font(.nx(.callout)).foregroundStyle(Kit.ink).textSelection(.enabled)
            }
            ForEach(Array(c.flags.enumerated()), id: \.offset) { _, f in
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        if !f.kindWord.isEmpty { Chip(text: f.kindWord, color: f.readsAsAI ? Theme.soon : Kit.muted) }
                        Text(f.words.count > 70 ? String(f.words.prefix(70)) + "…" : f.words).font(.nx(.callout, .medium)).foregroundStyle(Kit.ink)
                    }
                    Text(f.why).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                }
            }
        }
    }

    /// the draft with what the check found marked
    private static func shown(_ text: String, _ flags: [WritingVoice.Flag]) -> AttributedString {
        var out = AttributedString()
        for r in WritingVoice.marked(text, flags) {
            var a = AttributedString(r.text)
            if r.marked { a.swiftUI.backgroundColor = Kit.warnWash }
            out += a
        }
        return out
    }
}

/// One tone in his own words: who it is for, its habits, lines from his own writing. A new one gets a name first.
private struct ToneSheet: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let voice: VoiceModel
    let tone: WritingVoice.Tone?
    @State private var name = ""
    @State private var words = ""
    @State private var problem: String?
    @State private var sure = false

    var body: some View {
        NavigationStack {
            Form {
                if let problem { ProblemNote(what: problem, id: "voice-tone-problem").bareRow() }
                if tone == nil {
                    Section("Name") { TextField("School, Friends, College…", text: $name).accessibilityIdentifier("voice-tone-name") }
                }
                Section {
                    RichTextField(text: $words, placeholder: "Who it is for, how you open and sign off, words you really use", minHeight: 220, id: "voice-tone-words")
                } footer: { Text("One line on who it's for, then your habits as a list, and a line or two of your own writing as quotes.") }
                if tone != nil {
                    Section {
                        Button(role: .destructive) { sure = true } label: { Label("Remove this tone", systemImage: "trash") }
                            .accessibilityIdentifier("voice-tone-remove")
                    }
                }
            }
            .navigationTitle(tone?.name ?? "New tone")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.accessibilityIdentifier("voice-tone-cancel") }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.accessibilityIdentifier("voice-tone-save") }
            }
            .confirmationDialog("Remove this tone?", isPresented: $sure, titleVisibility: .visible) {
                Button("Remove", role: .destructive) { remove() }
            }
        }
        .onAppear { words = tone?.text ?? "" }
    }

    private func save() {
        guard let page = voice.page else { return }
        if let tone {
            if words == tone.text { dismiss(); return }
            finish(WritingVoice.setTone(page.text, tone.name, to: words), "Saved \(tone.name)")
        } else {
            if let p = WritingVoice.nameProblem(name, in: page) { problem = p; return }
            finish(WritingVoice.addTone(page.text, name, words), "Added \(name.trimmingCharacters(in: .whitespaces))")
        }
    }

    private func remove() {
        guard let page = voice.page, let tone else { return }
        finish(WritingVoice.removeTone(page.text, tone.name), "Removed \(tone.name)")
    }

    private func finish(_ text: String?, _ said: String) {
        guard let text else { problem = "This tone isn't on your page any more: it changed on another device."; return }
        Task {
            if await voice.save(text, said, store) { dismiss() } else { problem = voice.pageTrouble?.what ?? "That wasn't saved." }
        }
    }
}
