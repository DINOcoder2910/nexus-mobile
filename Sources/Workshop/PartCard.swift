import SwiftUI
import NexusCore

/// The picked part (the laptop's PartCard): what it is, how many are ready, its newest file, and what to do about it. At the
/// foot of the lists, or in their place on the iPhone. Changing a printed or made part with Claude is in the page's bar.
struct PartCard: View {
    @Environment(\.openURL) private var openURL
    @Environment(\.space) private var space
    let build: Workshop.Build
    let part: Workshop.Part?
    /// a piece of the model the parts list doesn't have
    let piece: String?
    /// its size as the model has it, in mm
    let size: String?
    let inModel: Bool
    /// the step open beside it, which can use this part
    let step: Workshop.Step?
    let close: () -> Void
    let hide: () -> Void
    let edit: () -> Void
    let set: ([(String, JSONValue)]) -> Void
    let queue: () -> Void
    let openFile: (Workshop.File) -> Void
    let add: () -> Void
    let addToStep: () -> Void
    let ask: () -> Void
    var changed: Workshop.Change?
    var openChange: (Workshop.Change) -> Void = { _ in }
    /// to it in the Dry run, when it stands on the bench
    var onBench: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            head
            if let part { known(part) } else { unknown }
        }
        .padding(.leading, space.colPad)
        .padding(.trailing, max(6, space.colPad - 12))
        .padding(.top, 6)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("part-card")
    }

    private var head: some View {
        HStack(alignment: .center, spacing: 10) {
            if let part { PartDot(status: part.status) }
            Text(part?.name ?? build.name(node: piece ?? "")).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("part-name")
            Spacer(minLength: 4)
            if part != nil {
                icon("pencil", "Change this part", id: "part-edit", run: edit)
            }
            icon("xmark", "Close", id: "part-close", run: close)
        }
    }

    private func icon(_ name: String, _ words: String, id: String, run: @escaping () -> Void) -> some View {
        Button(action: run) { Image(systemName: name).font(.system(size: 14, weight: .medium)).foregroundStyle(Kit.muted).frame(width: 44, height: 44).contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .accessibilityLabel(words)
            .accessibilityIdentifier(id)
    }

    @ViewBuilder private var unknown: some View {
        Text((size.map { "\($0) mm. " } ?? "") + "It isn’t on the parts list yet.").font(.nx(.callout)).foregroundStyle(Kit.muted)
        HStack(spacing: 8) {
            Button("Add it to the list", action: add).buttonStyle(KitButtonStyle(small: true)).accessibilityIdentifier("part-add")
            if let onBench { Button("In the Dry run", action: onBench).buttonStyle(KitButtonStyle(small: true)).accessibilityIdentifier("part-bench") }
        if inModel { Button("Hide", action: hide).buttonStyle(KitButtonStyle(kind: .plain, small: true)).accessibilityIdentifier("part-hide") }
        }
    }

    @ViewBuilder private func known(_ p: Workshop.Part) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(facts(p), id: \.0) { f in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(f.0).font(.nx(.footnote)).foregroundStyle(Kit.muted).frame(width: 72, alignment: .leading)
                    Text(f.1).font(.nx(.footnote)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
            if let f = p.printFile ?? p.files.first {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(f.kind == "print" ? "Print file" : "CAD file").font(.nx(.footnote)).foregroundStyle(Kit.muted).frame(width: 72, alignment: .leading)
                    Button(f.name) { openFile(f) }.buttonStyle(.plain).font(.nx(.footnote, .medium)).foregroundStyle(Theme.accent).lineLimit(1).truncationMode(.middle)
                        .accessibilityIdentifier("part-file")
                }
            }
            if let c = changed {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("Change").font(.nx(.footnote)).foregroundStyle(Kit.muted).frame(width: 72, alignment: .leading)
                    Button(c.state == .made ? "Ready to look at" : c.state == .kept ? "See before and after" : "Asked") { openChange(c) }
                        .buttonStyle(.plain).font(.nx(.footnote, .medium)).foregroundStyle(Theme.accent)
                        .accessibilityIdentifier("part-change")
                }
            }
        }
        if p.how != .kit { count(p) }
        actions(p)
    }

    private func facts(_ p: Workshop.Part) -> [(String, String)] {
        var out: [(String, String)] = []
        let of = [p.material, p.settings].filter { !$0.isEmpty }.joined(separator: ", ")
        let got = p.status == .ready || p.how == .kit ? p.how.words : p.how.todo.prefix(1).uppercased() + p.how.todo.dropFirst()
        out.append((got, of.isEmpty ? (p.how == .print ? "No material set" : "") : of))
        let dims = p.size.isEmpty ? size ?? "" : p.size
        if !dims.isEmpty { out.append(("Size", "\(dims) mm")) }
        if let c = p.cost {
            let each = Workshop.money(c, build.sum.currency)
            out.append(("Price", p.qty > 1 ? "\(each) each, \(Workshop.money(c * p.qty, build.sum.currency)) for \(Workshop.figure(p.qty))" : each))
        }
        if !p.supplier.isEmpty { out.append(("From", p.supplier)) }
        if let f = p.failed, p.status != .ready { out.append(("Last failed", Days.label(f))) }
        if !p.note.isEmpty { out.append(("Note", p.note)) }
        return out
    }

    private func count(_ p: Workshop.Part) -> some View {
        HStack(spacing: 6) {
            Text("Ready").font(.nx(.footnote)).foregroundStyle(Kit.muted).frame(width: 72, alignment: .leading)
            icon("minus", "One fewer ready", id: "part-fewer") { set([("have", .number(max(0, p.ready - 1)))]) }
                .disabled(p.ready <= 0).opacity(p.ready <= 0 ? 0.4 : 1)
            Text("\(Workshop.figure(p.ready)) of \(Workshop.figure(p.qty))").font(.nx(.callout, .semibold)).monospacedDigit().foregroundStyle(Kit.ink)
                .accessibilityIdentifier("part-ready")
            icon("plus", "One more ready", id: "part-more") { set([("have", .number(p.ready + 1))]) }
        }
    }

    private func actions(_ p: Workshop.Part) -> some View {
        // one row where it fits, else one under the other
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { buttons(p) }
            VStack(alignment: .leading, spacing: 8) { buttons(p) }
        }
    }

    @ViewBuilder private func buttons(_ p: Workshop.Part) -> some View {
        if let step, !step.parts.contains(p.id) {
            Button("Add to this step", action: addToStep).buttonStyle(KitButtonStyle(small: true)).accessibilityIdentifier("step-use")
        }
        if p.how == .print && p.status == .missing {
            Button("Queue the print", action: queue).buttonStyle(KitButtonStyle(small: true)).accessibilityIdentifier("part-queue")
                .accessibilityHint("Adds it to the print queue. You start the print yourself.")
        }
        if p.how == .buy && p.status == .missing {
            Button("Mark ordered") { set([("state", .string("ordered"))]) }.buttonStyle(KitButtonStyle(small: true)).accessibilityIdentifier("part-ordered")
        }
        if let u = URL(string: p.link), u.scheme?.hasPrefix("http") == true {
            Button("Shop page") { openURL(u) }.buttonStyle(KitButtonStyle(kind: .plain, small: true))
        }
        if p.how == .buy || p.how == .kit {
            Button { ask() } label: { Label("Ask about it", systemImage: "sparkles") }.buttonStyle(KitButtonStyle(kind: .claude, small: true))
                .accessibilityLabel("Ask Claude about it").accessibilityIdentifier("part-ask")
        }
        if inModel { Button("Hide", action: hide).buttonStyle(KitButtonStyle(kind: .plain, small: true)).accessibilityIdentifier("part-hide") }
    }
}

/// A part added or changed (the laptop's PartForm).
struct PartForm: View {
    enum Subject: Identifiable {
        case new, part(Workshop.Part)
        var id: String { if case .part(let p) = self { return p.id }; return "" }
    }

    @Environment(\.dismiss) private var dismiss
    let part: Workshop.Part?
    let groups: [String]
    let currency: String
    let save: ([(String, JSONValue)]) -> Void
    @State private var name: String
    @State private var how: Workshop.How
    @State private var qty: String
    @State private var cost: String
    @State private var group: String
    @State private var material: String
    @State private var settings: String
    @State private var supplier: String
    @State private var link: String
    @State private var note: String

    init(subject: Subject, build: Workshop.Build?, save: @escaping ([(String, JSONValue)]) -> Void) {
        var p: Workshop.Part?
        if case .part(let x) = subject { p = x }
        part = p
        var seen: [String] = []
        for g in (build?.parts ?? []).map(\.group) where !g.isEmpty && !seen.contains(g) { seen.append(g) }
        groups = seen
        currency = build?.sum.currency ?? "INR"
        self.save = save
        _name = State(initialValue: p?.name ?? "")
        _how = State(initialValue: p?.how ?? .print)
        _qty = State(initialValue: Workshop.figure(p?.qty ?? 1))
        _cost = State(initialValue: p?.cost.map { Workshop.figure($0) } ?? "")
        _group = State(initialValue: p?.group ?? "")
        _material = State(initialValue: p?.material ?? "")
        _settings = State(initialValue: p?.settings ?? "")
        _supplier = State(initialValue: p?.supplier ?? "")
        _link = State(initialValue: p?.link ?? "")
        _note = State(initialValue: p?.note ?? "")
    }

    private var ok: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty && Workshop.number(qty).ok && Workshop.number(cost).ok }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name).accessibilityIdentifier("part-f-name")
                    Picker("How you get it", selection: $how) {
                        ForEach(Workshop.How.allCases, id: \.self) { Text($0.words).tag($0) }
                    }
                }
                Section {
                    row("How many", $qty, "1", id: "part-f-qty").keyboardType(.decimalPad)
                    row("Price of one", $cost, "Not known yet", id: "part-f-cost").keyboardType(.decimalPad)
                } footer: { if !Workshop.number(qty).ok || !Workshop.number(cost).ok { Text("How many and the price are numbers.") } }
                Section {
                    row("Belongs to", $group, "Intake", id: "part-f-group")
                    if !groups.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(groups, id: \.self) { g in
                                    Button(g) { group = g }.buttonStyle(KitButtonStyle(kind: .tone, small: true)).accessibilityAddTraits(g == group ? .isSelected : [])
                                }
                            }
                        }
                    }
                    row(how == .print ? "Filament" : "Material", $material, how == .print ? "PETG" : "", id: "part-f-material")
                    if how == .print { row("Print settings", $settings, "4 walls, 40% gyroid", id: "part-f-settings") }
                }
                Section {
                    row("Bought from", $supplier, "The shop's name", id: "part-f-supplier")
                    row("Shop page", $link, "https://", id: "part-f-link").keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    WrittenField(text: $note, placeholder: "Note", oneLine: false, id: "part-f-note")
                }
                if let part {
                    Section {
                        Button("Take it off the list", role: .destructive) {
                            save([("part", .object([("id", .string(part.id))])), ("remove", .bool(true))])
                            dismiss()
                        }
                        .accessibilityIdentifier("part-remove")
                    }
                }
            }
            .navigationTitle(part == nil ? "Add a part" : "Change this part")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(part == nil ? "Add" : "Save", action: done).disabled(!ok).accessibilityIdentifier("part-save")
                }
            }
        }
    }

    private func row(_ label: String, _ text: Binding<String>, _ hint: String, id: String) -> some View {
        LabeledContent(label) { TextField(hint, text: text).multilineTextAlignment(.trailing).accessibilityLabel(label).accessibilityIdentifier(id) }
    }

    private func done() {
        var row: [(String, JSONValue)] = []
        if let part { row.append(("id", .string(part.id))) }
        row.append(("name", .string(name)))
        row.append(("how", .string(how.rawValue)))
        row.append(("qty", .number(Workshop.number(qty).value ?? 1)))
        // an emptied box takes the value off the part
        row.append(("cost", Workshop.number(cost).value.map { .number($0) } ?? .null))
        row.append(("group", .string(group)))
        row.append(("material", .string(material)))
        row.append(("settings", .string(settings)))
        row.append(("supplier", .string(supplier)))
        row.append(("link", .string(link)))
        row.append(("note", .string(note)))
        save([("part", .object(row))])
        dismiss()
    }
}
