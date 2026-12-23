import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass
import NexusCore

/// Cmd+click opens it in a new tab (the iPad; NexusCore CmdClick has the rule). Every press in the window is seen here before the
/// screen acts on it, and RootView, where every page opens, asks `take()` before it opens one.
@MainActor
enum CmdClickWatch {
    private static var click = CmdClick()

    static func press(command: Bool) { click.press(command: command) }
    static func clear() { click.clear() }
    /// the page about to open came from a Cmd+click: true once (never on the iPhone, which has no tabs)
    static func take() -> Bool { !Device.isPhone && click.take() }
}

/// Puts the watcher on the window it is in: an empty view behind the shell.
struct CmdClickSensor: UIViewRepresentable {
    func makeUIView(context: Context) -> CmdClickAnchor { CmdClickAnchor() }
    func updateUIView(_ view: CmdClickAnchor, context: Context) {}
}

final class CmdClickAnchor: UIView {
    private let presses = PressWatcher(target: nil, action: nil)

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        // typing ends the wait: what a word typed opens (Return in the search box) isn't the click's
        let c = NotificationCenter.default
        c.addObserver(self, selector: #selector(typed), name: UITextField.textDidChangeNotification, object: nil)
        c.addObserver(self, selector: #selector(typed), name: UITextView.textDidChangeNotification, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not from a nib") }

    @objc private func typed() { CmdClickWatch.clear() }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        presses.view?.removeGestureRecognizer(presses)
        window?.addGestureRecognizer(presses)
    }
}

/// Sees each press and lets it go at once: it never recognises anything, so no tap, drag or pencil stroke waits for it.
private final class PressWatcher: UIGestureRecognizer {
    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)
        // (a right click with Cmd opens a menu, not the thing)
        CmdClickWatch.press(command: event.modifierFlags.contains(.command) && !event.buttonMask.contains(.secondary))
        state = .failed
    }

    override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }
}
