import NexusCore
import PDFKit
import SwiftUI
import UIKit

/// Straighten and clean scans, and the archive copy (PDF/A), in Nexus PDF's All tools (Dec 23 2026): the laptop's clean.ts and pdfa.ts
/// run as they are in PdfEngine's page (tools/pdfedit/engine-scans.js), with PDFKit drawing the pages. The PDF crosses once, in
/// pieces, and stays there while it is worked on; one page at a time is drawn, so a long scan fits an iPhone's memory.
@MainActor
enum PdfHeld {
    /// a multiple of three bytes, so each piece is whole base64
    private static let piece = 3 * 1024 * 1024

    static func hold(_ data: Data) async throws {
        var at = 0
        repeat {
            let end = min(at + piece, data.count)
            let part = data.subdata(in: (data.startIndex + at)..<(data.startIndex + end)).base64EncodedString()
            _ = try await PdfEngine.shared.call("hold", [part, at == 0])
            at = end
        } while at < data.count
        _ = try await PdfEngine.shared.call("holdDone", [])
    }

    /// what the job made
    static func take() async throws -> Data {
        var out = Data()
        while true {
            let r = try await PdfEngine.shared.call("madePart", [out.count])
            guard let s = r["data"] as? String, let d = Data(base64Encoded: s) else { throw PdfEngine.Failure(message: "Nexus couldn’t read the new PDF.") }
            if d.isEmpty { return out }
            out.append(d)
        }
    }

    static func letGo() { Task { @MainActor in _ = try? await PdfEngine.shared.call("letGo", []) } }

    /// a job on the PDF held; handed over again first when WebKit has ended the page that held it
    static func job(_ data: Data, _ fn: String, _ args: [Any], within seconds: Double = 60) async throws -> [String: Any] {
        do { return try await PdfEngine.shared.call(fn, args, within: seconds) } catch {
            guard error.localizedDescription.contains("nothing is held") else { throw error }
            try await hold(data)
            return try await PdfEngine.shared.call(fn, args, within: seconds)
        }
    }

    static func picture(_ r: [String: Any]) -> UIImage? {
        (r["jpeg"] as? String).flatMap { Data(base64Encoded: $0) }.flatMap { UIImage(data: $0) }
    }

    /// "2, 3 and 7", "1, 2, 3, 4, 5 and 9 more"
    static func list(_ ps: [Int]) -> String {
        if ps.count > 6 { return ps.prefix(5).map(String.init).joined(separator: ", ") + " and \(ps.count - 5) more" }
        guard let last = ps.last else { return "" }
        return ps.count == 1 ? String(last) : ps.dropLast().map(String.init).joined(separator: ", ") + " and \(last)"
    }
}

/// What a long job is doing: its words, a bar when it counts, and Stop when it can.
struct PdfTProgress: View {
    let text: String
    var part: Double?
    var stop: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                if part == nil { ProgressView() }
                Text(text).font(.nx(.callout)).foregroundStyle(Kit.muted).accessibilityIdentifier("pdf-all-busy")
                Spacer(minLength: 0)
                if let stop { Button("Stop", action: stop).softButton().accessibilityIdentifier("pdf-clean-stop") }
            }
            if let part { ProgressView(value: part).tint(Theme.accent) }
            if stop != nil { Text("Pages done so far are kept if you stop.").font(.nx(.footnote)).foregroundStyle(Kit.muted) }
        }
        .accessibilityElement(children: .contain)
    }
}

struct PdfTClean: View {
    let tab: PdfTab
    @AppStorage("pdfClean.straighten") private var straighten = true
    @AppStorage("pdfClean.whiten") private var whiten = true
    @AppStorage("pdfClean.specks") private var specks = true
    @AppStorage("pdfClean.trim") private var trim = false
    @AppStorage("pdfClean.read") private var read = true

    enum Which: String, CaseIterable, Identifiable {
        case all, this, some
        var id: String { rawValue }
        var title: String { self == .all ? "All scans" : self == .this ? "This page" : "Some" }
    }
    struct Page { let scan: Bool; let dpi: Double }

    @State private var data: Data?
    @State private var pages: [Page] = []
    @State private var which: Which = .all
    @State private var some = ""
    @State private var before: UIImage?
    @State private var beforePage: Int?
    @State private var after: UIImage?
    @State private var angle = 0.0
    @State private var showAfter = true
    @State private var doing: String?
    @State private var part: Double?
    @State private var canStop = false
    @State private var result: String?
    @State private var failed: String?

    private var scans: [Int] { pages.indices.filter { pages[$0].scan } }
    private var asked: [Int] {
        switch which {
        case .all: return scans
        case .this: return [tab.page]
        case .some: return PdfPageRange.pages(some, count: pages.count)
        }
    }
    private var todo: [Int] { asked.filter { pages.indices.contains($0) && pages[$0].scan } }
    private var others: Int { (which == .all ? pages.count : asked.count) - todo.count }
    /// the page in view when it is one of them, else the first that is
    private var shown: Int? { todo.contains(tab.page) ? tab.page : todo.first }
    private var any: Bool { straighten || whiten || specks || trim }
    private var options: [String: Any] { ["straighten": straighten, "whiten": whiten, "specks": specks, "trim": trim] }
    private var previewKey: String { "\(shown ?? -1) \(straighten) \(whiten) \(specks) \(trim) \(doing == nil) \(data == nil)" }

    var body: some View {
        Form {
            if let doing {
                Section { PdfTProgress(text: doing, part: part, stop: canStop ? { stop() } : nil) }
            } else if let result {
                Section { PdfTResult(text: result) }
            } else if let failed {
                Section { PdfTResult(text: failed, bad: true) }
            } else if data == nil {
                Section { PdfTBusy(text: "Looking for scans…") }
            } else if scans.isEmpty {
                Section { Text("There are no scans in this PDF: its pages have real words on them, which are clean already.").font(.nx(.callout)).accessibilityIdentifier("pdf-clean-none") }
            } else {
                previewSection
                choices
                Section {
                    Button(todo.count > 1 ? "Clean \(todo.count) pages" : "Clean it") { run() }
                        .disabled(todo.isEmpty || !any)
                        .accessibilityIdentifier("pdf-all-run")
                } footer: {
                    Text(countWords).accessibilityIdentifier("pdf-clean-count")
                }
            }
        }
        .task { await look() }
        .task(id: previewKey) { await preview() }
        .onDisappear { if doing == nil { PdfHeld.letGo() } }
    }

    private var countWords: String {
        let n = todo.count == 1 ? "One scan" : "\(todo.count) scans"
        guard others > 0 else { return n }
        return n + (others == 1 ? "; one ordinary page is left alone" : "; \(others) ordinary pages are left alone")
    }

    // MARK: before and after

    @ViewBuilder private var previewSection: some View {
        Section {
            if shown == nil {
                Text(which == .this ? "This page isn’t a scan, so it is left alone." : "None of these pages is a scan.").font(.nx(.callout)).foregroundStyle(Kit.muted)
            } else if Device.isPhone {
                // one at a time, as big as the phone allows
                VStack(spacing: 10) {
                    Picker("Shown", selection: $showAfter) {
                        Text("Before").tag(false)
                        Text("After").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("pdf-clean-shown")
                    if showAfter { shot(after, afterWords, "pdf-clean-after") } else { shot(before, beforeWords, "pdf-clean-before") }
                }
            } else {
                HStack(alignment: .top, spacing: 16) {
                    shot(before, beforeWords, "pdf-clean-before")
                    shot(after, afterWords, "pdf-clean-after")
                }
            }
        }
    }

    private var beforeWords: String { "Page \((shown ?? 0) + 1) before" }
    private var afterWords: String { angle == 0 ? "After" : "After, turned \(String(format: "%.1f", abs(angle)))°" }

    private func shot(_ img: UIImage?, _ words: String, _ id: String) -> some View {
        VStack(spacing: 6) {
            ZStack {
                if let img {
                    Image(uiImage: img).resizable().scaledToFit().overlay(Rectangle().stroke(Kit.line))
                        .accessibilityLabel(words)
                        .accessibilityIdentifier(id)
                } else { ProgressView() }
            }
            .frame(maxWidth: .infinity)
            .frame(height: Device.isPhone ? 300 : 340)
            Text(words).font(.nx(.footnote)).foregroundStyle(Kit.muted)
        }
    }

    // MARK: what to do

    @ViewBuilder private var choices: some View {
        Section {
            Picker("Which pages", selection: $which) { ForEach(Which.allCases) { Text($0.title).tag($0) } }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("pdf-clean-pages")
            if which == .some {
                TextField("1-3, 5", text: $some).keyboardType(.numbersAndPunctuation).accessibilityLabel("Pages").accessibilityIdentifier("pdf-clean-range")
            }
        }
        Section {
            row("Straighten", "Turns the writing level", $straighten, "straighten")
            row("Whiten the paper", "Shadows and yellowing go; ink, pencil and photos stay", $whiten, "whiten")
            row("Remove specks", "Dust away from the writing; dots by words are kept", $specks, "specks")
            row("Trim dark edges", "The black strip a scanner leaves", $trim, "trim")
        }
        Section { row("Recognise text afterwards", "Reads the clean pages, so they can be searched", $read, "read") }
    }

    private func row(_ title: String, _ line: String, _ on: Binding<Bool>, _ id: String) -> some View {
        Toggle(isOn: on) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(line).font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
        }
        .accessibilityIdentifier("pdf-clean-" + id)
    }

    // MARK: work

    private func look() async {
        guard data == nil, let d = tab.bytes() else { return }
        do {
            try await PdfHeld.hold(d)
            let r = try await PdfHeld.job(d, "scans", [], within: 120)
            pages = (r["pages"] as? [[String: Any]] ?? []).map { Page(scan: $0["scan"] as? Bool ?? false, dpi: ($0["dpi"] as? NSNumber)?.doubleValue ?? 150) }
            data = d
        } catch { failed = error.localizedDescription }
    }

    private func preview() async {
        guard let data, doing == nil, result == nil, let i = shown, pages.indices.contains(i) else { return }
        let dpi = min(150, pages[i].dpi)
        // (switches pressed one after another make one preview)
        try? await Task.sleep(for: .milliseconds(200))
        guard !Task.isCancelled else { return }
        do {
            if beforePage != i {
                before = nil
                after = nil
                beforePage = nil
                let r = try await PdfHeld.job(data, "cleanBefore", [i, dpi])
                guard !Task.isCancelled else { return }
                before = PdfHeld.picture(r)
                beforePage = i
            }
            let r = try await PdfEngine.shared.call("cleanAfter", [dpi, options])
            guard !Task.isCancelled else { return }
            after = PdfHeld.picture(r)
            angle = (r["angle"] as? NSNumber)?.doubleValue ?? 0
        } catch {
            guard !Task.isCancelled else { return }
            // (the page that held it was ended: the next preview hands it over again)
            beforePage = nil
            if !error.localizedDescription.contains("nothing is held") { failed = error.localizedDescription }
        }
    }

    private func stop() {
        PdfEngine.shared.stop()
        canStop = false
        doing = "Stopping after this page…"
    }

    private func run() {
        guard !tab.held({ t in if t === tab { run() } }), let data, !todo.isEmpty, any else { return }
        let list = todo, left = others, o = options, words = read, marks = PdfTMarks.list(tab), revision = tab.revision
        doing = list.count > 1 ? "Cleaning \(list.count) pages…" : "Cleaning it…"
        canStop = list.count > 1
        part = nil
        // the picture shown is let go of too: a phone needs the room
        before = nil
        after = nil
        beforePage = nil
        PdfEngine.shared.onNote = { text, done, of in
            guard canStop || of <= 1 else { return }
            doing = text
            if of > 1 { part = Double(done) / Double(of) }
        }
        Task { @MainActor in
            defer {
                PdfEngine.shared.onNote = nil
                PdfHeld.letGo()
                doing = nil
                part = nil
                canStop = false
            }
            do {
                let r = try await PdfHeld.job(data, "clean", [list, o, words], within: 120 + 60 * Double(list.count))
                let stopped = r["stopped"] as? Bool ?? false
                guard r["made"] as? Bool == true else {
                    result = stopped ? "Stopped: nothing was changed." : "The scans in it can’t be drawn, so they were left as they are."
                    return
                }
                canStop = false
                var out = try await PdfHeld.take()
                let done = ints(r["done"]), turned = ints(r["turned"]).count, again = ints(r["again"]).count, marked = ints(r["marks"])
                var said = (stopped ? "Stopped. " : "") + "Cleaned \(done.count == 1 ? "one page" : "\(done.count) pages")" + (turned > 0 ? ", \(turned) straightened" : "")
                if left > 0 { said += left == 1 ? "; one ordinary page left alone" : "; \(left) ordinary pages left alone" }
                var found = 0
                if words, !stopped {
                    doing = "Reading the words…"
                    let from = out
                    let say: @Sendable (Int, Int) -> Void = { k, n in
                        Task { @MainActor in
                            guard doing != nil else { return }
                            doing = n > 1 ? "Reading page \(k + 1) of \(n)…" : "Reading the words…"
                            if n > 1 { part = Double(k) / Double(n) }
                        }
                    }
                    if let got = try? await Task.detached(operation: { try PdfTWork.readWords(from, pages: done, note: say) }).value {
                        out = got.data
                        found = got.words
                    }
                }
                if found > 0 { said += ". Read \(found) words" } else if again > 0 { said += ". Its words need reading again: Recognise text" } else if words, !stopped { said += ". No new words were read" }
                if !marked.isEmpty { said += ". Check the marks on page \(PdfHeld.list(marked.map { $0 + 1 })): they stay where they were" }
                guard tab.revision == revision else { result = "The PDF was changed while it was being cleaned, so it was left as it is. Clean it again."; return }
                guard PdfTMarks.apply(tab, out, marks, name: "Straighten and clean") else { throw PdfTWork.Failure.write }
                result = said + ". Save keeps it."
            } catch { failed = error.localizedDescription }
        }
    }

    private func ints(_ v: Any?) -> [Int] { (v as? [NSNumber] ?? []).map(\.intValue) }
}

// MARK: the archive copy

struct PdfTArchive: View {
    let tab: PdfTab
    let close: () -> Void
    @State private var doing: String?
    @State private var made: Made?
    @State private var failed: String?

    struct Made {
        var said: String
        /// the copy, when it is beside the PDF and can be opened
        var url: URL?
        var lines: [Line]
    }
    struct Line: Identifiable {
        let id: String
        let icon: String
        let title: String
        let words: String
    }

    var body: some View {
        Form {
            Section {
                Text("A second PDF in PDF/A-2b, the kind schools, courts and libraries keep because it needs nothing outside itself: its fonts are put in, and nothing in it runs or plays. This PDF stays as it is.")
                    .font(.nx(.callout)).foregroundStyle(Kit.muted)
            }
            Section {
                if let doing { PdfTProgress(text: doing) } else {
                    Button("Make the archive copy") { run() }.accessibilityIdentifier("pdf-all-run")
                }
                if let failed { PdfTResult(text: failed, bad: true) }
                if let made {
                    PdfTResult(text: made.said)
                    if let u = made.url {
                        Button("Open it") {
                            close()
                            NexusPdf.shared.open(u, root: tab.root)
                        }
                        .accessibilityIdentifier("pdf-archive-open")
                    }
                }
            }
            if let made, !made.lines.isEmpty {
                Section("What was done to it") {
                    ForEach(made.lines) { l in
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(l.title).font(.nx(.body, .medium))
                                Text(l.words).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                            }
                        } icon: { Image(systemName: l.icon).foregroundStyle(Theme.accent) }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("pdf-archive-" + l.id)
                    }
                }
            }
        }
    }

    private func run() {
        guard let data = tab.bytes() else { return }
        doing = "Making the copy…"
        made = nil
        failed = nil
        PdfEngine.shared.onNote = { text, _, _ in doing = text }
        Task { @MainActor in
            defer {
                PdfEngine.shared.onNote = nil
                PdfHeld.letGo()
                doing = nil
            }
            do {
                try await PdfHeld.hold(data)
                let r = try await PdfHeld.job(data, "archive", [], within: 120 + 10 * Double(max(1, tab.pageCount)))
                if let no = r["no"] as? String { failed = no + ". Nothing was written."; return }
                let out = try await PdfHeld.take()
                let sent = PdfTOut.deliver([(tab.name + " archive.pdf", out)], tab: tab)
                let beside = tab.dataPath != nil && !tab.unsaved && sent.url != nil
                made = Made(said: sent.words, url: beside ? sent.url : nil, lines: Self.lines(r))
            } catch { failed = error.localizedDescription }
        }
    }

    /// the laptop's report of what had to be done
    private static func lines(_ r: [String: Any]) -> [Line] {
        var out: [Line] = [], why: [String] = [], pages: [String: [Int]] = [:]
        for p in r["pictures"] as? [[String: Any]] ?? [] {
            guard let w = p["why"] as? String, let n = (p["page"] as? NSNumber)?.intValue else { continue }
            if pages[w] == nil { why.append(w) }
            pages[w, default: []].append(n)
        }
        for (k, w) in why.enumerated() {
            let ps = pages[w] ?? []
            out.append(Line(id: "picture-\(k)", icon: "photo", title: ps.count == 1 ? "Page \(ps[0]) is a picture now" : "Pages \(PdfHeld.list(ps)) are pictures now",
                            words: upper(w) + ". Its words can still be found and selected."))
        }
        let fonts = r["fonts"] as? [String] ?? []
        if !fonts.isEmpty {
            let names = fonts.prefix(4).joined(separator: ", ") + (fonts.count > 4 ? " and \(fonts.count - 4) more" : "")
            out.append(Line(id: "fonts", icon: "textformat", title: fonts.count == 1 ? "A font was put in" : "\(fonts.count) fonts were put in", words: names + ": a match, letter for letter as wide"))
        }
        let gone = r["out"] as? [String] ?? []
        if !gone.isEmpty { out.append(Line(id: "out", icon: "scissors", title: "Left out of the copy", words: upper(gone.joined(separator: ", ")))) }
        return out
    }

    private static func upper(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }
}
