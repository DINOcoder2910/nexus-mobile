import SwiftUI
import NexusCore

/// Update what's covered, the laptop's full panel (UnitsUpdate.tsx, Dec 5 2026): every unit of the subject at once, Not yet, Partly
/// or Done, each theme by its name with All done in one press, and the units your class recordings covered that are still Not yet
/// offered as partly covered, with the day of the class (`studyCoveredInClass`, asked again while the bank's words are first read).
/// Save writes only the units you changed, each one line of study/units.yaml (`studyUnitsSet`; one `studyUnitStatus` each from an
/// older shared library), with Undo. Ask Claude from my notes hands the subject to Claude, who proposes each change for you to check.
struct UnitsUpdateSheet: View {
    let study: StudyLibrary.Study
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var draft: [String: String] = [:]
    /// the units the class recordings covered: code and the class's day
    @State private var fromClass: [(code: String, day: String)] = []
    @State private var saving = false

    private static let statuses: [(String, String)] = [("not-yet", "Not yet"), ("partial", "Partly"), ("done", "Done")]

    private func was(_ code: String) -> String { (study.units ?? []).first { $0.code == code }?.status ?? "not-yet" }
    private func now(_ code: String) -> String { draft[code] ?? was(code) }
    private func set(_ code: String, _ to: String) { if was(code) == to { draft[code] = nil } else { draft[code] = to } }
    private var rel: String { StudyFolder.studyPath(study.workstream) + "/units.yaml" }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Set each unit, then Save: only the ones you change are written, and Undo puts them back.")
                        .font(.nx(.footnote)).foregroundStyle(.secondary)
                }
                let offer = fromClass.filter { now($0.code) == "not-yet" }
                if !offer.isEmpty {
                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            Label(classLine(offer), systemImage: "mic").font(.nx(.callout))
                            Button(offer.count == 1 ? "Mark it partly" : "Mark them partly") { offer.forEach { set($0.code, "partial") } }
                                .buttonStyle(.bordered)
                                .accessibilityIdentifier("units-update-classes-go")
                        }
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("units-update-classes")
                    }
                }
                ForEach(study.themes) { t in
                    Section {
                        ForEach(t.units) { u in row(u) }
                    } header: {
                        HStack(alignment: .firstTextBaseline) {
                            let name = t.name
                            VStack(alignment: .leading, spacing: 1) {
                                Text(name.main).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink).textCase(nil)
                                if let sub = name.sub { Text(sub).font(.nx(.caption)).textCase(nil) }
                            }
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
                // Claude reads your notes, class recordings and marked work for this subject and proposes what's covered
                ToolbarItem(placement: .bottomBar) {
                    Button { askClaude() } label: { Label("Ask Claude from my notes", systemImage: "sparkles").labelStyle(.titleAndIcon) }
                        .accessibilityIdentifier("units-update-claude")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(draft.isEmpty ? "Done" : "Save \(draft.count) change\(draft.count == 1 ? "" : "s")") { save() }
                        .disabled(saving)
                        .accessibilityIdentifier("units-update-save")
                }
            }
            .task { await loadClasses() }
        }
    }

    private func classLine(_ offer: [(code: String, day: String)]) -> String {
        var parts: [String] = []
        for c in offer { parts.append(c.day.isEmpty ? c.code : "\(c.code) (\(DayWords.day(c.day)))") }
        let list: String
        if parts.count > 1 { list = parts.dropLast().joined(separator: ", ") + " and " + (parts.last ?? "") } else { list = parts.first ?? "" }
        return "Your classes covered \(list), still Not yet."
    }

    private func row(_ u: StudyUnits.Unit) -> some View {
        HStack(spacing: 8) {
            Text(u.code).font(.nx(.callout)).foregroundStyle(.secondary).frame(width: 54, alignment: .leading)
            Text(u.title).font(.nx(.callout)).lineLimit(2)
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

    /// The units the last month's class recordings covered (nothing when the shared library is older than this); while the bank's
    /// words are still being read, asked again every 2 seconds (at most 15 times), as on the laptop.
    private func loadClasses() async {
        let folder = store.folder, id = study.id
        for _ in 0..<16 {
            let v = try? await Task.detached(priority: .utility) { try SharedBackend.shared.call("studyCoveredInClass", [("id", .string(id))], folder: folder) }.value
            guard let v else { return }
            var got: [(code: String, day: String)] = []
            for u in v["units"]?.array ?? [] {
                if let code = u["code"]?.string { got.append((code: code, day: u["day"]?.string ?? "")) }
            }
            fromClass = got
            if v["building"]?.bool != true { return }
            try? await Task.sleep(for: .seconds(2))
            if Task.isCancelled { return }
        }
    }

    private func save() {
        guard !draft.isEmpty else { dismiss(); return }
        saving = true
        let url = store.folder.appendingPathComponent(rel)
        let before = (try? FolderAccess.read(url)) ?? ""
        let changes = draft.sorted(by: { $0.key < $1.key })
        var set: [(String, JSONValue)] = []
        for (code, to) in changes { set.append((code, .string(to))) }
        var done = 0
        do {
            _ = try SharedBackend.shared.call("studyUnitsSet", [("id", .string(study.id)), ("set", .object(set))], folder: store.folder)
            done = changes.count
        } catch {
            // an older shared library has no studyUnitsSet: one unit at a time
            for (code, to) in changes {
                do {
                    _ = try SharedBackend.shared.call("studyUnitStatus", [("id", .string(study.id)), ("code", .string(code)), ("status", .string(to))], folder: store.folder)
                    done += 1
                } catch {
                    store.toast = .init(message: (error as? SharedBackend.Failure)?.description ?? error.localizedDescription)
                }
            }
        }
        store.didWrite()
        StudyLibrary.shared.load(store)
        if done > 0 {
            let message = "\(done) unit\(done == 1 ? "" : "s") updated in study/units.yaml"
            let after = (try? FolderAccess.read(url)) ?? ""
            if !before.isEmpty && before != after {
                store.toast = .init(message: message, change: Change(file: rel, before: before, after: after, message: message))
            } else {
                store.toast = .init(message: message)
            }
        }
        dismiss()
    }

    /// Claude reads the subject's notes, class recordings and marked practice and proposes each unit that moved (one line at a time),
    /// as the laptop's button does; the changes come as cards to accept in the conversation.
    private func askClaude() {
        let name = study.workstream.name
        let prompt = "Update what's covered in \(name): read my notebooks, class recordings and marked practice for it from the last weeks, then change the status of each unit in \(rel) that has moved (not-yet, partial or done), one line at a time and nothing else. List what you changed and why."
        dismiss()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))
            ClaudeChatSession.ask("Update what's covered in \(name)", prompt: prompt, looking: "Study")
        }
    }
}
