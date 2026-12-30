import AVFoundation
import NaturalLanguage
import Observation
import SwiftUI
import UIKit
import NexusCore

/// The turns said so far, kept on this device (Application Support/Travel/turns.json), and the one being translated.
@MainActor
@Observable
final class TravelTalk {
    struct Ask: Equatable { var said: String; var from: String; var to: String }

    private(set) var turns: [TravelWords.Turn] = []
    private(set) var asking: Ask?
    /// what didn't come back, to try again
    private(set) var failed: (ask: Ask, why: String)?
    @ObservationIgnored private var running: Task<Void, Never>?
    private static let file: URL = TravelRates.folder.appendingPathComponent("turns.json")

    func load() {
        guard turns.isEmpty, !TestHooks.travelCheck, let d = try? Data(contentsOf: Self.file) else { return }
        turns = (try? JSONDecoder().decode([TravelWords.Turn].self, from: d)) ?? []
    }

    func ask(_ a: Ask, _ translator: TravelTranslator, then: @escaping (TravelWords.Turn) -> Void) {
        running?.cancel()
        failed = nil
        asking = a
        running = Task {
            do {
                let r = try await translator.translate(a.said, from: a.from, to: a.to)
                if Task.isCancelled { return }
                let t = TravelWords.Turn(id: UUID().uuidString, from: a.from, to: a.to, said: a.said, text: r.text, engine: r.engine)
                turns = TravelWords.adding(t, to: turns)
                asking = nil
                keep()
                then(t)
            } catch {
                if Task.isCancelled { return }
                asking = nil
                failed = (a, error.localizedDescription)
            }
        }
    }

    func clear() {
        running?.cancel()
        asking = nil
        failed = nil
        turns = []
        keep()
    }

    private func keep() {
        if TestHooks.travelCheck { return }
        if turns.isEmpty { try? FileManager.default.removeItem(at: Self.file); return }
        if let d = try? JSONEncoder().encode(turns) { TravelRates.keep(d, in: Self.file) }
    }
}

/// Travel › Translate: a microphone for each of two languages, what is said put into the other one, large, and said aloud. Or typed, or
/// through the camera (TravelCamera). Google with internet, Apple's on this device without (TravelTranslator).
struct TravelTalkPart: View {
    @Environment(\.space) private var space
    @Environment(\.scenePhase) private var phase
    @AppStorage("travel.mine") private var mine = "en"
    @AppStorage("travel.theirs") private var theirs = "ja"
    @AppStorage("travel.sound") private var sound = true
    /// Google was spoken of once
    @AppStorage("travel.told") private var told = false
    @State private var talk = TravelTalk()
    @State private var ear = TravelEar()
    @State private var translator = TravelTranslator()
    @State private var typed = ""
    @State private var shown: TravelShown?
    @State private var camera = false
    @State private var voiceless: String?
    @State private var width: CGFloat = 0
    @FocusState private var typing: Bool

    private var wide: Bool { width >= 760 }

    var body: some View {
        page
            .background { TravelApple(translator: translator, mine: mine, theirs: theirs) }
            .fullScreenCover(item: $shown) { TravelShowPage(shown: $0) }
            .fullScreenCover(isPresented: $camera) { TravelCamera(mine: mine, theirs: theirs) }
            .onAppear { talk.load() }
            .onDisappear { quiet() }
            .onChange(of: phase) { _, now in if now == .background { quiet() } }
            .onChange(of: mine + theirs) { _, _ in quiet(); translator.forget() }
            .task {
                // a call, an alarm: the microphone is gone
                for await n in NotificationCenter.default.notifications(named: AVAudioSession.interruptionNotification) {
                    let raw = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                    if raw == AVAudioSession.InterruptionType.began.rawValue { quiet() }
                }
            }
            // (the iPhone's + and timer stay off the microphones; the iPad's feedback button would be lifted onto the camera, so there the foot stands above it)
            .background { if Device.isPhone { Color.clear.ownFoot() } }
    }

    private func quiet() {
        ear.cancel()
        TravelSpeaker.shared.stop()
    }

    private var page: some View {
        VStack(spacing: 0) {
            languages
            if wide {
                HStack(spacing: 0) {
                    list
                    Rectangle().fill(Kit.line).frame(width: 1)
                    VStack { Spacer(minLength: 0); foot }.frame(width: 380)
                }
            } else {
                list
                foot
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    // MARK: the two languages

    private var languages: some View {
        HStack(spacing: 6) {
            language(mine, mine: true)
            Button { let was = mine; mine = theirs; theirs = was } label: {
                Image(systemName: "arrow.left.arrow.right").font(.nx(.callout, .semibold)).foregroundStyle(Kit.muted).frame(width: 40, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Swap the languages")
            .accessibilityIdentifier("travel-lang-swap")
            language(theirs, mine: false)
            Spacer(minLength: 0)
            Button {
                sound.toggle()
                if !sound { TravelSpeaker.shared.stop() }
            } label: {
                Image(systemName: sound ? "speaker.wave.2.fill" : "speaker.slash").font(.nx(.body)).foregroundStyle(sound ? Theme.accent : Kit.muted)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Say translations aloud")
            .accessibilityValue(sound ? "On" : "Off")
            .accessibilityIdentifier("travel-sound")
            Menu {
                Button(role: .destructive) { quiet(); talk.clear() } label: { Label("Clear what was said", systemImage: "trash") }
                    .disabled(talk.turns.isEmpty)
                    .accessibilityIdentifier("travel-clear")
            } label: {
                Image(systemName: "ellipsis").font(.nx(.body)).foregroundStyle(Kit.ink).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("More")
            .accessibilityIdentifier("travel-more")
        }
        .padding(.horizontal, space.colPad)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    private func language(_ now: String, mine side: Bool) -> some View {
        Menu {
            ForEach(PhraseTranslation.languages, id: \.self) { l in
                Button {
                    let p = TravelWords.picked(l, mine: side, of: (mine, theirs))
                    mine = p.mine
                    theirs = p.theirs
                } label: {
                    if l == now { Label(PhraseTranslation.name(l), systemImage: "checkmark") } else { Text(PhraseTranslation.name(l)) }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(PhraseTranslation.name(now)).font(.nx(.body, .semibold)).lineLimit(1)
                Image(systemName: "chevron.down").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.muted)
            }
            .foregroundStyle(Kit.ink)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityIdentifier(side ? "travel-mine" : "travel-theirs")
    }

    // MARK: what was said

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: space.compact ? 8 : 12) {
                    offline
                    if talk.turns.isEmpty && talk.asking == nil && ear.on == nil { nothing }
                    ForEach(talk.turns) { t in turn(t).id(t.id) }
                    now
                    Color.clear.frame(height: 1).id("foot")
                }
                .padding(.horizontal, space.colPad)
                .padding(.vertical, 8)
            }
            .scrollDismissesKeyboard(.interactively)
            .onAppear { proxy.scrollTo("foot", anchor: .bottom) }
            .onChange(of: talk.turns.count) { _, _ in down(proxy) }
            .onChange(of: talk.asking) { _, _ in down(proxy) }
            .onChange(of: ear.on) { _, _ in down(proxy) }
            .onChange(of: typing) { _, _ in down(proxy) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func down(_ proxy: ScrollViewProxy) { withAnimation(Kit.snap) { proxy.scrollTo("foot", anchor: .bottom) } }

    private var nothing: some View {
        VStack(spacing: 12) {
            EmptyArt(icon: "character.bubble")
            Text("Press a language and speak").font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink)
            Text("What you say shows here in the other language, and is said aloud.")
                .font(.nx(.callout)).foregroundStyle(Kit.muted).multilineTextAlignment(.center)
        }
        .padding(.vertical, 28)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var offline: some View {
        if translator.offline == .canDownload {
            let name = PhraseTranslation.name(theirs == "en" ? mine : theirs)
            Button { translator.downloading = true } label: {
                HStack(spacing: 10) {
                    Image(systemName: "arrow.down.circle").font(.nx(size: 20)).foregroundStyle(Theme.accent)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Download \(name) for offline").font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink)
                        Text("Then this works without internet.").font(.nx(.footnote)).foregroundStyle(Kit.muted)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                .kitSurface()
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("travel-download")
        }
    }

    private func turn(_ t: TravelWords.Turn) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(t.said).font(.nx(.callout)).foregroundStyle(Kit.muted).travelTongue(t.from)
                Spacer(minLength: 8)
                Text(t.engine == .google ? "Google" : Device.isPhone ? "On this iPhone" : "On this iPad")
                    .font(.nx(.footnote)).foregroundStyle(Kit.faint)
            }
            Text(t.text).font(.nx(size: 28, .semibold)).foregroundStyle(Kit.ink).travelTongue(t.to)
                .textSelection(.enabled)
                .accessibilityIdentifier("travel-turn-text")
            HStack(spacing: 8) {
                TravelButton(title: "Say", icon: "speaker.wave.2", id: "travel-turn-say") { ear.cancel(); voiceless = TravelSpeaker.shared.say(t.text, t.to) }
                TravelButton(title: "Copy", icon: "doc.on.doc", id: "travel-turn-copy") { UIPasteboard.general.string = t.text }
                TravelButton(title: "Show", icon: "arrow.up.left.and.arrow.down.right", id: "travel-turn-show") {
                    shown = TravelShown(text: t.text, lang: t.to, under: t.said)
                }
            }
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
        }
        .padding(space.compact ? 12 : 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .kitSurface(t.from == mine ? Kit.rests : Kit.accentWash)
    }

    /// What is being heard, or translated, or didn't come back.
    @ViewBuilder private var now: some View {
        if let l = ear.on {
            Text(ear.heard.isEmpty ? "Listening in \(PhraseTranslation.name(l))…" : ear.heard)
                .font(.nx(size: 24, .medium)).foregroundStyle(ear.heard.isEmpty ? Kit.muted : Kit.ink)
                .padding(16).frame(maxWidth: .infinity, alignment: .leading).kitSurface()
                .accessibilityIdentifier("travel-heard")
        } else if let a = talk.asking {
            VStack(alignment: .leading, spacing: 8) {
                Text(a.said).font(.nx(.body)).foregroundStyle(Kit.muted)
                LoadingNote(what: "Translating")
            }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading).kitSurface()
        } else if let f = talk.failed {
            ProblemNote(what: f.why, safe: "“\(f.ask.said)” is still here.", id: "travel-problem") { send(f.ask) }
        }
        if let p = ear.problem {
            if p.settings {
                ProblemNote(what: p.text, actionLabel: "Settings", id: "travel-ear-problem") {
                    if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
                }
            } else {
                ProblemNote(what: p.text, id: "travel-ear-problem")
            }
        }
        if let v = voiceless { ProblemNote(what: v, id: "travel-voice-problem") }
    }

    // MARK: speaking, typing, the camera

    private var foot: some View {
        VStack(spacing: 10) {
            if !told {
                HStack(spacing: 10) {
                    Text("With internet, the words go to Google Translate. Without it they stay on this \(Device.isPhone ? "iPhone" : "iPad").")
                        .font(.nx(.footnote)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button("OK") { told = true }.font(.nx(.callout, .semibold)).foregroundStyle(Theme.accent)
                        .frame(minWidth: 44, minHeight: 44).buttonStyle(.plain).accessibilityIdentifier("travel-told")
                }
            }
            HStack(spacing: 8) {
                TextField("Type in either language", text: $typed, axis: .vertical)
                    .font(.nx(.body)).lineLimit(1...4).focused($typing)
                    .padding(.horizontal, 14).padding(.vertical, 11)
                    .background(Kit.hover, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                    .accessibilityIdentifier("travel-type")
                if typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    round("camera", "Camera", "travel-camera") { quiet(); typing = false; camera = true }
                } else {
                    round("arrow.up", "Translate", "travel-send") { sendTyped() }
                }
            }
            if !typing || wide {
                HStack(spacing: 10) {
                    mic(mine)
                    mic(theirs)
                }
            }
        }
        .padding(.horizontal, space.colPad)
        .padding(.top, 10)
        .padding(.bottom, Device.isPhone || KeyboardWatch.shared.up ? 12 : 76)
        .background(Kit.page)
    }

    private func round(_ icon: String, _ name: String, _ id: String, _ press: @escaping () -> Void) -> some View {
        Button(action: press) {
            Image(systemName: icon).font(.nx(size: 20, .semibold)).foregroundStyle(Kit.ink)
                .frame(width: 48, height: 48).background(Kit.hover, in: Circle()).contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityIdentifier(id)
    }

    private func mic(_ lang: String) -> some View {
        let on = ear.on == lang
        return Button { typing = false; voiceless = nil; ear.press(lang) { words, l in send(words, from: l) } } label: {
            VStack(spacing: 6) {
                Image(systemName: on ? "stop.fill" : "mic.fill").font(.nx(size: 28, .semibold))
                Text(on ? "Stop" : PhraseTranslation.name(lang)).font(.nx(.body, .semibold)).lineLimit(1)
            }
            .foregroundStyle(on ? Kit.onAccent : Kit.ink)
            .frame(maxWidth: .infinity, minHeight: 88)
            .background(on ? Theme.accent : Kit.hover, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityLabel(on ? "Stop listening" : "Speak \(PhraseTranslation.name(lang))")
        .accessibilityIdentifier(lang == mine ? "travel-mic-mine" : "travel-mic-theirs")
    }

    private func sendTyped() {
        let words = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return }
        typed = ""
        typing = false
        ear.cancel()
        send(words, from: tongue(words))
    }

    /// Which of the two languages it was typed in, found on this device; the first when it can't tell.
    private func tongue(_ words: String) -> String {
        let r = NLLanguageRecognizer()
        let a = NLLanguage(rawValue: TravelWords.apple(mine)), b = NLLanguage(rawValue: TravelWords.apple(theirs))
        r.languageConstraints = [a, b]
        r.processString(words)
        return r.dominantLanguage == b ? theirs : mine
    }

    private func send(_ words: String, from: String) {
        send(TravelTalk.Ask(said: words, from: from, to: from == mine ? theirs : mine))
    }

    private func send(_ a: TravelTalk.Ask) {
        voiceless = nil
        ear.problem = nil
        talk.ask(a, translator) { t in
            // (not over someone already speaking again)
            if sound, ear.on == nil { voiceless = TravelSpeaker.shared.say(t.text, t.to) }
        }
    }
}
