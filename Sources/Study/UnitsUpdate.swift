import SwiftUI
import NexusCore

/// Update what's covered (the laptop's UnitsUpdate.tsx, Dec 5 2026): every unit of the subject at once, Not yet, Partly or Done,
/// a theme all done in one press, and the units your class recordings covered that are still Not yet offered as partly covered
/// (`studyCoveredInClass`, when the shared library has it). Save writes only the units you changed, each one line of
/// study/units.yaml (`studyUnitStatus`, the same as a unit's own picker).
struct UnitsUpdateSheet: View {
    let study: StudyLibrary.Study
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var draft: [String: String] = [:]
    @State private var fromClass: [String] = []

    private static let statuses: [(String, String)] = [("not-yet", "Not yet"), ("partial", "Partly"), ("done", "Done")]

    private func was(_ code: String) -> String { (study.units ?? []).first { $0.code == code }?.status ?? "not-yet" }
    private func now(_ code: String) -> String { draft[code] ?? was(code) }
    private func set(_ code: String, _ to: String) { if was(code) == to { draft[code] = nil } else { draft[code] = to } }

    var body: some View {
        NavigationStack {
            List {
                let offer = fromClass.filter { now($0) == "not-yet" }
                if !offer.isEmpty {
                    Section {
                        HStack {
                            Label("Your classes covered \(offer.joined(separator: ", ")), still Not yet.", systemImage: "mic")
                                .font(.nx(.callout))
                            Spacer()
                            Button(offer.count == 1 ? "Mark it partly" : "Mark them partly") { offer.forEach { set($0, "partial") } }
                                .buttonStyle(.bordered)
                                .accessibilityIdentifier("units-update-classes-go")
                        }
                    }
                }
                ForEach(study.themes) { t in
                    Section {
                        ForEach(t.units) { u in row(u) }
                    } header: {
                        HStack {
                            Text(t.code).textCase(nil)
                            Spacer()
                            if t.units.contains(where: { now($0.code) != "done" }) {
                                Button("All done") { t.units.forEach { set($0.code, "done") } }
                                    .font(.nx(.caption)).textCase(nil)
                                    .accessibilityIdentifier("units-update-theme-\(t.code)")
                            }
                        }
                    }
                }
            }
            .navigationTitle("Update what's covered")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.accessibilityIdentifier("units-update-cancel") }
                ToolbarItem(placement: .confirmationAction) {
                    Button(draft.isEmpty ? "Done" : "Save \(draft.count)") { save() }
                        .accessibilityIdentifier("units-update-save")
                }
            }
            .task { loadClasses() }
        }
    }

    private func row(_ u: StudyUnits.Unit) -> some View {
        HStack(spacing: 8) {
            Text(u.code).font(.nx(.callout)).foregroundStyle(.secondary).frame(width: 54, alignment: .leading)
            Text(u.title).font(.nx(.callout)).lineLimit(1)
            Spacer()
            HStack(spacing: 4) {
                ForEach(Self.statuses, id: \.0) { s in
                    let on = now(u.code) == s.0
                    Button(s.1) { set(u.code, s.0) }
                        .buttonStyle(.bordered)
                        .tint(on ? .accentColor : .secondary)
                        .font(.nx(.caption))
                        .accessibilityIdentifier("units-update-\(u.code)-\(s.0)")
                        .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
        // the three buttons keep their own ids (a List row otherwise makes one element of them)
        .accessibilityElement(children: .contain)
        .listRowBackground(draft[u.code] != nil ? Kit.rests : nil)
    }

    /// the units the last month's class recordings covered, still Not yet (nothing when the shared library is older than this)
    private func loadClasses() {
        guard let v = try? SharedBackend.shared.call("studyCoveredInClass", [("id", .string(study.id))], folder: store.folder) else { return }
        fromClass = (v["units"]?.array ?? []).compactMap { $0["code"]?.string }
    }

    private func save() {
        guard !draft.isEmpty else { dismiss(); return }
        var done = 0
        for (code, to) in draft.sorted(by: { $0.key < $1.key }) {
            do {
                _ = try SharedBackend.shared.call("studyUnitStatus", [("id", .string(study.id)), ("code", .string(code)), ("status", .string(to))], folder: store.folder)
                done += 1
            } catch {
                store.toast = .init(message: (error as? SharedBackend.Failure)?.description ?? error.localizedDescription)
            }
        }
        store.didWrite()
        StudyLibrary.shared.load(store)
        if done > 0 { store.toast = .init(message: "\(done) unit\(done == 1 ? "" : "s") updated in study/units.yaml") }
        dismiss()
    }
}
