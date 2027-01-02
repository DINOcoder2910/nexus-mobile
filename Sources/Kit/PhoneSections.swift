import NexusCore
import SwiftUI

// What the last old pages of the iPhone needed beside PhonePage, PagePart and PhoneFolds (Dec 30 2026).

extension Device {
    /// The iPhone held upright (and most on their side): where a page has the iPhone's own layout.
    static func isPhonePage(_ size: UserInterfaceSizeClass?) -> Bool { isPhone && size == .compact }
}

/// A fold's heading alone, for a page whose rows must stay rows of the List themselves (swipes, a scroll to one of them): the page
/// shows them while `held` (PhoneFolds) is open.
struct FoldHead<Trail: View>: View {
    let title: String
    var count: String?
    /// the heading's own identifier where it had one before; nil: "fold-" and its name
    var id: String?
    let held: Binding<Bool>
    @ViewBuilder let trail: Trail

    init(_ title: String, count: String? = nil, id: String? = nil, held: Binding<Bool>, @ViewBuilder trail: () -> Trail) {
        self.title = title
        self.count = count
        self.id = id
        self.held = held
        self.trail = trail()
    }

    var body: some View {
        PhoneFold(title, page: "", id: title, count: count, held: held, named: id, trail: { trail }) { EmptyView() }
    }
}

extension FoldHead where Trail == EmptyView {
    init(_ title: String, count: String? = nil, id: String? = nil, held: Binding<Bool>) {
        self.init(title, count: count, id: id, held: held) { EmptyView() }
    }
}

extension View {
    /// A part's rows in their card (`pad`: at both sides of them); on the iPhone they lie flat on the page, at its own edge.
    @ViewBuilder
    func cardOffPhone(_ phone: Bool, pad: CGFloat = 0, tall: CGFloat = 0) -> some View {
        if phone { self } else { padding(.horizontal, pad).padding(.vertical, tall).kitSurface() }
    }

    /// A list whose rows lie flat on the iPhone's page, right under the bar; elsewhere it stays as it is (`grouped`: in cards).
    @ViewBuilder
    func flatOnPhone(_ phone: Bool, grouped: Bool = false) -> some View {
        // (one style, never a second round the first: the inner one wins)
        if phone { phoneList().contentMargins(.top, 4, for: .scrollContent) } else if grouped { listStyle(.insetGrouped) } else { self }
    }

    /// Its row there: the page's edge at both sides, the list's line under it kept or not.
    @ViewBuilder
    func flatRow(_ phone: Bool, line: Bool = true, top: CGFloat = 2, bottom: CGFloat = 2, edge: CGFloat = phoneEdge) -> some View {
        if phone {
            listRowInsets(EdgeInsets(top: top, leading: edge, bottom: bottom, trailing: edge))
                .listRowBackground(Color.clear)
                .listRowSeparator(line ? .automatic : .hidden)
        } else {
            self
        }
    }

    /// The bar stays the page's colour while something dark goes under it (Home's sky), so the name in it can be read.
    @ViewBuilder
    func plainPhoneBar(_ phone: Bool) -> some View {
        if phone {
            toolbarBackground(Kit.page, for: .navigationBar).toolbarBackground(.visible, for: .navigationBar).barKeepsTheme()
        } else {
            self
        }
    }

    /// For a bar that has the page's colour over something dark (a sky, Time's dial): iOS looks at what goes under it and turns its name
    /// and buttons white, in light mode too, where nobody can read them then.
    func barKeepsTheme() -> some View { modifier(BarKeepsTheme()) }
}

private struct BarKeepsTheme: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    func body(content: Content) -> some View { content.toolbarColorScheme(Device.isPhone ? scheme : nil, for: .navigationBar) }
}
