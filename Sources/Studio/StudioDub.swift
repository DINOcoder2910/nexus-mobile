import NexusCore
import SwiftUI

/// The language a film is heard in, by its controls: a press opens Languages.
struct StudioTongueButton: View {
    let model: StudioModel
    @Binding var shown: Bool

    var body: some View {
        let name: String = StudioTongues.name(model.hearing)
        Button { shown = true } label: {
            HStack(spacing: 6) {
                Image(systemName: "globe").font(.system(size: 15, weight: .medium))
                Text(name).font(.nx(.subheadline, .medium)).lineLimit(1).fixedSize()
            }
            .foregroundStyle(Kit.ink)
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(Kit.hover, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Languages, heard in \(name)")
        .accessibilityIdentifier("studio-tongue-button")
        .popover(isPresented: $shown) { StudioLanguages(model: model, shown: $shown) }
    }
}

/// A film's languages: which one is heard, dubbing it into another, and the words and voices of the one heard. The laptop does the work;
/// what he asked waits here until it has.
struct StudioLanguages: View {
    let model: StudioModel
    // (a binding, not a closure: a playing film draws its controls anew with each frame, and an open menu here must not be)
    @Binding var shown: Bool
    @AppStorage("studio.tongue") private var lang = "es"
    @State private var asking = false
    @State private var editing: String?
    /// the line whose box goes as soon as the keyboard has gone
    @State private var leaving: String?
    @State private var draft = ""
    @State private var size: PresentationDetent = .medium
    @FocusState private var typing: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                if let e = model.entry {
                    VStack(alignment: .leading, spacing: 22) {
                        if !e.film.languages.isEmpty { heard(e) }
                        dubbing(e)
                        lines(e)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Kit.page)
            .navigationTitle("Languages")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { shown = false }.accessibilityIdentifier("studio-tongue-done")
                }
            }
        }
        .frame(idealWidth: 420, idealHeight: 640)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidHideNotification)) { _ in left() }
        .task(id: leaving) {
            // (a keyboard that never says it has gone)
            guard leaving != nil, (try? await Task.sleep(for: .seconds(1))) != nil else { return }
            left()
        }
        // (on the iPhone the film stays in sight, and can be played, over the half sheet)
        .presentationDetents([.medium, .large], selection: $size)
        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        .overlay(alignment: .topLeading) { if TestHooks.studio { StudioTongueCheck(model: model) } }
        .alert("Get the voice?", isPresented: $asking) {
            Button("Get it") { model.dub(lang) }
            Button("Not now", role: .cancel) {}
        } message: {
            Text("The voice that speaks other languages is 400 MB, free, and comes to your laptop once. After that it works without the internet.")
        }
    }

    private func title(_ words: String) -> some View {
        Text(words).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader)
    }

    private func small(_ words: String) -> some View {
        Text(words).font(.nx(.footnote)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
    }

    // MARK: what is heard

    private func heard(_ e: StudioEntry) -> some View {
        let wish: String = model.wish
        let all: [String] = e.film.languages
        return VStack(alignment: .leading, spacing: 10) {
            title("Heard in")
            pick(all)
            if model.soundComing {
                small("\(StudioTongues.name(wish)) is still on its way from your laptop. You hear \(StudioTongues.name(model.hearing)) until it is here.")
                    .accessibilityIdentifier("studio-tongue-coming")
            }
            if wish != StudioTongues.first {
                title("First voices").padding(.top, 6)
                Picker("First voices", selection: Binding(get: { e.notes.faint(e.film) }, set: { model.hear(wish, faint: $0) })) {
                    Text("Gone").tag(false)
                    Text("Faint").tag(true)
                }
                .pickerStyle(.segmented)
                .disabled(!model.canWrite)
                .accessibilityIdentifier("studio-tongue-faint")
            }
            if let ask = e.notes.pick(e.film) { StudioTongueState(model: model, film: e.film, ask: ask, id: "heard") }
            small("Words that are part of the picture, and how loud the first voices are, follow when your laptop has made the film again.")
        }
    }

    @ViewBuilder private func pick(_ all: [String]) -> some View {
        let picker = Picker("Heard in", selection: Binding(get: { model.wish }, set: { model.hear($0) })) {
            ForEach(all, id: \.self) { l in Text(StudioTongues.name(l)).tag(l) }
        }
        .disabled(!model.canWrite)
        .accessibilityIdentifier("studio-tongue-heard")
        if all.count <= 3 {
            picker.pickerStyle(.segmented)
        } else {
            picker.pickerStyle(.menu)
        }
    }

    // MARK: dubbing it

    private func dubbing(_ e: StudioEntry) -> some View {
        let have: Bool = e.film.tongue(lang) != nil
        let waits: Bool = e.notes.dubs(e.film).contains { $0.lang == lang && $0.ask.took == nil }
        return VStack(alignment: .leading, spacing: 10) {
            title(e.film.languages.isEmpty ? "Dub this film" : "Dub it into another language")
            if e.film.languages.isEmpty {
                small("Claude translates every line to fit its time, and each person gets a voice of their own. The film as it was said stays.")
            }
            if model.canWrite {
                HStack(spacing: 8) {
                    Text("Language").font(.nx(.callout)).foregroundStyle(Kit.ink).accessibilityHidden(true)
                    Spacer(minLength: 8)
                    Picker("Language", selection: $lang) {
                        ForEach(StudioTongues.all, id: \.code) { t in Text(t.name).tag(t.code) }
                    }
                    .pickerStyle(.menu)
                    .accessibilityIdentifier("studio-dub-language")
                }
                .frame(minHeight: 44)
                Button { go() } label: { Label(have ? "Dub it again" : "Dub it", systemImage: "sparkles") }
                    .softButton()
                    .disabled(waits)
                    .accessibilityIdentifier("studio-dub-go")
            }
            ForEach(e.notes.dubs(e.film), id: \.ask.id) { d in
                VStack(alignment: .leading, spacing: 2) {
                    Text(StudioTongues.name(d.lang)).font(.nx(.callout, .medium)).foregroundStyle(Kit.ink)
                    StudioTongueState(model: model, film: e.film, ask: d.ask, id: "dub-\(d.lang)")
                }
            }
            small("Where you publish it, say the voice is a computer’s.")
        }
    }

    private func go() {
        Task {
            if await model.mustAskForVoice() { asking = true } else { model.dub(lang) }
        }
    }

    // MARK: its lines

    @ViewBuilder private func lines(_ e: StudioEntry) -> some View {
        let wish: String = model.wish
        let all: [StudioTongue.Line] = e.notes.lines(wish, e.film)
        if !all.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                title("Said in \(StudioTongues.name(wish))")
                small(model.canWrite ? "Press a time to go there, or the words to change them or the voice." : "Press a time to go there.")
                // (a plain stack: in a lazy one, after a line's box and the keyboard went, the iPhone lost the next tap on Take back)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(all) { l in line(l, wish, e) }
                }
            }
        }
    }

    private func line(_ l: StudioTongue.Line, _ wish: String, _ e: StudioEntry) -> some View {
        let out: Bool = model.time.isOut(l.start)
        let at: String = Studio.moment(model.time.now(l.start), fps: e.film.fps)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: 8) {
                Button {
                    size = .medium
                    model.go(sent: l.start)
                } label: {
                    Text(at).font(.nx(.footnote, .medium)).monospacedDigit().foregroundStyle(out ? Kit.muted : Theme.accent)
                        .frame(minWidth: 52, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(out ? "Go to \(at), this line is cut out" : "Go to \(at)")
                .accessibilityIdentifier("studio-tongue-at-\(l.id)")
                if editing == l.id {
                    editor(l, wish, e)
                } else {
                    words(l)
                }
            }
            ForEach(e.notes.asked(l.id, wish, e.film)) { a in
                StudioTongueState(model: model, film: e.film, ask: a, short: true, id: "line-\(l.id)").padding(.leading, 60)
            }
        }
        .padding(.vertical, 4)
        .overlay(alignment: .bottom) { Rectangle().fill(Kit.line).frame(height: 1) }
    }

    private func words(_ l: StudioTongue.Line) -> some View {
        Button {
            draft = l.text
            leaving = nil
            editing = l.id
        } label: {
            VStack(alignment: .leading, spacing: 1) {
                Text(l.text).font(.nx(.callout)).foregroundStyle(Kit.ink).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Text(StudioTongues.voice(l.voice)).font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!model.canWrite)
        .accessibilityLabel("\(l.text), \(StudioTongues.voice(l.voice))")
        .accessibilityHint("Changes the words or the voice")
        .accessibilityIdentifier("studio-tongue-line-\(l.id)")
    }

    private func editor(_ l: StudioTongue.Line, _ wish: String, _ e: StudioEntry) -> some View {
        let theirs: Int = e.film.sameVoice(l.id, wish).count
        let clean: String = Self.oneLine(draft)
        return VStack(alignment: .leading, spacing: 10) {
            TextField("What is said", text: $draft, axis: .vertical)
                .textFieldStyle(.kit).font(.nx(.body)).lineLimit(1...6)
                .focused($typing)
                .onAppear { typing = true }
                .accessibilityIdentifier("studio-tongue-words")
            HStack(spacing: 10) {
                Button("Save") {
                    if clean != l.text { model.reword(l.id, wish, clean) }
                    leave()
                }
                .mainButton()
                .disabled(clean.isEmpty)
                .accessibilityIdentifier("studio-tongue-save")
                Button("Cancel") { leave() }.softButton().accessibilityIdentifier("studio-tongue-cancel")
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(theirs > 1 ? "Voice, all \(theirs) lines" : "Voice").font(.nx(.footnote)).foregroundStyle(Kit.muted).accessibilityHidden(true)
                Picker(theirs > 1 ? "Voice, all \(theirs) lines" : "Voice", selection: Binding(get: { l.voice }, set: { if $0 != l.voice { model.revoice(l.id, wish, $0) } })) {
                    // (a voice this app doesn't know yet still shows)
                    if !StudioTongues.speakers.contains(where: { $0.code == l.voice }) { Text(l.voice).tag(l.voice) }
                    ForEach(StudioTongues.speakers, id: \.code) { s in Text(s.name).tag(s.code) }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .frame(minHeight: 44)
                .accessibilityIdentifier("studio-tongue-voice")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 6)
    }

    /// Closes a line's box: the keyboard goes first, then the box. Both at once shrink the list from two sides, and on the iPhone the next
    /// tap in it (Take back) did nothing though the button was in plain sight (why is not proven: docs/ci-lessons.md, Dec 26).
    private func leave() {
        typing = false
        if KeyboardWatch.shared.up { leaving = editing } else { editing = nil }
    }

    private func left() {
        guard let l = leaving else { return }
        leaving = nil
        if editing == l { editing = nil }
    }

    /// A line is said in one go: Return in the box is a space.
    static func oneLine(_ s: String) -> String {
        s.split(whereSeparator: { $0.isNewline }).joined(separator: " ").trimmingCharacters(in: .whitespaces)
    }
}

/// What became of something he asked: waiting, with the way back; done, and the film still to come; or why not.
private struct StudioTongueState: View {
    let model: StudioModel
    let film: StudioFilm
    let ask: StudioTongueAsk
    /// under a line, where many can wait
    var short = false
    let id: String

    var body: some View {
        switch ask.state(film) {
        case .waiting:
            VStack(alignment: .leading, spacing: 0) {
                Label(short ? "Waiting for your laptop" : "Your laptop does it when this film is open there", systemImage: "clock")
                    .font(.nx(.footnote)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("studio-tongue-waits-\(id)")
                if model.canWrite {
                    Button { model.takeBack(ask) } label: {
                        Text("Take back").font(.nx(.footnote, .semibold)).foregroundStyle(Theme.accent)
                            .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("studio-tongue-takeback-\(id)")
                }
            }
        case .done:
            Text(ask.said ?? "Done on your laptop. It comes with the next version of the film.")
                .font(.nx(.footnote)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("studio-tongue-done-\(id)")
        case .refused:
            ProblemNote(what: ask.said ?? "Your laptop couldn’t do this.", id: "studio-tongue-no-\(id)")
        case .past:
            EmptyView()
        }
    }
}

/// For the UI check: which files the sound comes from, and where the film is. (Its own view: it changes with every frame.)
private struct StudioTongueCheck: View {
    let model: StudioModel

    var body: some View {
        Text("sound \(model.sounding) \(model.playing ? "playing" : "still") at \(model.now) asks \(model.entry?.notes.asks.count ?? 0)")
            .font(.system(size: 2)).opacity(0.02).allowsHitTesting(false)
            .accessibilityIdentifier("studio-tongue-sound")
    }
}
