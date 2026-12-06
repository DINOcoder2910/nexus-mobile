import SwiftUI
import NexusCore

/// File as a sheet (ledger-32; the laptop's sheetIn.ts over backend sheetin.rs): a sheet someone sent by mail (the Spanish teacher's
/// sheet, the maths tutor's weekly set) goes to a class's Upload a sheet, which has Claude read it and propose where it goes in the
/// class's sheets folder, and so its question bank. Nothing is filed until File it there. The class the sender's sheets usually go to
/// comes first (`sheetFrom`: a class whose `people:` names them); the class picked remembers the sender (`sheetFromSet`), as on the
/// laptop. Long-press an attachment in Mail.
struct SheetHandoff: Identifiable {
    let id = UUID()
    var name: String
    var data: Data
    /// who sent it (an address), and where from ("Mail")
    var who: String
    var from: String
    /// the class the backend suggests by the sender, or the one Claude read the mail as being about
    var suggested: String?
}

struct FileAsSheetView: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let handoff: SheetHandoff
    @State private var picked: String?

    /// the classes with Study (a sheets folder and a question bank), the suggested one first
    private var classes: [Workstream] {
        let all: [Workstream] = StudyLibrary.shared.studies.map(\.workstream)
        guard let s = handoff.suggested else { return all }
        return all.filter { $0.id == s } + all.filter { $0.id != s }
    }

    var body: some View {
        if let p = picked {
            UploadSheetView(workstreamId: p, initial: [(name: handoff.name, data: handoff.data)], note: "Sent by \(handoff.who) (\(handoff.from)).")
        } else {
            NavigationStack {
                List {
                    Section {
                        Label(handoff.name, systemImage: "doc.richtext").accessibilityIdentifier("sheetin-file")
                    } footer: {
                        Text("Claude reads it in the class's Upload a sheet and proposes where it goes in its sheets; nothing is filed until you press File it.")
                    }
                    Section("File it in") {
                        ForEach(classes, id: \.id) { w in
                            Button { pick(w.id) } label: {
                                HStack {
                                    Text(w.name).foregroundStyle(Kit.ink)
                                    Spacer()
                                    if w.id == handoff.suggested { Text("Their sheets go here").font(.nx(.caption)).foregroundStyle(Theme.accent) }
                                }
                                .contentShape(Rectangle())
                            }
                            .accessibilityIdentifier("sheetin-class-" + w.id)
                        }
                        if classes.isEmpty { Text("No class has Study yet: add a sheets folder to a class first.").foregroundStyle(.secondary) }
                    }
                }
                .navigationTitle("File as a sheet")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            }
        }
    }

    /// the class remembers the sender (its People), so their next sheet is suggested there; then Upload a sheet takes the file
    private func pick(_ id: String) {
        let who = handoff.who, folder = store.folder
        if !who.isEmpty {
            Task.detached { _ = try? SharedBackend.shared.call("sheetFromSet", [("who", .string(who)), ("subject", .string(id))], folder: folder) }
        }
        picked = id
    }

    /// what the backend suggests for a sender (nil: no class names them)
    static func suggested(_ who: String, folder: URL) async -> String? {
        if who.isEmpty { return nil }
        return await Task.detached { () -> String? in
            (try? SharedBackend.shared.call("sheetFrom", [("who", .string(who))], folder: folder))?["subject"]?.string
        }.value
    }
}
