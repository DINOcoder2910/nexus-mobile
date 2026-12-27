import SwiftUI
import UIKit

/// The one text part on the iPad and iPhone (Dec 21 2026, the laptop's parts/RichText): a text box outside a board that types like a
/// board's text block, in the same editor page (RichEditor, the laptop's ProseMirror with its / menu, tables, chips, markdown typing)
/// and the same words (markdown in the boards' line format). Mail's compose box, a task's note, a workstream's notes and the week
/// review's note use it, so the words he writes there look and behave as they do on the laptop.
/// `oneLine`: a box for one line (a note, a reply, a log line): bold, links and the / menu's dates, tasks and places, no headings or lists;
/// Return calls `onSubmit`. A screen with several boxes, or one in a list, uses WrittenField, which makes the page only when it is tapped.
/// `id` names the editor page for UI tests (app.webViews[id]); `onFocus` hears typing start and end (a box that saves when it ends).
struct RichTextField: View {
    @Binding var text: String
    var placeholder: String = ""
    var minHeight: CGFloat = 44
    var size: CGFloat = 16
    var editable: Bool = true
    var id: String?
    var onFocus: ((Bool) -> Void)?
    var oneLine: Bool = false
    /// the caret and the keyboard at once, as the box appears
    var takesFocus: Bool = false
    /// the Return key's word on the keyboard: send, done, go, search
    var hint: String?
    /// true keeps the caret in the box after Return (an add box taking several)
    var staysOpen: Bool = false
    /// Claude's box: no / or @ menu, Return on an attached keyboard calls `onSubmit` (Shift+Return and the on-screen Return are a new line)
    var chat: Bool = false
    /// the box grows to this and then scrolls
    var maxHeight: CGFloat?
    /// the caret as a Bool the screen can read and set
    var focus: Binding<Bool>?
    var onSubmit: (() -> Void)?
    @State private var height: CGFloat = 0

    var body: some View {
        RichFieldView(text: $text, height: $height, size: size, editable: editable, id: id, onFocus: onFocus,
                      oneLine: oneLine, takesFocus: takesFocus, hint: hint, staysOpen: staysOpen, chat: chat, maxHeight: maxHeight, focus: focus, onSubmit: onSubmit)
            .frame(maxWidth: .infinity)
            .frame(height: min(maxHeight ?? .infinity, max(oneLine ? size * 1.5 : minHeight, height)))
            .overlay(alignment: .topLeading) {
                if text.isEmpty && !placeholder.isEmpty {
                    // the page's line is 1.5 high: the hint sits on the caret's line
                    Text(placeholder).font(.system(size: size)).foregroundStyle(Kit.faint)
                        .padding(.top, size * 0.25).allowsHitTesting(false).accessibilityHidden(true)
                }
            }
    }
}

/// The editor page in a box: the page as tall as its words (and an open / menu), a tap under them puts the caret at the end.
private struct RichFieldView: UIViewRepresentable {
    @Binding var text: String
    @Binding var height: CGFloat
    let size: CGFloat
    let editable: Bool
    let id: String?
    let onFocus: ((Bool) -> Void)?
    let oneLine: Bool
    let takesFocus: Bool
    let hint: String?
    let staysOpen: Bool
    let chat: Bool
    let maxHeight: CGFloat?
    let focus: Binding<Bool>?
    let onSubmit: (() -> Void)?

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> RichFieldBox {
        let box = RichFieldBox()
        let c = context.coordinator
        let e = RichEditor.takeForField()
        e.fieldStore = context.environment[NexusStore.self]
        c.editor = e
        c.box = box
        e.web.accessibilityIdentifier = id
        e.onChange = { [weak c] md in c?.changed(md) }
        e.onSize = { [weak c] h in c?.sized(h) }
        e.onFocus = { [weak c] on in c?.focused(on) }
        e.onCaret = { [weak c] in c?.revealSoon() }
        e.onReloaded = { [weak c] in c?.open() }
        e.onSubmit = { [weak c] in c?.submitted() }
        if chat { e.sendsOnReturn() }
        box.attach(e.web)
        box.onTapBelow = { [weak c] in c?.tapped() }
        box.loaded = { [weak c] in c?.editor?.loaded ?? true }
        c.open()
        c.makeSure()
        // (once the box is in its window: a view outside one can't take the keyboard)
        if takesFocus && editable { DispatchQueue.main.async { [weak c] in c?.editor?.focus() } }
        return box
    }

    func updateUIView(_ box: RichFieldBox, context: Context) {
        let c = context.coordinator
        c.parent = self
        // the words changed outside the box (a template went in, the file was read again): the page follows, the caret kept
        if text != c.held { c.held = text; c.editor?.remote(text); c.makeSure() }
        if c.locked == editable { c.locked = !editable; c.editor?.setOpts(chem: false, review: false, locked: !editable) }
        let dark = box.traitCollection.userInterfaceStyle == .dark
        if dark != c.dark { c.dark = dark; c.editor?.setLook(c.look()) }
        c.editor?.web.accessibilityIdentifier = id
        c.follow(focus?.wrappedValue)
    }

    static func dismantleUIView(_ box: RichFieldBox, coordinator: Coordinator) {
        coordinator.checking?.cancel()
        coordinator.editor?.release()
        coordinator.editor = nil
    }

    /// (RichEditor is on the main actor through WebKit's protocols, and a nested class doesn't take the view's)
    @MainActor
    final class Coordinator {
        var parent: RichFieldView
        var editor: RichEditor?
        weak var box: RichFieldBox?
        /// the words as the page last had them
        var held = ""
        var locked = false
        var dark = false
        private var typing = false
        /// the caret as the screen last asked for it (`focus`)
        private var wanted = false
        private var revealing: Task<Void, Never>?
        var checking: Task<Void, Never>?

        init(_ p: RichFieldView) { parent = p }

        func look() -> [String: Any] {
            RichEditor.look(BlockLook(field: parent.size), scale: 1, traits: box?.traitCollection ?? UITraitCollection.current, box: nil, page: nil)
        }

        /// The words into the page (again, after its process was ended), the caret at the end, the keyboard left down.
        func open() {
            held = parent.text
            locked = !parent.editable
            dark = (box?.traitCollection ?? UITraitCollection.current).userInterfaceStyle == .dark
            editor?.open(md: parent.text, jsonl: nil, look: look(), caret: "end", chem: false, review: false, locked: locked, lang: nil, marked: [], focus: false,
                         line: parent.oneLine, hint: parent.hint ?? (parent.oneLine ? "done" : nil), chat: parent.chat)
        }

        /// Words given to a box that is just appearing are sometimes not on its page (Claude's box opened with a draft, empty, on
        /// the CI's iPhone; why is not known): the page is asked a few times, and where it shows nothing they go in again.
        func makeSure() {
            checking?.cancel()
            guard !parent.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            checking = Task { [weak self] in
                for ms in [500, 1200, 2500] {
                    try? await Task.sleep(for: .milliseconds(ms))
                    guard !Task.isCancelled, let self, let e = self.editor else { return }
                    guard e.loaded else { continue }
                    let shown = await e.shownWords()
                    guard !Task.isCancelled, self.editor === e else { return }
                    let want = self.parent.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !want.isEmpty, (shown ?? "").isEmpty else { continue }
                    print("RICH empty page for \(self.parent.id ?? "a box"), \(want.count) characters: \(shown == nil ? "no answer" : "nothing shown")")
                    // (no answer at all: the page's process is gone without saying, so the page is loaded again)
                    if shown == nil { e.reload(); continue }
                    let was = self.typing
                    self.open()
                    if was { e.focus() }
                }
            }
        }

        /// A tap the page doesn't take itself: under its words, or anywhere while it still loads (the first box after Nexus opens).
        /// That one was lost: nothing had the keyboard until he tapped again. Now it types once the page is there: over the email in
        /// a reply, which starts with an empty line, else after the words.
        func tapped() {
            guard let e = editor else { return }
            if e.loaded { e.focus(); return }
            e.onLoaded = { [weak self, weak e] in
                guard let self, let e else { return }
                e.focus()
                if self.parent.text.hasPrefix("\n") { e.select(NSRange(location: 0, length: 0)) }
            }
        }

        func changed(_ md: String) {
            held = md
            if parent.text != md { parent.text = md }
        }

        /// The screen's `focus` changed: the caret and keyboard come or go with it.
        func follow(_ on: Bool?) {
            guard let on, on != wanted else { return }
            wanted = on
            DispatchQueue.main.async { [weak self] in
                guard let self, self.wanted == on, self.typing != on else { return }
                if on { self.editor?.focus() } else { self.editor?.blur() }
            }
        }

        /// Return in a one-line box: the keyboard goes, as with a system field, unless the box takes several.
        func submitted() {
            if !parent.staysOpen && !parent.chat { editor?.blur() }
            parent.onSubmit?()
        }

        func sized(_ h: CGFloat) {
            box?.contentHeight = h
            if let most = parent.maxHeight, let scroll = editor?.web.scrollView {
                scroll.isScrollEnabled = h > most + 0.5
                if !scroll.isScrollEnabled { scroll.contentOffset = .zero }
            }
            let binding = parent.$height
            DispatchQueue.main.async { if abs(binding.wrappedValue - h) > 0.5 { binding.wrappedValue = h } }
            revealSoon()
        }

        func focused(_ on: Bool) {
            typing = on
            wanted = on
            if let f = parent.focus, f.wrappedValue != on { f.wrappedValue = on }
            parent.onFocus?(on)
            // once more when the keyboard is up (its own wait: the caret's next move doesn't call it off)
            if on { Task { [weak self] in try? await Task.sleep(for: .milliseconds(450)); self?.revealSoon(after: 0) } }
        }

        /// The caret (and an open menu under it) kept in sight above the keyboard: a web view inside a page that scrolls doesn't move
        /// that page itself, as a text field does. A moment later, so the box has its new height first.
        func revealSoon(after ms: Int = 60) {
            guard typing else { return }
            revealing?.cancel()
            revealing = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(ms))
                guard !Task.isCancelled, let self, let e = self.editor, let caret = e.state.caret else { return }
                self.box?.reveal(caret, menuBottom: e.menuBottom)
            }
        }
    }
}

/// Holds the editor page at the top, as tall as its words; a tap in the room under them types at the end.
final class RichFieldBox: UIView, UIGestureRecognizerDelegate {
    private weak var web: UIView?
    var onTapBelow: (() -> Void)?
    /// the page is there to take its own taps
    var loaded: () -> Bool = { true }
    var contentHeight: CGFloat = 0 { didSet { if oldValue != contentHeight { setNeedsLayout() } } }

    func attach(_ w: UIView) {
        web = w
        w.transform = .identity
        addSubview(w)
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        tap.delegate = self
        tap.cancelsTouchesInView = false
        addGestureRecognizer(tap)
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        web?.frame = CGRect(x: 0, y: 0, width: bounds.width, height: max(24, min(max(bounds.height, 24), max(contentHeight, 24))))
    }

    /// Scrolls the page this box is in so the caret shows, with as much of an open menu as fits under it.
    func reveal(_ caret: CGRect, menuBottom: CGFloat) {
        guard let web else { return }
        var up: UIView? = superview
        while let v = up, !(v is UIScrollView) { up = v.superview }
        guard let scroll = up as? UIScrollView, !scroll.isDragging, !scroll.isTracking else { return }
        let inset = scroll.adjustedContentInset
        let room: CGFloat = scroll.bounds.height - inset.top - inset.bottom
        guard room > 40 else { return }
        let bottom: CGFloat = max(caret.maxY + 12, menuBottom)
        let top: CGFloat = max(0, caret.minY - 8)
        let rect = CGRect(x: 0, y: top, width: 1, height: min(bottom - top, room))
        scroll.scrollRectToVisible(web.convert(rect, to: scroll), animated: true)
    }

    @objc private func tapped() { onTapBelow?() }

    /// Only taps under the page's words, the page takes its own; while it still loads, every tap.
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let web, loaded() else { return true }
        return !web.frame.contains(touch.location(in: self))
    }

    /// Beside WebKit's own recognizers, which take the touch first and do nothing with it until the page is there.
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { !loaded() }
}
