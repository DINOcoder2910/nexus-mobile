import SwiftUI
import NexusCore

/// Study › Chemistry lab, as the laptop's `Lab.tsx` and `LabReaction.tsx` have it (Dec 3 2026): one search for a substance (a formula
/// or a name) or a reaction (an equation, reactants only, or a named one: Haber, contact, combustion of X), seen through lenses that
/// are switched on and off. Which lenses are off, the recent searches and the pinned reactions are the subject's `study/chem.yaml`
/// (`lab:`), shared with the laptop. All the chemistry is the laptop's backend through the shared library (`chemLab`, `chemLabSave`,
/// `chemReaction`, `mol`; nexus `core/src/study/reaction.rs`); this file only draws it. The full Molecules, VSEPR, Enthalpies and
/// Acids and bases pages stay one tap away.
enum ChemLab {
    struct Lens: Identifiable, Sendable {
        let id: String
        let label: String
        let icon: String
        let unit: String
        let full: String?
    }

    static let lenses: [Lens] = [
        Lens(id: "structure", label: "Structure", icon: "atom", unit: "S2.2", full: "molecules"),
        Lens(id: "shape", label: "Shape and bonding", icon: "cube.transparent", unit: "S2.2", full: "vsepr"),
        Lens(id: "acids", label: "Acids and bases", icon: "drop", unit: "R3.1", full: "acidbase"),
        Lens(id: "energetics", label: "Energetics", icon: "flame", unit: "R1.2", full: "enthalpies"),
        Lens(id: "gibbs", label: "Gibbs", icon: "speedometer", unit: "R1.4", full: nil),
        Lens(id: "equilibrium", label: "Equilibrium", icon: "arrow.left.arrow.right", unit: "R2.3", full: nil),
        Lens(id: "kinetics", label: "Kinetics", icon: "timer", unit: "R2.2", full: nil),
        Lens(id: "redox", label: "Redox", icon: "arrow.triangle.2.circlepath", unit: "R3.2", full: nil),
        Lens(id: "practice", label: "Practice", icon: "square.stack", unit: "", full: nil),
        // last in the strip: the strip shows the lenses that were there before it without scrolling (ChemLabTests kinetics)
        Lens(id: "orbitals", label: "Orbitals", icon: "play.circle", unit: "S2.2", full: nil),
    ]

    static func lens(_ id: String) -> Lens? { lenses.first { $0.id == id } }

    /// a number as the laptop shows it: one decimal at most, a real minus sign
    static func num(_ x: Double) -> String {
        let s = abs(x).formatted(.number.precision(.fractionLength(0...1)))
        return x < 0 && s != "0" ? "−" + s : s
    }
    static func signed(_ x: Double) -> String { x > 0 ? "+" + num(x) : num(x) }
    /// K, in scientific notation when it is very large or very small
    static func sci(_ k: Double) -> String {
        if k.isInfinite { return "very large" }
        guard k.isFinite, k > 0 else { return "about 0" }
        let e = Int(floor(log10(k)))
        if abs(e) < 3 { return k.formatted(.number.precision(.significantDigits(3))) }
        let m = k / pow(10, Double(e))
        return m.formatted(.number.precision(.fractionLength(1))) + " × 10" + sup(e)
    }
    static func strings(_ v: JSONValue?) -> [String] { v?.array?.compactMap { $0.string } ?? [] }
    /// an exponent in superscript digits (10⁵, 10⁻³)
    static func sup(_ e: Int) -> String {
        let digits: [Character: Character] = ["0": "⁰", "1": "¹", "2": "²", "3": "³", "4": "⁴", "5": "⁵", "6": "⁶", "7": "⁷", "8": "⁸", "9": "⁹", "-": "⁻"]
        return String(String(e).map { digits[$0] ?? $0 })
    }
    /// where Eₐ sits on the Maxwell–Boltzmann sketch's energy axis (0 to 1): always in the tail, further out for a bigger barrier
    static func eaPlace(_ ea: Double) -> Double {
        let capped: Double = min(ea, 300)
        return 0.35 + 0.6 * capped / 300
    }
    /// ΔG = ΔH − TΔS in kJ mol⁻¹ (ΔH in kJ, ΔS in J K⁻¹)
    static func dg(_ dh: Double, _ ds: Double, _ t: Double) -> Double {
        let tds: Double = t * ds / 1000
        return dh - tds
    }
    /// K from ΔG = −RT ln K
    static func k(_ dh: Double, _ ds: Double, _ t: Double) -> Double {
        let g: Double = dg(dh, ds, t) * 1000
        let rt: Double = 8.314 * t
        return exp(-g / rt)
    }
    /// a value's place on a plot from `lo` (the bottom, less `pad`) across `span`
    static func plotY(_ v: Double, lo: Double, span: Double, h: CGFloat, pad: CGFloat, room: CGFloat) -> CGFloat {
        let frac = CGFloat((v - lo) / span)
        let used: CGFloat = h - room
        return h - pad - frac * used
    }
}

struct ChemLabView: View {
    @Environment(NexusStore.self) private var store
    let workstreamId: String
    @State private var text = ""
    @State private var lab: JSONValue?
    @State private var shown = ""
    @State private var rx: JSONValue?
    @State private var mol: JSONValue?
    @State private var rows: [JSONValue] = []
    @State private var problem: String?
    @State private var busy = false
    @State private var temp: Double = 298
    @State private var ea: Double = 60
    @FocusState private var typing: Bool

    private var off: [String] { ChemLab.strings(lab?["off"]) }
    private var recent: [String] { ChemLab.strings(lab?["recent"]) }
    private var pinned: [String] { ChemLab.strings(lab?["pinned"]) }

    var body: some View {
        List {
            Section {
                HStack {
                    TextField("A formula, a name, an equation, or a reaction like Haber process", text: $text)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($typing)
                        .onSubmit { search(text) }
                        .accessibilityIdentifier("lab-search")
                    Button("Look") { search(text) }
                        .buttonStyle(.borderedProminent)
                        .disabled(busy)
                        .accessibilityIdentifier("lab-go")
                }
                if !pinned.isEmpty || !recent.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(pinned, id: \.self) { p in chip(p, pin: true) }
                            ForEach(Array(recent.filter { !pinned.contains($0) }.prefix(6)), id: \.self) { p in chip(p, pin: false) }
                        }
                    }
                }
                lensStrip
            } footer: {
                Text("Switch a lens off and it stays off, here and on the laptop.").font(.nx(.caption))
            }
            if let problem {
                Section { Text(problem).foregroundStyle(.red).accessibilityIdentifier("lab-problem") }
            }
            if let rx {
                LabReactionSections(workstreamId: workstreamId, r: rx, off: off, pinned: pinned.contains(shown), pin: { pin(shown) }, temp: $temp, ea: $ea)
            } else if let mol {
                LabSpeciesSections(workstreamId: workstreamId, q: shown, m: mol, rows: rows, off: off)
            } else if busy {
                Section { ProgressView() }
            }
            Section {
                ForEach(ChemLab.lenses.filter { $0.full != nil }) { l in
                    NavigationLink {
                        ChemToolScreen(name: l.full ?? "")
                    } label: {
                        Label("The " + l.label + " page", systemImage: l.icon)
                    }
                    .accessibilityIdentifier("lab-full-" + (l.full ?? ""))
                }
            } header: {
                SectionTitle(title: "Full pages")
            }
        }
        .listStyle(.insetGrouped)
        .accessibilityIdentifier("lab-list")
        .navigationTitle("Chemistry lab")
        .task { await loadLab() }
    }

    private var lensStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(ChemLab.lenses) { l in
                    let isOn = !off.contains(l.id)
                    Button { toggle(l.id) } label: {
                        Label(l.label, systemImage: l.icon)
                            .font(.nx(.caption, .semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(isOn ? Kit.accentWash : Color.secondary.opacity(0.08), in: Capsule())
                            .foregroundStyle(isOn ? Theme.accent : Color.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("lab-lens-" + l.id)
                    .accessibilityValue(isOn ? "on" : "off")
                }
            }
        }
    }

    private func chip(_ q: String, pin: Bool) -> some View {
        Button { search(q) } label: {
            Label(q, systemImage: pin ? "pin.fill" : "clock.arrow.circlepath").font(.nx(.caption)).lineLimit(1)
        }
        .buttonStyle(.bordered)
        .accessibilityIdentifier("lab-chip")
    }

    private func loadLab() async {
        switch await ChemP1.call("chemLab", [("id", .string(workstreamId))], folder: store.folder) {
        case .success(let v): lab = v
        case .failure(let e): problem = "\(e)"
        }
    }

    /// A change to the lab's block of study/chem.yaml: the backend writes it, then sync is told.
    private func save(_ args: [(String, JSONValue)]) async {
        let r = await ChemP1.call("chemLabSave", [("id", .string(workstreamId))] + args, folder: store.folder)
        if case .success(let v) = r {
            lab = v
            if let w = store.snapshot.workstreams[workstreamId] { store.didWrite(touched: [w.folder + "/study/chem.yaml"]) } else { store.didWrite() }
        }
    }

    private func list(_ xs: [String]) -> JSONValue { .array(xs.map { JSONValue.string($0) }) }

    private func toggle(_ id: String) {
        let now = off
        let next = now.contains(id) ? now.filter { $0 != id } : now + [id]
        Task { await save([("off", list(next))]) }
    }

    private func pin(_ q: String) {
        let now = pinned
        let next = now.contains(q) ? now.filter { $0 != q } : [q] + now
        Task { await save([("pinned", list(next))]) }
    }

    private func search(_ raw: String) {
        let q = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        text = q
        typing = false
        busy = true
        problem = nil
        Task {
            let r = await ChemP1.call("chemReaction", [("q", .string(q))], folder: store.folder)
            busy = false
            switch r {
            case .failure(let e):
                problem = "\(e)"
                return
            case .success(let v):
                let kind = v["kind"]?.string ?? ""
                if kind == "reaction" {
                    rx = v
                    mol = nil
                    shown = q
                } else if kind == "species" {
                    let s = v["q"]?.string ?? q
                    let m = await ChemP1.call("mol", [("q", .string(s))], folder: store.folder)
                    let d = await ChemP1.call("chemReaction", [("q", .string(s)), ("data", .bool(true))], folder: store.folder)
                    guard case .success(let mv) = m, mv["ok"]?.bool == true else {
                        if case .success(let mv) = m { problem = mv["why"]?.string ?? "That doesn't read as a substance." } else { problem = "That doesn't read as a substance." }
                        return
                    }
                    rx = nil
                    mol = mv
                    shown = s
                    if case .success(let dv) = d { rows = dv["rows"]?.array ?? [] } else { rows = [] }
                } else {
                    problem = v["why"]?.string ?? "That doesn't read as a substance or a reaction."
                    return
                }
            }
            let before = recent
            await save([("recent", list([q] + before.filter { $0 != q }))])
        }
    }
}

/// One lens: a section with the lens's name and unit, its content one element for the UI tests (`lens-<id>`).
struct LabLens<Content: View>: View {
    let id: String
    @ViewBuilder let content: Content

    var body: some View {
        let l = ChemLab.lens(id)
        Section {
            VStack(alignment: .leading, spacing: 6) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
                .font(.nx(.callout))
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("lens-" + id)
        } header: {
            HStack {
                Label(l?.label ?? id, systemImage: l?.icon ?? "circle")
                Spacer()
                if let u = l?.unit, !u.isEmpty { Text(u).foregroundStyle(.secondary) }
            }
        }
    }
}

/// A substance through the lenses: the molecule's facts (backend `mol`) and its standard values (`chemReaction` with `data`).
struct LabSpeciesSections: View {
    let workstreamId: String
    let q: String
    let m: JSONValue
    let rows: [JSONValue]
    let off: [String]

    private func on(_ l: String) -> Bool { !off.contains(l) }

    var body: some View {
        let ionic = m["r"]?["ionic"]?.string
        let status = m["acidBase"]?["status"]?.string ?? ""
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Text(m["name"]?.string ?? q).font(.nx(.title3, .semibold)).accessibilityIdentifier("lab-name")
                Text(q).font(.nx(.callout)).foregroundStyle(.secondary)
            }
        }
        if on("structure") {
            LabLens(id: "structure") {
                if let ionic {
                    Text("Ionic: " + ionic)
                } else {
                    let bc = m["bondCounts"]
                    Text("\(Int(bc?["sigma"]?.number ?? 0)) σ and \(Int(bc?["pi"]?.number ?? 0)) π bonds")
                }
                let pol = ChemLab.strings(m["polarity"]).filter { !$0.isEmpty }
                if !pol.isEmpty { Text(pol.joined(separator: ": ")) }
                if let o = m["octetReason"]?.string, !o.isEmpty { Text(o).foregroundStyle(.secondary) }
            }
        }
        if on("shape") {
            LabLens(id: "shape") {
                if let c = m["shape"]?["mg"]?["cell"], let mg = c["mg"]?.string {
                    Text("Shape: " + mg + "; electron domains: " + (c["eg"]?.string ?? ""))
                    Text("\(Int(c["bp"]?.number ?? 0)) bonding and \(Int(c["lp"]?.number ?? 0)) lone pairs around the central atom")
                    Text([c["hyb"]?.string, c["angles"]?.string].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")).foregroundStyle(.secondary)
                } else {
                    Text("No single central atom: the VSEPR and Molecules pages show each atom's shape.").foregroundStyle(.secondary)
                }
            }
        }
        if on("acids") {
            LabLens(id: "acids") {
                Text(status).font(.nx(.callout, .semibold))
                if let why = m["acidBase"]?["why"]?.string, !why.isEmpty { Text(why).foregroundStyle(.secondary) }
            }
        }
        if on("energetics") {
            LabLens(id: "energetics") {
                if rows.isEmpty { Text("Not in the table of standard values.").foregroundStyle(.secondary) }
                ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                    Text("\(r["f"]?.string ?? "")(\(r["state"]?.string ?? "")): ΔHf° \(ChemLab.signed(r["hf"]?.number ?? 0)) kJ mol⁻¹").monospacedDigit()
                }
            }
        }
        if on("gibbs") {
            LabLens(id: "gibbs") {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                    Text("\(r["f"]?.string ?? "")(\(r["state"]?.string ?? "")): S° \(ChemLab.num(r["s"]?.number ?? 0)) J K⁻¹ mol⁻¹").monospacedDigit()
                }
                Text("Search a reaction it takes part in for ΔG and how it changes with temperature.").foregroundStyle(.secondary)
            }
        }
        if on("redox") {
            LabLens(id: "redox") {
                ForEach(Array((m["averageOS"]?.array ?? []).enumerated()), id: \.offset) { _, a in
                    Text("\(a["el"]?.string ?? ""): oxidation state \(ChemLab.signed(a["average"]?.number ?? 0))").monospacedDigit()
                }
            }
        }
        if on("practice") {
            LabLens(id: "practice") {
                LabPractice(workstreamId: workstreamId, units: ["S2.2", status.lowercased().contains("acid") || status.lowercased().contains("base") ? "R3.1" : "", ionic != nil ? "S2.1" : "R1.2"])
            }
        }
        // last: it is the tallest, and the lenses above stay where they were (ChemLabTests "no acids and bases lens", train 8 run 3)
        if on("orbitals") {
            LabLens(id: "orbitals") { LabOrbitals(workstreamId: workstreamId, m: m, q: q) }
        }
    }
}

/// A reaction through the lenses (backend `chemReaction`, nexus core `study/reaction.rs`).
struct LabReactionSections: View {
    let workstreamId: String
    let r: JSONValue
    let off: [String]
    let pinned: Bool
    let pin: () -> Void
    @Binding var temp: Double
    @Binding var ea: Double

    private func on(_ l: String) -> Bool { !off.contains(l) }

    var body: some View {
        let dh = r["energy"]?["dh"]?.number
        let g = r["gibbs"]
        let gdh = g?["dh"]?.number
        let gds = g?["ds"]?.number
        Section {
            VStack(alignment: .leading, spacing: 6) {
                if let n = r["name"]?.string { Text(n).font(.nx(.title3, .semibold)) }
                Text(r["equation"]?.string ?? "")
                    .font(.system(.title3, design: .serif))
                    .textSelection(.enabled)
                    .accessibilityIdentifier("lab-equation")
                HStack(spacing: 6) {
                    if let c = r["class"]?.string { Chip(text: c) }
                    ForEach(ChemLab.strings(r["units"]), id: \.self) { u in Chip(text: u) }
                }
                if let note = r["note"]?.string, !note.isEmpty { Text(note).font(.nx(.footnote)).foregroundStyle(.secondary) }
            }
            Button(pinned ? "Unpin" : "Pin this reaction", systemImage: pinned ? "pin.slash" : "pin") { pin() }
                .accessibilityIdentifier("lab-pin")
        }
        if on("energetics") {
            LabLens(id: "energetics") {
                if let dh {
                    Text("ΔH° = \(ChemLab.signed(dh)) kJ mol⁻¹ (\(dh < 0 ? "exothermic" : "endothermic"))").font(.nx(.callout, .semibold)).accessibilityIdentifier("lab-dh")
                }
                ForEach(ChemLab.strings(r["energy"]?["hess"]), id: \.self) { h in Text(h).font(.system(.footnote, design: .monospaced)) }
                let missing = ChemLab.strings(r["energy"]?["missing"])
                if !missing.isEmpty { Text("No ΔHf° in the table for " + missing.joined(separator: ", ")).foregroundStyle(.secondary) }
                if let b = r["energy"]?["bonds"], let bdh = b["dh"]?.number {
                    Text("From average bond enthalpies: \(ChemLab.num(b["inSum"]?.number ?? 0)) broken − \(ChemLab.num(b["outSum"]?.number ?? 0)) formed = \(ChemLab.signed(bdh)) kJ").monospacedDigit()
                    if let n = b["note"]?.string, !n.isEmpty { Text(n).foregroundStyle(.secondary) }
                } else if let why = r["energy"]?["bondsWhy"]?.string {
                    Text(why).foregroundStyle(.secondary)
                }
            }
        }
        if on("gibbs") {
            LabLens(id: "gibbs") {
                if let gdh, let gds {
                    let dg = ChemLab.dg(gdh, gds, temp)
                    Text("ΔH° \(ChemLab.signed(gdh)) kJ mol⁻¹, ΔS° \(ChemLab.signed(gds)) J K⁻¹ mol⁻¹").monospacedDigit()
                    if let s = g?["dsSum"]?.string, !s.isEmpty { Text(s).font(.system(.footnote, design: .monospaced)).foregroundStyle(.secondary) }
                    HStack {
                        Text("T = \(Int(temp)) K").monospacedDigit().frame(width: 96, alignment: .leading)
                        Slider(value: $temp, in: 200...1500, step: 1).accessibilityIdentifier("lab-T")
                    }
                    Text("ΔG = ΔH − TΔS = \(ChemLab.signed(dg)) kJ mol⁻¹: \(dg < 0 ? "spontaneous" : "not spontaneous") at \(Int(temp)) K")
                        .font(.nx(.callout, .semibold))
                        .accessibilityIdentifier("lab-dg")
                    if let c = g?["cross"]?.number { Text("ΔG changes sign at about \(Int(c.rounded())) K.") }
                    if let v = g?["verdict"]?.string, !v.isEmpty { Text(v).foregroundStyle(.secondary) }
                    LabGibbsPlot(dh: gdh, ds: gds, temp: temp).frame(height: 140)
                } else {
                    Text("Not every substance here has ΔHf° and S° in the table, so there is no ΔG.").foregroundStyle(.secondary)
                }
            }
        }
        if on("equilibrium") {
            LabLens(id: "equilibrium") {
                let q = r["equilibrium"]
                Text(q?["kc"]?.string ?? "").font(.system(.callout, design: .monospaced)).accessibilityIdentifier("lab-kc")
                if let kp = q?["kp"]?.string { Text(kp).font(.system(.callout, design: .monospaced)) }
                Text("Moles of gas: \(Int(q?["gasLeft"]?.number ?? 0)) on the left, \(Int(q?["gasRight"]?.number ?? 0)) on the right")
                if let gdh, let gds {
                    let k = ChemLab.k(gdh, gds, temp)
                    Text("K at \(Int(temp)) K ≈ " + ChemLab.sci(k) + " (from ΔG = −RT ln K)").monospacedDigit()
                }
                ForEach(Array((q?["shifts"]?.array ?? []).enumerated()), id: \.offset) { _, s in
                    VStack(alignment: .leading, spacing: 2) {
                        Text((s["change"]?.string ?? "") + ": " + (s["way"]?.string ?? "")).font(.nx(.callout, .semibold))
                        Text(s["why"]?.string ?? "").font(.nx(.footnote)).foregroundStyle(.secondary)
                    }
                }
                if r["reversible"]?.bool != true { Text("Written as going to completion; the expression shows the pattern.").font(.nx(.footnote)).foregroundStyle(.secondary) }
            }
        }
        if on("kinetics") {
            LabLens(id: "kinetics") {
                let d = dh ?? 0
                let top = max(ea, d + 5, 5)
                HStack {
                    Text("Eₐ = \(Int(ea)) kJ").monospacedDigit().frame(width: 96, alignment: .leading)
                    Slider(value: $ea, in: 5...300, step: 1).accessibilityIdentifier("lab-ea")
                }
                LabProfile(dh: d, ea: top).frame(height: 130)
                Text("Forward barrier \(Int(top)) kJ, back barrier \(Int((top - d).rounded())) kJ. A catalyst lowers both by the same amount; ΔH stays.")
                    .foregroundStyle(.secondary)
                LabMB(temp: temp, ea: top).frame(height: 110)
                Text("Maxwell–Boltzmann at \(Int(temp)) K (green) and \(Int(temp) + 100) K (orange): more particles have E ≥ Eₐ (dashed) when it's hotter, so more collisions succeed.")
                    .font(.nx(.footnote)).foregroundStyle(.secondary)
            }
        }
        if on("acids") {
            let a = r["acids"]
            if let kind = a?["kind"]?.string {
                LabLens(id: "acids") {
                    Text(kind).font(.nx(.callout, .semibold))
                    ForEach(Array((a?["pairs"]?.array ?? []).enumerated()), id: \.offset) { _, p in
                        Text("Conjugate pair: " + (p["acid"]?.string ?? "") + " / " + (p["base"]?.string ?? ""))
                    }
                    if let n = a?["note"]?.string, !n.isEmpty { Text(n).foregroundStyle(.secondary) }
                }
            }
        }
        if on("redox") {
            LabLens(id: "redox") {
                let x = r["redox"]
                ForEach(Array((x?["changes"]?.array ?? []).enumerated()), id: \.offset) { _, c in
                    Text("\(c["el"]?.string ?? "") \(c["from"]?.string ?? "") → \(c["to"]?.string ?? ""): \(c["what"]?.string ?? "") (\(c["wasIn"]?.string ?? "") → \(c["nowIn"]?.string ?? ""))")
                }
                if let o = x?["oxidant"]?.string { Text("Oxidising agent: " + o) }
                if let rd = x?["reductant"]?.string { Text("Reducing agent: " + rd) }
                let halves = ChemLab.strings(x?["halves"])
                if !halves.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(halves, id: \.self) { h in Text(h).font(.system(.footnote, design: .monospaced)) }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("lab-halves")
                }
                if let v = x?["verdict"]?.string, !v.isEmpty { Text(v).foregroundStyle(.secondary) }
            }
        }
        if on("practice") {
            LabLens(id: "practice") {
                LabPractice(workstreamId: workstreamId, units: ChemLab.strings(r["units"]))
            }
        }
    }
}

/// The bank's questions on one of the lens's units that aren't done yet (backend `bankQuestions`, as the laptop's BankStrip).
struct LabPractice: View {
    @Environment(NexusStore.self) private var store
    let workstreamId: String
    let units: [String]
    @State private var unit = ""
    @State private var rows: [BankRow]?

    var body: some View {
        let us = units.filter { !$0.isEmpty }.reduce(into: [String]()) { a, u in if !a.contains(u) { a.append(u) } }
        let u = us.contains(unit) ? unit : (us.first ?? "")
        VStack(alignment: .leading, spacing: 6) {
            if us.count > 1 {
                Picker("Unit", selection: Binding(get: { u }, set: { unit = $0 })) {
                    ForEach(us, id: \.self) { Text($0).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            if u.isEmpty {
                Text("No syllabus unit for this one.").foregroundStyle(.secondary)
            } else if let rows {
                let todo = rows.filter { $0.mark != "done" }
                if todo.isEmpty {
                    Text("No questions on \(u) in your bank yet.").foregroundStyle(.secondary)
                } else {
                    Text("\(u) in your question bank: \(todo.count) not done yet").font(.nx(.callout, .semibold))
                    ForEach(Array(todo.prefix(5))) { q in
                        Text(q.title).lineLimit(2)
                    }
                    Text("Open them in the Question bank.").font(.nx(.footnote)).foregroundStyle(.secondary)
                }
            } else {
                ProgressView()
            }
        }
        .task(id: u) {
            guard !u.isEmpty else { return }
            rows = nil
            var f = BankFilter()
            f.unit = u
            rows = await BankLibrary.shared.questions(workstreamId, f, folder: store.folder)
        }
    }
}

/// ΔG against T (a straight line, ΔG = ΔH − TΔS), the dashed line ΔG = 0 and the dot at the slider's T.
struct LabGibbsPlot: View {
    let dh: Double
    let ds: Double
    let temp: Double

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let g0 = ChemLab.dg(dh, ds, 200)
            let g1 = ChemLab.dg(dh, ds, 1500)
            let lo = min(0, g0, g1)
            let span = max(max(0, g0, g1) - lo, 1)
            let y = { (gv: Double) -> CGFloat in ChemLab.plotY(gv, lo: lo, span: span, h: h, pad: 8, room: 16) }
            let x = { (t: Double) -> CGFloat in CGFloat((t - 200) / 1300) * w }
            ZStack(alignment: .topLeading) {
                Path { p in
                    p.move(to: CGPoint(x: 0, y: y(0)))
                    p.addLine(to: CGPoint(x: w, y: y(0)))
                }
                .stroke(Color.secondary.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                Path { p in
                    p.move(to: CGPoint(x: 0, y: y(g0)))
                    p.addLine(to: CGPoint(x: w, y: y(g1)))
                }
                .stroke(Theme.accent, lineWidth: 2)
                Circle().fill(Theme.accent).frame(width: 9, height: 9).position(x: x(temp), y: y(ChemLab.dg(dh, ds, temp)))
                Text("ΔG = 0").font(.caption2).foregroundStyle(.secondary).position(x: 28, y: y(0) - 9)
                Text("200 K").font(.caption2).foregroundStyle(.secondary).position(x: 20, y: h - 2)
                Text("1500 K").font(.caption2).foregroundStyle(.secondary).position(x: w - 24, y: h - 2)
            }
        }
        .accessibilityHidden(true)
    }
}

/// The energy profile: reactants at 0, the peak at Eₐ, products at ΔH.
struct LabProfile: View {
    let dh: Double
    let ea: Double

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let lo = min(0, dh)
            let span = max(ea - lo, 1)
            let y = { (e: Double) -> CGFloat in ChemLab.plotY(e, lo: lo, span: span, h: h, pad: 10, room: 26) }
            ZStack(alignment: .topLeading) {
                Path { p in
                    p.move(to: CGPoint(x: 0, y: y(0)))
                    p.addLine(to: CGPoint(x: w * 0.25, y: y(0)))
                    p.addQuadCurve(to: CGPoint(x: w * 0.5, y: y(ea)), control: CGPoint(x: w * 0.4, y: y(ea)))
                    p.addQuadCurve(to: CGPoint(x: w * 0.75, y: y(dh)), control: CGPoint(x: w * 0.6, y: y(ea)))
                    p.addLine(to: CGPoint(x: w, y: y(dh)))
                }
                .stroke(Theme.accent, lineWidth: 2)
                Text("reactants").font(.caption2).foregroundStyle(.secondary).position(x: w * 0.12, y: y(0) - 9)
                Text("products").font(.caption2).foregroundStyle(.secondary).position(x: w * 0.88, y: y(dh) - 9)
                Text("Eₐ").font(.caption2).foregroundStyle(.secondary).position(x: w * 0.5, y: y(ea) - 9)
            }
        }
        .accessibilityHidden(true)
    }
}

/// A schematic Maxwell–Boltzmann curve at T and T + 100 K (each with the same area), and Eₐ as a dashed line.
struct LabMB: View {
    let temp: Double
    let ea: Double

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let ex = CGFloat(ChemLab.eaPlace(ea)) * w
            ZStack {
                curve(temp, base: temp, w, h).stroke(Theme.accent, lineWidth: 2)
                curve(temp + 100, base: temp, w, h).stroke(Color.orange, lineWidth: 2)
                Path { p in
                    p.move(to: CGPoint(x: ex, y: 0))
                    p.addLine(to: CGPoint(x: ex, y: h))
                }
                .stroke(Color.secondary.opacity(0.7), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            }
        }
        .accessibilityHidden(true)
    }

    /// f(E) ∝ √E e^(−E/kT) / (kT)^1.5 on E from 0 to 1, scaled so the curve at `base` peaks near the top
    private func curve(_ t: Double, base: Double, _ w: CGFloat, _ h: CGFloat) -> Path {
        let kt = 0.25 * t / 298
        let k0 = 0.25 * base / 298
        let peak = sqrt(0.5) * exp(-0.5) / k0
        var path = Path()
        for i in 0...80 {
            let e = Double(i) / 80
            let f = sqrt(e) * exp(-e / kt) / pow(kt, 1.5)
            let pt = CGPoint(x: CGFloat(e) * w, y: ChemLab.plotY(f / peak, lo: 0, span: 1, h: h, pad: 0, room: 6))
            if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        return path
    }
}

/// The Orbitals lens (Dec 9 2026, the laptop's LabOrbitals.tsx, nexus 497pz8): the substance's σ and π bonds and hybrids, which of
/// Learn's bonding animations fits it (its own molecular orbital diagram for two like atoms, H₂ to Ne₂; else the hybrids laid
/// over the closest of methane, ethene, ethyne and benzene), and the two Learn lessons that play them (Learn's own scenes:
/// play, pause, scrub, Your turn), opened here.
struct LabOrbitals: View {
    let workstreamId: String
    let m: JSONValue
    let q: String
    @Environment(NexusStore.self) private var store
    @State private var lesson: String?

    static let hybridLesson = "chem-S2.2-sigma-pi-hybridisation"
    static let moLesson = "chem-S2.2-molecular-orbitals"

    /// the MO molecule (two like atoms from H to Ne, maybe an ion) and the hybrid picture closest to it
    static func pick(_ m: JSONValue) -> (mo: String?, kind: String, exact: Bool) {
        let atoms = (m["r"]?["g"]?["atoms"]?.array ?? []).compactMap(\.string)
        let ch = Int(m["r"]?["charge"]?.number ?? 0)
        let ion = ch == 0 ? "" : ch == 1 ? "+" : ch == -1 ? "-" : ch == -2 ? " 2-" : "?"
        let light = ["H", "He", "Li", "Be", "B", "C", "N", "O", "F", "Ne"]
        let mo = atoms.count == 2 && atoms[0] == atoms[1] && light.contains(atoms[0]) && ion != "?" ? "\(atoms[0])₂\(ion)" : nil
        let parts = m["atoms"]?.array ?? []
        let cs = parts.filter { $0["el"]?.string == "C" }
        let nH = atoms.filter { $0 == "H" }.count
        let exact: [String: String] = ["C1H4": "methane", "C2H4": "ethene", "C2H2": "ethyne", "C6H6": "benzene"]
        if let k = exact["C\(cs.count)H\(nH)"], atoms.count == cs.count + nH { return (mo, k, true) }
        let central = Int(m["r"]?["central"]?.number ?? -1)
        let hybs = (cs.isEmpty ? (parts.indices.contains(central) ? [parts[central]] : []) : cs).compactMap { $0["hyb"]?.string }
        let ring = m["r"]?["g"]?["ring"]?.bool ?? false
        let kind = hybs.contains("sp") ? "ethyne" : hybs.contains("sp²") ? (ring && cs.count >= 6 ? "benzene" : "ethene") : "methane"
        return (mo, kind, false)
    }

    var body: some View {
        let p = Self.pick(m)
        let bc = m["bondCounts"]
        let name = m["name"]?.string ?? q
        let hybs = Array(Set((m["atoms"]?.array ?? []).filter { $0["el"]?.string != "H" }.compactMap { a -> String? in
            guard let h = a["hyb"]?.string, !h.isEmpty, let el = a["el"]?.string else { return nil }
            return "\(el) \(h)"
        })).sorted()
        VStack(alignment: .leading, spacing: 8) {
            Text("\(Int(bc?["sigma"]?.number ?? 0)) σ, \(Int(bc?["pi"]?.number ?? 0)) π" + (hybs.isEmpty ? "" : " · " + hybs.joined(separator: ", ")))
                .accessibilityIdentifier("lab-orb-facts")
            Text(p.exact ? "The hybrids laid over: \(name) itself." : "The hybrids laid over: the closest picture is \(p.kind)\(hybs.isEmpty ? "" : ", as \(name) has \(hybs.joined(separator: ", "))").")
                .foregroundStyle(.secondary)
            if let mo = p.mo { Text("Molecular orbitals: \(mo) has its own diagram (bond order, magnetism).").foregroundStyle(.secondary) }
            HStack(spacing: 10) {
                Button { lesson = Self.hybridLesson } label: { Label("Hybrids, σ and π", systemImage: "play.fill") }
                    .accessibilityIdentifier("lab-orb-overlay")
                Button { lesson = Self.moLesson } label: { Label(p.mo == nil ? "Bond energy, orbitals" : "\(p.mo!)'s orbitals", systemImage: "play.fill") }
                    .accessibilityIdentifier("lab-orb-mo")
            }
            .buttonStyle(.bordered)
        }
        .sheet(item: Binding(get: { lesson.map { LessonId(id: $0) } }, set: { lesson = $0?.id })) { l in
            NavigationStack {
                if let w = store.workstream(workstreamId) {
                    LearnView(workstream: w, at: l.id)
                        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { lesson = nil } } }
                }
            }
        }
    }

    private struct LessonId: Identifiable { let id: String }
}
