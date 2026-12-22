import SwiftUI

/// A test bench for one question (this branch only, never merged): which list loses its rows' hold menus.
struct ProbeLists: View {
    @State private var said = "none"
    private let few = ["one", "two"]

    private func row(_ k: String, _ s: String) -> some View {
        Button { said = "opened \(k)" } label: { Text("\(k) \(s)").frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 8) }
            .buttonStyle(.plain)
    }
    private func simple(_ k: String) -> some View { Button("menu \(k)") { said = "menu \(k)" } }

    @ViewBuilder private func nested(_ k: String) -> some View {
        simple(k)
        Menu {
            Section("Group") { Button("in \(k)") {} }
            Button("last \(k)") {}
        } label: { Label("Keep it in…", systemImage: "folder") }
    }
    @ViewBuilder private func full(_ k: String) -> some View {
        simple(k)
        ShareLink(item: URL(fileURLWithPath: NSTemporaryDirectory())) { Label("Share…", systemImage: "square.and.arrow.up") }
        Menu {
            SwiftUI.Section("Group") { Button("in \(k)") {} }
        } label: { Label("Keep it in…", systemImage: "folder") }
        Divider()
        Button("Delete", role: .destructive) {}
    }

    var body: some View {
        VStack(spacing: 4) {
            Text(said).accessibilityIdentifier("probe-said")
            HStack(spacing: 4) {
                List { Section { ForEach(few, id: \.self) { s in row("A", s).contextMenu { simple("A") }.accessibilityIdentifier("probe-A-\(s)") } } }.listStyle(.insetGrouped)
                List { Section { ForEach(few, id: \.self) { s in row("B", s).contextMenu { nested("B") }.accessibilityIdentifier("probe-B-\(s)") } } }.listStyle(.insetGrouped)
                List { ForEach(few, id: \.self) { s in row("C", s).contextMenu { simple("C") }.accessibilityIdentifier("probe-C-\(s)") } }.listStyle(.insetGrouped)
                SwiftUI.List { Section { ForEach(few, id: \.self) { s in row("D", s).contextMenu { simple("D") }.accessibilityIdentifier("probe-D-\(s)") } } }.listStyle(.insetGrouped)
            }
            HStack(spacing: 4) {
                SwiftUI.List { SwiftUI.Section { ForEach(few, id: \.self) { s in row("E", s).contextMenu { full("E") }.accessibilityIdentifier("probe-E-\(s)") } }.listRowBackground(Kit.rests) }.listStyle(.insetGrouped)
                List { Section { ForEach(few, id: \.self) { s in
                    row("F", s).contextMenu { simple("F") }.swipeActions(edge: .trailing) { Button("x") {} }.accessibilityIdentifier("probe-F-\(s)")
                } } }.listStyle(.insetGrouped)
                List(plain: true) { Section { ForEach(few, id: \.self) { s in row("G", s).contextMenu { nested("G") }.accessibilityIdentifier("probe-G-\(s)") } } }
                List { Section { ForEach(few, id: \.self) { s in row("H", s).contextMenu { full("H") }.accessibilityIdentifier("probe-H-\(s)") } } }.listStyle(.insetGrouped)
            }
        }
    }
}
