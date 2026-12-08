import SwiftUI
import NexusCore

/// One pick list of a filter sheet: its title, its choices (without an "any" line), and the value it sets: one choice, or
/// several joined by "|" as the laptop's bank takes them (any of them matches). `single` lists take one choice at a time.
struct BankFilterList: Identifiable {
    var key: String
    var title: String
    var options: BankView.Options
    var value: Binding<String>
    var single = false
    var id: String { key }

    var picked: [String] { value.wrappedValue.split(separator: "|").map(String.init) }

    /// how many choices are picked over all the lists (the Filters button's number)
    static func count(_ lists: [BankFilterList]) -> Int {
        var n: Int = 0
        for l in lists { n += l.picked.count }
        return n
    }

    func label(_ v: String) -> String { options.first { $0.id == v }?.label ?? v }

    /// a choice tapped: on, or off again
    func toggle(_ v: String) {
        if single {
            value.wrappedValue = value.wrappedValue == v ? "" : v
        } else {
            value.wrappedValue = BankView.toggled(value.wrappedValue, v)
        }
    }

    /// one choice taken off (the chips under the find field)
    func remove(_ v: String) {
        value.wrappedValue = picked.filter { $0 != v }.joined(separator: "|")
    }
}

/// A quick pick at the top of the sheet: a few filters at once in one tap (Not done yet, My hard ones, Ran over time, ...).
struct BankFilterPreset: Identifiable {
    var id: String
    var label: String
    var icon: String
    var isOn: Bool
    var toggle: () -> Void
}

/// The question bank's filters on the iPad and iPhone, in one sheet (Dec 6 2026, his ask from Dec 2): every list open at once,
/// each choice a chip you tap on and off (several in a list, the sheet stays open), quick picks at the top, how many match as
/// you go, and Clear all. The list behind it follows every tap. The same sheet finds papers.
struct BankFilterSheet: View {
    var title: String
    /// "12 questions" / "4 papers": what the filters keep now
    var countText: String
    /// "bank-opt" for the questions' sheet, "bank-popt" for the papers'
    var idPrefix: String
    var presets: [BankFilterPreset] = []
    var lists: [BankFilterList]
    var anyOn: Bool
    var clear: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var unitFind = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if !presets.isEmpty { quickPicks }
                    ForEach(lists) { l in section(l) }
                }
                .padding(.horizontal, 18).padding(.vertical, 14)
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Clear all", action: clear)
                        .disabled(!anyOn)
                        .accessibilityIdentifier(idPrefix + "-clear")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                        .accessibilityIdentifier(idPrefix + "-done")
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button { dismiss() } label: {
                    Text("Show \(countText)")
                        .font(.nx(.body, .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
                .padding(.horizontal, 18).padding(.vertical, 10)
                .background(.bar)
                .accessibilityIdentifier(idPrefix + "-show")
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private var quickPicks: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Quick picks").font(.nx(.subheadline, .semibold)).foregroundStyle(.secondary)
            FlowRow(spacing: 8) {
                ForEach(presets) { p in
                    Button(action: p.toggle) {
                        HStack(spacing: 5) {
                            Image(systemName: p.isOn ? "checkmark" : p.icon).imageScale(.small)
                            Text(p.label).lineLimit(1)
                        }
                        .modifier(BankChipLook(on: p.isOn))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(p.isOn ? .isSelected : [])
                    .accessibilityIdentifier(idPrefix + "-quick-" + p.id)
                }
            }
        }
    }

    private func section(_ l: BankFilterList) -> some View {
        let picked = l.picked
        let many = l.key == "unit" && l.options.count > 12
        let f = unitFind.trimmingCharacters(in: .whitespaces).lowercased()
        let shown = many && !f.isEmpty ? l.options.filter { $0.label.lowercased().contains(f) || picked.contains($0.id) } : l.options
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(l.title).font(.nx(.subheadline, .semibold)).foregroundStyle(.secondary)
                if !picked.isEmpty {
                    Text("\(picked.count) picked").font(.nx(.caption, .medium)).foregroundStyle(Theme.accent)
                }
                Spacer(minLength: 8)
                if !picked.isEmpty {
                    Button("Any") { l.value.wrappedValue = "" }
                        .font(.nx(.callout))
                        .buttonStyle(.borderless)
                        .accessibilityIdentifier("\(idPrefix)-any-\(l.key)")
                }
            }
            if many {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary).imageScale(.small)
                    TextField("Find a unit", text: $unitFind)
                        .textFieldStyle(.plain)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .accessibilityIdentifier(idPrefix + "-find-unit")
                }
                .font(.nx(.callout))
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 8))
            }
            FlowRow(spacing: 8) {
                ForEach(shown, id: \.id) { o in
                    let on = picked.contains(o.id)
                    Button { l.toggle(o.id) } label: {
                        HStack(spacing: 5) {
                            if on { Image(systemName: "checkmark").imageScale(.small) }
                            Text(Self.short(o.label)).lineLimit(1)
                        }
                        .modifier(BankChipLook(on: on))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(o.label)
                    .accessibilityAddTraits(on ? .isSelected : [])
                    .accessibilityIdentifier("\(idPrefix)-\(l.key)-\(o.id)")
                }
            }
        }
    }

    /// a long unit title cut so its chip fits a line
    static func short(_ s: String) -> String { s.count > 40 ? String(s.prefix(38)) + "…" : s }
}

/// A filter chip's look: tinted with a check when on, plain when off.
struct BankChipLook: ViewModifier {
    var on: Bool
    func body(content: Content) -> some View {
        content
            .font(.nx(.callout, on ? .semibold : .regular))
            .foregroundStyle(on ? Theme.accent : .primary)
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(on ? Theme.accent.opacity(0.15) : Color(uiColor: .tertiarySystemFill), in: Capsule())
            .overlay(Capsule().strokeBorder(on ? Theme.accent.opacity(0.55) : .clear, lineWidth: 1))
            .contentShape(Capsule())
    }
}

/// What the filters keep, under the find field: a chip for each choice picked (tap to take it off), and Clear.
struct BankPickedChips: View {
    var lists: [BankFilterList]
    var idPrefix: String
    var clear: () -> Void

    var body: some View {
        FlowRow(spacing: 6) {
            ForEach(lists) { l in
                ForEach(l.picked, id: \.self) { v in
                    Button { l.remove(v) } label: {
                        HStack(spacing: 4) {
                            Text(BankFilterSheet.short(l.single ? "\(l.title): \(l.label(v))" : l.label(v))).lineLimit(1)
                            Image(systemName: "xmark").imageScale(.small)
                        }
                        .font(.nx(.caption, .semibold))
                        .foregroundStyle(Theme.accent)
                        .padding(.horizontal, 9).padding(.vertical, 5)
                        .background(Theme.accent.opacity(0.14), in: Capsule())
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Take off \(l.title): \(l.label(v))")
                    .accessibilityIdentifier("\(idPrefix)-on-\(l.key)-\(v)")
                }
            }
            Button("Clear all", action: clear)
                .font(.nx(.caption, .medium))
                .buttonStyle(.borderless)
                .padding(.vertical, 5)
                .accessibilityIdentifier(idPrefix + "-on-clear")
        }
    }
}
