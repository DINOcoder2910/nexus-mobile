import SwiftUI

/// The laptop's tag colours (kit.css --tc-*): a chip is 14 % of it on the page, its words 62 % of it in the ink.
enum CardTint {
    private static let hex: [String: (UInt32, light: String, dark: String)] = [
        "grey": (0x85857D, "#5D5D57", "#ACACA6"), "red": (0xD24B40, "#8C3932", "#DC8880"), "orange": (0xD9741A, "#90521A", "#E0A169"),
        "yellow": (0xC08A00, "#816009", "#D1AF58"), "green": (0x2E9E62, "#266C47", "#76BB95"), "blue": (0x3B7DD8, "#2E5890", "#7EA7DE"),
        "purple": (0x8E5BC7, "#624386", "#B192D4"), "pink": (0xD65A95, "#8F4267", "#DF91B5"),
    ]
    static func dot(_ name: String) -> Color {
        let h = (hex[name] ?? hex["grey"]!).0
        return Color(red: Double(h >> 16) / 255, green: Double((h >> 8) & 255) / 255, blue: Double(h & 255) / 255)
    }
    static func ink(_ name: String) -> Color {
        let c = hex[name] ?? hex["grey"]!
        return Theme.dynamic(light: c.light, dark: c.dark)
    }
    static func title(_ name: String) -> String { name.prefix(1).uppercased() + name.dropFirst() }
}
