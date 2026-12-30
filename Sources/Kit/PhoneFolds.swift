import NexusCore
import SwiftUI

// Sections of an iPhone page whose number and names come from what is in the files (Dec 30 2026, beside PhonePage).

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

/// The name over a List's section: on the iPhone it folds what is under it (`held`: PhoneFolds), elsewhere the plain title. The rows
/// ask `PhoneFolds.shows`.
struct FoldTitle: View {
    let title: String
    var count: Int?
    let held: Binding<Bool>
    @Environment(\.horizontalSizeClass) private var size

    init(_ title: String, count: Int? = nil, held: Binding<Bool>) {
        self.title = title
        self.count = count
        self.held = held
    }

    var body: some View {
        if Device.isPhone && size == .compact {
            PhoneFold(title, page: "", id: title, count: count.map { "\($0)" }, held: held) { EmptyView() }.textCase(nil)
        } else {
            SectionTitle(title: title, count: count)
        }
    }
}

extension PhoneFolds {
    /// Whether a section shows: always, but for one he shut on the iPhone.
    func shows(_ id: String, _ size: UserInterfaceSizeClass?, startsOpen: Bool = true) -> Bool {
        !(Device.isPhone && size == .compact) || self(id, startsOpen: startsOpen).wrappedValue
    }
}
