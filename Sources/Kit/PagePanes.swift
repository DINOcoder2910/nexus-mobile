import SwiftUI
import NexusCore

/// A redrawn screen whose list is the way in (Dec 28 2026): its list at the left, the page he picked there in the middle, and what says
/// more about that page at the side. Panes is the other order (the list in the middle, what he picked at the side). Which stand and how
/// wide: NexusCore PagePanesPlan. As the window narrows the side goes behind the page's own button first, then the list behind a back
/// arrow this puts in the bar; on an iPhone the page is one of its own.
///
///     PagePanes(picked: $open, state: $panes, back: "All clients", hasSide: { … }) { list } page: { p in … } side: { p in … }
///
/// A page's side is its content alone, no ScrollView and no air round it: this scrolls it, beside the page or over it. The page asks
/// `@Environment(\.pageSide)` where that is: `beside` (nothing to do), `button` (it shows a PageSideButton in its head) or `under` (an
/// iPhone, or pushed from another page: it puts the same content under its own). The page scrolls itself.
/// `sideTop`: what the side is about besides the page (someone picked in it); another one starts at its top.
/// Like Panes it stands at a stack's first page: the iPhone's page is a `navigationDestination(item:)`.
struct PagePanes<Item: Hashable, Rows: View, Page: View, Side: View>: View {
    @Binding private var picked: Item?
    @Binding private var state: PagePanesState
    private let back: String
    private let hasSide: (Item) -> Bool
    private let sideTop: AnyHashable?
    private let list: Rows
    private let page: (Item) -> Page
    private let side: (Item) -> Side

    @Environment(\.horizontalSizeClass) private var size
    @Environment(\.space) private var space
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var width: CGFloat?
    /// kept as state, not read from `size`, as in Panes: as the window widens the stack puts nil in the binding after its page went
    @State private var pushes = Device.isPhone

    init(picked: Binding<Item?>, state: Binding<PagePanesState>, back: String, hasSide: @escaping (Item) -> Bool, sideTop: AnyHashable? = nil,
         @ViewBuilder list: () -> Rows, @ViewBuilder page: @escaping (Item) -> Page, @ViewBuilder side: @escaping (Item) -> Side) {
        _picked = picked
        _state = state
        self.back = back
        self.hasSide = hasSide
        self.sideTop = sideTop
        self.list = list()
        self.page = page
        self.side = side
    }

    private var slim: Bool { Device.isPhone || size == .compact }
    private var sided: Bool { picked.map(hasSide) ?? false }
    /// nil until the width is known
    private var plan: PagePanesPlan? { slim ? .pushed : width.map { PagePanesPlan.at($0, slim: false, side: sided) } }

    /// the list's width beside a page; nil: it has all of it
    private var listWidth: CGFloat? {
        switch plan {
        case .columns(let l, _): return l
        case .list(let l, _): return l
        default: return nil
        }
    }
    private var besideWidth: CGFloat? {
        if case .columns(_, let s) = plan { return s }
        return nil
    }
    /// how wide the side comes over the page
    private var overWidth: CGFloat? {
        guard sided else { return nil }
        switch plan {
        case .list(_, let over): return over
        case .page(let over): return over
        default: return nil
        }
    }
    /// the page lies on the list, which waits behind the back arrow
    private var covered: Bool {
        if case .page = plan { return picked != nil }
        return false
    }

    var body: some View {
        // (the list keeps its place in this stack in every arrangement, so turning the iPad keeps where it was scrolled to)
        HStack(spacing: 0) {
            list
                .frame(width: listWidth)
                .frame(maxWidth: listWidth == nil ? .infinity : nil, maxHeight: .infinity, alignment: .top)
                .allowsHitTesting(!covered)
                .accessibilityHidden(covered)
            if listWidth != nil {
                PanesLine()
                Color.clear.frame(maxWidth: .infinity)
            }
        }
        .overlay(alignment: .trailing) {
            if !slim, let picked, let width, plan != nil { open(picked, room: width - (listWidth.map { $0 + 1 } ?? 0)) }
        }
        .background(Kit.page)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .onChange(of: slim, initial: true) { _, now in pushes = now }
        .onChange(of: listWidth != nil, initial: true) { _, now in if state.listStands != now { state.listStands = now } }
        .onChange(of: overWidth == nil) { _, gone in if gone { state.sideOpen = false } }
        .onChange(of: picked) { _, _ in state.sideOpen = false }
        .toolbar {
            if covered {
                ToolbarItem(placement: .topBarLeading) {
                    Button { picked = nil } label: { Label(back, systemImage: "chevron.left") }
                        .accessibilityLabel(back)
                        .accessibilityIdentifier("panes-back")
                }
            }
        }
        .navigationDestination(item: Binding(get: { pushes ? picked : nil }, set: { if pushes { picked = $0 } })) { item in
            page(item).id(item)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .background(Kit.page)
                .environment(\.pageSide, PageSide(place: .under))
        }
    }

    /// the page, with its side beside it or over it: the same view in both, so what is open in it stays through a turn of the iPad
    private func open(_ item: Item, room: CGFloat) -> some View {
        let over = overWidth != nil && state.sideOpen
        return ZStack(alignment: .trailing) {
            page(item).id(item)
                .environment(\.pageSide, PageSide(place: overWidth == nil ? .beside : .button, isOpen: state.sideOpen) { state.sideOpen.toggle() })
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .padding(.trailing, besideWidth.map { $0 + 1 } ?? 0)
            if over {
                Color.clear.contentShape(Rectangle()).onTapGesture { state.sideOpen = false }
                    .accessibilityHidden(true)
            }
            if let w = besideWidth ?? (over ? overWidth : nil) {
                sideColumn(item, over: over)
                    .frame(width: w)
                    .background { Kit.page.shadow(color: .black.opacity(over ? 0.18 : 0), radius: 18, x: -4).ignoresSafeArea(edges: .bottom) }
                    .overlay(alignment: .leading) { PanesLine() }
                    .transition(still ? .opacity : over ? .move(edge: .trailing).combined(with: .opacity) : .identity)
            }
        }
        .animation(Kit.snap, value: over)
        .frame(width: max(0, room))
        .background { Kit.page.ignoresSafeArea(edges: .bottom) }
    }

    private func sideColumn(_ item: Item, over: Bool) -> some View {
        VStack(spacing: 0) {
            if over {
                HStack {
                    Spacer()
                    Button { state.sideOpen = false } label: {
                        Image(systemName: "xmark").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.muted)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .hoverEffect()
                    .keyboardShortcut(.cancelAction)
                    .accessibilityLabel("Close")
                    .accessibilityIdentifier("page-side-close")
                }
                .padding(.horizontal, 6)
            }
            ScrollView {
                side(item)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, space.colPad)
                    .padding(.top, over ? 0 : space.colPad)
                    // (the feedback button floats over an iPad page's corner: the last line scrolls clear of it)
                    .padding(.bottom, space.partGap + 56)
            }
            .id([AnyHashable(item), sideTop])
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("page-side")
    }
}

/// What a PagePanes screen knows of its columns.
struct PagePanesState: Equatable {
    /// the list stands beside the page, so something can be open from the start (PagePanes sets it)
    fileprivate(set) var listStands = false
    /// the side is over the page
    var sideOpen = false
}

/// Where an open page's side is, for the page to ask.
struct PageSide {
    enum Place { case beside, button, under }
    var place: Place
    var isOpen = false
    var toggle: () -> Void = {}
}

private struct PageSideKey: EnvironmentKey {
    // (a page pushed from another page is in no PagePanes: its side goes under it)
    static var defaultValue: PageSide { PageSide(place: .under) }
}

extension EnvironmentValues {
    var pageSide: PageSide {
        get { self[PageSideKey.self] }
        set { self[PageSideKey.self] = newValue }
    }
}

/// The button an open page's head has for its side, there only while the side has no room of its own.
struct PageSideButton: View {
    let name: String
    let icon: String
    @Environment(\.pageSide) private var side

    var body: some View {
        if side.place == .button {
            Button(action: side.toggle) { Label(name, systemImage: icon).frame(minHeight: 30) }
                .softButton()
                .accessibilityIdentifier("page-side-open")
        }
    }
}
