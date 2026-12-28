import NexusCore
import SwiftUI

// Research's filters and comparison, and Add a school.

// MARK: - filters and compare

struct FiltersSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var filters: Unis.Filters
    @State private var f = Unis.Filters()
    @State private var state = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Type") { toggles(["pub", "pri"], names: Unis.ctrlNames, in: $f.type) }
                Section("Size") { toggles(["small", "medium", "large"], names: Unis.sizeNames, in: $f.size) }
                Section("Tier") { toggles(Unis.tiers + ["none"], names: Unis.tierNames.merging(["none": "No tier"]) { a, _ in a }, in: $f.tier) }
                Section("Admit rate") {
                    HStack { TextField("From %", text: $f.accMin).keyboardType(.decimalPad); Text("to"); TextField("To %", text: $f.accMax).keyboardType(.decimalPad) }
                }
                Section("Programs") {
                    Toggle("Engineering offered", isOn: $f.eng)
                    Toggle("Computer science offered", isOn: $f.cs)
                }
                Section("Ranked within") {
                    TextField("Top… (US News Engineering)", text: $f.rankTop).keyboardType(.numberPad)
                }
                Section("States") {
                    if !f.states.isEmpty { Text(f.states.joined(separator: ", ")) }
                    HStack {
                        TextField("Add a state (CA or California)", text: $state)
                        Button("Add") { if let c = Unis.stateCode(state), !f.states.contains(c) { f.states.append(c) }; state = "" }
                    }
                    if !f.states.isEmpty { Button("Clear states", role: .destructive) { f.states = [] } }
                }
            }
            .navigationTitle("Filters")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Clear all") { f = Unis.Filters() } }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { filters = f; dismiss() } }
            }
            .onAppear { f = filters }
        }
    }

    private func toggles(_ keys: [String], names: [String: String], in set: Binding<[String]>) -> some View {
        ForEach(keys, id: \.self) { k in
            Toggle(names[k] ?? k, isOn: Binding(get: { set.wrappedValue.contains(k) }, set: { on in
                if on { if !set.wrappedValue.contains(k) { set.wrappedValue.append(k) } } else { set.wrappedValue.removeAll { $0 == k } }
            }))
        }
    }
}

/// Up to three schools side by side.
struct CompareSheet: View {
    @Environment(\.dismiss) private var dismiss
    let rows: [UniRow]

    var body: some View {
        let lines: [(String, (UniRow) -> String?)] = [
            ("Tier", { r in Unis.tierOf(r).map { Unis.tierText($0, Unis.levelOf(r)) } }),
            ("Admit rate", { r in Unis.accOf(r).map(pct) }),
            ("Best early rate", { r in Apps.bestEarly(r.s, r.u).map(pct) }),
            ("US News", { r in Unis.rankText(r, "usnNational") }),
            ("US News Engineering", { r in Unis.rankText(r, Unis.anyEng) }),
            ("QS World", { r in Unis.rankText(r, "qs") }),
            ("Where", { r in [r.u?.city, r.u?.st].compactMap { $0 }.joined(separator: ", ") }),
            ("Undergraduates", { r in r.u?.ug.map { $0.formatted() } }),
            ("Net price", { r in r.u?.net.map { "$" + Int($0).formatted() } }),
            ("Graduation", { r in r.u?.grad.map(pct) }),
            ("Earnings", { r in r.u?.earn.map { "$" + Int($0).formatted() } }),
            ("Next deadline", { r in r.s?.nextDeadline.map { SiteFacts.fmtDate($0) } }),
        ]
        NavigationStack {
            ScrollView([.horizontal, .vertical]) {
                Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 10) {
                    GridRow {
                        Text("")
                        ForEach(rows) { r in Text(r.label).font(.nx(.headline)) }
                    }
                    Divider()
                    ForEach(lines, id: \.0) { l in
                        GridRow {
                            Text(l.0).foregroundStyle(.secondary)
                            ForEach(rows) { r in Text(l.1(r) ?? "–") }
                        }
                    }
                }
                .padding()
            }
            .navigationTitle("Compare")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

// MARK: - add a school

struct AddSchoolSheet: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    /// it is on the list, by its id
    let added: (String) -> Void
    @State private var name = ""
    @State private var round = ""
    @State private var start = false

    var body: some View {
        let db = AppsData.shared.db
        let q = name.trimmingCharacters(in: .whitespaces)
        let matches: [UniSchool] = q.count < 2 ? [] : (db?.list ?? []).filter { u in
            let h = (u.name + " " + u.short + " " + u.aliases.joined(separator: " ")).lowercased()
            return q.lowercased().split(separator: " ").allSatisfy { h.contains($0) }
        }.prefix(8).map { $0 }
        NavigationStack {
            Form {
                Section {
                    TextField("School name", text: $name).accessibilityIdentifier("apps-add-name")
                } footer: { Text("Pick it from the universities database when it is there: its figures and deadlines come with it.") }
                if !matches.isEmpty {
                    Section("In the database") {
                        ForEach(matches) { u in
                            Button { add(u) } label: {
                                VStack(alignment: .leading) {
                                    Text(u.short).foregroundStyle(.primary)
                                    Text([u.full, u.city, u.st].compactMap { $0 }.joined(separator: " · ")).font(.nx(.caption)).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                Section {
                    Picker("Round", selection: $round) {
                        Text("Not yet").tag("")
                        ForEach(Apps.roundKeys, id: \.self) { Text(Apps.roundLong[$0] ?? $0).tag($0) }
                    }
                    Toggle("Start applying now", isOn: $start)
                }
            }
            .navigationTitle("Add a school")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Add") { add(nil) }.disabled(q.isEmpty) }
            }
        }
    }

    private func add(_ u: UniSchool?) {
        var id: String?
        let ok = AppsData.shared.edit(store) { e, m in
            if let u {
                let row = m.rows(AppsData.shared.db).first { $0.u?.id == u.id } ?? UniRow(key: "u\(u.id)", u: u, s: nil, dropped: nil, t: nil)
                if let s = row.s { id = s.id; throw AppsEditor.Failure.cannot("\(s.name) is already in the list.") }
                let (c, i) = try e.consider(row, model: m, rows: m.rows(AppsData.shared.db), start: start, round: round.isEmpty ? nil : round, snapshot: store.snapshot, today: store.today)
                id = i; return c
            }
            let (c, i) = try e.addSchool(name, model: m, round: round.isEmpty ? nil : round, start: start, snapshot: store.snapshot, today: store.today)
            id = i; return c
        }
        dismiss()
        if ok, let id { added(id) }
    }
}
