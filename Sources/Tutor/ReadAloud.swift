import UIKit
import SwiftUI
import PDFKit
import AVFoundation
import NexusCore

/// Read aloud (the board redesign's piece 13): a typed block, a PDF page or any text, in the voice chosen in Settings › Tutor (Apple's
/// voices, offline), each sentence in its own language. Other parts of the app call `ReadAloud.shared.read(_:)` (selected text in the
/// writing editor, for one); a bar shows the words as they are said, the current one marked, with a stop button.
@MainActor
@Observable
final class ReadAloud {
    static let shared = ReadAloud()

    var text = ""
    /// The word being said now, in `text` (UTF-16 range).
    var word = NSRange(location: NSNotFound, length: 0)
    var reading = false
    var paused = false
    /// Called with each word's range while reading (a PDF page marks it on the page).
    @ObservationIgnored var onWord: ((NSRange) -> Void)?
    @ObservationIgnored private var parts: [(range: NSRange, utterance: AVSpeechUtterance)] = []
    /// iOS has loaded its speech and its list of voices, which the first reading waits for.
    @ObservationIgnored private var warm = false
    /// Which reading this is: one that was stopped while the voices loaded must not start after all.
    @ObservationIgnored private var turn = 0

    /// Reads `text` aloud, sentence by sentence (each in its language), replacing anything being read.
    func read(_ text: String, onWord: ((NSRange) -> Void)? = nil) {
        stop()
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        self.text = t
        self.onWord = onWord
        reading = true
        paused = false
        turn += 1
        if warm { return start() }
        // the first time, off the main thread: it held the whole app for seconds, with no bar to show for it (a Mac run, Dec 24 2026)
        let mine = turn
        Task {
            await Task.detached(priority: .userInitiated) {
                _ = AVSpeechSynthesizer()
                _ = Voices.voice(Voices.language(of: t))
            }.value
            warm = true
            if reading, turn == mine { start() }
        }
    }

    private func start() {
        let t = text
        let sp = Speaker.shared
        sp.onWord = { [weak self] r, u in self?.said(r, in: u) }
        sp.onFinish = { [weak self] u in
            guard let self, self.parts.last?.utterance === u else { return }
            self.done()
        }
        // one utterance a sentence, so a Spanish sentence is read in the Spanish voice
        let ns = t as NSString
        var out: [(range: NSRange, utterance: AVSpeechUtterance)] = []
        ns.enumerateSubstrings(in: NSRange(location: 0, length: ns.length), options: .bySentences) { s, r, _, _ in
            guard let s, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            out.append((range: r, utterance: Self.utterance(s)))
        }
        if out.isEmpty { out = [(range: NSRange(location: 0, length: ns.length), utterance: Self.utterance(t))] }
        parts = out
        // (paused while the voices loaded: it starts when it is let go on)
        if paused { changed = true; return }
        Audio.prepareForSpeaking()
        for p in out { sp.synth.speak(p.utterance) }
    }

    // MARK: its own voice and speed (picked on the bar; until then the tutor's, Settings › Tutor)

    static func voiceKey(_ lang: String) -> String { lang == "es" ? "readVoiceSpanish" : "readVoiceEnglish" }
    static let rateKey = "readRate"
    static func voice(_ lang: String) -> AVSpeechSynthesisVoice? {
        UserDefaults.standard.string(forKey: voiceKey(lang)).flatMap { AVSpeechSynthesisVoice(identifier: $0) } ?? Voices.voice(lang)
    }
    static var rate: Float {
        let r = UserDefaults.standard.float(forKey: rateKey)
        return r > 0 ? r : Voices.rate
    }
    private static func utterance(_ s: String) -> AVSpeechUtterance {
        let u = AVSpeechUtterance(string: s)
        u.voice = voice(Voices.language(of: s))
        u.rate = rate
        u.postUtteranceDelay = 0.05
        return u
    }

    /// The sentence being said (its place in `parts`).
    private var now: Int { parts.lastIndex { word.location != NSNotFound && $0.range.location <= word.location } ?? 0 }
    /// Its language: the bar offers that one's voices.
    var language: String {
        guard parts.indices.contains(now) else { return "en" }
        return Voices.language(of: parts[now].utterance.speechString)
    }
    /// The voice or the speed changed while it was paused: it goes on from the sentence's start.
    @ObservationIgnored private var changed = false

    func pick(voice id: String) {
        UserDefaults.standard.set(id, forKey: Self.voiceKey(language))
        settingsChanged()
    }
    func pick(rate: Float) {
        UserDefaults.standard.set(rate, forKey: Self.rateKey)
        settingsChanged()
    }
    private func settingsChanged() {
        guard reading else { return }
        if paused { changed = true } else { sayAgain() }
    }
    /// The sentence being said starts again, and the rest after it, in the voice and at the speed picked now.
    private func sayAgain() {
        changed = false
        let from = now
        guard parts.indices.contains(from) else { return }
        // (the new ones are in place before the old ones end, so the old last one's end is nobody's)
        for i in parts.indices.dropFirst(from) { parts[i].utterance = Self.utterance(parts[i].utterance.speechString) }
        Speaker.shared.stop()
        Audio.prepareForSpeaking()
        for p in parts.dropFirst(from) { Speaker.shared.synth.speak(p.utterance) }
    }

    private func said(_ r: NSRange, in u: AVSpeechUtterance) {
        guard let part = parts.first(where: { $0.utterance === u }) else { return }
        word = NSRange(location: part.range.location + r.location, length: r.length)
        onWord?(word)
    }

    private func done() {
        reading = false
        paused = false
        word = NSRange(location: NSNotFound, length: 0)
        onWord?(word)
        onWord = nil
        parts = []
        changed = false
    }

    func pause(_ on: Bool) {
        guard reading else { return }
        paused = on
        // (nothing is being said yet while the voices load: `start` looks at `paused`)
        if !on && changed { sayAgain() } else if !parts.isEmpty { Speaker.shared.pause(on) }
    }

    func stop() {
        guard reading else { return }
        if !parts.isEmpty { Speaker.shared.stop() }
        done()
    }
}

/// The words being read, the current one marked, with pause and stop. The person button opens every voice the device has and a speed
/// slider over it (the laptop's player has the same), kept for next time.
struct ReadAloudBar: View {
    var reader = ReadAloud.shared
    /// The reading ended (the bar over any screen takes itself away, ReadAloudAnywhere.swift).
    var onEnd: () -> Void = {}

    @State private var choosing = false
    @State private var voices: [Voices.Option] = []
    @State private var picked = ""
    @State private var rate = Double(ReadAloud.rate)

    var body: some View {
        bar.onChange(of: reader.reading) { _, on in if !on { choosing = false; onEnd() } }
    }

    private func choose() {
        withAnimation(Kit.snap) { choosing.toggle() }
        guard choosing else { return }
        let lang = reader.language
        rate = Double(ReadAloud.rate)
        Task {
            // (asking for the voices the first time takes a moment)
            let found = await Task.detached(priority: .userInitiated) { Voices.options(lang) }.value
            // the better ones (Premium, Enhanced) first, whatever their accent
            voices = [3, 2, 1].flatMap { rank in found.filter { $0.rank == rank } }
            picked = ReadAloud.voice(lang)?.identifier ?? ""
        }
    }

    private var chooser: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 136), spacing: 8)], spacing: 8) {
                    ForEach(voices) { v in
                        Button { picked = v.id; reader.pick(voice: v.id) } label: {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(v.name).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink).lineLimit(1)
                                Text(v.rank > 1 ? "\(v.accent) · \(v.quality)" : v.accent).font(.nx(.caption)).foregroundStyle(Kit.muted).lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(v.id == picked ? Kit.accentWash : Kit.rests, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(v.name), \(v.accent)")
                        .accessibilityAddTraits(v.id == picked ? .isSelected : [])
                        .accessibilityIdentifier("read-voice")
                    }
                }
            }
            .frame(height: 210)
            HStack(spacing: 12) {
                Image(systemName: "tortoise").foregroundStyle(Kit.muted).accessibilityHidden(true)
                // (taken when it is let go: each change starts the sentence again)
                Slider(value: $rate, in: 0.35...0.65) { Text("Reading speed") } onEditingChanged: { moving in if !moving { reader.pick(rate: Float(rate)) } }
                    .accessibilityIdentifier("read-speed")
                Image(systemName: "hare").foregroundStyle(Kit.muted).accessibilityHidden(true)
            }
        }
        .padding(.top, 4)
    }

    @ViewBuilder private var bar: some View {
        if reader.reading {
            VStack(spacing: 12) {
                if choosing { chooser }
                HStack(spacing: 12) {
                    Image(systemName: "speaker.wave.2.fill").foregroundStyle(.tint)
                    Text(around).lineLimit(2).frame(maxWidth: 520, alignment: .leading)
                    Button { choose() } label: { Image(systemName: choosing ? "person.wave.2.fill" : "person.wave.2").font(.nx(.title3)) }
                        .accessibilityLabel("Voice and speed")
                    Button { reader.pause(!reader.paused) } label: { Image(systemName: reader.paused ? "play.circle.fill" : "pause.circle.fill").font(.nx(.title2)) }
                        .accessibilityLabel(reader.paused ? "Go on reading" : "Pause reading")
                    Button { reader.stop() } label: { Image(systemName: "stop.circle.fill").font(.nx(.title2)) }.accessibilityLabel("Stop reading")
                }
            }
            .frame(maxWidth: 560)
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .shadow(color: .black.opacity(0.1), radius: 8, y: 2)
            // (it stands in the window by itself, outside the app's views and their tint)
            .tint(Theme.accent)
        }
    }

    /// The sentence around the word being said, that word in bold and tinted.
    var around: AttributedString {
        let ns = reader.text as NSString
        guard reader.word.location != NSNotFound, NSMaxRange(reader.word) <= ns.length else { return AttributedString(String(reader.text.prefix(160))) }
        let s = ns.rangeOfComposedCharacterSequences(for: NSRange(location: max(0, reader.word.location - 70), length: 0)).location
        let e = min(ns.length, NSMaxRange(reader.word) + 90)
        var out = AttributedString(ns.substring(with: NSRange(location: s, length: reader.word.location - s)))
        var w = AttributedString(ns.substring(with: reader.word))
        w.font = .body.bold()
        w.foregroundColor = Theme.accent
        out += w
        out += AttributedString(ns.substring(with: NSRange(location: NSMaxRange(reader.word), length: e - NSMaxRange(reader.word))))
        return out
    }
}

private var readBarKey: UInt8 = 0
private var pdfMarkKey: UInt8 = 0

extension BoardController {
    /// The read aloud button: the picked block, or the PDF page in the middle of the screen (worked out when the menu opens).
    func readAloudButton() -> UIButton {
        let menu = UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] done in done(self?.readAloudMenu() ?? []) }])
        return extraButton("speaker.wave.2", "Read aloud", menu: menu)
    }

    private func readAloudMenu() -> [UIMenuElement] {
        var children: [UIMenuElement] = []
        if let id = selected, let it = content.items.first(where: { $0.id == id }), it.type == "text" {
            children.append(UIAction(title: "Read this block", image: UIImage(systemName: "text.bubble")) { [weak self] _ in self?.readBlock(id) })
        }
        if pagePrintout() != nil {
            children.append(UIAction(title: "Read this page", image: UIImage(systemName: "doc.text")) { [weak self] _ in self?.readPage() })
        }
        if ReadAloud.shared.reading {
            children.append(UIAction(title: "Stop reading", image: UIImage(systemName: "stop.circle")) { _ in ReadAloud.shared.stop() })
        }
        if children.isEmpty {
            children.append(UIAction(title: "Pick a text block, or show a PDF page, to read it aloud", attributes: .disabled) { _ in })
        }
        return children
    }

    func readBlock(_ id: String) {
        let md = content.texts[shownKey(id)] ?? ""
        showReadBar()
        ReadAloud.shared.read(md.components(separatedBy: "\n").map { HandwritingIndex.Worker.plain($0) }.joined(separator: "\n"))
    }

    /// The printout and page in the middle of the screen.
    func pagePrintout() -> (PdfPrintout, Int)? {
        let v = visibleBoard, mid = CGPoint(x: v.midX, y: v.midY)
        var best: (PdfPrintout, Int, CGFloat)?
        for p in pdfs.values {
            for (i, f) in p.frames.enumerated() {
                let d = dist(f, mid)
                if best == nil || d < best!.2 { best = (p, i, d) }
            }
        }
        guard let best, best.2 < v.height / 2 else { return nil }
        return (best.0, best.1)
    }

    func readPage() {
        guard let (p, i) = pagePrintout(), let page = p.doc.page(at: i), let text = page.string, !text.isEmpty else {
            tell("This page has no text to read (it may be a scan).", brief: true)
            return
        }
        showReadBar()
        let frame = p.frames[i]
        ReadAloud.shared.read(text) { [weak self] r in self?.markOnPage(page, frame: frame, range: r) }
    }

    /// The word being read, marked on the PDF page.
    private func markOnPage(_ page: PDFPage, frame: CGRect, range: NSRange) {
        let mark: UIView
        if let m = objc_getAssociatedObject(self, &pdfMarkKey) as? UIView { mark = m } else {
            mark = UIView()
            mark.backgroundColor = UIColor.systemYellow.withAlphaComponent(0.35)
            mark.layer.cornerRadius = 2
            mark.isUserInteractionEnabled = false
            objc_setAssociatedObject(self, &pdfMarkKey, mark, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }
        guard range.location != NSNotFound, let sel = page.selection(for: range) else { mark.removeFromSuperview(); return }
        let r = sel.bounds(for: page), box = page.bounds(for: .cropBox)
        guard box.width > 0, box.height > 0, r.width > 0 else { return }
        let x = frame.minX + (r.minX - box.minX) / box.width * frame.width
        let y = frame.minY + (box.maxY - r.maxY) / box.height * frame.height
        let w = r.width / box.width * frame.width, h = r.height / box.height * frame.height
        if mark.superview == nil { world.addSubview(mark) }
        mark.frame = CGRect(x: x + offset.x - 1, y: y + offset.y - 1, width: w + 2, height: h + 2)
        // follow the reading down the page
        let v = visibleBoard
        if y + h > v.maxY - 40 || y < v.minY { glide(toBoard: CGPoint(x: v.minX, y: y - v.height * 0.3)) }
    }

    func showReadBar() {
        if objc_getAssociatedObject(self, &readBarKey) != nil { return }
        let host = UIHostingController(rootView: ReadAloudBar())
        host.view.backgroundColor = .clear
        host.sizingOptions = .intrinsicContentSize
        addChild(host)
        view.addSubview(host.view)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            host.view.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -16),
        ])
        host.didMove(toParent: self)
        objc_setAssociatedObject(self, &readBarKey, host, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }
}
