import SwiftUI
import UIKit

/// Plain text whose words can be picked one by one, with the whole edit menu (Read aloud, Look Up, Translate). SwiftUI's own
/// `.textSelection(.enabled)` on iOS only takes a Text whole, and its menu (Copy, Share) can't be added to (Dec 24 2026).
struct SelectableText: UIViewRepresentable {
    let text: String

    init(_ text: String) { self.text = text }

    func makeUIView(context: Context) -> UITextView {
        let v = UITextView()
        v.isEditable = false
        v.isScrollEnabled = false
        v.backgroundColor = .clear
        v.textContainerInset = .zero
        v.textContainer.lineFragmentPadding = 0
        v.adjustsFontForContentSizeCategory = true
        v.font = UIFontMetrics(forTextStyle: .body).scaledFont(for: UIFont.nx(17))
        v.textColor = Kit.ui.ink
        v.text = text
        return v
    }

    func updateUIView(_ v: UITextView, context: Context) {
        if v.text != text { v.text = text }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView v: UITextView, context: Context) -> CGSize? {
        guard let w = proposal.width, w > 0, w.isFinite else { return nil }
        return CGSize(width: w, height: ceil(v.sizeThatFits(CGSize(width: w, height: .greatestFiniteMagnitude)).height))
    }
}
