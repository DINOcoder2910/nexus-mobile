import SwiftUI
import NexusCore

/// Add quotes here, as on the laptop's Study › English › Quotes: words looked up in your copy of the book (backend `englishFind`), or
/// Claude finding quotes about a theme, a character or a moment (`englishSuggest`: with no Claude Code here, the backend sends Claude
/// the copy's passages about it). Keep saves one to the bank (`englishQuote`), checked word for word against the copy. A work with no
/// copy yet takes one from a PDF or text file in the subject's folder (`englishText`). The copies are plain files in the data folder
/// (study/english/texts/), so they are on every device; all of this runs on the laptop's own backend, here (SharedBackend).
struct EnglishQuoteFinder: View {
    let workstreamId: String
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var works: [Work] = []
    @State private var books: [String] = []
    @State private var work = ""
    @State private var words = ""
    @State private var ask = ""
    @State private var hits: [Found] = []
    @State private var suggested: [Found] = []
    @State private var dropped = 0
    @State private var kept: Set<String> = []
    @State private var busy: String?
    @State private var note: String?

    struct Work: Identifiable, Equatable { var id: String; var title: String; var words: Int? }
    struct Found: Identifiable, Equatable { var id: String { text }; var text: String; var detail: String; var quote: JSONValue }

    private var current: Work? { works.first { $0.id == work } }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Work", selection: $work) {
                        ForEach(works) { w in Text(w.title).tag(w.id) }
                    }
                    .accessibilityIdentifier("english-finder-work")
                    if let w = current {
                        if let n = w.words {
                            Text("Your copy: \(n.formatted()) words, here and on every device.").font(.nx(.caption)).foregroundStyle(.secondary)
                                .accessibilityIdentifier("english-finder-copy")
                        } else {
                            Text("No copy of \(w.title) yet. Pick the book's PDF or text file in this subject's folder:").font(.nx(.callout)).foregroundStyle(.secondary)
                            if books.isEmpty {
                                Text("There's none in the folder. Add the book's PDF to the subject's files (Files, or Drop), then come back.").font(.nx(.caption)).foregroundStyle(Kit.faint)
                            }
                            ForEach(books, id: \.self) { b in
                                Button { addCopy(b) } label: { Label(b.components(separatedBy: "/").last ?? b, systemImage: "book") }
                                    .disabled(busy != nil)
                            }
                        }
                    }
                }
                if current?.words != nil {
                    Section {
                        HStack {
                            TextField("Words in the book", text: $words)
                                .textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.search)
                                .onSubmit(find)
                                .accessibilityIdentifier("english-finder-words")
                            Button("Find", action: find).disabled(words.trimmingCharacters(in: .whitespaces).count < 3 || busy != nil)
                        }
                        ForEach(hits) { h in row(h) }
                    } header: { Text("Find in your copy") }
                    Section {
                        HStack {
                            TextField("A theme, a character or a moment", text: $ask, axis: .vertical)
                                .accessibilityIdentifier("english-finder-ask")
                            Button("Ask Claude", action: suggest).disabled(ask.trimmingCharacters(in: .whitespaces).isEmpty || busy != nil)
                                .accessibilityIdentifier("english-finder-claude")
                        }
                        ForEach(suggested) { h in row(h) }
                        if dropped > 0 {
                            Text("\(dropped) more Claude gave weren't word for word in your copy, so they were left out.").font(.nx(.caption)).foregroundStyle(Kit.faint)
                        }
                    } header: { Text("Find with Claude") } footer: { Text("Claude reads the parts of your copy about it; every quote it gives is checked word for word against your copy.") }
                }
                if let busy {
                    HStack(spacing: 6) { ProgressView().controlSize(.small); Text(busy).foregroundStyle(.secondary) }
                        .accessibilityIdentifier("english-finder-busy")
                }
                if let note { Text(note).font(.nx(.callout)).foregroundStyle(Theme.late) }
            }
            .navigationTitle("Add quotes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .task { load() }
            .onChange(of: work) { _, _ in hits = []; suggested = []; dropped = 0 }
        }
    }

    private func row(_ h: Found) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(h.text).font(.nx(.body))
                if !h.detail.isEmpty { Text(h.detail).font(.nx(.caption)).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 4)
            if kept.contains(h.text) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent).accessibilityLabel("Kept")
            } else {
                Button("Keep") { keep(h) }.buttonStyle(.bordered).accessibilityIdentifier("english-finder-keep")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("english-finder-found")
    }

    // MARK: the backend

    private func call(_ cmd: String, _ args: [(String, JSONValue)], job: Bool = false) async throws -> JSONValue {
        let folder = store.folder, all = [("id", JSONValue.string(workstreamId))] + args
        return try await Task.detached(priority: .userInitiated) { () async throws -> JSONValue in
            if job { return try await SharedBackend.shared.job(cmd, all, folder: folder) }
            return try SharedBackend.shared.call(cmd, all, folder: folder)
        }.value
    }

    private func load() {
        Task {
            do {
                let v = try await call("english", [])
                works = (v["works"]?.array ?? []).map { w in
                    Work(id: w["id"]?.string ?? "", title: w["title"]?.string ?? "", words: w["text"]?["words"]?.number.map { Int($0) })
                }
                books = (v["books"]?.array ?? []).compactMap(\.string)
                if current == nil { work = works.first?.id ?? "" }
            } catch { note = "\(error)" }
        }
    }

    private func addCopy(_ path: String) {
        busy = "Reading the book…"; note = nil
        Task {
            do {
                _ = try await call("englishText", [("work", .string(work)), ("path", .string(path))])
                store.didWrite(touched: [path])
                load()
            } catch { note = "Couldn't take that file: \(error)" }
            busy = nil
        }
    }

    private func find() {
        let q = words.trimmingCharacters(in: .whitespaces)
        guard q.count >= 3 else { return }
        Task {
            do {
                let v = try await call("englishFind", [("work", .string(work)), ("q", .string(q))])
                hits = (v["hits"]?.array ?? []).map { h in
                    let s = Self.sentence(h["context"]?.string ?? "", from: Int(h["from"]?.number ?? 0), to: Int(h["to"]?.number ?? 0))
                    let place = [h["place"]?["part"]?.string, h["place"]?["page"]?.number.map { "p. \(Int($0))" }].compactMap { $0 }.joined(separator: " · ")
                    return Found(text: s, detail: place, quote: .object([("work", .string(work)), ("text", .string(s))]))
                }
                if hits.isEmpty { note = "\"\(q)\" isn't in your copy." } else { note = nil }
            } catch { note = "\(error)" }
        }
    }

    private func suggest() {
        BackendClaude.install()
        busy = "Claude is reading your copy…"; note = nil; suggested = []; dropped = 0
        let about = ask.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            do {
                let v = try await call("englishSuggest", [("work", .string(work)), ("ask", .string(about))], job: true)
                suggested = (v["quotes"]?.array ?? []).map { q in
                    Found(text: q["text"]?.string ?? "", detail: [q["where"]?.string, q["why"]?.string].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "), quote: q)
                }
                dropped = Int(v["dropped"]?.number ?? 0)
                if suggested.isEmpty { note = "Claude found nothing in your copy for that. Try other words." }
            } catch { note = "\(error)" }
            busy = nil
        }
    }

    private func keep(_ h: Found) {
        Task {
            do {
                _ = try await call("englishQuote", [("quote", h.quote)])
                kept.insert(h.text)
                store.didWrite(touched: [EnglishLibrary.shared.workstream(workstreamId).map { $0.folder + "/" + English.quotes } ?? English.quotes])
                EnglishLibrary.shared.refreshIfChanged(store)
            } catch { note = "Couldn't keep it: \(error)" }
        }
    }

    /// the sentence a found word sits in, cut from the context the backend gave (`from`..`to` is the match, counted in characters)
    static func sentence(_ context: String, from: Int, to: Int) -> String {
        let c = Array(context)
        guard !c.isEmpty else { return context }
        let a = min(max(from, 0), c.count), b = min(max(to, a), c.count)
        var s = a
        while s > 0 && !".!?".contains(c[s - 1]) { s -= 1 }
        var e = b
        while e < c.count && !".!?".contains(c[e]) { e += 1 }
        if e < c.count { e += 1 }
        while e < c.count && "\"”’)".contains(c[e]) { e += 1 }
        return String(c[s..<e]).trimmingCharacters(in: .whitespaces)
    }
}
