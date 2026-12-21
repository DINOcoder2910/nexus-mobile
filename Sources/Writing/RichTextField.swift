import SwiftUI
import UIKit

/// The one text part on the iPad and iPhone (Dec 21 2026, the laptop's parts/RichText): a text box outside a board that types like a
/// board's text block, in the same editor page (RichEditor, the laptop's ProseMirror with its / menu, tables, chips, markdown typing)
/// and the same words (markdown in the boards' line format). Mail's compose box, a task's note, a workstream's notes and the week
/// review's note use it, so the words he writes there look and behave as they do on the laptop.
/// `id` names the editor page for UI tests (app.webViews[id]); `onFocus` hears typing start and end (a box that saves when it ends).
struct RichTextField: View {
    @Binding var text: String
    var placeholder: String = ""
    var minHeight: CGFloat = 44
    var size: CGFloat = 16
    var editable: Bool = true
    var id: String?
    var onFocus: ((Bool) -> Void)?
    @State private var height: CGFloat = 0

    var body: some View {
        RichFieldView(text: $text, height: $height, size: size, editable: editable, id: id, onFocus: onFocus)
            .frame(maxWidth: .infinity)
            .frame(height: max(minHeight, height))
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

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> RichFieldBox {
        let box = RichFieldBox()
        let c = context.coordinator
        let e = RichEditor.takeForField()
        c.editor = e
        c.box = box
        e.web.accessibilityIdentifier = id
        e.onChange = { [weak c] md in c?.changed(md) }
        e.onSize = { [weak c] h in c?.sized(h) }
        e.onFocus = { [weak c] on in c?.parent.onFocus?(on) }
        e.onReloaded = { [weak c] in c?.open() }
        box.attach(e.web)
        box.onTapBelow = { [weak c] in c?.editor?.focus() }
        c.open()
        return box
    }

    func updateUIView(_ box: RichFieldBox, context: Context) {
        let c = context.coordinator
        c.parent = self
        // the words changed outside the box (a template went in, the file was read again): the page follows, the caret kept
        if text != c.held { c.held = text; c.editor?.remote(text) }
        if c.locked == editable { c.locked = !editable; c.editor?.setOpts(chem: false, review: false, locked: !editable) }
        let dark = box.traitCollection.userInterfaceStyle == .dark
        if dark != c.dark { c.dark = dark; c.editor?.setLook(c.look()) }
        c.editor?.web.accessibilityIdentifier = id
    }

    static func dismantleUIView(_ box: RichFieldBox, coordinator: Coordinator) {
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

        init(_ p: RichFieldView) { parent = p }

        func look() -> [String: Any] {
            RichEditor.look(BlockLook(field: parent.size), scale: 1, traits: box?.traitCollection ?? UITraitCollection.current, box: nil, page: nil)
        }

        /// The words into the page (again, after its process was ended), the caret at the end, the keyboard left down.
        func open() {
            held = parent.text
            locked = !parent.editable
            dark = (box?.traitCollection ?? UITraitCollection.current).userInterfaceStyle == .dark
            editor?.open(md: parent.text, jsonl: nil, look: look(), caret: "end", chem: false, review: false, locked: locked, lang: nil, marked: [], focus: false)
        }

        func changed(_ md: String) {
            held = md
            if parent.text != md { parent.text = md }
        }

        func sized(_ h: CGFloat) {
            box?.contentHeight = h
            let binding = parent.$height
            DispatchQueue.main.async { if abs(binding.wrappedValue - h) > 0.5 { binding.wrappedValue = h } }
        }
    }
}

/// Holds the editor page at the top, as tall as its words; a tap in the room under them types at the end.
final class RichFieldBox: UIView, UIGestureRecognizerDelegate {
    private weak var web: UIView?
    var onTapBelow: (() -> Void)?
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

    @objc private func tapped() { onTapBelow?() }

    /// Only taps under the page's words: the page takes its own.
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let web else { return true }
        return !web.frame.contains(touch.location(in: self))
    }
}
