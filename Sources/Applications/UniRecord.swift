import NexusCore
import SwiftUI

/// A school of the universities database that isn't on his list, beside Research: its figures, its sites, and Consider, which puts it
/// on the list (or back on it).
struct UniRecordSide: View {
    let row: UniRow
    /// it is on the list now, by its id
    let added: (String) -> Void
    let close: () -> Void
    @Environment(NexusStore.self) private var store
    @Environment(\.space) private var space

    var body: some View {
        Detail(row.label, id: row.key, onClose: close) {
            if let u = row.u {
                Text(place(u)).font(.nx(.subheadline)).foregroundStyle(Kit.muted).padding(.top, 6 - space.partGap)
                part("Admissions", admissions(u))
                part("Rankings", rankings)
                part("Money and outcomes", money(u))
                part("Engineering", engineering(u))
                sites(u)
            }
        } head: {
            Text("In the database").font(.nx(.footnote, .medium)).foregroundStyle(Kit.muted)
            Spacer(minLength: 8)
            TierChip(row: row)
        } foot: {
            Menu {
                Button("Consider") { consider(nil) }
                Menu("Consider and start applying") {
                    ForEach(Apps.roundKeys, id: \.self) { k in Button(Apps.roundLong[k] ?? k) { consider(k) } }
                }
            } label: { Text(row.dropped != nil ? "Put back" : "Consider") } primaryAction: { consider(nil) }
                .mainButton()
                .disabled(store.snapshot.readOnlyReason != nil)
                .accessibilityIdentifier("record-consider")
        }
    }

    @ViewBuilder private func part(_ name: String, _ facts: [(String, String?)]) -> some View {
        let known = facts.filter { $0.1 != nil }
        if !known.isEmpty { DetailPart(name) { DetailFacts(known.map { DetailFact($0.0, $0.1) }) } }
    }

    private func place(_ u: UniSchool) -> String {
        let at = [u.city, u.st.flatMap { Unis.states[$0] }].compactMap { $0 }.joined(separator: ", ")
        let kind = u.ctrl.flatMap { Unis.ctrlNames[$0] } ?? ""
        return [u.full == row.label ? "" : u.full, at, kind].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func admissions(_ u: UniSchool) -> [(String, String?)] {
        var out: [(String, String?)] = [("Admit rate", u.acc.map(pct))]
        for k in Apps.roundKeys {
            guard let r = u.rounds[k], let rate = r.rate else { continue }
            out.append((Apps.roundNames[k] ?? k.uppercased(), pct(rate) + (r.year.map { " (fall \($0))" } ?? "")))
        }
        out.append(("SAT", u.sat.map { $0.map { String(Int($0)) }.joined(separator: "–") }))
        out.append(("ACT", u.act.map { $0.map { String(Int($0)) }.joined(separator: "–") }))
        return out
    }

    private var rankings: [(String, String?)] {
        [("US News", Unis.rankText(row, "usnNational")), ("US News Eng", Unis.rankText(row, Unis.anyEng)), ("QS World", Unis.rankText(row, "qs"))]
    }

    private func money(_ u: UniSchool) -> [(String, String?)] {
        [("Tuition", (u.tout ?? u.tin).map(dollars)), ("Net price", u.net.map(dollars)), ("Graduation", u.grad.map(pct)),
         ("Earnings", u.earn.map(dollars)), ("Undergrads", u.ug.map { $0.formatted() })]
    }
    private func dollars(_ n: Double) -> String { "$" + Int(n).formatted() }

    private func engineering(_ u: UniSchool) -> [(String, String?)] {
        let size: String? = Unis.engSizeOf(u.offersEng, u.engN).flatMap { Unis.engNames[$0] }
        let eng: String? = size.map { $0 + (u.engN.map { ", \($0) degrees a year" } ?? "") }
        let cs: String? = u.offersCS ? (u.csN.map { "\($0) degrees a year" } ?? "Offered") : nil
        return [("Engineering", eng), ("Fields", u.engFields.isEmpty ? nil : u.engFields.joined(separator: ", ")), ("Comp. science", cs)]
    }

    @ViewBuilder private func sites(_ u: UniSchool) -> some View {
        let links: [(String, URL)] = [("Admissions site", u.admissionsUrl), ("Net price calculator", u.npcUrl), ("Website", u.url)].compactMap { name, at in
            at.flatMap { URL(string: $0) }.map { (name, $0) }
        }
        if !links.isEmpty {
            DetailPart("Its sites") {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(links, id: \.0) { name, url in
                        Link(destination: url) { Text(name).foregroundStyle(Theme.accent).frame(minHeight: space.tap).contentShape(Rectangle()) }
                    }
                }
            }
        }
    }

    /// on the list; with a round, applying to it at once
    private func consider(_ round: String?) {
        var id: String?
        let ok = AppsData.shared.edit(store) { e, m in
            let (c, i) = try e.consider(row, model: m, rows: m.rows(AppsData.shared.db), start: round != nil, round: round, snapshot: store.snapshot, today: store.today)
            id = i
            return c
        }
        if ok, let id { added(id) }
    }
}
