import NexusCore
import PDFKit
import SwiftUI
import UIKit

/// A PDF signed with a digital ID, kept as it was signed (Dec 23 2026; the laptop's Doc.tsx "signed with a digital ID"). PDFKit writes
/// a PDF anew when it saves, which breaks every signature in it, so while nothing was changed the tab holds the file's own bytes
/// (`exactData`) and those are what Save, Share, Print, Save a copy and another signature use. Every change to a tab goes through
/// `held` first: he is asked once, and works on a copy, changes it anyway, or leaves it.
extension PdfTab {
    /// a signature in it still holds (or can't be judged), and he hasn't said to go on
    var guarded: Bool {
        guard exactData != nil, !changeAnyway, !undo.isUndoing, !undo.isRedoing else { return false }
        guard let signs else { return true }
        // (none: it says it is signed, but it couldn't be checked)
        return signs.isEmpty || PdfSign.standing(signs)
    }

    /// changed since it was signed, and not saved yet
    var touchedSince: Bool { _ = revision; return sealed && dirty && exactData == nil }

    /// Before a change: true when he has to be asked first. `again` runs with the tab to change once he says to go on (this one, or
    /// the copy), and not at all when he leaves it.
    func held(_ again: @escaping (PdfTab) -> Void) -> Bool {
        guard guarded else { return false }
        waitingChanges.append(again)
        if waitingChanges.count == 1 {
            // (a moment for a menu that was pressed to go)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { PdfSealAsk.show(self) }
        }
        return true
    }

    /// the PDF is these bytes now (opened, signed, saved, put back): they are held when they are signed, and the signatures checked
    func seal(_ data: Data) {
        guard PdfSign.hasOne(data) else {
            exactData = nil
            sealed = false
            signs = nil
            signsTurn += 1
            return
        }
        exactData = data
        sealed = true
        checkSigns(data)
    }

    /// the file as it was opened, however big it is
    func sealFile() {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return seal(Data()) }
        seal(data)
    }

    /// A change to the marks: the held bytes are let go of, and come back when Undo takes the change back. Registered before the change
    /// itself, so that Undo, which goes backwards, does it last.
    func unseal() {
        guard let was = exactData else { return }
        exactData = nil
        undo.registerUndo(withTarget: self) { t in t.reseal(was) }
    }

    private func reseal(_ data: Data) {
        // (checked again: a save in between may have left the bar speaking of what was saved)
        seal(data)
        undo.registerUndo(withTarget: self) { t in t.unseal() }
    }

    /// something was typed or ticked in its form, by PDFKit itself
    func filled() {
        guard exactData != nil else { return }
        exactData = nil
        dirty = true
        revision += 1
    }

    private func checkSigns(_ data: Data) {
        signsTurn += 1
        let turn = signsTurn
        signs = nil
        Task { @MainActor in
            let found = try? await Self.signatures(in: data)
            guard turn == signsTurn else { return }
            // (only the words of one, no signature: an ordinary PDF)
            if let found, found.isEmpty { exactData = nil; sealed = false; return }
            signs = found ?? []
        }
    }

    /// every digital signature in a PDF, checked by the laptop's code
    static func signatures(in data: Data) async throws -> [PdfSign] {
        let r = try await PdfEngine.shared.call("signatures", [data.base64EncodedString()], within: 120)
        guard let list = r["signs"], let json = try? JSONSerialization.data(withJSONObject: list), let signs = PdfSign.read(json) else {
            throw PdfEngine.Failure(message: "Nexus couldn’t read its signatures.")
        }
        return signs
    }

    /// the signed PDF as a file of its own, free to change: beside it in the data folder, else a new one Save asks a place for
    fileprivate func copyToChange() throws -> PdfTab {
        guard let data = bytes() else { throw PdfError.write }
        let pdf = NexusPdf.shared
        if dataPath != nil, !unsaved {
            let u = PdfTOut.free(url.deletingLastPathComponent(), name + " copy.pdf")
            try FolderAccess.writeData(u, data)
            pdf.open(u, root: root)
        } else {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("nexus-pdf-\(UUID().uuidString.prefix(8))", isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let u = dir.appendingPathComponent(name + " copy.pdf")
            try data.write(to: u)
            pdf.open(u, root: root)
            pdf.active?.unsaved = true
        }
        guard let t = pdf.active, t !== self else { throw PdfError.write }
        t.changeAnyway = true
        t.notice = "\(t.name) is yours to change; the signed one stays as it was"
        return t
    }
}

/// The question before the first change to a signed PDF, over whatever is on the screen (a sheet too).
@MainActor
enum PdfSealAsk {
    static func show(_ t: PdfTab) {
        guard let top = FilePicker.topController() else { t.waitingChanges = []; return }
        let known = t.signs ?? []
        let by = known.isEmpty ? "" : " by \(PdfSign.people(known))"
        let a = UIAlertController(title: "This PDF is digitally signed",
                                  message: "Signed\(by). Changing it breaks the signature: everyone who opens it will see that it was changed after it was signed. A copy leaves the signed one as it is.",
                                  preferredStyle: .alert)
        let copy = UIAlertAction(title: "Work on a copy", style: .default) { _ in
            let todo = take(t)
            do {
                let c = try t.copyToChange()
                for f in todo { f(c) }
            } catch { NexusPdf.shared.problem = error.localizedDescription }
        }
        a.addAction(copy)
        a.addAction(UIAlertAction(title: "Change it anyway", style: .destructive) { _ in
            t.changeAnyway = true
            for f in take(t) { f(t) }
        })
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in _ = take(t) })
        a.preferredAction = copy
        top.present(a, animated: true)
    }

    private static func take(_ t: PdfTab) -> [(PdfTab) -> Void] {
        let all = t.waitingChanges
        t.waitingChanges = []
        return all
    }
}

/// Over a PDF with a digital signature: who signed it and whether it was changed since, and Details.
struct PdfSignedBar: View {
    let tab: PdfTab
    let details: () -> Void

    var body: some View {
        if tab.sealed {
            let bar: (tone: PdfSign.Tone, words: String)? = tab.signs.flatMap { $0.isEmpty ? nil : PdfSign.bar($0, touched: tab.touchedSince) }
            HStack(spacing: 8) {
                if let bar {
                    PdfSignMark(tone: bar.tone)
                    Text(bar.words).font(.nx(.subheadline)).foregroundStyle(Kit.ink).fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("pdf-signed-bar")
                    Spacer(minLength: 4)
                    Button("Details", action: details).softButton().font(.nx(.subheadline)).accessibilityIdentifier("pdf-signed-details")
                } else if tab.signs == nil {
                    ProgressView()
                    Text("Checking its signatures…").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                    Spacer(minLength: 4)
                } else {
                    PdfSignMark(tone: .warn)
                    Text("Signed, but Nexus can’t check the signature").font(.nx(.subheadline)).foregroundStyle(Kit.ink)
                    Spacer(minLength: 4)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Kit.rests)
            .accessibilityElement(children: .contain)
            Divider()
        }
    }
}

struct PdfSignMark: View {
    let tone: PdfSign.Tone
    var body: some View {
        Image(systemName: tone == .good ? "checkmark.seal.fill" : tone == .warn ? "questionmark.circle.fill" : "exclamationmark.triangle.fill")
            .foregroundStyle(tone == .good ? Color.green : tone == .warn ? Color.orange : Color.red)
            .accessibilityHidden(true)
    }
}

/// Over the pages of a signed PDF: a form's fields don't open for typing before he is asked. Everything else on the pages, and a
/// drag from a field (which scrolls), works as ever.
final class PdfSealShield: UIView {
    var isField: ((CGPoint) -> Bool)?
    var pressed: (() -> Void)?
    var scroll: (() -> UIScrollView?)?
    private var from = CGPoint.zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isAccessibilityElement = false
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(dragged(_:))))
    }

    required init?(coder: NSCoder) { nil }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool { isField?(point) ?? false }

    @objc private func tapped() { pressed?() }

    @objc private func dragged(_ g: UIPanGestureRecognizer) {
        guard let s = scroll?() else { return }
        if g.state == .began { from = s.contentOffset }
        let d = g.translation(in: self), inset = s.adjustedContentInset
        let most = CGPoint(x: max(-inset.left, s.contentSize.width + inset.right - s.bounds.width), y: max(-inset.top, s.contentSize.height + inset.bottom - s.bounds.height))
        s.contentOffset = CGPoint(x: min(most.x, max(-inset.left, from.x - d.x)), y: min(most.y, max(-inset.top, from.y - d.y)))
    }
}

/// A page drawn to pixels by PDFKit for the engine's page (PdfEngine.swift), with the lines of words on it.
enum PdfPageDrawing {
    struct Word: Sendable {
        var text: String
        /// parts of the page as shown, from its top left
        var x, y, w, h: Double
    }
    struct Drawn: Sendable {
        var jpeg: Data
        var words: [Word]
    }

    /// the first page as it is shown (its own turn), on white, `scale` pixels to a point
    static func draw(_ data: Data, scale: Double, marks: Bool) -> Drawn? {
        autoreleasepool {
            guard let doc = PDFDocument(data: data), let page = doc.page(at: 0) else { return nil }
            page.displaysAnnotations = marks
            let b = page.bounds(for: .cropBox), side = page.rotation % 180 != 0
            let w = Double(side ? b.height : b.width), h = Double(side ? b.width : b.height)
            guard w > 0, h > 0 else { return nil }
            // (a canvas in WebKit holds 16.7 million pixels on a phone)
            let s = min(scale, (16_000_000 / (w * h)).squareRoot())
            let size = CGSize(width: max(1, (w * s).rounded()), height: max(1, (h * s).rounded()))
            let fmt = UIGraphicsImageRendererFormat()
            fmt.scale = 1
            fmt.opaque = true
            fmt.preferredRange = .standard
            let jpeg = UIGraphicsImageRenderer(size: size, format: fmt).jpegData(withCompressionQuality: 0.95) { c in
                let cg = c.cgContext
                cg.setFillColor(UIColor.white.cgColor)
                cg.fill(CGRect(origin: .zero, size: size))
                cg.interpolationQuality = .high
                cg.translateBy(x: 0, y: size.height)
                cg.scaleBy(x: size.width / w, y: -size.height / h)
                page.draw(with: .cropBox, to: cg)
            }
            let turn = page.transform(for: .cropBox)
            let words: [Word] = (page.selection(for: b)?.selectionsByLine() ?? []).compactMap { l in
                let r = l.bounds(for: page).applying(turn)
                guard let text = l.string, !text.isEmpty, r.width > 0, r.height > 0 else { return nil }
                return Word(text: text, x: Double(r.minX) / w, y: 1 - Double(r.maxY) / h, w: Double(r.width) / w, h: Double(r.height) / h)
            }
            return Drawn(jpeg: jpeg, words: words)
        }
    }
}
