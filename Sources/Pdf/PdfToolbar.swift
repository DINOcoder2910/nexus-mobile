import NexusCore
import SwiftUI
import UIKit

/// Nexus PDF's bar: the side, find, Undo, the tools, Pages, Print or save, Save and ⋯; under it the picked tool's own settings
/// (colours, thickness, which shape, which stamp, how to measure).
struct PdfToolbar: View {
    @Bindable var tab: PdfTab
    @Binding var finding: Bool
    @Binding var sideOn: Bool
    let organize: () -> Void
    let print: () -> Void
    let save: () -> Void
    let more: AnyView
    @State private var scaleSheet = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                icon("sidebar.left", "Side", on: sideOn, id: "pdf-side-toggle") { withAnimation(Kit.snap) { sideOn.toggle() } }
                icon("magnifyingglass", "Find", on: finding, id: "pdf-find") { finding.toggle() }
                icon("arrow.uturn.backward", "Undo", enabled: tab.canUndo, id: "pdf-undo") { tab.undoLast() }
                icon("arrow.uturn.forward", "Redo", enabled: tab.canRedo, id: "pdf-redo") { tab.redoLast() }
                Divider().frame(height: 22).padding(.horizontal, 4)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 2) {
                        ForEach(PdfTool.allCases) { t in toolButton(t) }
                    }
                }
                Divider().frame(height: 22).padding(.horizontal, 4)
                if !Device.isPhone {
                    Text("\(tab.page + 1) / \(max(1, tab.pageCount))").font(.nx(.caption)).foregroundStyle(Kit.muted).monospacedDigit()
                        .accessibilityIdentifier("pdf-page-number")
                }
                icon("square.grid.2x2", "Pages", id: "pdf-organize") { organize() }
                icon("printer", "Print or save", id: "pdf-print") { print() }
                Text("Save").font(.nx(.subheadline, .semibold)).padding(.horizontal, 10).frame(height: 32)
                    .background(tab.dirty || tab.unsaved ? Theme.accent : Kit.hover, in: RoundedRectangle(cornerRadius: Kit.controlRadius))
                    .foregroundStyle(tab.dirty || tab.unsaved ? Kit.onAccent : Kit.muted)
                    .barTap("Save", id: "pdf-save") { save() }
                more
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            if hasOptions {
                Divider()
                options.padding(.horizontal, 12).padding(.vertical, 6)
            }
        }
        .background(Kit.page)
        .sheet(isPresented: $scaleSheet) { PdfScaleSheet(scale: $tab.scale) }
    }

    /// The bar's buttons take their taps through UIKit (`barTap`). As SwiftUI plain buttons side by side, a tap in the middle of one
    /// went to the solid button on its right on the iPad: Pages opened Print or save, and Find pressed Undo (PR 183 run 3's
    /// recordings; PR 158 fought the same with content shapes and fills).
    private func icon(_ name: String, _ label: String, on: Bool = false, enabled: Bool = true, id: String, _ act: @escaping () -> Void) -> some View {
        Image(systemName: name).font(.nx(.body)).frame(width: 34, height: 34)
            .background(on ? Kit.hover : .clear, in: RoundedRectangle(cornerRadius: Kit.controlRadius))
            .foregroundStyle(Kit.ink)
            .opacity(enabled ? 1 : 0.35)
            .barTap(label, id: id, enabled: enabled, act)
    }

    private func toolButton(_ t: PdfTool) -> some View {
        let on = tab.tool == t
        return HStack(spacing: 4) {
            Image(systemName: t.icon)
            if !Device.isPhone && on { Text(t.title).font(.nx(.subheadline, .medium)) }
        }
        .frame(minWidth: 34, minHeight: 34)
        .padding(.horizontal, on && !Device.isPhone ? 8 : 0)
        // a picked tool rests on a tone, in ink, as on a board's bar
        .background(on ? Kit.hover : .clear, in: RoundedRectangle(cornerRadius: Kit.controlRadius))
        .foregroundStyle(Kit.ink)
        .barTap(t.title, id: "pdf-tool-" + t.rawValue, value: on ? "on" : "off") { tab.tool = t }
    }

    private var hasOptions: Bool { ![.select, .eraser, .sign, .image].contains(tab.tool) }

    @ViewBuilder
    private var options: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                switch tab.tool {
                case .highlight:
                    Picker("Style", selection: $tab.textStyle) { ForEach(PdfTextStyle.allCases) { Text($0.title).tag($0) } }
                        .pickerStyle(.segmented).frame(width: Device.isPhone ? 300 : 380)
                        .accessibilityIdentifier("pdf-text-style")
                    PdfColours(color: $tab.color)
                    hint("Drag over the words")
                case .draw:
                    PdfColours(color: $tab.color)
                    widthStepper
                    Picker("See-through", selection: $tab.opacity) {
                        Text("Solid").tag(1.0)
                        Text("See-through").tag(0.45)
                    }
                    .pickerStyle(.segmented).frame(width: 200)
                case .text:
                    PdfColours(color: $tab.color)
                    Stepper("Size \(Int(tab.textSize))", value: $tab.textSize, in: 6...72, step: 2).fixedSize()
                    hint("Tap where the words go")
                case .note:
                    PdfColours(color: $tab.color)
                    hint("Tap to put a comment")
                case .shape:
                    Picker("Shape", selection: $tab.shape) {
                        ForEach(PdfShape.allCases) { s in Label(s.title, systemImage: s.icon).tag(s) }
                    }
                    .pickerStyle(.menu)
                    .accessibilityIdentifier("pdf-shape-kind")
                    PdfColours(color: $tab.color)
                    widthStepper
                    hint(tab.shape.byTaps ? "Tap each corner, then Done" : tab.shape == .callout ? "Tap what it points at" : "Drag on the page")
                case .stamp:
                    Picker("Stamp", selection: $tab.stampId) {
                        ForEach(PdfMark.stamps) { s in Text(s.label.isEmpty ? "Today's date" : s.label.capitalized).tag(s.id) }
                    }
                    .pickerStyle(.menu)
                    .accessibilityIdentifier("pdf-stamp-kind")
                    hint("Tap to stamp")
                case .measure:
                    Picker("Measure", selection: $tab.measure) { ForEach(PdfMeasure.allCases) { Text($0.title).tag($0) } }
                        .pickerStyle(.segmented).frame(width: 300)
                        .accessibilityIdentifier("pdf-measure-kind")
                    Button { scaleSheet = true } label: { Label(PdfMark.scaleWords(tab.scale), systemImage: "ruler") }
                        .softButton()
                        .accessibilityIdentifier("pdf-scale")
                    hint(tab.measure == .distance ? "Drag from one end to the other" : "Tap each corner, then Done")
                case .edit:
                    PdfEditOptions(tab: tab)
                default:
                    EmptyView()
                }
            }
        }
    }

    private var widthStepper: some View {
        Stepper("Thickness \(PdfMark.nice(tab.width))", value: $tab.width, in: 0.5...12, step: 0.5).fixedSize()
    }

    private func hint(_ s: String) -> some View { Text(s).font(.nx(.caption)).foregroundStyle(Kit.muted) }
}

private extension View {
    /// This picture is a button: exactly its own frame takes the tap, and VoiceOver reads `label`.
    func barTap(_ label: String, id: String, value: String? = nil, enabled: Bool = true, _ act: @escaping () -> Void) -> some View {
        accessibilityHidden(true)
            .overlay { PdfBarTap(label: label, id: id, value: value, enabled: enabled, act: act) }
    }
}

/// The clear UIKit view over a bar button that takes its tap. (Not a UIButton: a drag that starts on one doesn't scroll the tools.)
private struct PdfBarTap: UIViewRepresentable {
    let label: String
    let id: String
    let value: String?
    let enabled: Bool
    let act: () -> Void

    func makeUIView(context: Context) -> PdfBarTapView { PdfBarTapView() }

    func updateUIView(_ v: PdfBarTapView, context: Context) {
        v.act = act
        v.tap.isEnabled = enabled
        v.accessibilityLabel = label
        v.accessibilityIdentifier = id
        v.accessibilityValue = value
        v.accessibilityTraits = enabled ? .button : [.button, .notEnabled]
    }
}

private final class PdfBarTapView: UIView, UIPointerInteractionDelegate {
    var act: () -> Void = {}
    let tap = UITapGestureRecognizer()

    init() {
        super.init(frame: .zero)
        isAccessibilityElement = true
        layer.cornerRadius = Kit.controlRadius
        tap.addTarget(self, action: #selector(tapped))
        tap.cancelsTouchesInView = false
        addGestureRecognizer(tap)
        addInteraction(UIPointerInteraction(delegate: self))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("made in code") }

    @objc private func tapped() { act() }

    override func accessibilityActivate() -> Bool {
        guard tap.isEnabled else { return false }
        act()
        return true
    }

    // pressed: a light wash while the finger is down
    private func press(_ down: Bool) { backgroundColor = down && tap.isEnabled ? UIColor.label.withAlphaComponent(0.08) : .clear }
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) { super.touchesBegan(touches, with: event); press(true) }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { super.touchesEnded(touches, with: event); press(false) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { super.touchesCancelled(touches, with: event); press(false) }

    func pointerInteraction(_ interaction: UIPointerInteraction, styleFor region: UIPointerRegion) -> UIPointerStyle? {
        tap.isEnabled ? UIPointerStyle(effect: .highlight(UITargetedPreview(view: self))) : nil
    }
}

/// The measuring scale: so many centimetres (or inches, millimetres) of page are so many metres (or feet…).
struct PdfScaleSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var scale: PdfMark.Scale
    var body: some View {
        NavigationStack {
            Form {
                Section("On the page") {
                    TextField("Length", value: $scale.page, format: .number).keyboardType(.decimalPad)
                    Picker("Unit", selection: $scale.pageUnit) { ForEach(["mm", "cm", "in"], id: \.self) { Text($0).tag($0) } }.pickerStyle(.segmented)
                }
                Section("Is really") {
                    TextField("Length", value: $scale.real, format: .number).keyboardType(.decimalPad)
                    Picker("Unit", selection: $scale.unit) { ForEach(PdfMark.units, id: \.self) { Text($0).tag($0) } }
                }
                Section { Text(PdfMark.scaleWords(scale)).foregroundStyle(Kit.muted) }
            }
            .navigationTitle("Scale")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium])
    }
}
