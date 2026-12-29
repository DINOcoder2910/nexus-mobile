import LocalAuthentication
import NexusCore
import SwiftUI

/// How a thing in the Wallet looks: its colour, its sign, and its face as a card.
enum WalletLook {
    /// nil: nothing that can be called
    static func phone(_ t: String) -> URL? {
        let n = t.filter { $0.isASCII && $0.isNumber || $0 == "+" }
        return n.count < 3 ? nil : URL(string: "tel:\(n)")
    }

    /// light and dark are the same: a card has the colour it has
    static func tone(_ r: WalletRow) -> (Color, Color) {
        switch r.kind {
        case "pass":
            switch r["type"] {
            case "hotel": return (hex(0x4F3A8C), hex(0x2F2356))
            case "event": return (hex(0x7A3A63), hex(0x43203A))
            case "train", "bus": return (hex(0x1F6A73), hex(0x143D47))
            default: return (hex(0x1F5078), hex(0x18324F))
            }
        case "card": return (hex(0x1E7D60), hex(0x12382F))
        case "id":
            let what = (r["type"] + " " + r.title).lowercased()
            if what.contains("aadha") { return (hex(0x9A632A), hex(0x5A3614)) }
            if what.contains("passport") { return (hex(0x2E4780), hex(0x1C2A50)) }
            return (hex(0x5A5470), hex(0x322E44))
        case "document": return (hex(0x4B5B6B), hex(0x2A343F))
        default: return (Kit.hover, Kit.hover)
        }
    }
    private static func hex(_ v: UInt32) -> Color {
        Color(red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255)
    }
    static func isCard(_ r: WalletRow) -> Bool { ["pass", "card", "id", "document"].contains(r.kind) }
    static func fill(_ r: WalletRow) -> LinearGradient {
        let t = tone(r)
        return LinearGradient(colors: [t.0, t.1], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    static func icon(_ r: WalletRow) -> String {
        switch r.kind {
        case "pass":
            switch r["type"] {
            case "flight": return "airplane"
            case "hotel": return "bed.double"
            case "train": return "tram"
            case "bus": return "bus"
            case "event": return "ticket"
            default: return "suitcase"
            }
        case "card": return "creditcard"
        case "id": return "person.text.rectangle"
        case "login": return "globe"
        case "note": return "note.text"
        case "document": return "doc.text"
        default: return "key"
        }
    }

    /// In a card's corner. (a card says its last four, wherever they are kept)
    static func corner(_ r: WalletRow) -> String {
        WalletPages.ends(r).map { "Ends \($0)" } ?? WalletWords.corner(r)
    }
    static func line(_ r: WalletRow) -> String {
        if let n = WalletPages.notice(r) { return n }
        if r.kind == "card", let four = WalletPages.ends(r) { return "Ends \(four)" }
        // (a password with no site is named after what it says: not the same word twice)
        let words = WalletWords.line(r)
        return words == r.title ? "" : words
    }
}

/// How the device asks: its own words for the button.
enum WalletFace {
    enum Way { case face, touch, code }
    static let way: Way = {
        #if targetEnvironment(simulator)
        // (it has neither; the pictures show what his devices say)
        return .face
        #else
        let c = LAContext()
        // `biometryType` is known only after this
        guard c.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) else { return .code }
        return c.biometryType == .faceID ? .face : c.biometryType == .touchID ? .touch : .code
        #endif
    }()
    static var words: String {
        switch way {
        case .face: return "Open with Face ID"
        case .touch: return "Open with Touch ID"
        case .code: return "Open with your passcode"
        }
    }
    static var icon: String {
        switch way {
        case .face: return "faceid"
        case .touch: return "touchid"
        case .code: return "lock"
        }
    }
}

/// The square sign before a row's words.
struct WalletTile: View {
    let icon: String
    var fill: AnyShapeStyle = AnyShapeStyle(Kit.hover)
    var onColour = false

    init(icon: String) { self.icon = icon }
    init(_ r: WalletRow) {
        icon = WalletLook.icon(r)
        onColour = WalletLook.isCard(r)
        if onColour { fill = AnyShapeStyle(WalletLook.tone(r).0) }
    }

    var body: some View {
        Image(systemName: icon).font(.system(size: 17)).foregroundStyle(onColour ? Color.white : Kit.ink)
            .frame(width: 42, height: 42)
            .background(fill, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// A round button in a head: 44 points, its sign alone.
struct WalletRound: View {
    let name: String
    let icon: String
    let id: String
    let action: () -> Void

    var body: some View {
        Button(action: action) { WalletRoundSign(icon: icon) }
            .buttonStyle(.plain)
            .hoverEffect()
            .accessibilityLabel(name)
            .accessibilityIdentifier(id)
    }
}
struct WalletRoundSign: View {
    let icon: String
    var body: some View {
        Image(systemName: icon).font(.system(size: 17, weight: .medium)).foregroundStyle(Kit.ink)
            .frame(width: 44, height: 44)
            .background(Kit.hover, in: Circle())
            .contentShape(Circle())
    }
}

/// A pass as it is held out: number and boarding on top, from and to (or its name), and the four things asked for.
struct WalletPassFace<Foot: View>: View {
    let row: WalletRow
    @ViewBuilder var foot: () -> Foot

    private var corner: String { WalletPages.boards(row) ?? WalletLook.corner(row) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                Text(WalletWords.number(row))
                Spacer(minLength: 8)
                Text(corner)
            }
            .font(.nx(.subheadline)).foregroundStyle(.white.opacity(0.78))
            middle
            facts
            foot()
        }
        .foregroundStyle(.white)
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(WalletLook.fill(row), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        // a face is read by its colours whatever the theme
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder private var middle: some View {
        if WalletPages.isJourney(row) {
            VStack(spacing: 4) {
                HStack(alignment: .center, spacing: 12) {
                    code(row["from"]).frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: WalletLook.icon(row)).font(.system(size: 20)).accessibilityLabel("to")
                    code(row["to"]).frame(maxWidth: .infinity, alignment: .trailing)
                }
                HStack {
                    // (the corner says when it boards: the day goes here)
                    Text(WalletPages.boards(row) == nil ? "" : WalletWords.corner(row))
                    Spacer(minLength: 8)
                    Text(row["place"])
                }
                .font(.nx(.subheadline)).foregroundStyle(.white.opacity(0.78))
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Text(row.title).font(.nx(.title2, .bold)).fixedSize(horizontal: false, vertical: true)
                if !row["place"].isEmpty { Text(row["place"]).font(.nx(.subheadline)).foregroundStyle(.white.opacity(0.78)) }
            }
        }
    }
    private func code(_ t: String) -> some View {
        Text(t).font(.nx(size: 34, .bold, display: true, relativeTo: .largeTitle)).lineLimit(1).minimumScaleFactor(0.45)
    }

    @ViewBuilder private var facts: some View {
        let f = WalletPages.facts(row)
        if !f.isEmpty {
            HStack(alignment: .top, spacing: 10) {
                ForEach(f) { x in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(x.label).font(.nx(.footnote)).foregroundStyle(.white.opacity(0.78))
                        Text(x.value).font(.nx(.headline, .semibold)).minimumScaleFactor(0.7)
                    }
                    .lineLimit(1)
                    .accessibilityElement(children: .combine)
                    if x.id != f.last?.id { Spacer(minLength: 0) }
                }
            }
        }
    }
}
extension WalletPassFace where Foot == EmptyView {
    init(row: WalletRow) { self.init(row: row) { EmptyView() } }
}

/// A bank card, or an ID, drawn: its number as dots, never more than the last four.
struct WalletCardFace: View {
    let row: WalletRow

    private var top: String {
        guard row.kind == "card" else { return row["country"].isEmpty ? row["issuer"] : row["country"] }
        return row["type"].isEmpty ? row["network"] : row["type"].prefix(1).uppercased() + row["type"].dropFirst()
    }
    private var until: String { WalletPages.slashed(row["expiry"].isEmpty ? row["expires"] : row["expiry"]) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(row["bank"].isEmpty ? row.title : row["bank"]).font(.nx(.title3, .semibold)).lineLimit(2)
                Spacer(minLength: 8)
                Text(top).font(.nx(.footnote)).foregroundStyle(.white.opacity(0.8))
            }
            Spacer(minLength: 16)
            if row.kind == "card" {
                Text(WalletPages.dots(row, "number")).font(.title2.monospaced()).lineLimit(1).minimumScaleFactor(0.5)
                    .accessibilityLabel(WalletPages.ends(row).map { "Ends \($0)" } ?? "Number hidden")
            }
            Spacer(minLength: 16)
            HStack {
                Text(row["name"].uppercased())
                Spacer(minLength: 8)
                Text(until)
            }
            .font(.nx(.subheadline)).lineLimit(1).minimumScaleFactor(0.7)
        }
        .foregroundStyle(.white)
        .padding(20)
        .frame(maxWidth: 420)
        .aspectRatio(1.6, contentMode: .fit)
        .background(WalletLook.fill(row), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("wallet-card-face")
    }
}

/// The iPhone's cards lying over each other: each shows its top, the last one all of itself. A tap opens one.
struct WalletStack: View {
    let rows: [WalletRow]
    let open: (WalletRow) -> Void
    @Environment(\.space) private var space
    @ScaledMetric(relativeTo: .headline) private var unit: CGFloat = 1

    private var peek: CGFloat { (space.compact ? 54 : 64) * unit }
    private var full: CGFloat { max(space.compact ? 150 : 200, peek * 2) }

    var body: some View {
        // each button is only as tall as what shows of it, and the card hangs out under the next: so a press, VoiceOver and a test
        // all find it where it is seen
        VStack(spacing: 0) {
            ForEach(rows) { r in
                let last = r.id == rows.last?.id
                Button { open(r) } label: {
                    // (the whole card, not its words alone: a press on the last one's empty half did nothing)
                    top(r).frame(height: last ? full : peek, alignment: .top).contentShape(Rectangle())
                }
                    .buttonStyle(.plain)
                    .background(alignment: .top) {
                        RoundedRectangle(cornerRadius: 20, style: .continuous).fill(WalletLook.fill(r))
                            .overlay { RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.white.opacity(0.1), lineWidth: 0.5) }
                            .shadow(color: .black.opacity(0.35), radius: 8, y: -2)
                            .frame(height: last ? full : peek + 24)
                    }
                    .contextMenu { WalletMenu(row: r) }
                    .accessibilityIdentifier("wallet-card-\(r.id)")
            }
        }
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("wallet-stack")
    }

    private func top(_ r: WalletRow) -> some View {
        HStack(spacing: 8) {
            Text(r.title).font(.nx(.headline, .semibold)).lineLimit(1)
            Spacer(minLength: 8)
            if r.kind == "pass" { Image(systemName: WalletLook.icon(r)).font(.system(size: 13)).accessibilityHidden(true) }
            Text(WalletPages.notice(r) ?? WalletLook.corner(r)).font(.nx(.subheadline)).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 18)
        .frame(height: min(peek, 60 * unit))
        .contentShape(Rectangle())
    }
}
