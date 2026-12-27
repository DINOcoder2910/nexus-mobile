import SwiftUI
import NexusCore

/// Nexus's look on the iPad: the laptop's tokens (Tokens.swift, from nexus design/tokens.json) and workstream colours, light and dark.
enum Theme {
    /// The laptop's default accent, green.
    static let accent = dynamic(Tok.accent)
    static let late = dynamic(Tok.late)
    static let soon = dynamic(Tok.soon)
    static let planned = dynamic(Tok.planned)
    static let key = dynamic(Tok.key)
    /// Claude's colour (the laptop's --claude and --claude-tint): the API chip.
    static let claude = dynamic(Tok.claude)
    static let claudeTint = dynamic(Tok.claudeTint)
    /// Sent in full (the laptop's --ws-violet on Applications' Submitted essays and the board's sent prompts).
    static let sent = dynamic(light: "#6A57B3", dark: "#B6AAFF")

    /// A workstream's colour; one without a colour gets a stable one from its id, as the laptop's Applications do.
    static func workstream(_ stored: String?, key: String) -> Color {
        let pair = workstreamHex(stored, key: key)
        return dynamic(light: pair.light, dark: pair.dark)
    }

    /// The same colour as hex, light and dark (the Live Activity carries it to the extension).
    static func workstreamHex(_ stored: String?, key: String) -> (light: String, dark: String) {
        let name = WorkstreamColor.name(stored) ?? {
            var x: UInt32 = 7
            for c in key.unicodeScalars { x = x &* 31 &+ c.value }
            return WorkstreamColor.names[Int(x % UInt32(WorkstreamColor.names.count))]
        }()
        let pair = WorkstreamColor.hex[name] ?? ("#556B82", "#A2BAD4")
        return (pair.light, pair.dark)
    }

    /// A token's light and dark pair (Tokens.swift, written from nexus design/tokens.json) as a Color.
    static func dynamic(_ pair: (light: String, dark: String)) -> Color { dynamic(light: pair.light, dark: pair.dark) }

    static func dynamic(light: String, dark: String) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? uiColor(dark) : uiColor(light) })
    }

    static func uiColor(_ hex: String) -> UIColor {
        let c = WorkstreamColor.rgb(hex) ?? [128, 128, 128]
        return UIColor(red: c[0] / 255, green: c[1] / 255, blue: c[2] / 255, alpha: 1)
    }
}

/// A small rounded fact next to a task: a deadline, a time, an estimate.
struct Chip: View {
    var text: String
    var icon: String?
    var color: Color = .secondary
    var strong = false

    var body: some View {
        HStack(spacing: 3) {
            if let icon { Image(systemName: icon).imageScale(.small) }
            Text(text)
        }
        .font(.nx(.caption, strong ? .semibold : .regular))
        .foregroundStyle(color)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        // the kit's chip: a tone of its own colour, radius 8, no line
        .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: Kit.chipRadius, style: .continuous))
        .lineLimit(1)
    }
}

/// The section header style every screen uses.
struct SectionTitle: View {
    var title: String
    var count: Int?
    var body: some View {
        HStack(spacing: 6) {
            Text(title)
            if let count { Text("\(count)").foregroundStyle(.secondary) }
        }
        .font(.nx(.headline, .semibold))
        .foregroundStyle(Kit.ink)
        .textCase(nil)
    }
}

/// A calm empty state.
struct EmptyNote: View {
    var title: String
    var detail: String?
    var icon = "checkmark.circle"
    /// over a page's own buttons, which should stay in sight: a smaller picture and less round it
    var tight = false
    var body: some View {
        VStack(spacing: tight ? 5 : 8) {
            if tight { EmptyArt(icon: icon).scaleEffect(0.75).frame(width: 99, height: 72) } else { EmptyArt(icon: icon).padding(.bottom, 8) }
            Text(title).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink).multilineTextAlignment(.center)
            if let detail { Text(detail).font(.nx(.subheadline)).foregroundStyle(Kit.muted).multilineTextAlignment(.center).frame(maxWidth: 380) }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, tight ? 6 : 40)
    }
}
