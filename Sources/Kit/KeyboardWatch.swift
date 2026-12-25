import SwiftUI

/// Whether the keyboard is up, for what floats at the iPhone's foot: with it up, the + and the timer sat on the very button the typing
/// was for (Mark it, Send).
@MainActor
@Observable
final class KeyboardWatch {
    static let shared = KeyboardWatch()
    private(set) var up = false
    /// Pages in view with a box of their own at the foot (a tutor's chat, a practice set's letters and green button): the + and the timer sat on them.
    fileprivate(set) var feet = 0
    var ownFoot: Bool { feet > 0 }

    private init() {
        let center = NotificationCenter.default
        center.addObserver(forName: UIResponder.keyboardWillShowNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { KeyboardWatch.shared.up = true }
        }
        center.addObserver(forName: UIResponder.keyboardWillHideNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { KeyboardWatch.shared.up = false }
        }
    }
}

extension View {
    /// For a page with a box of its own at the foot: no floating + or timer over it on the iPhone.
    func ownFoot() -> some View {
        onAppear { KeyboardWatch.shared.feet += 1 }.onDisappear { KeyboardWatch.shared.feet = max(0, KeyboardWatch.shared.feet - 1) }
    }
}
