import SwiftUI
import NexusCore

/// A row of How Nexus works' left column: a kind of feature with its count, or a chapter of the guide.
struct GuideNavRow: View {
    let name: String
    var count: Int?
    /// a sub-heading, under its chapter
    var under = false
    var on = false
    let id: String
    let go: () -> Void
    @Environment(\.space) private var space

    var body: some View {
        Button(action: go) {
            HStack(spacing: 10) {
                Text(name).foregroundStyle(under ? Kit.muted : Kit.ink).multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let count { Text("\(count)").foregroundStyle(Kit.muted).monospacedDigit() }
            }
            .font(.nx(under ? .footnote : .subheadline))
            .padding(.leading, under ? 22 : 10).padding(.trailing, 10).padding(.vertical, 6)
            .frame(minHeight: max(36, space.tap))
            .background(on ? Kit.selected : .clear, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier(id)
    }
}

/// Where the left column has no room: what is open in it, over the list, with the rest in its menu.
struct GuidePickMenu<Items: View>: View {
    let title: String
    var count: Int?
    let id: String
    @ViewBuilder let items: Items
    @Environment(\.space) private var space

    var body: some View {
        Menu { items } label: {
            HStack(spacing: 8) {
                Text(title).font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink).multilineTextAlignment(.leading)
                if let count { Text("\(count)").font(.nx(.subheadline)).foregroundStyle(Kit.muted).monospacedDigit() }
                Image(systemName: "chevron.down").font(.nx(.caption2, .semibold)).foregroundStyle(Kit.muted)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, space.colPad)
            .frame(maxWidth: .infinity, minHeight: max(40, space.tap), alignment: .leading)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(count.map { "\(title), \($0)" } ?? title)
        .accessibilityIdentifier(id)
        .background(Kit.page)
        .overlay(alignment: .bottom) { Kit.line.frame(height: 1) }
    }
}

/// One choice in a menu, ticked while it is on.
struct GuideMenuItem: View {
    let name: String
    let on: Bool
    let id: String
    let go: () -> Void

    var body: some View {
        Button(action: go) {
            if on { Label(name, systemImage: "checkmark") } else { Text(name) }
        }
        .accessibilityIdentifier(id)
    }
}

/// A feature's devices as small icons.
struct FeatureDevices: View {
    let devices: [String]
    static let names: [String: String] = ["laptop": "Laptop", "ipad": "iPad", "iphone": "iPhone", "android": "Android"]
    /// in the order the icons and the filter have them
    static let order = ["laptop", "ipad", "iphone", "android"]
    private static let icons: [String: String] = ["laptop": "laptopcomputer", "ipad": "ipad", "iphone": "iphone", "android": "candybarphone"]

    static func words(_ devices: [String]) -> String { order.filter(devices.contains).compactMap { names[$0] }.joined(separator: " · ") }

    var body: some View {
        HStack(spacing: 7) {
            ForEach(Self.order.filter(devices.contains), id: \.self) { d in Image(systemName: Self.icons[d] ?? "questionmark") }
        }
        .font(.nx(.caption)).foregroundStyle(Kit.muted)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.words(devices))
    }
}
