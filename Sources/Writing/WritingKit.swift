import UIKit
import NexusCore

/// The kit's look for the block editor's UIKit parts: the Writing view's top bar and outline, and the format bar.
enum WritingKit {
    /// Behind what is on or where the caret is. (Kit.ui.accentWash is made for the page; on the resting tone it hardly shows.)
    static let wash = UIColor {
        Kit.ui.accent.resolvedColor(with: $0).withAlphaComponent($0.userInterfaceStyle == .dark ? 0.18 : 0.12)
    }
    static let onAccent = Theme.uiDynamic(Tok.onAccent)
    static let warn = Theme.uiDynamic(Tok.warn)

    static func font(_ size: CGFloat, _ weight: UIFont.Weight = .regular) -> UIConfigurationTextAttributesTransformer {
        UIConfigurationTextAttributesTransformer { a in
            var a = a
            a.font = UIFont.nx(size, weight)
            return a
        }
    }

    /// A quiet button: an icon in the muted colour, no pill, 44 points to tap. `config` titles beside the icon are set later.
    static func icon(_ symbol: String, _ label: String, id: String? = nil) -> UIButton {
        var c = UIButton.Configuration.plain()
        c.image = UIImage(systemName: symbol)
        c.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 17, weight: .regular)
        c.baseForegroundColor = Kit.ui.muted
        c.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 8, bottom: 0, trailing: 8)
        c.imagePadding = 4
        c.titleTextAttributesTransformer = font(13, .medium)
        c.background.cornerRadius = Kit.chipRadius
        c.background.backgroundInsets = NSDirectionalEdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0)
        let b = UIButton(configuration: c)
        b.widthAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        b.heightAnchor.constraint(equalToConstant: 44).isActive = true
        b.setContentCompressionResistancePriority(.required, for: .horizontal)
        b.accessibilityLabel = label
        b.accessibilityIdentifier = id
        b.toolTip = label
        return b
    }
}

extension WritingSession {
    /// The words written, with the practice time left when the block is in practice mode; `over` when that time is up.
    var countWords: (text: String, practice: String?, over: Bool) {
        let n = LiveMarkdown.count(text).words
        let words = n == 1 ? "1 word" : "\(n) words"
        guard let it = item, let left = Practice.left(it) else { return (words, nil, false) }
        return (words, left > 0 ? "Practice \(Practice.clock(left)) left" : "Practice time's up", left <= 0)
    }
}
