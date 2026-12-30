import SwiftUI

// What a project's and a subject's page are made of on the iPhone, on PhonePage's parts (Dec 30 2026): the row of tabs under the bar,
// and a part that folds there and keeps the iPad's own heading everywhere else.

/// Between the edge of an iPhone page and its words, the same as PhoneLine's.
let phoneEdge: CGFloat = 18

/// A part of a page: on the iPhone a PhoneFold, elsewhere `head` over the same content. It gives its rows one after another, so it
/// goes in a stack that has what is always there (the part's `.task` too: a shut part still reads what its count says).
struct PagePart<Head: View, Content: View>: View {
    let title: String
    let page: String
    let id: String
    /// what the iPhone says beside the name, shut and open
    var count: String?
    var startsOpen = false
    /// between the rows, on the iPhone
    var gap: CGFloat = 2
    /// as PhoneFold's
    var held: Binding<Bool>?
    var named: String?
    @ViewBuilder let head: Head
    @ViewBuilder let content: () -> Content
    @Environment(\.horizontalSizeClass) private var size

    init(_ title: String, page: String, id: String, count: String? = nil, startsOpen: Bool = false, gap: CGFloat = 2,
         held: Binding<Bool>? = nil, named: String? = nil,
         @ViewBuilder head: () -> Head, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.page = page
        self.id = id
        self.count = count
        self.startsOpen = startsOpen
        self.gap = gap
        self.held = held
        self.named = named
        self.head = head()
        self.content = content
    }

    var body: some View {
        if Device.isPhone && size == .compact {
            PhoneFold(title, page: page, id: id, count: count, startsOpen: startsOpen, held: held, named: named) {
                VStack(alignment: .leading, spacing: gap) { content() }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, 14)
            }
        } else {
            head
            content()
        }
    }
}

/// Parts under one another: with air between them, or close on the iPhone, where they fold (a part with nothing to show takes no room
/// there: ClassStack).
struct PartStack<Content: View>: View {
    let phone: Bool
    let spacing: CGFloat
    var close: CGFloat = 0
    @ViewBuilder let content: Content

    var body: some View {
        if phone { ClassStack(spacing: close) { content } } else { VStack(alignment: .leading, spacing: spacing) { content } }
    }
}

/// The one row of tabs under an iPhone page's bar: words side by side, the picked one on a pill. It scrolls sideways, and the picked
/// one comes into sight.
struct PhoneTabRow<T: Hashable, Lead: View>: View {
    let items: [(T, String)]
    @Binding var selection: T
    /// before the first (a word that the project is parked)
    @ViewBuilder let lead: Lead

    var body: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    lead
                    ForEach(items.indices, id: \.self) { i in tab(items[i].0, items[i].1) }
                }
                .padding(.horizontal, phoneEdge - 12)
            }
            .onAppear { reader.scrollTo(selection) }
            .onChange(of: selection) { _, now in withAnimation(Kit.spring) { reader.scrollTo(now) } }
        }
        .padding(.bottom, 4)
        .overlay(alignment: .bottom) { Rectangle().fill(Kit.line).frame(height: 1).accessibilityHidden(true) }
    }

    private func tab(_ value: T, _ title: String) -> some View {
        let on: Bool = value == selection
        return Button { withAnimation(Kit.spring) { selection = value } } label: {
            Text(title)
                .font(.nx(.subheadline, on ? .semibold : .regular)).foregroundStyle(on ? Kit.ink : Kit.muted)
                .lineLimit(1).fixedSize()
                .padding(.horizontal, 12)
                .frame(minHeight: 34)
                .background { if on { Capsule().fill(Kit.hover) } }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .id(value)
    }
}

extension View {
    /// A list on an iPhone page: rows on the page's own tone, no cards, with room under the last for the +.
    func phoneList() -> some View {
        listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Kit.page)
            .contentMargins(.bottom, PhonePlus.room, for: .scrollContent)
            .environment(\.defaultMinListRowHeight, 44)
    }

    /// The rows in one (on a Group round them, it is each row's).
    func phoneRow() -> some View {
        listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 3, leading: phoneEdge, bottom: 3, trailing: phoneEdge))
    }
}
