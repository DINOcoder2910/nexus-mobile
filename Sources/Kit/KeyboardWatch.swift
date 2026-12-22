import SwiftUI

/// Whether the keyboard is up, for what floats at the iPhone's foot: with it up, the + and the timer sat on the very button the typing
/// was for (Mark it, Send).
@MainActor
@Observable
final class KeyboardWatch {
    static let shared = KeyboardWatch()
    private(set) var up = false
    /// Pages on screen with their own buttons at the foot (a chat's Ask), which the + and the timer would sit on (`ownFoot()`).
    fileprivate(set) var pages = 0
    /// Nothing floats at the iPhone's foot now.
    var footTaken: Bool { up || pages > 0 }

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
    /// For a page with its own box and button at the foot, opened inside another page (so the iPhone's path doesn't name it).
    func ownFoot() -> some View {
        onAppear { KeyboardWatch.shared.pages += 1 }
            .onDisappear { KeyboardWatch.shared.pages -= 1 }
    }
}
