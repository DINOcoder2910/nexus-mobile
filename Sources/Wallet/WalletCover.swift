import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// What keeps the Wallet out of pictures: a plain cover over everything (sheets too: a window of its own) from the moment the app stops
/// being in front, so the app switcher's picture shows nothing; whether the screen is being recorded or mirrored; and a flag after a
/// screenshot, which iOS lets no app stop.
@MainActor
@Observable
final class WalletCover {
    static let shared = WalletCover()

    /// How many of the Wallet's views are on a screen: each calls `appeared()` and `disappeared()`.
    private(set) var views = 0
    var viewUp: Bool { views > 0 }
    /// The screen is recorded, mirrored or sent by AirPlay: values and photos stay covered.
    private(set) var watched = false
    /// A screenshot was taken while the Wallet was up. The screen says so, then sets it back.
    var screenshotTaken = false

    @ObservationIgnored private var covers: [ObjectIdentifier: UIWindow] = [:]
    @ObservationIgnored private var started = false

    func appeared() {
        start()
        views += 1
        WalletModel.shared.cameUp()
    }
    func disappeared() {
        views = max(0, views - 1)
        if views == 0 { screenshotTaken = false }
    }

    func start() {
        guard !started else { return }
        started = true
        let nc = NotificationCenter.default
        // a window at a time: on the iPad one can leave the screen while another stays
        _ = nc.addObserver(forName: UIScene.willDeactivateNotification, object: nil, queue: nil) { n in
            MainActor.assumeIsolated { WalletCover.shared.cover(n.object as? UIWindowScene) }
        }
        _ = nc.addObserver(forName: UIScene.didActivateNotification, object: nil, queue: nil) { n in
            MainActor.assumeIsolated { WalletCover.shared.uncover(n.object as? UIWindowScene) }
        }
        _ = nc.addObserver(forName: UIScene.didDisconnectNotification, object: nil, queue: nil) { n in
            MainActor.assumeIsolated { WalletCover.shared.uncover(n.object as? UIWindowScene) }
        }
        _ = nc.addObserver(forName: UIScreen.capturedDidChangeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { WalletCover.shared.lookAtScreen() }
        }
        _ = nc.addObserver(forName: UIApplication.userDidTakeScreenshotNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { if WalletCover.shared.viewUp { WalletCover.shared.screenshotTaken = true } }
        }
        lookAtScreen()
    }

    private func lookAtScreen() {
        watched = UIScreen.main.isCaptured
        if watched { WalletModel.shared.hideAll() }
    }

    private func cover(_ scene: UIWindowScene?) {
        guard let scene, viewUp || WalletModel.shared.state == .open, covers[ObjectIdentifier(scene)] == nil else { return }
        let w = UIWindow(windowScene: scene)
        w.windowLevel = .alert + 1
        w.rootViewController = UIHostingController(rootView: WalletCoverView())
        // (shown, never the key window: the keyboard and what has it stay as they are)
        w.isHidden = false
        covers[ObjectIdentifier(scene)] = w
    }
    private func uncover(_ scene: UIWindowScene?) {
        guard let scene, let w = covers.removeValue(forKey: ObjectIdentifier(scene)) else { return }
        w.isHidden = true
    }
}

private struct WalletCoverView: View {
    var body: some View {
        ZStack {
            Color(uiColor: .systemBackground)
            Image(systemName: "lock").font(.system(size: 34)).foregroundStyle(.secondary)
        }
        .ignoresSafeArea()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Covered")
        .accessibilityIdentifier("wallet-cover")
    }
}

/// What was copied from the Wallet: on this device's clipboard only and gone after a minute, and no part of Nexus that reads the
/// clipboard to send or keep it takes it.
@MainActor
enum WalletClipboard {
    static let refusal = "That was copied from the Wallet, so it stays on this \(Device.name)."
    /// The clipboard's own count when the Wallet wrote to it: another copy, here or in another app, moves it on.
    private static var mark: Int?

    static func put(_ words: String) {
        let gone = Date().addingTimeInterval(WalletModel.copiedFor)
        UIPasteboard.general.setItems([[UTType.utf8PlainText.identifier: words]], options: [.localOnly: true, .expirationDate: gone])
        mark = UIPasteboard.general.changeCount
    }
    static var holds: Bool { mark != nil && mark == UIPasteboard.general.changeCount }
}
