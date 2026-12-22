import NexusCore
import SwiftUI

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
                icon("arrow.uturn.backward", "Undo", id: "pdf-undo") { tab.undoLast() }.disabled(!tab.canUndo)
                icon("arrow.uturn.forward", "Redo", id: "pdf-redo") { tab.redoLast() }.disabled(!tab.canRedo)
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
                Button { save() } label: {
                    Text("Save").font(.nx(.subheadline, .semibold)).padding(.horizontal, 10).frame(height: 32)
                        .background(tab.dirty || tab.unsaved ? Theme.accent : Kit.hover, in: RoundedRectangle(cornerRadius: Kit.controlRadius))
                        .foregroundStyle(tab.dirty || tab.unsaved ? Kit.onAccent : Kit.muted)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("pdf-save")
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

    /// A plain button takes taps only where its picture is drawn (the printer's hollow middle didn't open Print, PR 158 run 4),
    /// so every icon is filled with the bar's own colour and all 34 points are its button. (The iPad's later "Pages opened Print"
    /// was iOS's notifications ask over the window, not this: PR 158 run 9.)
    private func icon(_ name: String, _ label: String, on: Bool = false, id: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Image(systemName: name).font(.nx(.body)).frame(width: 34, height: 34)
                .background(on ? Kit.hover : .clear, in: RoundedRectangle(cornerRadius: Kit.controlRadius))
                .foregroundStyle(Kit.ink)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }

    private func toolButton(_ t: PdfTool) -> some View {
        let on = tab.tool == t
        return Button { tab.tool = t } label: {
            HStack(spacing: 4) {
                Image(systemName: t.icon)
                if !Device.isPhone && on { Text(t.title).font(.nx(.subheadline, .medium)) }
            }
            .frame(minWidth: 34, minHeight: 34)
            .padding(.horizontal, on && !Device.isPhone ? 8 : 0)
            // a picked tool rests on a tone, in ink, as on a board's bar
            .background(on ? Kit.hover : .clear, in: RoundedRectangle(cornerRadius: Kit.controlRadius))
            .foregroundStyle(Kit.ink)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(t.title)
        .accessibilityIdentifier("pdf-tool-" + t.rawValue)
        .accessibilityValue(on ? "on" : "off")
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
