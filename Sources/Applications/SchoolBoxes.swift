import NexusCore
import SwiftUI

// The sheets a school opens (SchoolDesk.swift hangs them), and the words Claude writes to the counsellor.

// MARK: - a round's deadline and rate

struct RoundSheet: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let school: School
    /// The school in the database: its published rate shows on the page until one is typed here.
    var uni: UniSchool?
    let k: String
    @State private var dl = ""
    @State private var rate = ""
    @State private var label = ""

    /// Where the rate on the page comes from: "9% is the published rate, …".
    private var whence: String {
        guard let i = Apps.roundInfo(school, uni, k), let rate = i.rate, !i.whence.isEmpty else { return "" }
        return "\(pct(rate)): \(i.whence).\n"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Deadline: 1 Nov or 2026-11-01", text: $dl)
                    TextField("Admit rate %", text: $rate).keyboardType(.decimalPad)
                    TextField("Name on the school's site (REA, EA I…)", text: $label)
                } footer: { Text("\(whence)A rate typed here is yours: Claude's research never replaces it. Leave a field empty to clear it.") }
            }
            .navigationTitle(Apps.roundLong[k] ?? k)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() } }
            }
            .onAppear {
                let r = school.research.rounds[k]
                dl = r?.dl ?? ""; rate = r?.rate.map { JSONValue.format($0) } ?? ""; label = r?.label ?? ""
            }
        }
    }

    private func save() {
        let d = dl.trimmingCharacters(in: .whitespaces)
        let iso = d.isEmpty ? nil : Apps.parseDateInput(d, today: store.today)
        if !d.isEmpty && iso == nil { store.problem = "\"\(d)\" is not a date Nexus can read."; return }
        let old = school.research.rounds[k]
        let rv = Double(rate.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "%", with: ""))
        let rateChange: Double?? = rv == old?.rate ? .none : .some(rv)
        let l = label.trimmingCharacters(in: .whitespaces)
        AppsData.shared.edit(store) { e, _ in
            try e.setRound(school, k, dl: .some(iso), rate: rateChange, label: .some(l.isEmpty ? nil : l))
        }
        dismiss()
    }
}

// MARK: - an admit's offer

/// An admit's offer from the aid letter, as the laptop's Applications › Offers keep it: the fields that changed go to `appsOffer`.
struct OfferSheet: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let school: School
    let save: ([(String, JSONValue)]) -> Void
    @State private var typed: [String: String] = [:]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(AppsResults.offerFields, id: \.key) { f in
                        TextField(f.label, text: field(f.key))
                            .keyboardType(OfferSheet.isAmount(f.key) ? .decimalPad : .default)
                            .accessibilityIdentifier("offer-\(f.key)")
                    }
                } footer: { Text("Amounts in US dollars; days as 1 May or 2027-05-01. An empty field takes it away.") }
                if AppsResults.offer(school.raw) != nil {
                    Section {
                        Button("Remove the offer", role: .destructive) {
                            save([("id", .string(school.id)), ("values", .null)])
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle("\(school.short)'s offer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { done() }.accessibilityIdentifier("offer-save") }
            }
            .onAppear {
                let o = AppsResults.offer(school.raw)
                var t: [String: String] = [:]
                for f in AppsResults.offerFields { t[f.key] = o?.typed(f.key) ?? "" }
                typed = t
            }
        }
    }

    static func isAmount(_ k: String) -> Bool { !["reply", "start", "note"].contains(k) }

    private func field(_ k: String) -> Binding<String> { Binding(get: { typed[k] ?? "" }, set: { typed[k] = $0 }) }

    private func done() {
        var fields: [(key: String, text: String)] = []
        for f in AppsResults.offerFields { fields.append((key: f.key, text: typed[f.key] ?? "")) }
        let r = AppsResults.offerValues(fields, was: AppsResults.offer(school.raw), today: store.today)
        if let p = r.problem { store.problem = p; return }
        if !r.values.isEmpty { save([("id", .string(school.id)), ("values", .object(r.values))]) }
        dismiss()
    }
}

// MARK: - a prompt of your own

struct AddEssaySheet: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let school: School
    @State private var title = ""
    @State private var lim = ""
    @State private var unit = "words"

    var body: some View {
        NavigationStack {
            Form {
                Section { TextField("The prompt", text: $title, axis: .vertical).lineLimit(2...6) }
                Section {
                    TextField("Limit", text: $lim).keyboardType(.numberPad)
                    Picker("Counted in", selection: $unit) { Text("Words").tag("words"); Text("Characters").tag("characters") }
                } footer: { Text("Its kind (why us, community…) is guessed from the words; change it on the board.") }
            }
            .navigationTitle("Add a prompt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        let t = title, l = Int(lim), u = unit
                        AppsData.shared.edit(store) { e, _ in try e.addEssay(school, title: t, lim: l, unit: u) }
                        dismiss()
                    }
                    .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

// MARK: - the counsellor's words

/// Lines of the meeting notes (a person's dated notes, "2026-10-01 meeting.md") that name the school, newest first.
/// A decision step's word to the counsellor (Draft it, on the school page and in the task's panel): the laptop's ask, its "To:"
/// line from the counsellor's People page (a person whose role says counsellor), opened in Claude ready to send. The draft is his
/// to edit and send; nothing is sent from here.
enum CounsellorDraft {
    @MainActor
    static func ask(_ t: NexusTask, store: NexusStore) -> String? {
        guard let step = t.step, let ws = t.workstream, let s = AppsData.shared.model(store).school(ws) else { return nil }
        let d = AppsResults.decision(s.raw)
        let round: String = d?.round ?? s.round ?? ""
        return AppsDraft.ask(step: step, title: t.title, school: s.short, result: d?.result ?? "", round: round, counsellor: counsellor(store))
    }

    @MainActor
    static func open(_ t: NexusTask, store: NexusStore) {
        guard let words = ask(t, store: store) else { return }
        ClaudeChatSession.open(looking: "Applications", draft: words)
    }

    /// The People pages (workstreams of kind person) with their role and `people:` (names, addresses), read from their files.
    @MainActor
    static func counsellor(_ store: NexusStore) -> AppsDraft.Counsellor? {
        var pages: [(name: String, role: String, people: [String])] = []
        for w in store.snapshot.workstreams.values where w.kind == "person" {
            let text: String = DataFolder.text(store.folder, w.folder + "/workstream.yaml") ?? ""
            let yaml = (try? TaskFile.settings(text)) ?? [:]
            let role: String = TaskFile.string(yaml["role"]) ?? ""
            pages.append((name: w.name, role: role, people: TaskFile.list(yaml["people"])))
        }
        pages.sort { $0.name < $1.name }
        return AppsDraft.counsellor(pages)
    }
}

enum CounsellorAdvice {
    struct Line { var line, who, date: String }

    @MainActor
    static func about(_ s: School, store: NexusStore) -> [Line] {
        let names = [s.short, s.name.replacingOccurrences(of: #"\s*\(.*\)\s*$"#, with: "", options: .regularExpression)].filter { $0.count > 2 }
        guard !names.isEmpty else { return [] }
        let pattern = "\\b(" + names.map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: "|") + ")\\b"
        guard let re = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return [] }
        var out: [Line] = []
        let fm = FileManager.default
        for w in store.snapshot.workstreams.values where w.kind == "person" {
            let dir = store.folder.appendingPathComponent(w.folder)
            guard let files = try? fm.contentsOfDirectory(atPath: dir.path) else { continue }
            for f in files where f.lowercased().hasSuffix(".md") && f.range(of: #"^\d{4}-\d{2}-\d{2}"#, options: .regularExpression) != nil {
                guard let text = DataFolder.text(store.folder, w.folder + "/" + f) else { continue }
                let date = String(f.prefix(10))
                for raw in text.components(separatedBy: "\n") {
                    if raw.trimmingCharacters(in: .whitespaces).hasPrefix("|") { continue }
                    let line = raw.replacingOccurrences(of: #"^[\s>*\-+#\d.]+"#, with: "", options: .regularExpression)
                        .replacingOccurrences(of: #"\[\[([^\]|]+\|)?([^\]]+)\]\]"#, with: "$2", options: .regularExpression)
                        .trimmingCharacters(in: .whitespaces)
                    if line.count > 12 && line.count < 400 && re.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil {
                        out.append(Line(line: line, who: w.name, date: date))
                    }
                }
            }
        }
        return Array(out.sorted { $0.date > $1.date }.prefix(8))
    }
}
