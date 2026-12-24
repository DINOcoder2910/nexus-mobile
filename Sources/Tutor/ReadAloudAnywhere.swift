import UIKit
import SwiftUI
import WebKit
import PDFKit

/// Read aloud on any words selected in Nexus (Dec 24 2026, the laptop's Ctrl+Alt+L): the edit menu's **Read aloud**, in every text
/// box, page, mail, web page and PDF. A small bar over whatever is open (a sheet too) shows the
/// words with Pause, Stop, and the voice and speed (Settings › Tutor's until others are picked there). iOS lets no app read another app's words; there the system's own Speak Selection does.
///
/// The row is added by the app's delegate, the last one UIKit asks as it builds an edit menu. A board's own text editors have a Read
/// aloud of their own in that menu, so it is left out there; the same editor outside a board (a task's note, an email) has none and gets this one.
final class NexusAppDelegate: UIResponder, UIApplicationDelegate {
    override func buildMenu(with builder: UIMenuBuilder) {
        super.buildMenu(with: builder)
        guard builder.system == .context else { return }
        ReadAloudAnywhere.trace()
        guard let from = UIResponder.nxFirst, !ReadAloudAnywhere.hasOwn(from), !ReadAloudAnywhere.nothingPicked(from) else { return }
        let read = UIAction(title: "Read aloud", image: UIImage(systemName: "speaker.wave.2")) { _ in ReadAloudAnywhere.readSelection() }
        builder.insertSibling(UIMenu(options: .displayInline, children: [read]), afterMenu: .standardEdit)
    }
}

@MainActor
enum ReadAloudAnywhere {
    private static var bar: UIHostingController<ReadAloudBar>?

    static func hasOwn(_ r: UIResponder) -> Bool {
        var at: UIResponder? = r
        while let x = at {
            if let block = x as? BlockTextView { return block.session?.board != nil }
            if let page = x as? RichWebView { return page.session?.board != nil }
            at = x.next
        }
        return false
    }

    /// Only the cursor is in the text box: its menu (Paste, Select) has nothing to read.
    static func nothingPicked(_ r: UIResponder) -> Bool {
        if let box = r as? UITextView { return box.selectedRange.length == 0 }
        if let box = r as? UITextField { return box.selectedTextRange?.isEmpty ?? true }
        return false
    }

    // TEMPORARY (first Mac run): what has the keys when a menu is built, for the test to print
    static func trace() {
        guard ProcessInfo.processInfo.arguments.contains("-NexusTestReadAloud") else { return }
        var names: [String] = []
        var at: UIResponder? = UIResponder.nxFirst
        while let x = at, names.count < 6 { names.append(String(String(describing: type(of: x)).prefix(60)) + (x is any UITextInput ? " (input)" : "")); at = x.next }
        let said = "menu built; first: " + (names.isEmpty ? "nobody" : names.joined(separator: " < "))
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for w in scene.windows { w.accessibilityIdentifier = said }
        }
    }

    /// The words selected where the keys are, read aloud.
    static func readSelection() {
        guard let from = UIResponder.nxFirst else { return }
        let window = (from as? UIView)?.window
        words(from) { text in
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            show(in: window)
            ReadAloud.shared.read(text)
        }
    }

    private static func words(_ from: UIResponder, then: @escaping @MainActor (String) -> Void) {
        // a web page's or a PDF's own view is above the one with the keys
        var at: UIResponder? = from
        while let x = at {
            if let web = x as? WKWebView {
                web.evaluateJavaScript("String(getSelection() || '')") { said, _ in
                    let text = said as? String ?? ""
                    Task { @MainActor in then(text) }
                }
                return
            }
            if let pdf = x as? PDFView { then(pdf.currentSelection?.string ?? ""); return }
            at = x.next
        }
        if let input = from as? any UITextInput, let r = input.selectedTextRange { then(input.text(in: r) ?? "") }
    }

    /// The bar at the foot of the window, over a sheet that is open in it; it takes itself away when the reading ends.
    private static func show(in window: UIWindow?) {
        guard let window = window ?? UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first else { return }
        hide()
        let host = UIHostingController(rootView: ReadAloudBar(onEnd: { hide() }))
        host.view.backgroundColor = .clear
        host.sizingOptions = .intrinsicContentSize
        host.view.translatesAutoresizingMaskIntoConstraints = false
        window.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.centerXAnchor.constraint(equalTo: window.centerXAnchor),
            host.view.leadingAnchor.constraint(greaterThanOrEqualTo: window.leadingAnchor, constant: 12),
            host.view.bottomAnchor.constraint(equalTo: window.keyboardLayoutGuide.topAnchor, constant: -12),
        ])
        bar = host
    }
    private static func hide() {
        bar?.view.removeFromSuperview()
        bar = nil
    }
}

@MainActor private weak var nxFound: UIResponder?
extension UIResponder {
    /// The view that has the keys (or the selection) now.
    @MainActor static var nxFirst: UIResponder? {
        nxFound = nil
        UIApplication.shared.sendAction(#selector(nxTellFirst), to: nil, from: nil, for: nil)
        return nxFound
    }
    @objc private func nxTellFirst() { MainActor.assumeIsolated { nxFound = self } }
}
