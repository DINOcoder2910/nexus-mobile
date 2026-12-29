import SwiftUI
import NexusCore

/// A build's 3D model with its tools lying on it (the laptop's ModelTools): where it is looked at from at the top left, what it can
/// show at the top right, taking it apart at its foot. What the sliders move is kept here, so moving one never draws the lists again.
struct BuildStage: View {
    let build: Workshop.Build
    let model: Model3D
    let joints: [ModelJoint]
    /// the pieces lit, and the only ones solid
    let lit: Set<String>
    let focus: Set<String>?
    let tag: ModelView.Tag?
    @Binding var hidden: Set<String>
    @Binding var full: Bool
    let pick: (String?) -> Void

    @Environment(\.space) private var space
    @State private var side = ModelView.Side.whole
    @State private var recentre = 0
    @State private var stands = false
    @State private var apart = 0.0
    @State private var cut: Double?
    @State private var moving = false
    @State private var values: [String: Double] = [:]

    private var movable: [ModelJoint] { joints.filter(\.movable) }
    private var many: Bool { model.parts.count > 1 }

    var body: some View {
        ModelView(model: model, selected: lit, onSelect: pick, explode: apart, hidden: hidden, focus: focus,
                  tints: stands ? tints : [:], joints: joints, values: values, cut: cut, side: side, recentre: recentre, tag: tag)
            // clear of the tools at its head and the slider at its foot
            .padding(.top, 48)
            .padding(.bottom, many ? 44 : 0)
            .overlay(alignment: .top) { head }
            .overlay(alignment: .bottom) { under }
    }

    private var tints: [String: UIColor] {
        let dark = UITraitCollection(userInterfaceStyle: .dark)
        var out: [String: UIColor] = [:]
        for p in model.parts { out[p.name] = PartDot.tint(build.part(node: p.name)?.status ?? .missing).resolvedColor(with: dark) }
        return out
    }

    // MARK: over it

    /// always one row: where the words don't fit, the tools are in a menu
    private var head: some View {
        ViewThatFits(in: .horizontal) {
            row(words: true)
            row(words: false)
        }
        .padding(.horizontal, max(10, space.colPad - 8))
        .padding(.top, 6)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    /// (pressing the side it already has looks from it again, after he turned it)
    private var looked: Binding<ModelView.Side> {
        Binding(get: { side }, set: { side = $0; recentre += 1 })
    }

    private func row(words: Bool) -> some View {
        HStack(spacing: 2) {
            KitSwitch(items: ModelView.Side.allCases.map { ($0, $0.rawValue) }, selection: looked)
                .fixedSize()
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("build-sides")
            Spacer(minLength: 4)
            if words {
                if many { word("Where it stands", on: stands, id: "build-stands", run: toggleStands) }
                word("Cut through", on: cut != nil, id: "build-cut", run: toggleCut)
                if !movable.isEmpty { word("Move it", on: moving, id: "build-move", run: toggleMove) }
            } else {
                menu
            }
            Button { withAnimation(Kit.snap) { full.toggle() } } label: {
                Image(systemName: full ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 15, weight: .medium)).foregroundStyle(Kit.muted)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(full ? "Show the list again" : "Give the model the whole page")
            .accessibilityIdentifier("build-wide")
        }
    }

    private func word(_ words: String, on: Bool, id: String, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Text(words).font(.nx(.subheadline, on ? .semibold : .regular)).foregroundStyle(on ? Kit.ink : Kit.muted).lineLimit(1).fixedSize()
                .padding(.horizontal, 10)
                .frame(height: 32)
                .background(on ? Kit.hover : .clear, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                .frame(height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier(id)
    }

    private var menu: some View {
        let on = stands || cut != nil || moving
        return Menu {
            if many { item("Where it stands", on: stands, id: "build-stands", run: toggleStands) }
            item("Cut through", on: cut != nil, id: "build-cut", run: toggleCut)
            if !movable.isEmpty { item("Move it", on: moving, id: "build-move", run: toggleMove) }
        } label: {
            Image(systemName: "slider.horizontal.3").font(.system(size: 16, weight: .medium)).foregroundStyle(on ? Theme.accent : Kit.muted)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .accessibilityLabel("What the model shows")
        .accessibilityIdentifier("build-tools")
    }

    private func item(_ words: String, on: Bool, id: String, run: @escaping () -> Void) -> some View {
        Button(action: run) { if on { Label(words, systemImage: "checkmark") } else { Text(words) } }
            .accessibilityIdentifier(id)
    }

    private func toggleStands() { stands.toggle() }
    private func toggleCut() { withAnimation(Kit.snap) { cut = cut == nil ? 0.5 : nil } }
    private func toggleMove() { withAnimation(Kit.snap) { moving.toggle() } }

    // MARK: at its foot

    private var under: some View {
        VStack(spacing: 6) {
            if !hidden.isEmpty {
                Button("Show \(Workshop.plural(hidden.count, "hidden part"))") { hidden = [] }
                    .buttonStyle(KitButtonStyle(small: true))
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("build-show-all")
            }
            if stands { legend }
            if moving || cut != nil {
                VStack(spacing: 0) {
                    if moving { moves }
                    if let at = cut { cutter(at) }
                }
                .padding(.horizontal, 12)
                .background(Kit.rests.opacity(0.88), in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
            }
            if many { apartRow }
        }
        .frame(maxWidth: 380)
        .padding(.horizontal, 14)
        .padding(.bottom, 4)
    }

    private var apartRow: some View {
        HStack(spacing: 12) {
            Text("Together").foregroundStyle(Kit.muted)
            Slider(value: $apart, in: 0...1).frame(maxWidth: 200)
                .accessibilityLabel("Take apart").accessibilityIdentifier("build-apart")
            Text("Apart").foregroundStyle(Kit.muted)
        }
        .font(.nx(.footnote))
        .lineLimit(1)
        .frame(height: 44)
    }

    private func cutter(_ at: Double) -> some View {
        HStack(spacing: 10) {
            Text("Cut through").font(.nx(.footnote)).foregroundStyle(Kit.ink).lineLimit(1).frame(width: 90, alignment: .leading)
            Slider(value: Binding(get: { at }, set: { cut = $0 }), in: 0...1)
                .accessibilityLabel("Where to cut").accessibilityIdentifier("build-cut-at")
        }
        .frame(height: 44)
    }

    /// more than three scroll, so they never cover the model
    @ViewBuilder private var moves: some View {
        if movable.count > 3 {
            ScrollView { VStack(spacing: 0) { ForEach(movable) { j in joint(j) } } }.frame(height: 132)
        } else {
            ForEach(movable) { j in joint(j) }
        }
    }

    private func joint(_ j: ModelJoint) -> some View {
        let low = j.min ?? 0
        let high = max(low + 1, j.max ?? 360)
        let now = values[j.name] ?? 0
        let unit = j.kind == "turn" ? "°" : " mm"
        return HStack(spacing: 10) {
            Text(j.name).font(.nx(.footnote)).foregroundStyle(Kit.ink).lineLimit(1).frame(width: 90, alignment: .leading)
            Slider(value: Binding(get: { now }, set: { values[j.name] = $0 }), in: low...high)
                .accessibilityLabel(j.name).accessibilityIdentifier("build-joint-\(j.name)")
            Text("\(Int(now.rounded()))\(unit)").font(.nx(.footnote)).monospacedDigit().foregroundStyle(Kit.muted).frame(width: 52, alignment: .trailing)
        }
        .frame(height: 44)
    }

    private var legend: some View {
        HStack(spacing: 12) {
            ForEach([Workshop.Status.ready, .ordered, .missing], id: \.self) { s in
                HStack(spacing: 5) {
                    Circle().fill(Color(uiColor: PartDot.tint(s))).frame(width: 9, height: 9)
                    Text(s == .ordered ? "On its way" : s.words).font(.nx(.caption)).foregroundStyle(Kit.muted)
                }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 7)
        .background(Kit.rests, in: Capsule())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("build-legend")
    }
}
