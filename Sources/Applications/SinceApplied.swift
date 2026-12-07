import SwiftUI
import NexusCore

/// "Since you applied" on a deferred or waitlisted school's Result card (Dec 7 2026; the laptop's AppsOffers.tsx `SinceApplied`,
/// backend appsince.rs): what's new since he applied there, from his grades, finals papers, side projects and the grade forecast,
/// the facts for the letter of continued interest he writes himself. Keep as a note writes `Since I applied.md` in the school's
/// folder with an empty My letter section (kept again, only the facts change); Open edits it here. The facts come from the shared
/// backend: a core older than the laptop's has no `appsSince`, so nothing shows until the core is rebuilt (NexusCore `AppsSince`).
struct SinceAppliedPart: View {
    let school: School
    @Environment(NexusStore.self) private var store
    @State private var facts: AppsSince.Facts?
    /// bumped after Keep or a save, to read the facts again
    @State private var turn = 0
    @State private var keeping = false
    /// the note's text while it is open, and its path
    @State private var editing: String?
    @State private var editingPath = ""

    var body: some View {
        // always one view here, so the loader runs (an empty Group would have nothing to attach it to)
        VStack(alignment: .leading, spacing: 10) {
            if let f = facts {
                Divider()
                card(f)
            } else {
                Color.clear.frame(height: 0)
            }
        }
        .task(id: "\(school.id)|\(turn)|\(store.snapshot.loadedAt.timeIntervalSince1970)") { await load() }
        .sheet(isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })) {
            let base = editing ?? ""
            let path = editingPath
            NotesEditor(title: AppsSince.note, text: base) { new in
                let note = store.writeText(path, new, base: base, message: "Saved: \(AppsSince.note)")
                turn += 1
                return note
            }
        }
    }

    private func card(_ f: AppsSince.Facts) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Since you applied").font(.nx(.subheadline, .semibold))
                Text(sinceLine(f)).font(.nx(.caption)).foregroundStyle(.secondary)
            }
            if f.empty {
                Text("Nothing new in your grades, finals, projects or forecast since then yet.")
                    .font(.nx(.caption)).foregroundStyle(.secondary)
                    .accessibilityIdentifier("school-since-empty")
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 12, alignment: .top)], alignment: .leading, spacing: 12) {
                    ForEach(f.blocks) { b in block(b) }
                }
            }
            if !f.letter.isEmpty {
                Text(letterLine(f.letter)).font(.nx(.caption)).foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                Button { keep() } label: {
                    Label(f.note == nil ? "Keep as a note" : "Update the note", systemImage: "square.and.pencil")
                }
                .font(.nx(.subheadline))
                .buttonStyle(.bordered)
                .disabled(keeping || store.snapshot.readOnlyReason != nil)
                .accessibilityIdentifier("school-since-keep")
                if let path = f.note, let name = f.noteName {
                    Button("Open \(name)") { open(path) }
                        .font(.nx(.subheadline))
                        .accessibilityIdentifier("school-since-open")
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("school-since")
    }

    private func block(_ b: AppsSince.Block) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(b.label.uppercased()).font(.nx(.caption2, .semibold)).foregroundStyle(.secondary)
            ForEach(b.lines) { l in
                lineText(l).font(.nx(.caption)).fixedSize(horizontal: false, vertical: true)
            }
            if b.more > 0 {
                Text("and \(b.more) more").font(.nx(.caption)).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("school-since-\(b.id)")
    }

    private func lineText(_ l: AppsSince.Line) -> Text {
        let head: Text = Text(l.head).bold()
        let words: Text = Text(" \(l.words)")
        let faint: Text = Text(l.faint).foregroundColor(.secondary)
        return head + words + faint
    }

    private func sinceLine(_ f: AppsSince.Facts) -> String {
        let day: String = f.since.isEmpty ? "" : "from \(Days.label(f.since)): "
        return "\(day)the facts for your letter of continued interest, which you write yourself"
    }

    private func letterLine(_ letter: String) -> String {
        let n: Int = letter.split(whereSeparator: { $0.isWhitespace }).count
        return "Your letter: \(n) word\(n == 1 ? "" : "s") under My letter"
    }

    private func load() async {
        let folder = store.folder
        let id = school.id
        let v: JSONValue? = await Task.detached(priority: .utility) { () -> JSONValue? in
            try? SharedBackend.shared.call("appsSince", [("id", .string(id))], folder: folder)
        }.value
        facts = v.map { AppsSince.read($0) }
    }

    /// Keep as a note (or bring it up to date): through the laptop's backend, his letter left as it was
    private func keep() {
        let folder = store.folder
        let id = school.id
        let fallback = school.folder + "/" + AppsSince.note
        keeping = true
        Task {
            do {
                let v = try await Task.detached(priority: .userInitiated) { () throws -> JSONValue in
                    try SharedBackend.shared.call("appsSinceKeep", [("id", .string(id))], folder: folder)
                }.value
                let path: String = v["path"]?.string ?? fallback
                let made: Bool = v["made"]?.bool ?? false
                store.reload()
                store.didWrite(touched: [path])
                store.toast = .init(message: AppsSince.keptWords(path: path, made: made))
                turn += 1
            } catch {
                store.problem = (error as? SharedBackend.Failure)?.description ?? error.localizedDescription
            }
            keeping = false
        }
    }

    /// the note, to write the letter in
    private func open(_ path: String) {
        editingPath = path
        editing = DataFolder.text(store.folder, path) ?? ""
    }
}
