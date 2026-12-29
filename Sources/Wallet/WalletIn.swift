import PDFKit
import SwiftUI
import Vision
import NexusCore

/// The Wallet from outside its own screens: "add to wallet" in Capture, Say it and Siri, and what another app shares. What comes in is
/// looked at on this device only and sealed at once; nothing of it is written, logged or said back but what kind of thing it is.
@MainActor
enum WalletIn {
    enum Kept {
        /// what went in, and that in words with nothing of it
        case kept([WalletModel.Added], String)
        /// nothing went in, and why
        case failed(String)
    }

    /// A Wallet sheet to open over whatever shows (NexusStore.walletIn)
    struct Sheet: Identifiable {
        let id = UUID()
        var start: WalletAddSheet.Start
    }

    /// Straight in, asking nothing. `said`: his words without "add to wallet". `original`: a picture's own copy stays where it was.
    static func keep(said: String, things: [WalletThing] = [], original: Bool = false) async -> Kept {
        let model = WalletModel.shared
        if model.state == .looking { await model.look() }
        switch model.state {
        case .none, .looking: return .failed("There is no Wallet on this \(Device.name) yet. Open the Wallet in the Brain and make it first. Nothing was kept.")
        case .needsKey: return .failed("This \(Device.name) hasn’t the Wallet’s key yet. Open the Wallet here once first. Nothing was kept.")
        default: break
        }
        guard let (found, extra) = await look(said: said, things: things) else { return .failed("There was nothing in it the Wallet can keep.") }
        // each through the form's own saving: it brings a pass that is there already up to date, and names the pictures
        var added: [WalletModel.Added] = []
        for one in [found] + extra.map({ WalletPasses(kind: $0.kind, forms: [$0], shots: [], note: nil) }) {
            let draft = WalletDraft(found: settled(one))
            let r = await draft.save()
            added += draft.added
            guard case .failed = r else { continue }
            // all of it or none, so trying again adds nothing twice
            for a in added { _ = await model.undo(a) }
            model.problem = nil
            return .failed(draft.problem ?? "The Wallet couldn’t take it.")
        }
        return .kept(added, words(found.forms + extra, new: added.count, original: original))
    }

    /// Nobody looks at the form before this is saved: a time read with doubt is left out (its day stays), and so is an end that can't be.
    private static func settled(_ p: WalletPasses) -> WalletPasses {
        var p = p
        guard p.kind == "pass" else { return p }
        for i in p.forms.indices {
            for n in p.forms[i].unsure { p.forms[i][n] = WalletTimes.day(p.forms[i][n]) ?? "" }
            if p.forms[i].problem != nil { for n in ["end", "zone_end", "boards"] { p.forms[i][n] = "" } }
        }
        return p
    }

    /// What was shared, filled in for him to check and save. nil: nothing the Wallet can keep.
    static func found(said: String, things: [WalletThing]) async -> WalletPasses? {
        guard let (found, extra) = await look(said: said, things: things) else { return nil }
        guard extra.isEmpty else {
            // (the form shows one kind of thing, and words that may hide something can't stand in a pass)
            var f = found
            f.note = [f.note, "The words that came with it aren’t in yet."].compactMap { $0 }.joined(separator: " ")
            return f
        }
        return found
    }

    /// Undo, and what to say when it couldn't be.
    static func takeBack(_ added: [WalletModel.Added]) async -> String? {
        var all = true
        for a in added { all = await WalletModel.shared.undo(a) && all }
        if all { return nil }
        let why = WalletModel.shared.problem ?? "It couldn’t be taken back. It is in the Wallet once you open it."
        WalletModel.shared.problem = nil
        return why
    }

    static func things(_ images: [UIImage]) async -> [WalletThing] {
        await WalletCamera.shots(images).map { WalletThing(name: "Photo", type: "public.jpeg", data: $0.bytes) }
    }

    /// A .pkpass is for the Wallet and nothing else.
    nonisolated static func isPass(name: String, type: String?) -> Bool {
        ["pkpass", "pkpasses"].contains((name as NSString).pathExtension.lowercased()) || type?.hasPrefix("com.apple.pkpass") == true
    }

    // MARK: what it is

    private static func look(said: String, things: [WalletThing]) async -> (WalletPasses, extra: [WalletForm])? {
        let said = said.trimmingCharacters(in: .whitespacesAndNewlines)
        if !things.isEmpty, var pass = await WalletReader.read(things), !pass.forms.isEmpty {
            guard !said.isEmpty else { return (pass, []) }
            let own = WalletGuess.form(said: said)
            // a pass's note shows without his face: words that may hide something are an item of their own
            if own.kind == "note", own["hidden"].isEmpty, pass.forms[0]["note"].isEmpty { pass.forms[0]["note"] = said; return (pass, []) }
            return (pass, [own])
        }
        // (a pass that can't be read shows nothing: it isn't kept as if it did)
        if things.contains(where: { isPass(name: $0.name, type: $0.type) }) { return nil }
        let read = await Task.detached(priority: .userInitiated) { () -> (shots: [WalletShot], seen: [String]) in
            var shots: [WalletShot] = [], seen: [String] = []
            var photos = 0, files = 0
            for t in things {
                guard var s = WalletShot.of(t.data) else { continue }
                if s.type == "application/pdf" {
                    files += 1
                    s.field = files == 1 ? "file" : "file\(files)"
                } else {
                    photos += 1
                    s.field = photos == 1 ? "photo" : "photo\(photos)"
                }
                seen += lines(s)
                shots.append(s)
            }
            return (shots, seen)
        }.value
        if read.shots.isEmpty, said.isEmpty { return nil }
        // (some of what came can't be kept: none of it is, so nothing is thought to be in that isn't)
        if read.shots.count < things.count { return nil }
        let f = WalletGuess.form(said: said, seen: read.seen)
        return (WalletPasses(kind: f.kind, forms: [f], shots: read.shots, note: nil), [])
    }

    /// The words on a picture or a PDF's first pages, read here by the device.
    private nonisolated static func lines(_ s: WalletShot) -> [String] {
        if s.type == "application/pdf" {
            guard let d = PDFDocument(data: s.bytes) else { return [] }
            return (0..<min(3, d.pageCount)).flatMap { (d.page(at: $0)?.string ?? "").split(whereSeparator: \.isNewline).map(String.init) }
        }
        guard let cg = UIImage(data: s.bytes)?.cgImage else { return [] }
        let r = VNRecognizeTextRequest()
        r.recognitionLevel = .accurate
        // (it would "mend" a number or a password)
        r.usesLanguageCorrection = false
        try? VNImageRequestHandler(cgImage: cg).perform([r])
        return (r.results ?? []).compactMap { $0.topCandidates(1).first?.string }
    }

    private static func words(_ forms: [WalletForm], new: Int, original: Bool) -> String {
        let what = forms.count == 1 ? WalletAddSheet.named(forms[0].kind) : "\(forms.count) things"
        var out = new == 0 ? "The Wallet had it already. It is up to date now." : "In the Wallet: \(what)."
        if forms.contains(where: { !$0.unsure.isEmpty }) { out += " Check its day and time there." }
        return out + (original ? " The original picture is still where it was." : "")
    }
}

extension View {
    /// Asked where "wallet" was said and it isn't sure that he meant his Wallet; nothing is kept anywhere before he answers.
    func walletAsk(_ asking: Binding<Bool>, answer: @escaping (_ wallet: Bool) -> Void) -> some View {
        alert("Keep it in the Wallet?", isPresented: asking) {
            Button("Keep it in the Wallet") { answer(true) }
            Button("No, capture it as usual") { answer(false) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Nothing is saved yet. In the Wallet it is locked, and Claude doesn’t see it now.")
        }
    }
    /// The app switcher's picture is covered while this is for the Wallet, as over the Wallet's own screens.
    func walletCovered(_ on: Bool) -> some View { modifier(WalletCovered(on: on)) }
}

private struct WalletCovered: ViewModifier {
    let on: Bool
    @State private var counted = false
    func body(content: Content) -> some View {
        content
            .onChange(of: on, initial: true) { _, now in count(now) }
            .onDisappear { count(false) }
    }
    private func count(_ now: Bool) {
        guard now != counted else { return }
        counted = now
        if now { WalletCover.shared.appeared() } else { WalletCover.shared.disappeared() }
    }
}

extension NexusStore.Toast {
    /// `line` says what kind of thing went in, never what is in it.
    @MainActor static func wallet(_ line: String, _ added: [WalletModel.Added], _ store: NexusStore) -> NexusStore.Toast {
        var t = NexusStore.Toast(message: line)
        // (nothing new to take out where a pass was only brought up to date)
        if added.isEmpty { return t }
        t.action = .init(label: "Undo", testId: "toast-wallet-undo") {
            Task { @MainActor in if let why = await WalletIn.takeBack(added) { store.problem = why } }
        }
        return t
    }
}

extension WalletCatch {
    /// The words for the Wallet out of a line nobody can be asked about; nil: it isn't for the Wallet.
    static func siri(_ text: String) -> String? {
        switch read(text) {
        case .yes(let words): return words
        case .no: return nil
        case .maybe:
            let f = WalletGuess.form(said: text)
            return f.kind != "note" || !f["hidden"].isEmpty ? text : nil
        }
    }
}
