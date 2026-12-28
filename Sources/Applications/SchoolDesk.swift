import NexusCore
import SwiftUI

/// What a school's boxes and sheets hold while they are open, and what this device can record. The school's page and the picked school
/// beside the list (SchoolSide.swift) each have their own; the boxes themselves are `schoolSheets`.
@MainActor
@Observable
final class SchoolDesk {
    /// its notes.md, as last read
    var notes: String?
    var editingNotes: String?
    var addingReq = false
    var reqText = ""
    var addingEssay = false
    var checking = false
    var editingRound: String?
    var editingOwn: String?
    var ownText = ""
    var addingSource = false
    var sourceText = ""
    var confirmStart: String?
    var settingDate = false
    var dateText = ""
    /// what this iPad's core can record (a core older than the laptop's has no results or offers: the page shows what the file holds)
    var canDecide = false
    var canOffer = false
    var editingPortal = false
    var portalText = ""
    var offering = false
    /// the results day (`results_on`, `results_at`): set through the backend when this core keeps its key date, else read-only
    var canResultsDay = false
    var editingResultsDay = false
    var resultsDayText = ""
    var resultsAtText = ""

    func readNotes(_ s: School, _ store: NexusStore) { notes = DataFolder.text(store.folder, s.folder + "/notes.md") }

    func askResultsDay(_ s: School) {
        let r = AppsResults.resultsDay(s.raw)
        resultsDayText = r?.on ?? ""
        resultsAtText = r?.at ?? ""
        editingResultsDay = true
    }
    func askPortal(_ s: School) { portalText = AppsResults.portal(s.raw) ?? ""; editingPortal = true }

    /// what this device's core can record
    func look(_ folder: URL) async {
        let can = await Task.detached(priority: .utility) { () -> (Bool, Bool, Bool) in
            let b = SharedBackend.shared
            // appsSet with no items writes nothing; a core that keeps the results day's key date answers resultsTasks
            let probe: JSONValue? = try? b.call("appsSet", [("items", .array([]))], folder: folder)
            return (b.knows("appDecisionSet", folder: folder), b.knows("appsOffer", folder: folder), AppsResults.keepsResultsDay(probe))
        }.value
        canDecide = can.0
        canOffer = can.1
        canResultsDay = can.2
    }

    /// Start applying in a round: at once, or asked first where another early decision stands in the way.
    func start(_ s: School, _ k: String, _ m: AppsModel, _ store: NexusStore) {
        if Apps.edConflict(m.schools, schoolId: s.id, round: k) != nil { confirmStart = k } else { Self.start(s, k, store) }
    }
    static func start(_ s: School, _ k: String, _ store: NexusStore) {
        AppsData.shared.edit(store) { e, m in try e.startApplying(s, round: k, model: m, snapshot: store.snapshot, today: store.today) }
    }
}

extension View {
    /// Every box and sheet of a school's page, for the page and for the school beside the list.
    func schoolSheets(_ desk: SchoolDesk, _ s: School, _ m: AppsModel, _ r: UniRow?) -> some View {
        // in three parts: one chain of all of them was too long for the type checker (train 4 run 3)
        modifier(SchoolSheets(desk: desk, s: s)).modifier(SchoolMoreSheets(desk: desk, s: s, r: r)).modifier(SchoolLastSheets(desk: desk, s: s, m: m))
    }
}

private struct SchoolSheets: ViewModifier {
    @Bindable var desk: SchoolDesk
    let s: School
    @Environment(NexusStore.self) private var store

    func body(content: Content) -> some View {
        content
        .sheet(isPresented: Binding(get: { desk.editingNotes != nil }, set: { if !$0 { desk.editingNotes = nil } })) {
            let base = desk.editingNotes ?? ""
            NotesEditor(title: "\(s.short) notes", text: base) { new in
                let note = store.writeText(s.folder + "/notes.md", new, base: base, message: "Notes saved: \(s.short)")
                desk.notes = DataFolder.text(store.folder, s.folder + "/notes.md")
                return note
            }
        }
        .sheet(isPresented: $desk.addingEssay) { AddEssaySheet(school: s) }
        .sheet(isPresented: $desk.offering) { OfferSheet(school: s, save: { args in saveOffer(s, args) }) }
        .alert("\(s.short)'s applicant portal", isPresented: $desk.editingPortal) {
            TextField("https://…", text: $desk.portalText).keyboardType(.URL).textInputAutocapitalization(.never)
            Button("Save") { savePortal(s) }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Where the school posts its decision. Empty takes it away.") }
    }

    private func savePortal(_ s: School) {
        var u = desk.portalText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !u.isEmpty && !u.lowercased().hasPrefix("http://") && !u.lowercased().hasPrefix("https://") { u = "https://" + u }
        let value: JSONValue = u.isEmpty ? .null : .string(u)
        let item: JSONValue = .object([("id", .string(s.id)), ("values", .object([("portal", value)]))])
        let words = u.isEmpty ? "\(s.short)'s portal removed" : "\(s.short)'s portal saved"
        AppsOutcome.write("appsSet", [("items", .array([item]))], s, store) { _ in store.toast = .init(message: words) }
    }

    /// The offer sheet's fields that changed (`values` null: no offer), as the laptop's Offers save it (its "add the offer" step
    /// is ticked then).
    private func saveOffer(_ s: School, _ args: [(String, JSONValue)]) {
        let gone = args.contains { $0.0 == "values" && $0.1 == .null }
        let words = gone ? "\(s.short)'s offer removed" : "\(s.short)'s offer saved"
        AppsOutcome.write("appsOffer", args, s, store) { _ in store.toast = .init(message: words) }
    }

}

private struct SchoolMoreSheets: ViewModifier {
    @Bindable var desk: SchoolDesk
    let s: School
    let r: UniRow?
    @Environment(NexusStore.self) private var store

    func body(content: Content) -> some View {
        content
        .alert("When \(s.short)'s results come out", isPresented: $desk.editingResultsDay) {
            TextField("15 Dec, or 2026-12-15 (empty: no day)", text: $desk.resultsDayText)
            TextField("At: 19:00 or 7pm (optional)", text: $desk.resultsAtText)
            Button("Save") { saveResultsDay(s) }
            Button("Cancel", role: .cancel) {}
        } message: { Text("The day goes on your key dates, with a reminder at the time.") }
        .sheet(isPresented: $desk.checking) { SiteCheckSheet(school: s, start: r?.u?.admissionsUrl ?? r?.u?.url ?? "") }
        .sheet(item: Binding(get: { desk.editingRound.map { RoundKey(k: $0) } }, set: { desk.editingRound = $0?.k })) { k in RoundSheet(school: s, uni: r?.u, k: k.k) }
        .alert("Add to the checklist", isPresented: $desk.addingReq) {
            TextField("Interview, portfolio…", text: $desk.reqText)
            Button("Add") { let t = desk.reqText; AppsData.shared.edit(store) { e, _ in try e.addRequirement(s, t) }; desk.reqText = "" }
            Button("Cancel", role: .cancel) { desk.reqText = "" }
        }
        .alert(ownLabel(desk.editingOwn), isPresented: Binding(get: { desk.editingOwn != nil }, set: { if !$0 { desk.editingOwn = nil } })) {
            TextField("Number (empty clears it)", text: $desk.ownText).keyboardType(.decimalPad)
            Button("Save") {
                let f = desk.editingOwn ?? "", v = Double(desk.ownText.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "%", with: ""))
                AppsData.shared.edit(store) { e, _ in try e.setOwn(s, field: f, value: v) }
                desk.editingOwn = nil
            }
            Button("Cancel", role: .cancel) { desk.editingOwn = nil }
        } message: { Text("Your own figure wins over the database's.") }
    }

    private func ownLabel(_ f: String?) -> String {
        switch f { case "acc": return "Admit rate %"; case "usn": return "US News rank"; case "usne": return "US News Engineering rank"; case "qs": return "QS World rank"; default: return "" }
    }

    /// The results day through the laptop's backend (`appsSet` results_on / results_at): its "<School> results" key date is made,
    /// moved or, with no day, parked.
    private func saveResultsDay(_ s: School) {
        let r = AppsResults.resultsDayValues(day: desk.resultsDayText, time: desk.resultsAtText, today: store.today)
        if let p = r.problem { store.problem = p; return }
        let item: JSONValue = .object([("id", .string(s.id)), ("values", .object(r.values))])
        let on: String? = r.values.first?.1.string
        var words = "\(s.short): no results day"
        if let on { words = "\(s.short)'s results: \(Days.label(on)), on your key dates" }
        let message = words
        AppsOutcome.write("appsSet", [("items", .array([item]))], s, store) { _ in store.toast = .init(message: message) }
    }
}

private struct SchoolLastSheets: ViewModifier {
    @Bindable var desk: SchoolDesk
    let s: School
    let m: AppsModel
    @Environment(NexusStore.self) private var store

    func body(content: Content) -> some View {
        content
        .alert("Add a source", isPresented: $desk.addingSource) {
            TextField("https://…", text: $desk.sourceText).keyboardType(.URL).textInputAutocapitalization(.never)
            Button("Add") { let u = desk.sourceText.trimmingCharacters(in: .whitespaces); if !u.isEmpty { AppsData.shared.edit(store) { e, _ in try e.addSource(s, url: u) } }; desk.sourceText = "" }
            Button("Cancel", role: .cancel) { desk.sourceText = "" }
        }
        .alert("Your own date for \(s.short)", isPresented: $desk.settingDate) {
            TextField("1 Nov, or 2026-11-01 (empty clears it)", text: $desk.dateText)
            Button("Save") {
                let d = desk.dateText.trimmingCharacters(in: .whitespaces)
                let iso = d.isEmpty ? nil : Apps.parseDateInput(d, today: store.today)
                if !d.isEmpty && iso == nil { store.problem = "\"\(d)\" is not a date Nexus can read." }
                else { AppsData.shared.edit(store) { e, _ in try e.setInternal(s, iso) } }
            }
            Button("Cancel", role: .cancel) {}
        } message: { Text("The day you want it done by, before the real deadline.") }
        .confirmationDialog("Applying \(Apps.roundNames[desk.confirmStart ?? "ed"] ?? "ED") to \(s.short)?", isPresented: Binding(get: { desk.confirmStart != nil }, set: { if !$0 { desk.confirmStart = nil } }), titleVisibility: .visible) {
            Button("Start applying anyway") { if let k = desk.confirmStart { SchoolDesk.start(s, k, store) } }
        } message: { Text(desk.confirmStart.flatMap { Apps.edConflict(m.schools, schoolId: s.id, round: $0) } ?? "") }
    }
}
