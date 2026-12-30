import SwiftUI

/// The hours on the iPhone run to the screen's end under the tab bar, and their last row scrolls clear of it and of the +
/// (PhoneFoot keeps the bar's height free while the bar is gone).
struct PhoneRunsUnder: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if on { content.contentMargins(.bottom, PhonePlus.room, for: .scrollContent).feedsPhoneFoot() } else { content }
    }
}
