import SwiftUI
import UIKit
import NexusCore

/// The box a sticky note is written in: plain markdown, one line of the file a line of the box. A task's line shows its title only
/// (the rest of the link is there, drawn with no width), Backspace after it takes the whole link, and Return on "/task words" or
/// "/capture words" hands the words to `onTask`, whose answer (the task's link) takes the line's place (Dec 23 2026).
struct StickyTextBox: UIViewRepresentable {
    @Binding var text: String
    /// the line the caret is on, from 0
    @Binding var line: Int?
    var focused: Bool
    var ink: UIColor
    var identifier: String
    /// the words of a typed task: the link to put there, nil when it wasn't added (the words stay)
    var onTask: (String) -> String?

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UITextView {
        let v = UITextView()
        v.delegate = context.coordinator
        v.backgroundColor = .clear
        v.textContainerInset = UIEdgeInsets(top: 20, left: 12, bottom: 20, right: 12)
        v.adjustsFontForContentSizeCategory = true
        v.smartDashesType = .no
        v.smartQuotesType = .no
        v.alwaysBounceVertical = true
        v.keyboardDismissMode = .interactive
        v.accessibilityIdentifier = identifier
        v.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        v.text = text
        let c = context.coordinator
        c.pushed = text
        c.style(v)
        let end = (text as NSString).length
        v.selectedRange = NSRange(location: end, length: 0)
        if focused {
            // (the box is on the screen a moment later)
            DispatchQueue.main.async { v.becomeFirstResponder() }
        }
        return v
    }

    func updateUIView(_ v: UITextView, context: Context) {
        let c = context.coordinator
        c.parent = self
        if c.ink != ink { c.style(v) }
        // only a change made elsewhere (a tick box added, a task taken back) is copied in, never the box's own last words
        guard text != c.pushed else { return }
        c.pushed = text
        guard v.text != text else { return }
        let old = v.text as NSString
        let after = old.length - v.selectedRange.location
        v.text = text
        c.style(v)
        // the caret keeps its distance from the end: at the end of the words it stays there
        v.selectedRange = NSRange(location: max(0, (text as NSString).length - after), length: 0)
    }

    @MainActor
    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: StickyTextBox
        /// the words the binding last had from here or gave
        var pushed = ""
        var ink: UIColor?
        private var caret = 0

        init(_ p: StickyTextBox) { parent = p }

        /// Every line in the note's ink; a task link's brackets and address take no room.
        func style(_ v: UITextView) {
            ink = parent.ink
            let font = UIFont.preferredFont(forTextStyle: .body)
            let base: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: parent.ink]
            v.typingAttributes = base
            v.tintColor = parent.ink
            // (words the keyboard is still composing keep its own marks)
            guard v.markedTextRange == nil else { return }
            let s = v.textStorage
            s.beginEditing()
            s.setAttributes(base, range: NSRange(location: 0, length: s.length))
            let hidden: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 0.1), .foregroundColor: UIColor.clear]
            for l in StickyNotes.taskLinks(v.text) {
                s.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: l.title)
                s.addAttributes(hidden, range: NSRange(location: l.whole.location, length: l.title.location - l.whole.location))
                let end = NSMaxRange(l.title)
                s.addAttributes(hidden, range: NSRange(location: end, length: NSMaxRange(l.whole) - end))
            }
            s.endEditing()
        }

        func textViewDidChange(_ v: UITextView) {
            style(v)
            pushed = v.text
            if parent.text != pushed { parent.text = pushed }
            place(v)
        }

        func textViewDidChangeSelection(_ v: UITextView) {
            let r = v.selectedRange
            if r.length == 0, v.markedTextRange == nil,
               let l = StickyNotes.taskLinks(v.text).first(where: { r.location > NSMaxRange($0.title) && r.location < NSMaxRange($0.whole) }) {
                // never inside the hidden address: over it, the way the caret was going
                let to = caret >= NSMaxRange(l.whole) ? NSMaxRange(l.title) : NSMaxRange(l.whole)
                caret = to
                v.selectedRange = NSRange(location: to, length: 0)
                return
            }
            caret = r.location
            place(v)
        }

        private func place(_ v: UITextView) {
            let s = v.text as NSString
            let before = s.substring(to: min(v.selectedRange.location, s.length))
            let at = before.components(separatedBy: "\n").count - 1
            guard parent.line != at else { return }
            let binding = parent.$line
            DispatchQueue.main.async { binding.wrappedValue = at }
        }

        func textView(_ v: UITextView, shouldChangeTextIn range: NSRange, replacementText new: String) -> Bool {
            let s = v.text as NSString
            if new.isEmpty, range.length == 1,
               let l = StickyNotes.taskLinks(v.text).first(where: { NSMaxRange($0.whole) == NSMaxRange(range) }) {
                put(v, l.whole, "")
                return false
            }
            guard new == "\n", range.length == 0 else { return true }
            var full = s.lineRange(for: range)
            if full.length > 0, s.character(at: NSMaxRange(full) - 1) == 10 { full.length -= 1 }
            guard range.location == NSMaxRange(full), let words = StickyNotes.typedTask(s.substring(with: full)),
                  let link = parent.onTask(words) else { return true }
            put(v, full, link + "\n")
            return false
        }

        /// A change of the box's own, in its undo like a typed one.
        private func put(_ v: UITextView, _ range: NSRange, _ words: String) {
            guard let a = v.position(from: v.beginningOfDocument, offset: range.location),
                  let b = v.position(from: a, offset: range.length), let r = v.textRange(from: a, to: b) else { return }
            v.replace(r, withText: words)
            textViewDidChange(v)
        }
    }
}
