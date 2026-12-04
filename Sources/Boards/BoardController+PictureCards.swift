import SwiftUI
import UIKit
import NexusCore

/// Insert › Picture cards (as the laptop's): the next drag boxes part of the board (Mark as question's box), that part is taken as a
/// picture as it shows, and the Picture cards sheet (Sources/Study/PictureCardViews.swift) covers its parts and writes the cards.
extension BoardController {
    func pictureCards() {
        guard store != nil else { return }
        view.window?.endEditing(true)
        view.subviews.first { $0 is QuestionBoxView }?.removeFromSuperview()
        let box = QuestionBoxView(frame: view.bounds)
        box.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        box.onDone = { [weak self, weak box] r in
            box?.removeFromSuperview()
            guard let self, let r, r.width > 12, r.height > 12 else { return }
            // (the box gone before the picture is taken)
            DispatchQueue.main.async { self.showPictureCards(r) }
        }
        view.addSubview(box)
        toast("Draw a box round what the cards are about")
    }

    /// The part of the board in `r` (this view's points) as it shows now.
    func boardPicture(_ r: CGRect) -> UIImage {
        let v: UIView = view
        let hidden = tutorPanelView?.isHidden
        tutorPanelView?.isHidden = true
        defer { if let hidden { tutorPanelView?.isHidden = hidden } }
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = min(2, 1800 / max(r.width, r.height))
        fmt.opaque = true
        return UIGraphicsImageRenderer(size: r.size, format: fmt).image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: r.size))
            v.drawHierarchy(in: CGRect(x: -r.minX, y: -r.minY, width: v.bounds.width, height: v.bounds.height), afterScreenUpdates: true)
        }
    }

    private func showPictureCards(_ r: CGRect) {
        guard let store else { return }
        saveNow()
        let picture = boardPicture(r)
        let sheet = PictureCardsSheet(full: picture, board: path, subject: questionSubject(), startCropped: true) { [weak self] message in
            self?.toast(message, hold: 2.5)
        }
        let host = UIHostingController(rootView: sheet.environment(store).tint(Theme.accent))
        host.modalPresentationStyle = .pageSheet
        presentOver(host)
    }
}
