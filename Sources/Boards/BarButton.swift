import UIKit

/// A button of the board's bar. While its menu is open the canvas doesn't hold the keyboard's focus: with it, iOS 26 brings the
/// system's keyboard up over the menu though nothing is being typed (Dec 24 2026, BoardBarEditTests' pictures on both devices; why is
/// not known). The focus goes back as the menu closes, so a keyboard's own keys (J, K, the tools) work on.
final class BarButton: UIButton {
    private weak var board: BoardController?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        // (the same identifier replaces the one added before)
        addAction(UIAction(identifier: UIAction.Identifier("bar-menu-focus")) { [weak self] _ in self?.letGo() }, for: .menuActionTriggered)
    }

    override func contextMenuInteraction(_ interaction: UIContextMenuInteraction, willDisplayMenuFor configuration: UIContextMenuConfiguration,
                                         animator: (any UIContextMenuInteractionAnimating)?) {
        letGo()
        super.contextMenuInteraction(interaction, willDisplayMenuFor: configuration, animator: animator)
    }

    override func contextMenuInteraction(_ interaction: UIContextMenuInteraction, willEndFor configuration: UIContextMenuConfiguration,
                                         animator: (any UIContextMenuInteractionAnimating)?) {
        super.contextMenuInteraction(interaction, willEndFor: configuration, animator: animator)
        // the bar may have been built again meanwhile, with this button out of it: the board is the one from when the menu opened
        guard let b = board else { return }
        board = nil
        if let animator { animator.addCompletion { Self.giveBack(b) } } else { Self.giveBack(b) }
    }

    private func letGo() {
        guard board == nil else { return }
        var r: UIResponder? = self
        while let n = r, !(n is BoardController) { r = n.next }
        guard let b = r as? BoardController, b.canvas.isFirstResponder else { return }
        board = b
        b.canvas.resignFirstResponder()
    }

    /// Unless what was picked put the focus somewhere (a text, a search).
    private static func giveBack(_ b: BoardController) {
        guard !Device.isPhone, !b.readOnly, let w = b.view.window, !holdsFocus(w) else { return }
        b.canvas.becomeFirstResponder()
    }

    private static func holdsFocus(_ v: UIView) -> Bool { v.isFirstResponder || v.subviews.contains(where: holdsFocus) }
}
