import NexusCore
import SwiftUI

// What a page needs to follow the iPhone's rules without a layout of its own (Dec 30 2026, IPHONE-RULES): its name in the bar, and
// sections whose number and names come from what is in the files.

private struct PhoneBar<Choices: View>: ViewModifier {
    let title: String
    let id: String?
    let hint: String?
    let taken: CGFloat
    let choices: Choices?
    @Environment(\.horizontalSizeClass) private var size

    @ViewBuilder
    func body(content: Content) -> some View {
        if !(Device.isPhone && size == .compact) {
            content
        } else if let choices {
            content.phoneHead(title, id: id, hint: hint, taken: taken) { choices }
        } else {
            content.phoneHead(title, wordsId: id, taken: taken)
        }
    }
}

extension View {
    /// The page's name large in the iPhone's bar (`phoneHead`); nothing anywhere else. The page then has no middle item of its own there.
    func phoneBar(_ title: String, id: String? = nil, taken: CGFloat = 112) -> some View {
        modifier(PhoneBar<EmptyView>(title: title, id: id, hint: nil, taken: taken, choices: nil))
    }

    /// The same, opening a menu.
    func phoneBar<Choices: View>(_ title: String, id: String? = nil, hint: String? = nil, taken: CGFloat = 112,
                                 @ViewBuilder menu: () -> Choices) -> some View {
        modifier(PhoneBar(title: title, id: id, hint: hint, taken: taken, choices: menu()))
    }
}

/// The folds of a page whose sections come and go (a day, a month, a group of notices): one text for all of them, so old ones don't
/// pile up. `folds("month:2027-02")` is what a PhoneFold takes as `held`.
struct PhoneFolds: DynamicProperty {
    @AppStorage private var text: String

    init(_ page: String) { _text = AppStorage(wrappedValue: "", PhonePage.foldKey(page, "pressed")) }

    func callAsFunction(_ id: String, startsOpen: Bool = true) -> Binding<Bool> {
        let kept = $text
        return Binding(get: { PressedFolds(text: kept.wrappedValue).open(id) ?? startsOpen },
                       set: { now in
                           var p = PressedFolds(text: kept.wrappedValue)
                           p.set(id, open: now)
                           kept.wrappedValue = p.text
                       })
    }
}
