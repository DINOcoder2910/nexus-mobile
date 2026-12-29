import SwiftUI
import Observation
import NexusCore

/// Nexus's own microphones that write into a field (Say it, the evening check-in), in two kinds (his ask, Dec 2026): Plain types what
/// was said; Clean tidies it when he stops, "like Wispr Flow": fillers and repeats gone, shorter. A hold on the mic picks the kind, and
/// so does the small menu under it; kept on this device, Plain at first. The tidy is the laptop's own (nexus cleanwords.rs, the backend's
/// `dictationClean`), asked through BackendClaude on what Settings › Claude › What runs where has for Clean dictation. His words are
/// never lost: a tidy that fails or is slow leaves them with only ums and repeats gone, and "Show what I said" puts the exact ones back.
enum CleanWords {
    enum Kind: String, CaseIterable {
        case plain, clean
        var name: String { self == .clean ? "Clean" : "Plain" }
        var hint: String { self == .clean ? "Fillers and repeats gone, shorter" : "Exactly what you say" }
        var icon: String { self == .clean ? "wand.and.stars" : "text.quote" }
    }
    static let key = "dictation.kind"
    static var kind: Kind { Kind(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .plain }

    /// Seconds a G14 model gets for one part of the words (ClaudeClient), and the whole tidy.
    static let wait: TimeInterval = 15
    static let most: TimeInterval = 20

    struct Tidied {
        var text: String
        /// why the words aren't as tidy as asked, a sentence
        var why: String?
    }

    /// What was said, tidied; never throws.
    static func tidy(_ words: String, folder: URL) async -> Tidied {
        if EnginesDemo.active {
            try? await Task.sleep(for: .milliseconds(700))
            return Tidied(text: EnginesDemo.tidied, why: nil)
        }
        BackendClaude.install()
        do {
            let until = Date().addingTimeInterval(most)
            let started = try await call("dictationClean", [("text", .string(words))], folder)
            guard let job = started["job"] else { return simple(words, "The words couldn't be tidied.") }
            while Date() < until {
                try await Task.sleep(for: .milliseconds(300))
                let v = try await call("claudeJob", [("job", job)], folder)
                guard v["done"]?.bool == true else { continue }
                guard let text = v["value"]?["text"]?.string, !text.isEmpty else { return simple(words, v["error"]?.string ?? "The words couldn't be tidied.") }
                let why = v["value"]?["why"]?.string
                let byRules = v["value"]?["by"]?.string == "rules"
                return Tidied(text: text, why: byRules ? why.map(onlyRules) : why)
            }
            return simple(words, "Tidying took too long.")
        } catch let e as SharedBackend.Failure where e.description.hasPrefix("unknown command") {
            // (the built core in this app is older than nexus's cleanwords.rs)
            return Tidied(text: words, why: "This version of the app can't tidy words yet, so they are as you said them.")
        } catch {
            return simple(words, (error as? SharedBackend.Failure)?.description ?? "The words couldn't be tidied.")
        }
    }

    private static func simple(_ words: String, _ why: String) -> Tidied { Tidied(text: DictatedWords.rules(words), why: onlyRules(why)) }
    private static func onlyRules(_ why: String) -> String { "\(why) Only ums and repeats were taken out." }

    private static func call(_ cmd: String, _ args: [(String, JSONValue)], _ folder: URL) async throws -> JSONValue {
        try await Task.detached(priority: .userInitiated) { try SharedBackend.shared.call(cmd, args, folder: folder) }.value
    }
}

/// One field's microphone: listens, writes what it hears after what the field had, and in Clean tidies it at the end.
@MainActor
@Observable
final class Dictation {
    private(set) var listening = false
    private(set) var tidying = false
    /// why the last words aren't as tidy as asked
    private(set) var note: String?
    /// the last words exactly as said, and what stands in the field for them
    private var said: String?
    private var tidied: String?

    @ObservationIgnored private var listener: Listener?
    @ObservationIgnored private var field: Binding<String>?
    @ObservationIgnored private var before = ""
    @ObservationIgnored private var heard = ""
    /// one tidy's number: a newer one, or leaving, drops its answer
    @ObservationIgnored private var turn = 0

    init() { _ = Self.fresh }
    /// (the UI check starts on Plain: the simulator keeps what an earlier test picked)
    private static let fresh: Void = { if EnginesDemo.active { UserDefaults.standard.removeObject(forKey: CleanWords.key) } }()

    /// Starts listening into `field`, or stops. nil, or why it can't start.
    func toggle(_ field: Binding<String>, folder: URL) async -> String? {
        if listening { await finish(folder); return nil }
        forget()
        if !EnginesDemo.active, let why = await Listener.ask() { return why }
        before = field.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)
        heard = ""
        self.field = field
        if EnginesDemo.active {
            put(EnginesDemo.said)
        } else {
            let l = Listener()
            l.onPartial = { [weak self] t in self?.put(t) }
            if let why = l.start() { return why }
            listener = l
        }
        listening = true
        return nil
    }

    private func put(_ words: String) {
        heard = words
        field?.wrappedValue = before.isEmpty ? words : before + " " + words
    }

    private func finish(_ folder: URL) async {
        listening = false
        let last = await listener?.stop() ?? ""
        listener = nil
        if !last.isEmpty { put(last) }
        let words = heard.trimmingCharacters(in: .whitespacesAndNewlines)
        guard CleanWords.kind == .clean, !words.isEmpty else { return }
        // (words for the Wallet are never sent to be tidied)
        guard WalletCatch.read(field?.wrappedValue ?? words) == .no, WalletCatch.read(words) == .no else { return }
        turn += 1
        let mine = turn
        tidying = true
        let r = await CleanWords.tidy(words, folder: folder)
        guard mine == turn else { return }
        tidying = false
        // (words he changed or sent meanwhile stay as he has them)
        guard swap(words, for: r.text) else { return }
        note = r.why
        if r.text != words { said = words; tidied = r.text }
    }

    /// Puts `new` where `old` stands last in the field; false when it isn't there any more.
    private func swap(_ old: String, for new: String) -> Bool {
        guard let field else { return false }
        var text = field.wrappedValue
        guard let at = text.range(of: old, options: .backwards) else { return false }
        text.replaceSubrange(at, with: new)
        field.wrappedValue = text
        return true
    }

    /// Whether the field still holds tidied words that can go back to what was said.
    func canShowSaid(in text: String) -> Bool { tidied.map { text.contains($0) } ?? false }
    func showSaid() {
        guard let said, let tidied else { return }
        _ = swap(tidied, for: said)
        forget()
    }

    /// The field goes, or its words are sent: the microphone stops and what is in the field stays.
    func leave() {
        if listening { listener?.cancel() }
        listener = nil
        listening = false
        forget()
    }

    private func forget() {
        turn += 1
        tidying = false
        note = nil
        said = nil
        tidied = nil
    }
}

/// The microphone's button: a tap starts and stops, a hold picks Clean or Plain. Its look is the caller's button style.
struct DictationMic: View {
    let title: String
    let icon: String
    let action: () -> Void

    var body: some View {
        Menu { DictationKinds() } label: { Label(title, systemImage: icon) } primaryAction: { action() }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .accessibilityHint("Hold to choose clean or plain words")
    }
}

/// Clean or Plain, the one in use ticked.
private struct DictationKinds: View {
    @AppStorage(CleanWords.key) private var kind = CleanWords.Kind.plain.rawValue

    var body: some View {
        Picker("Dictation", selection: $kind) {
            ForEach(CleanWords.Kind.allCases, id: \.rawValue) { k in
                Label { Text(k.name); Text(k.hint) } icon: { Image(systemName: k.icon) }.tag(k.rawValue)
            }
        }
        .pickerStyle(.inline)
    }
}

/// The line under a microphone: which kind it is on (a menu), the tidy while it works, why it couldn't, and the way back to the exact words.
struct DictationLine: View {
    let dictation: Dictation
    /// what the field has now
    let text: String
    @AppStorage(CleanWords.key) private var kind = CleanWords.Kind.plain.rawValue

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 14) {
                Menu { DictationKinds() } label: {
                    HStack(spacing: 4) {
                        Text("\((CleanWords.Kind(rawValue: kind) ?? .plain).name) words")
                        Image(systemName: "chevron.down").imageScale(.small)
                    }
                    .contentShape(Rectangle())
                }
                .accessibilityIdentifier("dictation-kind")
                if dictation.tidying {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("Tidying…").foregroundStyle(Kit.muted)
                    }
                }
                if dictation.canShowSaid(in: text) {
                    Button("Show what I said") { dictation.showSaid() }
                        .buttonStyle(.borderless)
                        .accessibilityIdentifier("dictation-said")
                }
            }
            if let note = dictation.note {
                Text(note).foregroundStyle(Kit.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("dictation-note")
            }
        }
        .font(.nx(.footnote))
        // (or the List makes the whole row the menu's button, and VoiceOver presses its empty middle)
        .accessibilityElement(children: .contain)
    }
}
