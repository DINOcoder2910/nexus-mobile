import NexusCore
import SwiftUI
import UIKit

/// The fingers on the "Working on" bars (Stretches.swift): a tap, a hold that is then dragged, and a drag of a bar's end. UIKit's own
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
    private let hold = UILongPressGestureRecognizer()
    private let grip = UIPanGestureRecognizer()
    private var active = false
    /// Where the finger came down, along it and in the window: a busy app hears of a hold when the finger has already moved on, and
    /// the hold then took the day it had got to for the one it began on (a quick move only opened the bar, iPad, Dec 24).
    private var down: (x: CGFloat, point: CGPoint) = (0, .zero)

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        tap.addTarget(self, action: #selector(tapped))
        hold.addTarget(self, action: #selector(holding))
        hold.minimumPressDuration = 0.25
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
        if let row { board?.open(row); return }
        if let d = day(tap.location(in: self).x) { tapDay?(d) }
    }

    @objc private func holding() {
        switch hold.state {
        case .began: start(down.x, down.point); board?.over(hold.location(in: nil))
        case .changed: board?.over(hold.location(in: nil))
        case .ended: board?.over(hold.location(in: nil)); stop(keep: true)   // a quick drag can end with no change said before
        case .cancelled, .failed: stop(keep: false)
        default: break
        }
    }

    @objc private func gripping() {
        switch grip.state {
        case .began:
            start(down.x, down.point)
            board?.over(grip.location(in: nil))
        case .changed: board?.over(grip.location(in: nil))
        case .ended: board?.over(grip.location(in: nil)); stop(keep: true)
        case .cancelled, .failed: stop(keep: false)
        default: break
        }
    }

    private func start(_ x: CGFloat, _ point: CGPoint) {
        guard let board else { return }
        let way: Stretches.Drag = self.way(x)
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
        down = (touch.location(in: self).x, touch.location(in: nil))
        guard g === grip else { return true }
        guard row != nil else { return false }
        return way(touch.location(in: self).x) != .move
    }

    /// The page's scroll, and iOS's swipe back, wait for the end's drag to say it isn't one.
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        g === grip && other !== grip && other is UIPanGestureRecognizer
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
