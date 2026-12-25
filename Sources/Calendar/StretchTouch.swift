import NexusCore
import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// A hold that is then dragged, told by when the finger did what, not by when the app came to hear of it. `UILongPressGestureRecognizer`
/// goes by a timer: an app busy for a second took a hold and a drag for a tap (the Planner on the iPad, Dec 24).
final class HoldDragRecognizer: UIGestureRecognizer {
    static let wait: TimeInterval = 0.25
    static let slack: CGFloat = 10
    /// Where the finger came down, and where it is, in the window.
    private(set) var down: CGPoint = .zero
    private(set) var at: CGPoint = .zero
    private var finger: UITouch?
    private var since: TimeInterval = 0
    private var timer: Timer?

    private func far(_ p: CGPoint) -> Bool { hypot(p.x - down.x, p.y - down.y) > Self.slack }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        for t in touches {
            if finger != nil { ignore(t, for: event); continue }
            finger = t
            since = t.timestamp
            down = t.location(in: nil)
            at = down
            let timer = Timer(timeInterval: Self.wait, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { if let self, self.state == .possible { self.state = .began } }
            }
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let finger, touches.contains(finger) else { return }
        at = finger.location(in: nil)
        if state != .possible { state = .changed; return }
        // the first of the places it went through that is away from where it came down: before the wait it is a scroll, after it a drag
        guard far(at) else { return }
        let gone: UITouch = event.coalescedTouches(for: finger)?.first { far($0.location(in: nil)) } ?? finger
        state = gone.timestamp - since >= Self.wait ? .began : .failed
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let finger, touches.contains(finger) else { return }
        at = finger.location(in: nil)
        if state == .possible { state = finger.timestamp - since >= Self.wait ? .ended : .failed } else { state = .ended }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let finger, touches.contains(finger) else { return }
        state = state == .possible ? .failed : .cancelled
    }

    override func reset() {
        super.reset()
        timer?.invalidate()
        timer = nil
        finger = nil
    }
}

/// The fingers on the "Working on" bars (Stretches.swift): a tap, a hold that is then dragged, and a drag of a bar's end. UIKit's
/// recognizers, so a page that scrolls keeps scrolling: a hold that has begun stops the page's scroll, a finger that moves first
/// scrolls and the hold is off. One view lies over the days (a row of columns) and one over each bar; which day a finger is over is
/// asked of every row of days on the screen, so a bar moves across a month's weeks.
final class StretchTouchView: UIView, UIGestureRecognizerDelegate {
    weak var board: StretchBoard?
    weak var store: NexusStore?
    /// The days under it, a column each (a bar's own view has none).
    var days: [String] = []
    /// The room between two columns.
    var gap: CGFloat = 0
    /// The bar it is over; nil over the days.
    var row: Stretch?
    /// How far in from each end a drag changes that end (0: the bar goes on past the days shown).
    var gripFrom: CGFloat = 0
    var gripTo: CGFloat = 0
    /// A swipe that starts here isn't the Calendar's step to the next week.
    var claims = true
    var tapDay: ((String) -> Void)?

    /// Every one on a screen, for `owns`.
    private static let all = NSHashTable<StretchTouchView>.weakObjects()
    /// When the last hold or drag of an end was let go of.
    private static var letGo = Date.distantPast
    private static var held = false

    private let tap = UITapGestureRecognizer()
    private let hold = HoldDragRecognizer()
    private let grip = UIPanGestureRecognizer()
    private var active = false
    /// Where the finger came down, in the window: a busy app hears of a drag when the finger has already moved on.
    private var down: CGPoint = .zero
    /// What the last finger did, for the UI tests to say when a drag comes to nothing.
    private static let testing = ProcessInfo.processInfo.arguments.contains("-NexusTestStretches")
    private static var trace = ""
    private func note(_ what: String, _ at: CGPoint) {
        guard Self.testing else { return }
        Self.trace += " \(what) \(Int(at.x)),\(Int(at.y)) \(board?.day(at: at) ?? "no day");"
    }
    override var accessibilityValue: String? {
        get { Self.testing && !days.isEmpty ? Self.trace : super.accessibilityValue }
        set { super.accessibilityValue = newValue }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        tap.addTarget(self, action: #selector(tapped))
        hold.addTarget(self, action: #selector(holding))
        tap.require(toFail: hold)
        grip.addTarget(self, action: #selector(gripping))
        grip.maximumNumberOfTouches = 1
        for g in [tap, hold, grip] as [UIGestureRecognizer] {
            g.delegate = self
            addGestureRecognizer(g)
        }
        Self.all.add(self)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not from a nib") }

    /// Whether a swipe from this point of the window belongs to a bar or a strip, or ran while one was held.
    static func owns(_ point: CGPoint) -> Bool {
        if held || Date().timeIntervalSince(letGo) < 0.5 { return true }
        for v in all.allObjects where v.claims && v.window != nil {
            if v.convert(v.bounds, to: nil).contains(point) { return true }
        }
        return false
    }

    /// The day at a place along it.
    func day(_ x: CGFloat) -> String? {
        guard !days.isEmpty, bounds.width > 0 else { return nil }
        let each: CGFloat = (bounds.width + gap) / CGFloat(days.count)
        let i = Int((x / each).rounded(.down))
        return days[max(0, min(days.count - 1, i))]
    }

    /// What a drag from this place along the bar does.
    private func way(_ x: CGFloat) -> Stretches.Drag {
        if row == nil { return .new }
        if x <= gripFrom { return .from }
        if x >= bounds.width - gripTo { return .to }
        return .move
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil && active { stop(keep: false) }
    }

    override func accessibilityActivate() -> Bool {
        if let row { board?.open(row); return board != nil }
        guard let tapDay, let first = days.first else { return false }
        let today: String = store?.today ?? first
        tapDay(days.contains(today) ? today : first)
        return true
    }

    // MARK: the gestures

    @objc private func tapped() {
        note("tap", tap.location(in: window))
        if let row { board?.open(row); return }
        if let d = day(tap.location(in: self).x) { tapDay?(d) }
    }

    @objc private func holding() {
        follow(hold.state, hold.down, hold.at)
    }

    @objc private func gripping() { follow(grip.state, down, grip.location(in: window)) }

    private func follow(_ state: UIGestureRecognizer.State, _ from: CGPoint, _ at: CGPoint) {
        switch state {
        case .began: start(from); board?.over(at)
        case .changed: board?.over(at)
        case .ended:
            // a quick one can end with nothing said before
            if !active { start(from) }
            board?.over(at)
            note("up", at)
            stop(keep: true)
        case .cancelled, .failed: note("off", at); stop(keep: false)
        default: break
        }
    }

    private func start(_ point: CGPoint) {
        guard let board else { return }
        note("hold", point)
        let way: Stretches.Drag = self.way(convert(point, from: nil).x)
        let under: String? = board.day(at: point)
        var from: String?
        switch way {
        case .from: from = row?.from
        case .to: from = row?.to
        default: from = under
        }
        guard let from else { return }
        active = true
        Self.held = true
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        board.begin(way, row, at: from)
    }

    private func stop(keep: Bool) {
        guard active else { return }
        active = false
        Self.held = false
        Self.letGo = Date()
        if keep, let store { board?.letGo(store) } else { board?.hold = nil }
    }

    // MARK: beside the page's own

    /// An end is dragged sideways; up or down is the page's scroll.
    override func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        guard g === grip else { return true }
        let v: CGPoint = grip.velocity(in: self)
        return abs(v.x) > abs(v.y)
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if g === grip { down = touch.location(in: nil) }
        guard g === grip else { return true }
        guard row != nil else { return false }
        return way(touch.location(in: self).x) != .move
    }

    /// The page's scroll, and iOS's swipe back, wait for the hold and the end's drag to say they aren't one.
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        (g === grip || g === hold) && other !== grip && other is UIPanGestureRecognizer
    }
}

/// `StretchTouchView` in SwiftUI: over a row of days (`days`), or over a bar (`row`).
struct StretchTouch: UIViewRepresentable {
    @Environment(NexusStore.self) private var store
    let board: StretchBoard
    var days: [String] = []
    var gap: CGFloat = 0
    var row: Stretch?
    var gripFrom: CGFloat = 0
    var gripTo: CGFloat = 0
    /// Off where the days under it have taps and drags of their own (the Planner's month): it only says where each day is.
    var listens = true
    var claims = true
    /// What VoiceOver calls the days (nil: not said).
    var spoken: String?
    var tapDay: ((String) -> Void)?

    func makeUIView(context: Context) -> StretchTouchView { StretchTouchView(frame: .zero) }

    func updateUIView(_ v: StretchTouchView, context: Context) {
        v.board = board
        v.store = store
        v.days = days
        v.gap = gap
        v.row = row
        v.gripFrom = gripFrom
        v.gripTo = gripTo
        v.claims = claims && listens
        v.tapDay = tapDay
        v.isUserInteractionEnabled = listens
        if !days.isEmpty { board.ground(v) }
        if let row {
            v.isAccessibilityElement = true
            v.accessibilityTraits = .button
            v.accessibilityLabel = row.spoken
            v.accessibilityValue = row.done ? "done" : nil
            v.accessibilityHint = "Opens it. Hold and drag to move it."
            v.accessibilityIdentifier = "stretch"
        } else {
            v.isAccessibilityElement = spoken != nil
            v.accessibilityTraits = .button
            v.accessibilityLabel = spoken
            v.accessibilityIdentifier = spoken == nil ? nil : "stretch-days"
        }
    }
}
