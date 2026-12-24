import SwiftUI
import NexusCore

/// Compare offers (nexus AppsOffers.tsx Results, its table): the schools that said yes side by side, the one he is going to first,
/// then the cheapest. On the iPad each line's name stands before it; on the iPhone it stands over it, and more than two schools
/// slide sideways.
struct CompareOffers: View {
    @Environment(NexusStore.self) private var store
    let model: AppsModel
    let admits: [School]
    let canDecide: Bool
    let canCommit: Bool
    var go: (Screen) -> Void
    @State private var rows: [OfferTable.Row] = []
    @State private var width: CGFloat = 0

    private var wide: Bool { width >= 620 }
    private var label: CGFloat { wide ? 190 : 0 }
    private var column: CGFloat {
        let room: CGFloat = width - label - 28
        return max(wide ? 160 : 150, min(room / CGFloat(max(1, admits.count)), 440))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if width > 0 {
                ScrollView(.horizontal) {
                    VStack(alignment: .leading, spacing: 0) {
                        head
                        line("Result") { s in ResultSaid(school: s, menu: canDecide && writable) }
                        ForEach(rows) { r in
                            line(r.label) { s in
                                if let i = admits.firstIndex(where: { $0.id == s.id }), i < r.cells.count { cell(r, r.cells[i], s) }
                            }
                            .accessibilityElement(children: .contain)
                            .accessibilityIdentifier("compare-\(r.id)")
                        }
                        if canCommit && writable { line("") { s in GoingButton(school: s, admits: admits) } }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                }
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 60, alignment: .topLeading)
        .background(Kit.rests, in: RoundedRectangle(cornerRadius: Kit.surfaceRadius))
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("apps-compare")
        .task(id: "\(store.snapshot.loadedAt.timeIntervalSince1970)|\(AppsData.shared.dbVersion)|\(admits.map(\.id))") { read() }
    }

    private var writable: Bool { store.snapshot.readOnlyReason == nil }

    /// The rows, with what the universities database and his notes say of each.
    private func read() {
        let ids = Set(admits.map(\.id))
        var uni: [String: UniRow] = [:]
        for r in model.rows(AppsData.shared.db) { if let id = r.s?.id, ids.contains(id) { uni[id] = r } }
        rows = OfferTable.rows(admits, today: model.today,
                               uni: { uni[$0.id] ?? UniRow(key: "s:" + $0.id, u: nil, s: $0, dropped: nil, t: nil) },
                               notes: { DataFolder.text(store.folder, $0.folder + "/notes.md") ?? "" })
    }

    private var head: some View {
        HStack(alignment: .top, spacing: 0) {
            if wide { Color.clear.frame(width: label, height: 1) }
            ForEach(admits) { s in
                VStack(alignment: .leading, spacing: 0) {
                    Button { go(.school(s.id)) } label: {
                        Text(s.short).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink).lineLimit(2).multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("compare-school-\(s.id)")
                    let words = about(s)
                    if !words.isEmpty { Text(words).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
                }
                .padding(.trailing, 12)
                .frame(width: column, alignment: .leading)
            }
        }
        .padding(.bottom, 6)
    }

    private func about(_ s: School) -> String {
        var out: [String] = []
        if OfferTable.isBinding(s) { out.append("Binding") }
        if let t = s.tier { out.append((Unis.tierNames[t] ?? t.capitalized) + (s.tierLevel.map { " \($0)" } ?? "")) }
        return out.joined(separator: ", ")
    }

    /// One line of the table: its name, then each school's.
    private func line<C: View>(_ name: String, @ViewBuilder _ cell: @escaping (School) -> C) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Rectangle().fill(Kit.line).frame(height: 1)
            if !wide && !name.isEmpty { Text(name).font(.nx(.footnote)).foregroundStyle(Kit.muted).padding(.top, 8) }
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                if wide { Text(name).font(.nx(.subheadline)).foregroundStyle(Kit.muted).frame(width: label, alignment: .leading) }
                ForEach(admits) { s in cell(s).padding(.trailing, 12).frame(width: column, alignment: .leading) }
            }
            .padding(.vertical, wide ? 8 : 4)
            .frame(minHeight: wide ? 40 : 30)
        }
    }

    @ViewBuilder private func cell(_ r: OfferTable.Row, _ c: OfferTable.Cell, _ s: School) -> some View {
        if r.id == "net" && c.tone == .none {
            Button("Add the offer") { go(.school(s.id)) }.softButton().controlSize(.small).accessibilityIdentifier("compare-add-\(s.id)")
        } else {
            VStack(alignment: .leading, spacing: 1) {
                Text(c.text).font(r.id == "net" ? .nx(.title3, .semibold) : .nx(.callout)).monospacedDigit()
                    .foregroundStyle(c.tone == .none ? Kit.faint : c.tone == .best ? Theme.accent : c.tone == .near ? Theme.soon : Kit.ink)
                    .lineLimit(r.id == "notes" ? 6 : 3)
                if let n = c.note { Text(n).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(c.tone == .none ? "Not known" : c.text + (c.note.map { ", \($0)" } ?? ""))
        }
    }
}

/// "I'm going here" on an admit: the getting-there checklist becomes the school's tasks and the other offers get one to decline
/// (the laptop's `appsCommit`); Undo, or Not decided after all, takes both back.
struct GoingButton: View {
    @Environment(NexusStore.self) private var store
    let school: School
    let admits: [School]

    var body: some View {
        if OfferTable.isGoing(school) {
            Menu {
                Button("Not decided after all") { set(false) }
            } label: {
                Label("Going here", systemImage: "checkmark").font(.nx(.callout, .semibold)).foregroundStyle(Theme.accent).lineLimit(1).frame(minHeight: 36)
            }
            .accessibilityIdentifier("going-\(school.id)")
        } else {
            Button { set(true) } label: { Text("I'm going here").lineLimit(1) }
                .softButton().controlSize(.small)
                .disabled(admits.contains { OfferTable.isGoing($0) })
                .accessibilityIdentifier("commit-\(school.id)")
        }
    }

    private func set(_ going: Bool) {
        let s = school, store = store
        // the other offers' tasks and the checklist's own file are written too
        AppsOutcome.write("appsCommit", [("id", .string(s.id)), ("going", .bool(going))], s, store, all: true) { v in
            guard going else { store.toast = .init(message: "\(s.short): not decided yet"); return }
            let n = v["tasks"]?.array?.count ?? 0
            store.toast = .init(message: "Going to \(s.short): \(n) step\(n == 1 ? "" : "s") to get there", action: .init(label: "Undo", testId: "commit-undo") {
                AppsOutcome.write("appsCommit", [("id", .string(s.id)), ("going", .bool(false))], s, store, all: true) { _ in store.toast = .init(message: "Undone") }
            })
        }
    }
}
