import SwiftUI

/// Whether the keyboard is up, for what floats at the iPhone's foot: with it up, the + and the timer sat on the very button the typing
/// was for (Mark it, Send).
@MainActor
@Observable
final class KeyboardWatch {
    static let shared = KeyboardWatch()
    private(set) var up = false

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
