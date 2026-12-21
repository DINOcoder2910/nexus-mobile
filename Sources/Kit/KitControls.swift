import SwiftUI

// The kit's controls drawn on the system's own (Dec 22 2026): iOS's buttons keep their press, their keyboard and their menus, and
// take Nexus's corner, spacing and colours in one place, so every screen's buttons and boxes are the same ones.

private struct SystemButton: ViewModifier {
    @Environment(\.isEnabled) private var enabled
    let main: Bool

    func body(content: Content) -> some View {
        if main {
            content
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.roundedRectangle(radius: Kit.controlRadius))
                .labelStyle(ButtonLabel())
                // white on the dark theme's light green was hard to read: the words on the accent have a colour of their own
                .foregroundStyle(enabled ? Kit.onAccent : Kit.faint)
        } else {
            content
                .buttonStyle(.bordered)
                .buttonBorderShape(.roundedRectangle(radius: Kit.controlRadius))
                .labelStyle(ButtonLabel())
        }
    }
}

/// A button's icon and word, close together (in a list, iOS gives the icon a column as wide as a row's).
private struct ButtonLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon
            configuration.title
        }
    }
}

extension View {
    /// The one thing to press here: filled in the accent (or the tint it is given).
    func mainButton() -> some View { modifier(SystemButton(main: true)) }
    /// Every other button with a shape: a wash of the tint.
    func softButton() -> some View { modifier(SystemButton(main: false)) }
}

/// A box to type in: the page's tone with a line round it, on a card or on the page.
struct KitFieldStyle: TextFieldStyle {
    // the one name TextFieldStyle has for it
    // swiftlint:disable:next identifier_name
    func _body(configuration: TextField<Self._Label>) -> some View {
        configuration
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Kit.page, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous).strokeBorder(Kit.line)
                    .allowsHitTesting(false)
            }
    }
}

extension TextFieldStyle where Self == KitFieldStyle {
    static var kit: KitFieldStyle { KitFieldStyle() }
}

/// What an empty place shows: three of Nexus's cards, fanned, with the place's own sign on the front one. Drawn, still, and the same
/// everywhere, so an empty screen looks finished instead of broken.
struct EmptyArt: View {
    var icon: String
    var tint: Color = Theme.accent

    var body: some View {
        ZStack {
            card(Kit.selected).rotationEffect(.degrees(-11)).offset(x: -24, y: 5)
            card(Kit.hover).rotationEffect(.degrees(9)).offset(x: 24, y: 4)
            card(Kit.page)
                .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Kit.line) }
                .shadow(color: .black.opacity(0.07), radius: 8, y: 4)
                .overlay {
                    VStack(spacing: 9) {
                        Image(systemName: icon).font(.system(size: 24, weight: .medium)).foregroundStyle(tint).frame(height: 28)
                        VStack(alignment: .leading, spacing: 5) {
                            Capsule().fill(Kit.selected).frame(width: 34, height: 4)
                            Capsule().fill(Kit.hover).frame(width: 24, height: 4)
                        }
                    }
                }
        }
        .frame(width: 132, height: 94)
        .accessibilityHidden(true)
    }

    private func card(_ fill: Color) -> some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous).fill(fill).frame(width: 62, height: 78)
    }
}

/// A page that opens with its own big title: the bar says the name only once that title has scrolled away (the name stood twice, one
/// over the other). On the iPhone; the iPad's bar keeps it.
private struct TitleOnScroll: ViewModifier {
    let title: String
    @State private var gone = false

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *), Device.isPhone {
            content
                .onScrollGeometryChange(for: Bool.self) { g in g.contentOffset.y + g.contentInsets.top > 44 } action: { _, now in
                    withAnimation(Kit.snap) { gone = now }
                }
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        Text(title).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink).lineLimit(1).opacity(gone ? 1 : 0)
                            .accessibilityHidden(!gone)
                    }
                }
        } else {
            content
        }
    }
}

extension View {
    /// see TitleOnScroll; beside `.navigationTitle`, which still names the page
    func titleOnScroll(_ title: String) -> some View { modifier(TitleOnScroll(title: title)) }
}
