import NexusCore
import SwiftUI

/// A part touched in the drawing: what it can be made to do now, its numbers, and where each pin goes. A wire: its two ends.
struct DryPartSheet: View {
    @Environment(\.dismiss) private var dismiss
    let model: DryModel
    /// to its row in the build's parts list
    let toRow: (String) -> Void
    @State private var naming = false
    @State private var name = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    switch model.picked {
                    case .part(let p): part(p)
                    case .wire(let w): wire(w)
                    case nil: EmptyView()
                    }
                }
                .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Kit.page)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("dry-part-done") } }
            .alert("The part’s name", isPresented: $naming) {
                TextField("Name", text: $name)
                Button("Save") { rename() }
                Button("Cancel", role: .cancel) {}
            }
        }
    }

    private var title: String {
        switch model.picked {
        case .part(let p): return p.name
        case .wire: return "A wire"
        case nil: return ""
        }
    }

    @ViewBuilder private func part(_ p: DryRun.Part) -> some View {
        HStack {
            Text(p.kind).font(.nx(.footnote)).foregroundStyle(Kit.muted)
            Spacer()
            if p.mine {
                Menu {
                    Button { name = p.name; naming = true } label: { Label("Rename", systemImage: "pencil") }
                    if let row = p.row { Button { dismiss(); toRow(row) } label: { Label("Its row in the parts list", systemImage: "list.bullet") } }
                    Button(role: .destructive) { dismiss(); Task { await model.save([DryRun.op("dropPart", [("id", .string(p.id))])]) } } label: { Label("Take it off the bench", systemImage: "trash") }
                } label: { Image(systemName: "ellipsis").foregroundStyle(Kit.ink).frame(width: 44, height: 44).contentShape(Rectangle()) }
                    .accessibilityLabel("More with \(p.name)").accessibilityIdentifier("dry-part-more")
            }
        }
        if !p.acts.isEmpty {
            DryHead("Do it now")
            ForEach(p.acts) { a in act(a, p) }
        }
        if !p.settings.isEmpty {
            DryHead("Its numbers").padding(.top, 8)
            ForEach(p.settings) { s in setting(s, p) }
        }
        if !p.pins.isEmpty {
            DryHead("Where it goes").padding(.top, 8)
            ForEach(p.pins) { q in
                ForEach(q.to, id: \.wire) { e in
                    Button { model.pick(wire: e.wire) } label: {
                        HStack { Text(q.label).foregroundStyle(Kit.ink); Spacer(minLength: 10); Text("\(e.name) \(e.label)").foregroundStyle(Kit.muted); Image(systemName: "chevron.right").foregroundStyle(Kit.faint) }
                            .font(.nx(.callout)).frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("dry-pin")
                }
            }
        }
    }

    @ViewBuilder private func act(_ a: DryRun.Act, _ p: DryRun.Part) -> some View {
        switch a.how {
        case .hold, .once:
            DryButton(a.label, id: "dry-act-\(a.key)", wide: false) {
                model.act(p.id, a, "down")
                if a.how == .once { model.act(p.id, a, "up"); return }
                // a press as long as a finger's
                Task { try? await Task.sleep(for: .milliseconds(300)); model.act(p.id, a, "up") }
            }
        case .set:
            if a.choices.isEmpty {
                DryNumber(label: a.label, value: a.value ?? .number(a.min ?? 0), unit: a.unit, min: a.min, max: a.max, note: nil, id: "dry-act-\(a.key)") { v in
                    model.act(p.id, a, "down", v)
                    model.act(p.id, a, "up")
                }
            } else {
                Menu(a.label) { ForEach(a.choices, id: \.self) { c in Button(c) { model.act(p.id, a, "down", .string(c)); model.act(p.id, a, "up") } } }.frame(minHeight: 44)
            }
        }
    }

    @ViewBuilder private func setting(_ s: DryRun.Setting, _ p: DryRun.Part) -> some View {
        let id = "dry-set-\(s.key)"
        if let on = s.value.bool {
            Toggle(s.label, isOn: Binding(get: { on }, set: { model.set(p.id, s.key, .bool($0)) })).font(.nx(.callout)).frame(minHeight: 44).accessibilityIdentifier(id)
        } else if !s.choices.isEmpty {
            HStack {
                Text(s.label).font(.nx(.callout)).foregroundStyle(Kit.ink)
                Spacer()
                Picker(s.label, selection: Binding(get: { s.value.string ?? s.value.number.map(DryRun.figure) ?? "" }, set: { c in model.set(p.id, s.key, s.value.number == nil ? .string(c) : .number(Double(c) ?? 0)) })) {
                    ForEach(s.choices, id: \.self) { Text($0).tag($0) }
                }
                .labelsHidden().accessibilityIdentifier(id)
            }
            .frame(minHeight: 44)
        } else {
            DryNumber(label: s.own ? "\(s.label), changed" : s.label, value: s.value, unit: s.unit, min: s.min, max: s.max, note: s.note, id: id) { model.set(p.id, s.key, $0) }
        }
    }

    @ViewBuilder private func wire(_ w: DryRun.Wire) -> some View {
        Text(w.off ? "Loose at the moment" : "Both ends are on").font(.nx(.footnote)).foregroundStyle(Kit.muted)
        ForEach(w.ends, id: \.part) { e in
            Button { model.pick(part: e.part) } label: {
                HStack { Text(e.label).foregroundStyle(Kit.ink); Spacer(); Text(e.name).foregroundStyle(Kit.muted); Image(systemName: "chevron.right").foregroundStyle(Kit.faint) }
                    .font(.nx(.callout)).frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        if w.off { DryButton("Put it back on", id: "dry-wire-on", wide: false) { model.attempt(nil); dismiss() } } else {
            DryButton("See what happens without it", id: "dry-wire-off", wide: false) { model.pull(w.id); dismiss() }
        }
        if w.mine { Button("Take this wire off the bench", role: .destructive) { dismiss(); Task { await model.save([DryRun.op("dropWire", [("id", .string(w.id))])]) } }.font(.nx(.callout)).frame(minHeight: 44) }
    }

    private func rename() {
        let to = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard case .part(let p) = model.picked, !to.isEmpty, to != p.name else { return }
        Task { await model.save([DryRun.op("rename", [("id", .string(p.id)), ("name", .string(to))])]) }
    }
}

/// A part to put on the bench, by what it is for.
struct DryAdd: View {
    @Environment(\.dismiss) private var dismiss
    let kinds: [DryRun.Kind]
    let add: (String) -> Void
    @State private var find = ""

    var body: some View {
        let words = find.lowercased()
        let list = words.isEmpty ? kinds : kinds.filter { $0.name.lowercased().contains(words) || $0.group.lowercased().contains(words) }
        let groups = list.reduce(into: [String]()) { g, k in if !g.contains(k.group) { g.append(k.group) } }
        NavigationStack {
            List {
                ForEach(groups, id: \.self) { g in
                    Section(g) { ForEach(list.filter { $0.group == g }) { k in Button(k.name) { add(k.id); dismiss() }.foregroundStyle(Kit.ink).accessibilityIdentifier("dry-kind-\(k.id)") } }
                }
            }
            .searchable(text: $find, prompt: "Find a part")
            .navigationTitle("Add a part")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}
