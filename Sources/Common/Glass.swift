import SwiftUI

/// Glass (Settings › Look › Glass; Dec 18 2026, his pick "Floating layers only" of the Liquid Glass look, as the laptop's
/// Settings › Appearance › Glass): Nexus's floating layers (the toast, the edge drawer, Go anywhere) are drawn on the system's
/// see-through material with a lit edge, so what is behind them shows through softened. Pages and cards stay solid. On unless
/// turned off; kept per device (the laptop keeps its own choice).
enum Glass {
    static let key = "nexus.glass"
}

private struct GlassLayer<S: InsettableShape>: ViewModifier {
    @AppStorage(Glass.key) private var on = true
    @Environment(\.colorScheme) private var scheme
    let shape: S
    /// what the layer is drawn on with Glass off
    let solid: AnyShapeStyle

    func body(content: Content) -> some View {
        if on {
            content
                .background(.ultraThinMaterial, in: shape)
                .overlay {
                    // the lit edge: bright along the top, fading down the sides, as light catches a glass rim
                    shape.strokeBorder(LinearGradient(colors: [.white.opacity(scheme == .dark ? 0.22 : 0.85), .white.opacity(scheme == .dark ? 0.05 : 0.25)],
                                                      startPoint: .top, endPoint: .bottom), lineWidth: 1)
                        .allowsHitTesting(false)
                }
        } else {
            content.background(solid, in: shape)
        }
    }
}

extension View {
    /// a floating layer drawn as glass (Settings › Look › Glass), or on `solid` with Glass off
    func glassLayer<S: InsettableShape>(_ shape: S, solid: some ShapeStyle) -> some View {
        modifier(GlassLayer(shape: shape, solid: AnyShapeStyle(solid)))
    }
}

/// Settings › Look: the Glass switch
struct GlassSettings: View {
    @AppStorage(Glass.key) private var on = true

    var body: some View {
        Section {
            Toggle("Glass", isOn: $on).accessibilityIdentifier("settings-glass")
        } header: { SettingsHeading("Look", key: "look") } footer: {
            Text(on ? "The toast, the edge drawer and Go anywhere are glass: what is behind them shows through, softened. Pages stay solid."
                 : "The toast, the edge drawer and Go anywhere are solid.")
        }
    }
}
