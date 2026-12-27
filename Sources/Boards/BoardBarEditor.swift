import SwiftUI
import NexusCore

/// Edit toolbar (Murtaza, Dec 24 2026), from a board's ⋯, View, or a touch and hold on a button: which buttons are on the bar, in what
/// order, and which are in the menu; the drawing row's tools; how many colours and sizes show. The bar behind changes as you go.
struct BoardBarEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var part = Part.top

    enum Part: String, CaseIterable { case top = "Top bar", draw = "Drawing row" }

    private var layout: BoardBarLayout { .shared }
    /// The iPhone's bar has room for the way back, Undo and Redo: there the tools at the foot are what can be edited.
    private var phone: Bool { Device.isPhone }

    var body: some View {
        NavigationStack {
            List {
                if !phone {
                    Section {
                        Picker("Which row", selection: $part) { ForEach(Part.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                            .pickerStyle(.segmented)
                            .accessibilityIdentifier("bar-edit-part")
                    }
                }
                if part == .top && !phone { top } else { draw }
            }
            .accessibilityIdentifier("bar-edit-list")
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Edit toolbar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Reset", role: .destructive) { withAnimation { layout.reset() } }.accessibilityIdentifier("bar-edit-reset")
                }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("bar-edit-done") }
            }
        }
    }

    @ViewBuilder private var top: some View {
        rows(\.top, on: "On the bar", foot: "Drag to reorder. Some buttons show only on a board with a paper. When the bar is too narrow, the last ones wait in the menu.",
             off: "In the menu", offFoot: "Image, New page and the other extras also stay in Insert and View.")
        Section {
            Toggle("Page arrows beside Close", isOn: Binding(get: { layout.now.noArrows != true }, set: { layout.now.noArrows = $0 ? nil : true }))
                .accessibilityIdentifier("bar-edit-arrows")
        } footer: {
            Text("The arrows to the notebook's previous and next page, on boards without a PDF.")
        }
    }

    @ViewBuilder private var draw: some View {
        rows(\.draw, on: "Tools in the row", foot: phone ? "Drag to reorder." : "Drag to reorder. The last tool stays.",
             off: phone ? "Not in the row" : "In the menu", offFoot: "")
        if !phone {
            Section {
                Picker("Colours", selection: Binding(get: { layout.now.colors ?? 0 }, set: { layout.now.colors = $0 == 0 ? nil : $0 })) {
                    Text("All").tag(0)
                    ForEach([8, 6, 4, 2], id: \.self) { Text("First \($0)").tag($0) }
                }
                .accessibilityIdentifier("bar-edit-colors")
                Picker("Sizes", selection: Binding(get: { layout.now.sizes ?? 0 }, set: { layout.now.sizes = $0 == 0 ? nil : $0 })) {
                    Text("All").tag(0)
                    ForEach([4, 3, 2], id: \.self) { Text("First \($0)").tag($0) }
                }
                .accessibilityIdentifier("bar-edit-sizes")
            } footer: {
                Text("The colour and size you are using always show.")
            }
        }
    }

    @ViewBuilder private func rows(_ row: WritableKeyPath<BarLayout, BarLayout.Row>, on: String, foot: String, off: String, offFoot: String) -> some View {
        let now = layout.now[keyPath: row], keepOne = row == \.draw
        Section {
            ForEach(now.on, id: \.self) { id in
                line(id, "minus.circle.fill", .red, "Take \(BoardBarLayout.title(id)) off the bar", !(keepOne && now.on.count == 1)) {
                    layout.now[keyPath: row].set(id, on: false, keepOne: keepOne)
                }
            }
            .onMove { layout.now[keyPath: row].move(from: $0, to: $1) }
        } header: { Text(on) } footer: { Text(foot) }
        if !now.off.isEmpty {
            Section {
                ForEach(now.off, id: \.self) { id in
                    line(id, "plus.circle.fill", .green, "Put \(BoardBarLayout.title(id)) on the bar", true) { layout.now[keyPath: row].set(id, on: true) }
                }
            } header: { Text(off) } footer: { if !offFoot.isEmpty { Text(offFoot) } }
        }
    }

    private func line(_ id: String, _ symbol: String, _ color: Color, _ says: String, _ can: Bool, _ act: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Button { withAnimation { act() } } label: {
                Image(systemName: symbol).foregroundStyle(can ? color : .secondary).font(.title3).frame(width: 36, height: 36).contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .disabled(!can)
            .accessibilityLabel(says)
            .accessibilityIdentifier("bar-edit-" + id)
            Image(systemName: BoardBarLayout.symbol(id)).frame(width: 26)
            Text(BoardBarLayout.title(id))
            Spacer(minLength: 0)
        }
    }
}

extension BoardController {
    /// Edit toolbar, from the bar's end so the bar stays in view (a sheet on an iPhone).
    func editBar() {
        guard presentedViewController == nil else { return }
        endWriting()
        let host = UIHostingController(rootView: BoardBarEditor())
        host.modalPresentationStyle = .popover
        host.preferredContentSize = CGSize(width: 400, height: 660)
        host.popoverPresentationController?.sourceView = view
        host.popoverPresentationController?.sourceRect = barEnd
        host.popoverPresentationController?.permittedArrowDirections = .up
        present(host, animated: true)
    }
}
