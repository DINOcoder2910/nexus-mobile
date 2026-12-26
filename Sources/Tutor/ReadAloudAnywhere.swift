import UIKit
import SwiftUI
import WebKit
import PDFKit

/// Read aloud on any words selected in Nexus (Dec 24 2026, the laptop's Ctrl+Alt+L): the edit menu's **Read aloud**, in every text
/// box, page, mail, web page and PDF. A small bar over whatever is open (a sheet too) shows the
/// words with Pause, Stop, and the voice and speed (Settings › Tutor's until others are picked there). iOS lets no app read another app's words; there the system's own Speak Selection does.
///
/// UIKit asks the view with the selection to build its edit menu, then each responder after it; every one of them ends in UIResponder's
/// own `buildMenu`, so the row is added there. (The app's delegate is never asked: under SwiftUI the last responder is SwiftUI's own
/// delegate, which doesn't pass this on; the first Mac run, Dec 24 2026.) A board's own text editors have a Read aloud of their own in
/// that menu, so it is left out there; the same editor outside a board (a task's note, an email) has none and gets this one.
final class NexusAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        ReadAloudAnywhere.joinEditMenus()
        return true
    }
}

@MainActor
enum ReadAloudAnywhere {
    private static var bar: UIHostingController<ReadAloudBar>?
    private static var foot: NSLayoutConstraint?
    /// Where the keyboard is on the screen (kept from the start: the bar opens over one that is already up).
    private static var keyboard = CGRect.zero
    private static let rowId = UIMenu.Identifier("nexus.readaloud")

    static func joinEditMenus() {
        let asked = #selector(UIResponder.buildMenu(with:))
        guard let method = class_getInstanceMethod(UIResponder.self, asked) else { return }
        typealias Build = @convention(c) (UIResponder, Selector, any UIMenuBuilder) -> Void
        let before = unsafeBitCast(method_getImplementation(method), to: Build.self)
        let build: @convention(block) (UIResponder, any UIMenuBuilder) -> Void = { responder, builder in
            MainActor.assumeIsolated { addRow(to: builder, for: responder) }
            before(responder, asked, builder)
        }
        method_setImplementation(method, imp_implementationWithBlock(build))
        NotificationCenter.default.addObserver(forName: UIResponder.keyboardWillChangeFrameNotification, object: nil, queue: .main) { note in
            let to = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue ?? .zero
            MainActor.assumeIsolated {
                keyboard = to
                guard let window = bar?.view.window else { return }
                foot?.constant = -above(window)
                UIView.animate(withDuration: 0.25) { window.layoutIfNeeded() }
            }
        }
    }

    /// (asked once for each responder up the chain: the first adds it)
    private static func addRow(to builder: any UIMenuBuilder, for responder: UIResponder) {
        guard builder.system == .context, builder.menu(for: rowId) == nil else { return }
        let from = UIResponder.nxFirst ?? responder
        // (a book's page has a bar of its own over picked words, Read aloud in it)
        guard !BookWebView.reading(from), !hasOwn(from), hasWords(from) else { return }
        let read = UIAction(title: "Read aloud", image: UIImage(systemName: "speaker.wave.2")) { _ in readSelection(from) }
        var rows: [UIMenuElement] = [read, translateRow { translateSelection(from) }]
        // (after Read aloud: an iPhone's bar fits one of the two beside Copy, and this long one would push Read aloud behind the arrow)
        if canLookUp(from) {
            rows.append(UIAction(title: lookUpTitle(from), image: UIImage(systemName: "text.magnifyingglass")) { _ in lookUp(from) })
        }
        builder.insertSibling(UIMenu(identifier: rowId, options: .displayInline, children: rows), afterMenu: .standardEdit)
    }

    // MARK: What Nexus has on "…" (Dec 24 2026, the laptop's right-click): Go anywhere on the words, the notes, lessons, bank questions
    // and flashcards that say them.

    /// Go anywhere is a sheet of the window itself, so it can't open over a sheet or a full-screen page (Nexus PDF): no row there,
    /// rather than one that does nothing until that closes.
    private static func canLookUp(_ from: UIResponder) -> Bool {
        guard let root = (from as? UIView)?.window?.rootViewController else { return false }
        return root.presentedViewController == nil
    }

    /// (a web page says its words only a moment later, so its row can't name them)
    private static func lookUpTitle(_ from: UIResponder) -> String {
        var at: UIResponder? = from
        var words = ""
        while let x = at {
            if x is WKWebView { return "What Nexus has on this" }
            if let pdf = x as? PDFView { words = pdf.currentSelection?.string ?? ""; break }
            at = x.next
        }
        if words.isEmpty, let input = from as? any UITextInput, let r = input.selectedTextRange { words = input.text(in: r) ?? "" }
        let line = oneLine(words)
        if line.isEmpty { return "What Nexus has on this" }
        return "What Nexus has on “\(line.count > 24 ? line.prefix(23).trimmingCharacters(in: .whitespaces) + "…" : line)”"
    }

    private static func oneLine(_ s: String) -> String { s.split(whereSeparator: \.isWhitespace).joined(separator: " ") }

    private static func lookUp(_ from: UIResponder) {
        words(from) { text in
            let line = String(oneLine(text).prefix(80))
            guard !line.isEmpty else { return }
            // the keyboard goes first, or it comes back up over the page when the box closes
            from.resignFirstResponder()
            WindowRouter.shared.lookUp = line
        }
    }

    /// **Translate in Nexus**, beside Read aloud (TranslateSheet). Named so because iOS puts a Translate of its own in many of these menus.
    static func translateRow(_ go: @escaping @MainActor () -> Void) -> UIAction {
        UIAction(title: "Translate in Nexus", image: UIImage(systemName: "character.bubble")) { _ in go() }
    }

    private static func translateSelection(_ from: UIResponder) {
        let window = (from as? UIView)?.window
        words(from) { text in
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            TranslateSheet.show(.words(text), in: window, store: AppServices.store)
        }
    }

    static func hasOwn(_ r: UIResponder) -> Bool {
        var at: UIResponder? = r
        while let x = at {
            if let block = x as? BlockTextView { return block.session?.board != nil }
            if let page = x as? RichWebView { return page.session?.board != nil }
            at = x.next
        }
        return false
    }

    /// Something here has words picked: a web page or a PDF (their menus only come with a selection), or text that isn't just a cursor
    /// (its menu, Paste and Select, has nothing to read). A board's own menu over the page is none of these.
    static func hasWords(_ r: UIResponder) -> Bool {
        var at: UIResponder? = r
        while let x = at {
            // (the text editor's page has a cursor too; before it has said where that is, only a selection can be copied)
            if x is RichWebView {
                if let picked = (r as? any UITextInput)?.selectedTextRange { return !picked.isEmpty }
                return r.canPerformAction(#selector(UIResponderStandardEditActions.copy(_:)), withSender: nil)
            }
            if x is WKWebView || x is PDFView { return true }
            at = x.next
        }
        guard let input = r as? any UITextInput, let picked = input.selectedTextRange else { return false }
        return !picked.isEmpty
    }

    /// The words selected in `from`, read aloud.
    static func readSelection(_ from: UIResponder) {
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
        // (a window's own keyboardLayoutGuide stays at its top, which put the bar off the screen: second Mac run)
        let foot = host.view.bottomAnchor.constraint(equalTo: window.bottomAnchor, constant: -above(window))
        self.foot = foot
        NSLayoutConstraint.activate([
            host.view.centerXAnchor.constraint(equalTo: window.centerXAnchor),
            host.view.leadingAnchor.constraint(greaterThanOrEqualTo: window.leadingAnchor, constant: 12),
            foot,
        ])
        bar = host
    }
    /// How far over the window's foot the bar stands: over the keyboard, else over the safe area (and the iPhone's tab bar).
    private static func above(_ window: UIWindow) -> CGFloat {
        let k = window.convert(keyboard, from: window.screen.coordinateSpace)
        // (a small floating keyboard is not at the foot)
        let up = k.width >= window.bounds.width * 0.9 ? max(0, window.bounds.maxY - k.minY) : 0
        if up > window.safeAreaInsets.bottom { return up + 12 }
        return window.safeAreaInsets.bottom + (Device.isPhone ? 64 : 12)
    }
    private static func hide() {
        bar?.view.removeFromSuperview()
        bar = nil
        foot = nil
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
