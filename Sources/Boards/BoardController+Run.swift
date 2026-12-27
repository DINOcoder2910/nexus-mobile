import UIKit
import NexusCore

/// From question to question on the board itself (Dec 24 2026). A board opened from the question bank knows the questions it came from
/// (NexusCore QuestionRun: a paper's, or the list as it was filtered): ‹ and › beside the question's name go to the one before and
/// after, on this board or on its own, across the screen's width; the tick marks it Done. Which question it is follows where he writes
/// and scrolls, so a mark goes to the question he is working on. Closing the board goes back to that question.
extension BoardController {
    /// Where the run's questions are on this board and how they are marked, from the laptop's own backend (`bankQuestions`).
    struct RunPlaces {
        var rects: [String: QuestionRun.Rects] = [:]
        var marks: [String: String] = [:]
        /// the printouts' places and the room opened in them when this was read: moved since, the places are asked for again
        var laid = ""
    }

    var runName: String {
        guard let run else { return "" }
        let n = BankRow.qName(run.now.q)
        return n.first?.isNumber == true ? "Question " + n : n
    }
    var runMark: String? { run.flatMap { runPlaces.marks[$0.now.id] } }

    private var laid: String {
        content.items.filter { $0.type == "pdf" }.map { "\($0.id) \($0.x) \($0.y) \($0.json["space"]?.text ?? "")" }.sorted().joined(separator: "|")
    }

    /// Reads the places of the questions of the paper now worked on.
    func readRun(then: (() -> Void)? = nil) {
        guard let run else { return }
        let id = run.workstream, paper = run.now.paper, folder = root, laid = laid
        Task { [weak self] in
            var f = BankFilter()
            f.paper = paper
            let rows = await BankLibrary.shared.questions(id, f, folder: folder)
            guard let self, self.run?.now.paper == paper else { return }
            var p = RunPlaces(laid: laid)
            for r in rows {
                if let at = r.place, at.board == self.path { p.rects[r.id] = at.rects }
                p.marks[r.id] = r.mark
            }
            self.runPlaces = p
            self.refreshExtraButtons()
            then?()
        }
    }

    func goQuestion(_ by: Int) {
        guard let run, !runGoing, !replay else { return }
        guard by > 0 ? run.hasNext : run.hasPrevious else {
            toast(by > 0 ? "That was the last question" : "This is the first question")
            return
        }
        if presentedViewController == nil { endWriting() }
        cancelSpaceDrag()
        saveNow() // the backend finds the question from the board's files (Insert space may have moved it)
        runGoing = true
        let folder = root
        Task { [weak self] in
            var next = run
            var found: BankLibrary.Place?
            var i = run.at + by
            // one whose paper has no board yet is passed over
            while found == nil, run.stops.indices.contains(i) {
                let s = run.stops[i]
                found = await BankLibrary.shared.question(run.workstream, paper: s.paper, q: s.q, folder: folder)?.place
                next.go(to: i)
                i += by
            }
            guard let self else { return }
            self.runGoing = false
            guard let found, let box = BankQuestionView.union(found.rects) else {
                self.toast("The other questions aren't on a board yet")
                return
            }
            self.runMoved(next)
            guard found.board == self.path else {
                self.saveNow()
                self.store?.openBoard = .init(path: found.board, focus: box, solve: self.solving, run: next)
                return
            }
            let samePaper = self.run?.now.paper == next.now.paper
            self.run = next
            self.focus = box
            self.showQuestion(box)
            self.refreshExtraButtons()
            if !samePaper || self.runPlaces.laid != self.laid { self.readRun() }
        }
    }

    /// The board closes on the question he is at, not the one it was opened from.
    private func runMoved(_ r: QuestionRun) {
        let lib = BankLibrary.shared
        lib.returnTo?.target.paper = r.now.paper
        lib.returnTo?.target.q = r.now.q
        if lib.returnTo?.target.list == true { lib.lastAt = r.now.id } else { lib.movedTo = r.now }
    }

    /// The question across the screen's width, its top just under the bar: a short slide when it is near, at once when it is far
    /// (pages rushing past would only have to be drawn).
    private func showQuestion(_ f: CGRect) {
        let z = questionZoom(f), top = topInset
        let to = CGPoint(x: max(0, (f.minX - questionSide / z + offset.x) * z), y: max(0, (f.minY - (24 + top) / z + offset.y) * z))
        let far = abs(to.y - canvas.contentOffset.y) > view.bounds.height * 1.5
        guard !far, abs(canvas.zoomScale - z) < 0.005, !UIAccessibility.isReduceMotionEnabled else { showStart(again: true); return }
        canvas.setContentOffset(to, animated: true)
        startPlace = (width: view.bounds.width, zoom: canvas.zoomScale, at: to)
    }

    /// A question's room at its sides: as the laptop's BoardFull (40 pt, 8 on a narrow screen).
    var questionSide: CGFloat { view.bounds.width < BoardBar.compactWidth ? 8 : 40 }
    func questionZoom(_ f: CGRect) -> CGFloat { min(2, max(0.25, (view.bounds.width - 2 * questionSide) / max(f.width, 1))) }

    /// A stroke landed (board units): the question it is on is the one being worked on.
    func runWritten(at p: CGPoint) {
        guard let run, runPlaces.laid == laid, let i = run.written(x: p.x, y: p.y, places: runPlaces.rects) else { return }
        runNow(i)
    }

    /// The board was scrolled and stands still.
    func runSeen() {
        guard let run, !runGoing else { return }
        guard runPlaces.laid == laid else { if !dirty { readRun() }; return }
        let v = visibleBoard, z = canvas.zoomScale
        guard let i = run.seen(top: v.minY + topInset / z, bottom: v.maxY, places: runPlaces.rects) else { return }
        runNow(i)
    }

    private func runNow(_ i: Int) {
        guard var r = run, r.at != i else { return }
        r.go(to: i)
        run = r
        runMoved(r)
        refreshExtraButtons()
    }

    /// How much room one press of Room to work opens (board units), as on the laptop.
    static let workRoom: CGFloat = 360

    /// The end of the question he is at, when it is on a paper's printout (a box drawn on a class board doesn't grow with room under it).
    private var workEnd: (x: CGFloat, y: CGFloat)? {
        guard let run, !readOnly, !replay, run.now.paper.lowercased().hasSuffix(".pdf"), let r = runPlaces.rects[run.now.id]?.last, r.count >= 4 else { return nil }
        return (CGFloat((r[0] + r[2]) / 2), CGFloat(r[3]))
    }
    var hasWorkRoom: Bool { workEnd != nil }

    /// Room to work: space under the question on its board, as Insert space makes it by hand; again gives as much more, Undo closes it.
    func openWorkRoom(looked: Bool = false) {
        guard !runGoing, workEnd != nil else { return }
        if writing != nil { endWriting() }
        cancelSpaceDrag()
        guard runPlaces.laid == laid, let end = workEnd else {
            // the printout moved since the questions' places were read (Undo, Insert space by hand): they are asked for first
            guard !looked else { return }
            saveNow()
            readRun { [weak self] in self?.openWorkRoom(looked: true) }
            return
        }
        syncStrokes()
        let plan = addPlan(at: end.y - 1, sideways: false, band: nil, exactAt: end.x)
        guard plan.pdf != nil, doSpace(plan, by: Self.workRoom) else { return }
        runPlaces.rects = QuestionRun.opened(runPlaces.rects, line: Double(end.y - 1), by: Double(Self.workRoom))
        runPlaces.laid = laid
        // the whole of the room on the screen
        let below = end.y + Self.workRoom - visibleBoard.maxY
        if below > 0 {
            canvas.setContentOffset(CGPoint(x: canvas.contentOffset.x, y: canvas.contentOffset.y + below * canvas.zoomScale), animated: !UIAccessibility.isReduceMotionEnabled)
        }
        refreshExtraButtons()
    }

    /// Done, Hard or Review later for the question he is at; the same one again takes it back.
    func markRun(_ m: String) {
        guard let run, let store else { return }
        let to = runMark == m ? nil : m
        runPlaces.marks[run.now.id] = to
        BankLibrary.shared.mark(store, run.workstream, paper: run.now.paper, q: run.now.q, to)
        toast(to.map { "\(runName): \(BankRow.markWord[$0] ?? $0)" } ?? "\(runName): mark taken back")
        refreshExtraButtons()
    }

    /// The menu under the question's name: its marks, then the board's own.
    func runMenu() -> UIMenu {
        let symbols = ["done": "checkmark.circle", "hard": "flame", "review": "clock.arrow.circlepath"]
        let marks = BankRow.marks.map { m in
            UIAction(title: BankRow.markWord[m] ?? m, image: UIImage(systemName: symbols[m] ?? "circle"), state: runMark == m ? .on : .off) { [weak self] _ in self?.markRun(m) }
        }
        return UIMenu(children: [
            UIMenu(options: .displayInline, children: marks),
            UIMenu(title: boardName, image: UIImage(systemName: "doc.text"), children: titleMenu().children),
        ])
    }
}

extension BoardBar {
    /// Room to work, with its words while the bar has the width for them.
    func roomButton(_ b: BoardController) -> UIButton? {
        guard b.hasWorkRoom else { return nil }
        let act = { [weak b] in b?.openWorkRoom() ?? () }
        let r = tight || folded ? icon(BoardTool.space.symbol, "Room to work", action: act) : textButton("Room to work", BoardTool.space.symbol, action: act)
        r.accessibilityLabel = "Room to work"
        r.toolTip = "Space under this question; press again for more, Undo closes it"
        r.accessibilityIdentifier = "board-q-room"
        r.setContentCompressionResistancePriority(.required, for: .horizontal)
        return r
    }

    /// ‹ Question 4(b), 3 of 12 › and the tick, in place of the board's name and its pages.
    func questionRow(_ b: BoardController) -> UIView? {
        guard let run = b.run else { return nil }
        let s = UIStackView()
        s.axis = .horizontal
        s.alignment = .center
        s.spacing = 0
        let prev = icon("chevron.left", "Previous question") { [weak b] in b?.goQuestion(-1) }
        prev.isEnabled = run.hasPrevious
        prev.accessibilityIdentifier = "board-q-prev"
        var c = titleConfig(b)
        c.title = b.runName
        c.subtitle = "\(run.at + 1) of \(run.stops.count)"
        c.titleAlignment = .center
        titleButton.configuration = c
        titleButton.contentHorizontalAlignment = .center
        titleButton.menu = b.runMenu()
        let next = icon("chevron.right", "Next question") { [weak b] in b?.goQuestion(1) }
        next.isEnabled = run.hasNext
        next.accessibilityIdentifier = "board-q-next"
        let done = b.runMark == "done"
        let tick = icon(done ? "checkmark.circle.fill" : "checkmark.circle", done ? "Done, tap to take it back" : "Mark Done") { [weak b] in b?.markRun("done") }
        if done { tick.configuration?.baseForegroundColor = UIColor(BankMarks.color("done")) }
        tick.accessibilityIdentifier = "board-q-done"
        [prev, titleButton, next, tick].forEach { s.addArrangedSubview($0) }
        return s
    }
}
