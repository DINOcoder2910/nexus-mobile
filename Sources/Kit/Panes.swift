import SwiftUI
import NexusCore

/// A redrawn screen (Dec 28 2026, the laptop's parts/Panes): its list, what he picked at the side, and at most one narrow column at the
/// left. Side by side on a wide iPad, each scrolling on its own with a hairline between; on a narrow one what he picked comes over the
/// list from the right; on an iPhone it is a page of its own. Which and how wide: NexusCore PanesPlan. All on the page's own tone.
///
///     Panes(picked: $picked, state: $panes) { list } side: { id in AskDetail(id: id) } rest: { WhereItStands() } left: { filters }
///
/// `rest` is what the side says while nothing is picked, and `left` the narrow column; leave either out. Both are out of sight where
/// there is no room: `state` says so, and its `showRest` and `showLeft` bring them up as sheets, from a button in the screen's bar.
/// On the iPhone the picked page is a `navigationDestination(item:)`: put Panes at a stack's first page, never inside a List, and not
/// on a page that was itself pushed into the iPad's path (docs/ci-lessons.md: those lose theirs).
struct Panes<Item: Hashable, Main: View, Side: View, Rest: View, Left: View>: View {
    @Binding private var picked: Item?
    private let state: Binding<PanesState>?
    private let shape: PanesPlan.Shape
    private let main: Main
    private let side: (Item) -> Side
    private let rest: Rest
    private let left: Left

    @Environment(\.horizontalSizeClass) private var size
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var width: CGFloat?
    /// kept as state, not read from `size`: as the window widens the stack puts nil in the binding after its page went, and what he
    /// picked has to stay
    @State private var pushes = Device.isPhone

    /// `shape: .reading` gives what he picked the most room (Mail), and the list the narrow column
    init(picked: Binding<Item?>, state: Binding<PanesState>? = nil, shape: PanesPlan.Shape = .list, @ViewBuilder main: () -> Main,
         @ViewBuilder side: @escaping (Item) -> Side, @ViewBuilder rest: () -> Rest, @ViewBuilder left: () -> Left) {
        _picked = picked
        self.state = state
        self.shape = shape
        self.main = main()
        self.side = side
        self.rest = rest()
        self.left = left()
    }

    private var hasRest: Bool { Rest.self != EmptyView.self }
    private var hasLeft: Bool { Left.self != EmptyView.self }
    private var slim: Bool { Device.isPhone || size == .compact }
    /// nil until the width is known (before anything is drawn)
    private var plan: PanesPlan? { slim ? .pushed : width.map { PanesPlan.at($0, slim: false, shape: shape) } }

    /// a list with nothing beside it, only the left column
    private var alone: Bool { hasLeft && !hasRest && Side.self == EmptyView.self }

    /// the left column's width, while it stands
    private var leftWidth: CGFloat? {
        if alone { return width.flatMap { PanesPlan.leftAlone($0, slim: slim) } }
        if hasLeft, case .columns(let left, _) = plan { return left }
        return nil
    }
    /// the side column's width, while it stands
    private var sideWidth: CGFloat? {
        if case .columns(_, let side) = plan, picked != nil || hasRest { return side }
        return nil
    }
    /// how wide what he picked lies over the list, while it does
    private var overWidth: CGFloat? {
        if case .over(let w) = plan, picked != nil { return w }
        return nil
    }

    var body: some View {
        // (the list keeps its place in this stack in every arrangement, so turning the iPad keeps where it was scrolled to)
        HStack(spacing: 0) {
            if let leftWidth {
                left.frame(width: leftWidth).frame(maxHeight: .infinity, alignment: .top)
                PanesLine()
            }
            main.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            if let sideWidth { Color.clear.frame(width: sideWidth) }
        }
        // beside the list and over it, the side is the same view: words half typed in it stay through a turn of the iPad
        .overlay(alignment: .trailing) {
            ZStack(alignment: .trailing) {
                if overWidth != nil {
                    Color.clear.contentShape(Rectangle()).onTapGesture { picked = nil }
                        .accessibilityHidden(true)
                }
                if let w = sideWidth ?? overWidth {
                    sideColumn
                        .frame(width: w)
                        .frame(maxHeight: .infinity, alignment: .top)
                        .background { Kit.page.shadow(color: .black.opacity(overWidth != nil ? 0.18 : 0), radius: 18, x: -4).ignoresSafeArea(edges: .bottom) }
                        .overlay(alignment: .leading) { PanesLine() }
                        .transition(still ? .opacity : overWidth != nil ? .move(edge: .trailing).combined(with: .opacity) : .identity)
                }
            }
            .animation(Kit.snap, value: overWidth != nil)
        }
        .background(Kit.page)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .onChange(of: slim, initial: true) { _, now in pushes = now }
        .onChange(of: facts, initial: true) { _, now in tell(now) }
        .navigationDestination(item: Binding(get: { pushes ? picked : nil }, set: { if pushes { picked = $0 } })) { item in
            side(item).id(item)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .background(Kit.page)
                .environment(\.detailPushed, true)
        }
        .sheet(isPresented: shows(\.showLeft)) { PanesSheet { left } }
        .sheet(isPresented: shows(\.showRest)) { PanesSheet { rest } }
    }

    @ViewBuilder private var sideColumn: some View {
        if let picked { side(picked).id(picked) } else { rest }
    }

    // MARK: what the screen's bar has to know

    private struct Facts: Equatable { var leftFolded, restHidden: Bool }
    private var facts: Facts? {
        guard let plan else { return nil }
        var left = true, rest = true
        if case .columns(let l, _) = plan { left = l == nil; rest = false }
        if alone { left = leftWidth == nil }
        return Facts(leftFolded: hasLeft && left, restHidden: hasRest && rest)
    }

    private func tell(_ f: Facts?) {
        guard let f, let state else { return }
        var s = state.wrappedValue
        s.leftFolded = f.leftFolded
        s.restHidden = f.restHidden
        // (its column is back: the sheet with the same in it goes)
        if !f.leftFolded { s.showLeft = false }
        if !f.restHidden { s.showRest = false }
        if s != state.wrappedValue { state.wrappedValue = s }
    }

    private func shows(_ which: WritableKeyPath<PanesState, Bool>) -> Binding<Bool> {
        Binding(get: { state?.wrappedValue[keyPath: which] ?? false }, set: { state?.wrappedValue[keyPath: which] = $0 })
    }
}

extension Panes where Left == EmptyView {
    init(picked: Binding<Item?>, state: Binding<PanesState>? = nil, @ViewBuilder main: () -> Main, @ViewBuilder side: @escaping (Item) -> Side,
         @ViewBuilder rest: () -> Rest) {
        self.init(picked: picked, state: state, main: main, side: side, rest: rest, left: { EmptyView() })
    }
}

extension Panes where Rest == EmptyView {
    init(picked: Binding<Item?>, state: Binding<PanesState>? = nil, @ViewBuilder main: () -> Main, @ViewBuilder side: @escaping (Item) -> Side,
         @ViewBuilder left: () -> Left) {
        self.init(picked: picked, state: state, main: main, side: side, rest: { EmptyView() }, left: left)
    }
}

extension Panes where Rest == EmptyView, Left == EmptyView {
    init(picked: Binding<Item?>, shape: PanesPlan.Shape = .list, @ViewBuilder main: () -> Main, @ViewBuilder side: @escaping (Item) -> Side) {
        self.init(picked: picked, state: nil, shape: shape, main: main, side: side, rest: { EmptyView() }, left: { EmptyView() })
    }
}

/// What a Panes screen's bar knows of its columns: a button for one shows only while that one is out of sight.
struct PanesState: Equatable {
    /// the left column has no room (Panes sets these two)
    fileprivate(set) var leftFolded = false
    /// what the side says with nothing picked has no room
    fileprivate(set) var restHidden = false
    /// set true: that column as a sheet
    var showLeft = false
    var showRest = false
}

/// The hairline between two columns.
struct PanesLine: View {
    var body: some View { Kit.line.frame(width: 1).ignoresSafeArea(edges: .bottom).allowsHitTesting(false).accessibilityHidden(true) }
}

private struct PanesSheet<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .background(Kit.page)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

// MARK: what he picked

private struct DetailPushedKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// a Detail on a page of its own: Back closes it
    var detailPushed: Bool {
        get { self[DetailPushedKey.self] }
        set { self[DetailPushedKey.self] = newValue }
    }
}

extension View {
    /// A Detail that is a page of its own outside a Panes (pushed by a NavigationLink, or a Screen of the iPad's path): Back closes it.
    func detailPage() -> some View { environment(\.detailPushed, true) }
}

/// What he picked, in a Panes' side: `head` is its state at the left and small controls at the right (put a Spacer between), then
/// Close, which Esc presses too; its title and its parts, scrolling on their own; and `foot`, what to do about it, one main button at
/// most. Another `id` starts at its top. A page to read says how wide its words go at most (`maxWidth`), and `boxFoot` is for a foot
/// that is a box of its own (Mail's answer box): no hairline over it. On a page of its own there is no Close, and the bar says the title once it scrolled away.
struct Detail<Head: View, Content: View, Foot: View>: View {
    private let title: String
    private let id: AnyHashable
    private let onClose: () -> Void
    private let maxWidth: CGFloat?
    private let titleID: String
    private let boxFoot: Bool
    /// what stands in the head is in the bar of its page (an iPhone's mail)
    private let headInBar: Bool
    private let content: Content
    private let head: Head
    private let foot: Foot

    @Environment(\.space) private var space
    @Environment(\.detailPushed) private var pushed

    init(_ title: String, id: some Hashable, onClose: @escaping () -> Void, maxWidth: CGFloat? = nil, titleID: String = "detail-title",
         boxFoot: Bool = false, headInBar: Bool = false, @ViewBuilder content: () -> Content, @ViewBuilder head: () -> Head, @ViewBuilder foot: () -> Foot) {
        self.title = title
        self.maxWidth = maxWidth
        self.titleID = titleID
        self.boxFoot = boxFoot
        self.headInBar = headInBar
        self.id = AnyHashable(id)
        self.onClose = onClose
        self.content = content()
        self.head = head()
        self.foot = foot()
    }

    private var hasHead: Bool { Head.self != EmptyView.self }
    private var hasFoot: Bool { Foot.self != EmptyView.self }

    var body: some View {
        VStack(spacing: 0) {
            if !(headInBar && pushed) && (hasHead || !pushed) { headLine }
            ScrollView {
                VStack(alignment: .leading, spacing: space.partGap) {
                    Text(title).font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier(titleID)
                    content
                }
                .frame(maxWidth: maxWidth ?? .infinity, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, space.colPad)
                .padding(.top, 8)
                // (the feedback button floats over an iPad page's corner: its last line scrolls clear of it)
                .padding(.bottom, space.partGap + (hasFoot || Device.isPhone ? 0 : 56))
            }
            .modifier(DetailPageTitle(title: title, on: pushed))
            .id(id)
            if hasFoot { footLine }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("detail")
        .accessibilityAction(.escape, onClose)
    }

    private var headLine: some View {
        HStack(spacing: 4) {
            HStack(spacing: 4) { head }.frame(maxWidth: .infinity, alignment: .leading)
            if !pushed {
                Button(action: onClose) {
                    Image(systemName: "xmark").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.muted)
                        .frame(width: space.tap, height: space.tap)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .hoverEffect()
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel("Close")
                .accessibilityIdentifier("detail-close")
                // (the cross itself, not its room to press, ends where the words do)
                .padding(.trailing, -9)
            }
        }
        .frame(minHeight: space.row)
        .padding(.horizontal, space.colPad)
    }

    @ViewBuilder private var footLine: some View {
        let line = VStack(spacing: 0) {
            if !boxFoot { Kit.line.frame(height: 1) }
            HStack(spacing: 8) { foot }
                .frame(maxWidth: maxWidth ?? .infinity, minHeight: space.tap, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, space.colPad)
                .padding(.vertical, 10)
        }
        // (a tall foot takes its height from the words above, or it lies over them)
        .fixedSize(horizontal: false, vertical: true)
        // (the iPhone's floating + would lie on it, and the iPad's feedback button on a box)
        if pushed || boxFoot { line.ownFoot() } else { line }
    }
}

extension Detail where Foot == EmptyView {
    init(_ title: String, id: some Hashable, onClose: @escaping () -> Void, @ViewBuilder content: () -> Content, @ViewBuilder head: () -> Head) {
        self.init(title, id: id, onClose: onClose, content: content, head: head, foot: { EmptyView() })
    }
}

extension Detail where Head == EmptyView, Foot == EmptyView {
    init(_ title: String, id: some Hashable, onClose: @escaping () -> Void, @ViewBuilder content: () -> Content) {
        self.init(title, id: id, onClose: onClose, content: content, head: { EmptyView() }, foot: { EmptyView() })
    }
}

private struct DetailPageTitle: ViewModifier {
    let title: String
    let on: Bool

    func body(content: Content) -> some View {
        if on {
            content.navigationTitle(title).navigationBarTitleDisplayMode(.inline).titleOnScroll(title)
        } else {
            content
        }
    }
}

/// A small quiet name over a piece of a Detail ("What you asked for").
struct DetailPart<Content: View>: View {
    private let name: String
    private let content: Content

    init(_ name: String, @ViewBuilder content: () -> Content) {
        self.name = name
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(name).font(.nx(.footnote, .medium)).foregroundStyle(Kit.muted).accessibilityAddTraits(.isHeader)
            content.font(.nx(.subheadline)).foregroundStyle(Kit.ink)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One fact: a name and what it says, as words or as a view (a switch, a link).
struct DetailFact {
    let name: String
    fileprivate let value: AnyView?

    /// words; nil or blank is left out
    init(_ name: String, _ words: String?) {
        let said = words?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.name = name
        value = said.isEmpty ? nil : AnyView(Text(said).textSelection(.enabled))
    }

    /// a view; `when` false is left out
    init(_ name: String, when: Bool = true, @ViewBuilder value: () -> some View) {
        self.name = name
        self.value = when ? AnyView(value()) : nil
    }
}

/// Facts about it, a name and a value a line; one with nothing to say is left out, and with none there is nothing here.
struct DetailFacts: View {
    private let facts: [DetailFact]
    @ScaledMetric(relativeTo: .subheadline) private var names: CGFloat = 92
    @Environment(\.dynamicTypeSize) private var type

    init(_ facts: [DetailFact]) { self.facts = facts.filter { $0.value != nil } }

    var body: some View {
        if !facts.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(facts.indices, id: \.self) { i in line(facts[i]) }
            }
            .font(.nx(.subheadline))
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func line(_ f: DetailFact) -> some View {
        // (at the largest text the value goes under its name: beside it there would be room for a letter or two)
        let across = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        return across {
            Text(f.name).foregroundStyle(Kit.muted).frame(width: type.isAccessibilitySize ? nil : names, alignment: .leading)
            f.value.foregroundStyle(Kit.ink).frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .contain)
    }
}
