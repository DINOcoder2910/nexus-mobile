import UIKit
import NexusCore

/// How this device shows a board and lines things up on it (View › Options, as the laptop's): each on or off here only, never in the
/// board. The raw values are the toolbar's ids.
enum BoardWay: String, CaseIterable {
    case minimap
    case farTitles = "far-titles"
    case lineUp = "line-up"
    case grid

    private var key: String {
        switch self {
        case .minimap: return "board.minimap"
        case .farTitles: return "board.farTitles"
        case .lineUp: return "board.lineUp"
        case .grid: return "board.grid"
        }
    }
    /// as the laptop comes
    private var standard: Bool { self == .farTitles || self == .lineUp }

    var on: Bool {
        get { UserDefaults.standard.object(forKey: key) == nil ? standard : UserDefaults.standard.bool(forKey: key) }
        nonmutating set { UserDefaults.standard.set(newValue, forKey: key) }
    }
    static func forget() { for w in allCases { UserDefaults.standard.removeObject(forKey: w.key) } }

    @MainActor var title: String { BoardBarLayout.title(rawValue) }
    /// what tests tap, as the laptop's test ids
    var testId: String {
        switch self {
        case .minimap: return "minimap-btn"
        case .farTitles: return "far-titles-btn"
        case .lineUp: return "line-up"
        case .grid: return "snap-grid"
        }
    }
}

extension BoardController {
    /// The switches this board has a use for: no minimap on an iPhone, nothing to line up where nothing can be moved.
    func hasWay(_ w: BoardWay) -> Bool {
        switch w {
        case .minimap: return !Device.isPhone
        case .farTitles: return true
        case .lineUp, .grid: return !readOnly
        }
    }

    func wayMenu() -> UIMenu {
        let rows: [UIAction] = BoardWay.allCases.filter(hasWay).map { w in
            let a = UIAction(title: w.title, image: UIImage(systemName: BoardBarLayout.symbol(w.rawValue)), state: w.on ? .on : .off) { [weak self] _ in self?.flipWay(w) }
            a.accessibilityIdentifier = w.testId
            return a
        }
        return UIMenu(title: "Options", image: UIImage(systemName: BoardBarLayout.symbol("options")), children: rows)
    }

    func flipWay(_ w: BoardWay) {
        w.on.toggle()
        switch w {
        case .minimap: placeMinimap()
        case .farTitles: farFollowView()
        case .lineUp, .grid: break // (looked at as something is dragged)
        }
        bar.refresh()
        refreshExtraButtons()
    }

    /// One of them as a button of the bar's own.
    func wayButton(_ w: BoardWay) -> UIButton? {
        guard hasWay(w) else { return nil }
        let b = extraButton(BoardBarLayout.symbol(w.rawValue), w.title, tinted: w.on) { [weak self] in self?.flipWay(w) }
        b.accessibilityIdentifier = w.testId
        return b
    }
}
