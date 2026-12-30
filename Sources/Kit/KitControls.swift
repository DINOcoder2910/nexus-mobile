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
        ShortWhole {
            HStack(spacing: 6) {
                configuration.icon
                configuration.title
            }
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

/// A way to start something, as a tile: its sign over its word, for two to four of them side by side (`softButton` gives the wash).
struct TileLabel: View {
    let title: String
    let icon: String
    var big = false

    var body: some View {
        if big || Device.isPhone {
            VStack(spacing: big ? 6 : 3) { picture; words }
                .frame(maxWidth: .infinity, minHeight: big ? 96 : 44)
        } else {
            // the button's own padding makes it 50 or so tall
            HStack(spacing: 8) { picture; words }
                .frame(maxWidth: .infinity, minHeight: 36)
        }
    }

    private var picture: some View {
        Image(systemName: icon).font(big ? .nx(.title2, .semibold) : .nx(.title3, .semibold)).frame(height: big ? 32 : 22)
    }

    private var words: some View {
        Text(title).font(.nx(big ? .headline : .subheadline, .semibold)).lineLimit(1).minimumScaleFactor(0.8)
    }
}

/// A list row that opens to more words under it: what a screen explains once stays a tap away instead of filling the page.
struct Fold<Content: View>: View {
    let title: String
    let icon: String
    var id: String
    @ViewBuilder var content: () -> Content
    @State private var open = false

    var body: some View {
        Button { withAnimation(.snappy(duration: 0.2)) { open.toggle() } } label: {
            HStack(spacing: 12) {
                Image(systemName: icon).foregroundStyle(Theme.accent).frame(width: 26)
                Text(title).foregroundStyle(Kit.ink)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.faint)
                    .rotationEffect(.degrees(open ? 90 : 0))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(open ? "Open" : "Closed")
        .accessibilityIdentifier(id)
        if open { content() }
    }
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
/// over the other). `never`: its own title stays in view, so the bar doesn't say it at all.
private struct TitleOnScroll: ViewModifier {
    let title: String
    var never = false
    @State private var gone = false

    func body(content: Content) -> some View {
        if never {
            content.toolbar { ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1).accessibilityHidden(true) } }
        } else if #available(iOS 18.0, *) {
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
    /// see TitleOnScroll; beside `.navigationTitle`, which still names the page. `on` false: a part of a page that has a head of its own
    @ViewBuilder
    func titleOnScroll(_ title: String, on: Bool = true) -> some View {
        if on { modifier(TitleOnScroll(title: title)) } else { self }
    }
    /// for a page whose own title never scrolls away
    func titleOnPage() -> some View { modifier(TitleOnScroll(title: "", never: true)) }
}
