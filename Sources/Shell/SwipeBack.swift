import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass
import PencilKit
import WebKit
import NexusCore

/// Swiping in from the left edge goes to the screen he was on before (Dec 29 2026, his ask). The system's own swipe only goes back
/// over pages of one stack; this one does the rest: another tab, a tile on Go, a link or a search result that opened somewhere else,
/// a place picked in the iPad's sidebar (NexusCore PlaceTrail says which it is), and the things that stand over the window (a board,
/// a PDF, a task opened full screen), which say so themselves with `.swipeBack`.

/// Where a window's stack of pages starts.
enum RootPlace: Equatable {
    case phone(RootView.PhoneTab)
    /// a tab of the iPad's window, and the place it shows
    case pad(UUID, Screen)
}

/// The window's trail: a class, so noting a screen doesn't draw the window again.
@MainActor
final class SwipeWay {
    var trail = PlaceTrail<RootPlace, Screen>()
}

/// On the window's shell: notes each screen, and takes the swipe.
struct SwipeBackWindow: ViewModifier {
    let way: SwipeWay
    /// the screen showing (nil: on its way there, or a board is over it)
    let spot: PlaceTrail<RootPlace, Screen>.Spot?
    /// the pages in the window's own path: more on the screen were pushed by a page itself, and go back the system's way
    let pages: Int
    /// whether the swipe is the window's; told true where the system's own swipe is off (the page hides its bar)
    let can: (Bool) -> Bool
    let back: () -> Void

    func body(content: Content) -> some View {
        content
            // (the trail is kept from the sensor's update, which comes with every drawing of the window)
            .background { SwipeBackSensor(way: way, spot: spot, pages: pages, can: can, back: back) }
            .overlay(alignment: .topLeading) {
                if NavTrace.on && Device.isPhone {
                    Text(NavTrace.shared.lines.joined(separator: " | ")).font(.system(size: 1)).opacity(0.02).frame(width: 2, height: 2)
                        .accessibilityIdentifier("nav-trace").accessibilityLabel(NavTrace.shared.lines.joined(separator: " | "))
                }
            }
    }
}

extension View {
    /// What the swipe from the left edge does while this shows: its own way back (nil: nothing of its own).
    func swipeBack(_ go: (() -> Void)?) -> some View {
        background { SwipeBackPlace(go: go).accessibilityHidden(true) }
    }
}

private struct SwipeBackPlace: UIViewRepresentable {
    let go: (() -> Void)?
    func makeUIView(context: Context) -> SwipeBackMark { SwipeBackMark() }
    func updateUIView(_ view: SwipeBackMark, context: Context) { view.go = go }
}

/// An empty view that says "the swipe is mine" while it is in a window.
final class SwipeBackMark: UIView {
    var go: (() -> Void)?
    private struct Weak { weak var mark: SwipeBackMark? }
    private static var marks: [Weak] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not from a nib") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        Self.marks.removeAll { $0.mark == nil || $0.mark === self }
        if window != nil { Self.marks.append(Weak(mark: self)) }
    }

    /// The newest one inside `top`, unless a page was pushed over it.
    static func live(in top: UIView, nav: UINavigationController?) -> SwipeBackMark? {
        marks.last { w in
            guard let m = w.mark, m.go != nil, m.superview?.isHidden != true, m.isDescendant(of: top) else { return false }
            guard let nav, nav.viewControllers.count > 1, let page = nav.topViewController?.viewIfLoaded else { return true }
            return m.isDescendant(of: page)
        }?.mark
    }
}

private struct SwipeBackSensor: UIViewRepresentable {
    let way: SwipeWay
    let spot: PlaceTrail<RootPlace, Screen>.Spot?
    let pages: Int
    /// whether the swipe is the window's; told true where the system's own swipe is off (the page hides its bar)
    let can: (Bool) -> Bool
    let back: () -> Void

    func makeUIView(context: Context) -> SwipeBackAnchor { SwipeBackAnchor() }
    func updateUIView(_ view: SwipeBackAnchor, context: Context) {
        if let spot, spot != way.trail.now {
            way.trail.moved(to: spot)
            NavTrace.note("trail \(way.trail.past.count) before \(spot.base) \(spot.path.count)")
        }
        view.pages = pages
        view.can = can
        view.back = back
    }
}

/// The pan itself. Nothing else keeps it from beginning: asking the others to wait for it wasn't enough (runs 52541261773 and
/// 52558434642: the stack's own swipe won one time in two, to the wrong page).
private final class EdgePan: UIPanGestureRecognizer {
    var over: () -> Void = {}
    override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }
    /// the touch is over, whatever became of it
    override func reset() { super.reset(); over() }
}

/// Puts the swipe on the window it is in (what stands over the window is in it too), and draws the arrow that follows the finger.
final class SwipeBackAnchor: UIView, UIGestureRecognizerDelegate {
    var pages = 0
    var can: (Bool) -> Bool = { _ in false }
    var back: () -> Void = {}

    private enum Way { case window, mark(SwipeBackMark) }
    private var way: Way?
    /// a plain pan that only takes a touch landing on the edge: with the system's edge recognizer nothing happened on the iPad in
    /// landscape (run 52541261773, why isn't known; this one works there), and it doesn't say how wide its edge is
    private let edge = EdgePan(target: nil, action: nil)
    /// the stacks' own swipes and the iPhone board's pen, off while this touch is ours
    private var resting: [UIGestureRecognizer] = []
    private static let width: CGFloat = 20
    private var start = CGPoint.zero
    private let tick = UIImpactFeedbackGenerator(style: .light)
    private var arrow: UIView?
    private var ready = false
    /// how far the finger goes before letting go goes back
    private static let far: CGFloat = 80

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        edge.maximumNumberOfTouches = 1
        edge.over = { [weak self] in self?.wakeStacks() }
        edge.delegate = self
        // a finger: the Pencil writes right up to the edge
        edge.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        edge.addTarget(self, action: #selector(swiped))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not from a nib") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        edge.view?.removeGestureRecognizer(edge)
        window?.addGestureRecognizer(edge)
    }

    // MARK: whose swipe it is

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        // (a palm resting on the edge while he writes)
        guard let window, g.numberOfTouches == 0 else { return false }
        let at = touch.location(in: window)
        guard at.x <= Self.width, touch.majorRadius < 45 else { return false }
        start = at
        way = whose(touch)
        NavTrace.note("edge touch at \(Int(at.x)),\(Int(at.y)): \(way == nil ? "not ours" : "ours")")
        guard way != nil else { return false }
        restStacks(under: touch.view)
        return true
    }

    /// The stack's own swipes don't see this touch at all: they would go to the page under this one, not to the screen before.
    private func restStacks(under view: UIView?) {
        wakeStacks()
        for nav in Self.chain(view).compactMap({ $0 as? UINavigationController }) {
            var own: [UIGestureRecognizer?] = [nav.interactivePopGestureRecognizer]
            if #available(iOS 26.0, *) { own.append(nav.interactiveContentPopGestureRecognizer) }
            for case let g? in own where g.isEnabled {
                g.isEnabled = false
                resting.append(g)
            }
        }
        guard Device.isPhone, case .mark? = way, let window else { return }
        for g in Self.pens(in: window) where g.isEnabled {
            g.isEnabled = false
            resting.append(g)
        }
    }

    /// A view and everything it is in, up to the app.
    private static func chain(_ view: UIView?) -> [UIResponder] {
        var out: [UIResponder] = []
        var at: UIResponder? = view
        while let r = at { out.append(r); at = r.next }
        return out
    }

    private func wakeStacks() {
        for g in resting { g.isEnabled = true }
        resting = []
    }

    /// The boards' pens on the iPhone, where the finger draws: a pen begins with the touch, and the swipe, a pan, then never does
    /// (run 52576266270). So a line can't begin in the first 20 points there. Never on the iPad: a palm on the edge would stop the Pencil.
    private static func pens(in view: UIView) -> [UIGestureRecognizer] {
        // (and what makes a shape of a line held still: it watches the finger by itself, and showed one while the swipe was held)
        var own: [UIGestureRecognizer] = (view.gestureRecognizers ?? []).filter { $0 is HoldWatcher }
        if let c = view as? PKCanvasView { own.append(c.drawingGestureRecognizer) }
        return view.subviews.reduce(own) { $0 + pens(in: $1) }
    }

    /// Going in, not up or down the page.
    override func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        guard g === edge, let window else { return true }
        let at = g.location(in: window)
        return at.x - start.x > abs(at.y - start.y)
    }

    /// Lists and boards wait for this one; it lets go at once when the finger isn't going in from the edge.
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        other is UIPanGestureRecognizer
    }

    private func whose(_ touch: UITouch) -> Way? {
        guard let window, let root = window.rootViewController else { return nil }
        func no(_ why: String) -> Way? { NavTrace.note("no swipe: " + why); return nil }
        let responders = Self.chain(touch.view)
        // a slider or a board's own round button at the edge
        if responders.contains(where: { $0 is UIControl }) { return no("a control") }
        // a web page with a page before it goes back to that, itself
        if let web = responders.first(where: { $0 is WKWebView }) as? WKWebView, web.allowsBackForwardNavigationGestures, web.canGoBack { return no("the web page's") }
        var top = root
        while let over = top.presentedViewController, !over.isBeingDismissed { top = over }
        let nav = responders.first { $0 is UINavigationController } as? UINavigationController
        if let mark = SwipeBackMark.live(in: top.view, nav: nav) { return .mark(mark) }
        // (a page without its bar, a book read in peace or the iPhone's Browser: the system's swipe goes with the bar)
        guard top === root else { return no("\(type(of: top)) is over the window") }
        guard can(nav?.isNavigationBarHidden == true) else { return no("the system's, or nothing before") }
        guard Self.pushed(root) <= pages else { return no("\(Self.pushed(root)) pages on the screen, \(pages) in the path") }
        if !Device.isPhone {
            // the drawer's own place on the edge, the middle third
            let y = touch.location(in: window).y / max(window.bounds.height, 1)
            if DrawerState.shared.open || (0.3...0.7).contains(y) { return no("the drawer's") }
        }
        return .window
    }

    /// How many pages the deepest stack on the screen has over its first.
    private static func pushed(_ c: UIViewController) -> Int {
        guard c.viewIfLoaded?.window != nil else { return 0 }
        let own = (c as? UINavigationController).map { $0.viewControllers.count - 1 } ?? 0
        return c.children.reduce(own) { max($0, pushed($1)) }
    }

    // MARK: the swipe

    @objc private func swiped(_ g: UIPanGestureRecognizer) {
        guard let window else { return }
        let x = max(0, g.location(in: window).x - start.x)
        switch g.state {
        case .began:
            ready = false
            tick.prepare()
            showArrow(in: window, y: g.location(in: window).y)
            moveArrow(x)
        case .changed:
            moveArrow(x)
            if (x >= Self.far) != ready {
                ready.toggle()
                if ready { tick.impactOccurred() }
            }
        case .ended:
            let flicked = x > 25 && g.velocity(in: window).x > 500
            hideArrow()
            if x >= Self.far || flicked { go(window) }
            way = nil
        default:
            hideArrow()
            way = nil
        }
    }

    private func go(_ window: UIWindow) {
        switch way {
        case .mark(let m): m.go?()
        case .window:
            // the screen he leaves slides away over the one he goes to (the iPad's sidebar stays, so there it fades)
            let old = window.snapshotView(afterScreenUpdates: false)
            if let old { window.addSubview(old) }
            var quiet = Transaction()
            quiet.disablesAnimations = true
            withTransaction(quiet) { back() }
            guard let old else { return }
            old.isUserInteractionEnabled = false
            let slides = Device.isPhone && !UIAccessibility.isReduceMotionEnabled
            UIView.animate(withDuration: slides ? 0.28 : 0.18, delay: 0.05, options: [.curveEaseOut]) {
                if slides { old.transform = CGAffineTransform(translationX: window.bounds.width, y: 0) } else { old.alpha = 0 }
            } completion: { _ in old.removeFromSuperview() }
        case nil: break
        }
    }

    // MARK: the arrow

    private func showArrow(in window: UIWindow, y: CGFloat) {
        arrow?.removeFromSuperview()
        let a = UIView(frame: CGRect(x: 0, y: 0, width: 44, height: 44))
        a.isUserInteractionEnabled = false
        a.backgroundColor = UIColor(Theme.accent)
        a.layer.cornerRadius = 22
        let i = UIImageView(image: UIImage(systemName: "chevron.backward", withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .semibold)))
        i.tintColor = UIColor(Kit.onAccent)
        i.contentMode = .center
        i.frame = a.bounds
        a.addSubview(i)
        a.center = CGPoint(x: -22, y: min(max(y, 60), window.bounds.height - 60))
        window.addSubview(a)
        arrow = a
    }

    private func moveArrow(_ x: CGFloat) {
        let share = min(1, x / Self.far)
        arrow?.center.x = -22 + 56 * share
        arrow?.alpha = share < 1 ? 0.35 + 0.35 * share : 1
    }

    private func hideArrow() {
        guard let a = arrow else { return }
        arrow = nil
        UIView.animate(withDuration: 0.15) { a.center.x = -22; a.alpha = 0 } completion: { _ in a.removeFromSuperview() }
    }
}
