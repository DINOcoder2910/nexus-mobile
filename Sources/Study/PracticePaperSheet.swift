import SwiftUI
import NexusCore

/// The question bank's Practice paper, as the laptop's `PracticePaper.tsx` has it: Claude writes an original paper on the units
/// picked (none: every unit covered so far), at the subject's level, with its markscheme; both are saved as PDFs labelled as
/// Claude's in the sheets folder's "Practice from Claude" and show under Papers like any other (bank.rs `bankPracticePaper`, run
/// here on the laptop's own backend). The writing goes on if the sheet is closed; a toast says when it is done.
struct PracticePaperSheet: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let workstreamId: String
    let units: [(code: String, title: String)]
    @State private var picked: Set<String> = []
    @State private var marks = 40
    @State private var busy = false
    @State private var problem: String?
    static let marksChoices = [20, 40, 60]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Claude writes an original paper with its markscheme, at this subject's level. Both go under Papers, labelled as Claude's, so check its answers.")
                        .font(.nx(.callout)).foregroundStyle(.secondary)
                        .accessibilityIdentifier("practice-lede")
                }
                Section {
                    Picker("Marks", selection: $marks) { ForEach(Self.marksChoices, id: \.self) { Text("\($0)").tag($0) } }
                        .pickerStyle(.segmented)
                        .accessibilityIdentifier("practice-marks")
                } header: { Text("Marks") }
                Section {
                    ForEach(units, id: \.code) { u in
                        Button {
                            if picked.contains(u.code) { picked.remove(u.code) } else { picked.insert(u.code) }
                        } label: {
                            HStack {
                                Text(u.code).font(.nx(.callout, .semibold)).monospacedDigit()
                                Text(u.title).font(.nx(.callout)).foregroundStyle(.primary)
                                Spacer()
                                if picked.contains(u.code) { Image(systemName: "checkmark").foregroundStyle(Theme.accent) }
                            }
                        }
                        .accessibilityIdentifier("practice-unit-\(u.code)")
                    }
                } header: {
                    Text(picked.isEmpty ? "Units: every unit covered so far" : "Units: \(picked.count) picked")
                }
                .accessibilityIdentifier("practice-units")
                if let problem {
                    Section { Label(problem, systemImage: "exclamationmark.triangle").font(.nx(.callout)).foregroundStyle(Theme.late) }
                }
            }
            .navigationTitle("Practice paper")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.accessibilityIdentifier("practice-cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(busy ? "Writing…" : "Write it") { write() }
                        .disabled(busy || !store.snapshot.isDataFolder)
                        .accessibilityIdentifier("practice-write")
                }
            }
        }
    }

    private func write() {
        busy = true
        problem = nil
        BackendClaude.install()
        let folder = store.folder, id = workstreamId, marks = marks
        let units = self.units.map(\.code).filter(picked.contains)
        let store = store
        store.toast = .init(message: "Claude is writing a \(marks)-mark practice paper and its markscheme. It shows under Papers when it's done.")
        dismiss()
        Task.detached(priority: .userInitiated) {
            let got: Result<JSONValue, Error>
            do {
                got = .success(try await SharedBackend.shared.job("bankPracticePaper", [("id", .string(id)), ("units", .array(units.map { .string($0) })), ("marks", .number(Double(marks)))], folder: folder))
            } catch { got = .failure(error) }
            await MainActor.run {
                switch got {
                case .success(let v):
                    store.didWrite()
                    BankLibrary.shared.refresh(id, store: store)
                    store.toast = .init(message: "\(v["title"]?.string ?? "Your practice paper") written, with its markscheme: it's under Papers. Claude wrote it, so check its answers.")
                case .failure(let e):
                    store.toast = .init(message: "Could not write a practice paper: \(e)")
                }
            }
        }
    }
}
