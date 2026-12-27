import SwiftUI

extension MoneyView {
    /// Money's parts, in the order of the switch over them. A new one: its case and name here, its page in MoneyView's body.
    enum Part: Hashable, CaseIterable {
        case streams, paying
        var name: String {
            switch self {
            case .streams: return "Streams"
            case .paying: return "What I pay for"
            }
        }
    }
}

/// The switch between them, at the top of each part.
struct MoneyPartSwitch: View {
    @Binding var part: MoneyView.Part
    var body: some View {
        KitSwitch(items: MoneyView.Part.allCases.map { ($0, $0.name) }, selection: $part)
            .fixedSize()
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("money-part")
    }
}
