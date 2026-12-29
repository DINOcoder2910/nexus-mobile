import SwiftUI
import NexusCore

// Normal and Compact (the rules and the numbers: NexusCore PanesPlan.swift). Kept on this device, never in the data folder. A screen
// reads `@Environment(\.space)` and writes its numbers; it hardly ever needs to know which of the two it is.

extension LayoutMode {
    static let key = "nexus.layout"
    /// `-NexusTestLayoutCompact`: a UI test's Compact, whatever is kept
    static let forced: LayoutMode? = ProcessInfo.processInfo.arguments.contains("-NexusTestLayoutCompact") ? .compact : nil

    static var kept: LayoutMode { forced ?? UserDefaults.standard.string(forKey: key).flatMap(LayoutMode.init(rawValue:)) ?? .normal }
    var space: LayoutSpace { space(phone: Device.isPhone) }
}

extension LayoutSpace {
    /// Compact: for the few words a row leaves out there
    var compact: Bool { self == LayoutMode.compact.space }
}

private struct LayoutSpaceKey: EnvironmentKey {
    // (a view hosted from UIKit has no root above it to say)
    static var defaultValue: LayoutSpace { LayoutMode.kept.space }
}

extension EnvironmentValues {
    var space: LayoutSpace {
        get { self[LayoutSpaceKey.self] }
        set { self[LayoutSpaceKey.self] = newValue }
    }
}

private struct LayoutSpacing: ViewModifier {
    @AppStorage(LayoutMode.key) private var mode = LayoutMode.normal

    func body(content: Content) -> some View { content.environment(\.space, (LayoutMode.forced ?? mode).space) }
}

extension View {
    /// The chosen spacing for everything under it, its sheets and pushed pages too: once, at the window's root (App.swift).
    func layoutSpacing() -> some View { modifier(LayoutSpacing()) }
}

/// Settings › Look: Normal or Compact
struct LayoutSettings: View {
    @AppStorage(LayoutMode.key) private var mode = LayoutMode.normal

    var body: some View {
        Section {
            ForEach(LayoutMode.allCases, id: \.self) { m in
                Button { mode = m } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(m.name).foregroundStyle(Kit.ink)
                            Text(m.note.prefix(1).uppercased() + m.note.dropFirst()).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                        }
                        Spacer(minLength: 8)
                        if m == mode {
                            Image(systemName: "checkmark").font(.nx(.callout, .semibold)).foregroundStyle(Theme.accent).accessibilityHidden(true)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(m == mode ? .isSelected : [])
                .accessibilityIdentifier("settings-layout-" + m.rawValue)
            }
        } header: { Text("Layout").accessibilityIdentifier("settings-layout") } footer: {
            Text("For this \(Device.name) only.")
        }
    }
}
