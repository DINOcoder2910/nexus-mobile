import SwiftUI

// Every list, form and section in the app, in Nexus's look (Dec 22 2026). iOS draws its own on a lavender-grey page with white rows,
// so half the app (every list) sat on a different page from the other half (Today, Tasks, the Planner) and from the tab strip above.
// These three take SwiftUI's names on purpose: inside this module a plain `List { … }`, `Form { … }` or `Section { … }` is one of these, so
// a new screen has the look without asking for it, and no screen can forget it. What the system's own is needed for (the iPad's sidebar,
// a list with a selection) says `SwiftUI.List`.

/// A list on the page: rows rest on the kit's card tone, separated by its one line. `plain` rows lie on the page itself.
/// A row's own `.listRowBackground` still wins.
struct List<Content: View>: View {
    private let plain: Bool
    private let content: Content

    init(plain: Bool = false, @ViewBuilder content: () -> Content) {
        self.plain = plain
        self.content = content()
    }

    /// a row for each of `data`
    init<Data: RandomAccessCollection, Row: View>(plain: Bool = false, _ data: Data, @ViewBuilder row: @escaping (Data.Element) -> Row)
        where Data.Element: Identifiable, Content == ForEach<Data, Data.Element.ID, Row> {
        self.plain = plain
        self.content = ForEach(data) { row($0) }
    }

    var body: some View {
        SwiftUI.List {
            content
                .listRowBackground(plain ? Kit.page : Kit.rests)
                .listRowSeparatorTint(Kit.line)
        }
        .modifier(PageWidth(on: !plain))
        .scrollContentBackground(.hidden)
        .background(Kit.page)
    }
}

extension View {
    /// An iPhone list whose title stands in the bar starts right under it (Dec 27 2026): an inset list keeps about 35 points of its own
    /// over its first card, meant for a header, and with nothing there the page began with an empty strip. The space between the
    /// sections stays. `also` false: the page has something of its own above the list.
    @ViewBuilder
    func listTop(_ also: Bool = true) -> some View {
        if Device.isPhone && also { contentMargins(.top, 8, for: .scrollContent) } else { self }
    }
}

/// On a wide iPad a list's rows keep to a width the eye can cross (a switch sat a hand's width from its name): the rest is margin, and
/// the page scrolls from there too.
private struct PageWidth: ViewModifier {
    let on: Bool
    @State private var width: CGFloat = 0
    private static let most: CGFloat = 860

    func body(content: Content) -> some View {
        let spare = (width - Self.most) / 2
        return content
            // more safe area, not `contentMargins`: beside the floating sidebar those took the list's own margin away on its left, and
            // every card's edge slid under the sidebar (Habits, Files, Settings, Money, Drop). A list keeps 20 points of its own.
            .safeAreaPadding(.horizontal, on && spare > 20 ? spare - 20 : 0)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}

/// A form is the same list with a form's controls.
struct Form<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        SwiftUI.Form {
            content
                .listRowBackground(Kit.rests)
                .listRowSeparatorTint(Kit.line)
        }
        .modifier(PageWidth(on: true))
        .scrollContentBackground(.hidden)
        .background(Kit.page)
    }
}

/// A section: its name in the kit's heading, its note small and quiet under it (both took the body's 17 points from the app's font, so
/// a note read louder than the rows it explained). Words with a font or colour of their own keep it.
struct Section<Parent: View, Content: View, Footer: View>: View {
    private let expanded: Binding<Bool>?
    private let parent: Parent
    private let content: Content
    private let footer: Footer

    init(@ViewBuilder content: () -> Content, @ViewBuilder header: () -> Parent, @ViewBuilder footer: () -> Footer) {
        expanded = nil
        self.content = content()
        parent = header()
        self.footer = footer()
    }

    var body: some View {
        // a header or note that isn't there is left out, not passed on empty, so it takes no room
        if let expanded {
            SwiftUI.Section(isExpanded: expanded) { content } header: { parent }
        } else if Parent.self == EmptyView.self && Footer.self == EmptyView.self {
            SwiftUI.Section { content }
        } else if Footer.self == EmptyView.self {
            SwiftUI.Section { content } header: { head }
        } else if Parent.self == EmptyView.self {
            SwiftUI.Section { content } footer: { note }
        } else {
            SwiftUI.Section { content } header: { head } footer: { note }
        }
    }

    private var head: some View {
        parent.font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink).textCase(nil)
    }

    private var note: some View {
        ShortNote(note: footer).font(.nx(.footnote)).foregroundStyle(Kit.faint)
    }
}

/// A note longer than three lines shows three and More (Settings read as a wall of grey words, most of them needed once).
private struct ShortNote<Note: View>: View {
    let note: Note
    @State private var open = false
    @State private var shown: CGFloat = 0
    @State private var whole: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            note.lineLimit(open ? nil : 3)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { shown = $0 }
                .background(alignment: .top) {
                    // the same note at its full height, unseen: longer than what shows means there is more
                    if !open {
                        note.lineLimit(nil).fixedSize(horizontal: false, vertical: true).hidden().allowsHitTesting(false)
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { whole = $0 }
                    }
                }
            if !open && whole > shown + 4 {
                Button("More") { withAnimation(.snappy(duration: 0.2)) { open = true } }
                    .buttonStyle(.plain).font(.nx(.footnote, .semibold)).foregroundStyle(Theme.accent)
                    .accessibilityIdentifier("note-more")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension Section where Footer == EmptyView {
    init(@ViewBuilder content: () -> Content, @ViewBuilder header: () -> Parent) {
        self.init(content: content, header: header, footer: { EmptyView() })
    }

    /// one that folds (the sidebar's groups), drawn as the system does
    init(isExpanded: Binding<Bool>, @ViewBuilder content: () -> Content, @ViewBuilder header: () -> Parent) {
        expanded = isExpanded
        self.content = content()
        parent = header()
        footer = EmptyView()
    }
}

extension Section where Parent == EmptyView {
    init(@ViewBuilder content: () -> Content, @ViewBuilder footer: () -> Footer) {
        self.init(content: content, header: { EmptyView() }, footer: footer)
    }
}

extension Section where Parent == EmptyView, Footer == EmptyView {
    init(@ViewBuilder content: () -> Content) {
        self.init(content: content, header: { EmptyView() }, footer: { EmptyView() })
    }
}

extension Section where Parent == Text, Footer == EmptyView {
    init(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) {
        self.init(content: content, header: { Text(title) }, footer: { EmptyView() })
    }

    @_disfavoredOverload
    init<S: StringProtocol>(_ title: S, @ViewBuilder content: () -> Content) {
        self.init(content: content, header: { Text(title) }, footer: { EmptyView() })
    }
}
