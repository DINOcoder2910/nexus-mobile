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

    /// The subject the board's cards go to: Mark as question's (one with a Study folder), else the same search over every active
    /// subject, so one with no deck yet is offered a new deck named for it.
    func cardSubject() -> String? {
        if let id = questionSubject() { return id }
        guard let store else { return nil }
        let all: [String: Workstream] = store.snapshot.workstreams
        if let id = WriteOnIt.subject(of: path, store.writeSubjects()), let w = all[id], !w.parked, !w.finished { return id }
        guard path.hasPrefix("notebooks/"), let nb = path.split(separator: "/").dropFirst().first.map(String.init) else { return nil }
        let meta = (try? FolderAccess.read(root.appendingPathComponent("notebooks/\(nb)/notebook.json"))).flatMap { try? JSONValue.parse($0) }
        if let id = meta?["subject"]?.string, let w = all[id], !w.parked, !w.finished { return id }
        if let id = tutorSessionSubject(), let w = all[id], !w.parked, !w.finished { return id }
        var byName: [String] = []
        for (id, w) in all where !w.parked && !w.finished && SubjectNotebooks.belongs(nb, to: w.name) { byName.append(id) }
        return byName.count == 1 ? byName[0] : nil
    }

    private func showPictureCards(_ r: CGRect) {
        guard let store else { return }
        saveNow()
        let picture = boardPicture(r)
        let sheet = PictureCardsSheet(full: picture, board: path, subject: cardSubject(), startCropped: true) { [weak self] message in
            self?.toast(message, hold: 2.5)
        }
        let host = UIHostingController(rootView: sheet.environment(store).tint(Theme.accent))
        host.modalPresentationStyle = .pageSheet
        presentOver(host)
    }
}
