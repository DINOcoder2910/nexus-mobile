import SwiftUI
import UIKit
import NexusCore

/// Sit it on a paper's board, as on the laptop (nexus desktop/src/board/sitting.tsx): a Sit it button in the top row (a paper
/// whose subject has a question bank) starts a clock at the time on its cover, the Markscheme button waits until Finish, then
/// Mark it goes question by question (the board at the question, its answer beside it) and the score shows at the top. The
/// sitting and the marks are the subject's `study/question-marks.yaml` (backend bank.rs bankSit / bankScore / bankSitting).
extension BoardController {
    /// The Sit it button (nil while a sitting's strip is up, or when the paper isn't in a subject's bank).
    func sitBarButton(_ pdf: String) -> UIButton? {
        guard !readOnly, let model = sitModel(pdf), let info = model.info else { return nil }
        if info.clock != nil && !model.away { return nil }
        let again = info.clock?.done == true
        let b = extraButton("timer", again ? "Sit it again" : "Sit it") { [weak self] in self?.startSitting() }
        b.accessibilityIdentifier = "sit-it"
        b.toolTip = "Do this paper as in the exam: timed, the markscheme shut until you finish, then mark it"
        return b
    }

    /// While the clock runs the markscheme stays shut.
    var sittingLocksMarkscheme: Bool { sit?.info?.clock.map { !$0.done } ?? false }

    /// This board's sitting, made once for its paper (its subject found as Mark as question finds it).
    func sitModel(_ pdf: String) -> SitModel? {
        if let sit, sit.paper == pdf { return sit }
        guard sitNone != pdf else { return nil } // looked for once: not in a subject's bank
        guard let store, let id = questionSubject() else { sitNone = pdf; return nil }
        let m = SitModel(board: self, store: store, id: id, paper: pdf)
        sit = m
        Task { await m.load() }
        return m
    }

    func startSitting() {
        guard let sit else { return }
        if showingMarkscheme { split?.closeSide() }
        Task {
            await sit.step("start")
            if sit.info?.clock == nil { toast("Couldn't start it", hold: 2) }
        }
    }

    private var showingMarkscheme: Bool {
        guard let nav = split?.side as? UINavigationController else { return false }
        return nav.viewControllers.first is PdfPaneController
    }

    /// The strip at the top of the board: shown while there is a sitting to show (the clock, Mark it or the score).
    func layOutSitStrip() {
        guard let sit, sit.showsStrip, !isSidePane else {
            if let h = sitHost { h.willMove(toParent: nil); h.view.removeFromSuperview(); h.removeFromParent(); sitHost = nil }
            return
        }
        let host: UIHostingController<SitStripView>
        if let h = sitHost { host = h } else {
            host = UIHostingController(rootView: SitStripView(model: sit))
            host.sizingOptions = .intrinsicContentSize
            host.view.backgroundColor = .clear
            addChild(host)
            view.addSubview(host.view)
            host.didMove(toParent: self)
            sitHost = host
        }
        let size = host.sizeThatFits(in: CGSize(width: min(view.bounds.width - 24, 760), height: 200))
        host.view.frame = CGRect(x: (view.bounds.width - size.width) / 2, y: topInset + 8, width: size.width, height: size.height)
        view.bringSubviewToFront(host.view)
    }

    /// The board at a question: its printout's page, that far down, a little above it.
    func showSitQuestion(_ q: PaperSitting.Question) {
        guard let p = pdfs.values.first(where: { BoardLinks.resolve(path, $0.item.src ?? "") == sit?.paper }),
              let at = PaperSitting.boardPoint(p.segments, page: q.from.page, y: q.from.y) else { return }
        let z = canvas.zoomScale
        scroll(toBoard: CGPoint(x: at.x - 20 / z, y: at.y - (80 + topInset) / z))
    }

    /// A question's answer beside the board (the markscheme at it, from the backend's sheetMap).
    func showSitAnswer(_ a: MarkschemeAt.Answer?, fallback: String?) {
        if let a { showClean(a.path, title: "Markscheme at \(BankRow.qName(a.q))", page: a.page, y: a.y) }
        else if let ms = fallback { showClean(ms, title: "Markscheme") }
    }
}

/// One paper's sitting on a board: read from the backend, stepped through it, the clock moved on the screen every second.
@MainActor @Observable
final class SitModel {
    weak var board: BoardController?
    weak var store: NexusStore?
    let id: String
    let paper: String
    var info: PaperSitting?
    var now = Date()
    private var readAt = Date()
    /// Mark it: the question shown, and the marks typed for it
    var marking: Int?
    var got = ""
    var of = ""
    var busy = false
    private var awayN = 0
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var map: JSONValue??

    init(board: BoardController, store: NexusStore, id: String, paper: String) {
        self.board = board
        self.store = store
        self.id = id
        self.paper = paper
    }

    var clock: PaperSitting.Clock? { info?.clock }
    private var since: Double { clock?.running == true ? max(0, now.timeIntervalSince(readAt)) : 0 }
    var left: Double { (clock?.left ?? 0) - since }
    var used: Double { (clock?.used ?? 0) + since }

    /// A finished sitting's score, once put away, stays away (per paper, for that sitting), as on the laptop.
    var away: Bool {
        _ = awayN
        guard let c = clock, c.done else { return false }
        return UserDefaults.standard.string(forKey: "nexus.sit.away.\(paper)") == c.key
    }
    func putAway() {
        if let c = clock { UserDefaults.standard.set(c.key, forKey: "nexus.sit.away.\(paper)") }
        awayN += 1
        changed()
    }
    var showsStrip: Bool { clock != nil && (!away || marking != nil) }

    private func call(_ cmd: String, _ args: [(String, JSONValue)]) async -> JSONValue? {
        guard let store else { return nil }
        let folder = store.folder
        let all: [(String, JSONValue)] = [("id", .string(id)), ("paper", .string(paper))] + args
        return await Task.detached(priority: .userInitiated) { try? SharedBackend.shared.call(cmd, all, folder: folder) }.value
    }

    func load() async {
        let v = await call("bankSitting", [])
        readAt = Date()
        now = readAt
        info = PaperSitting(v)
        tick()
        changed()
    }

    private func wrote() {
        guard let store else { return }
        if let w = store.snapshot.workstreams[id] { store.didWrite(touched: [w.folder + "/" + BankLibrary.marksFile]) } else { store.didWrite() }
    }

    func step(_ act: String, minutes: Int? = nil) async {
        guard let store, BankLibrary.shared.canWrite(store) else { board?.toast("This folder can't be changed here", hold: 2); return }
        var args: [(String, JSONValue)] = [("act", .string(act))]
        if let minutes { args.append(("minutes", .number(Double(minutes)))) }
        let done = await call("bankSit", args)
        if done != nil { wrote() }
        if act == "clear" || act == "start" { marking = nil }
        await load()
    }

    /// The clock moves on the screen once a second while it runs.
    private func tick() {
        let running = clock?.running == true
        if running, timer == nil {
            timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] t in
                guard let self else { t.invalidate(); return } // the board closed
                MainActor.assumeIsolated { self.now = Date() }
            }
        } else if !running {
            timer?.invalidate()
            timer = nil
        }
    }

    /// The bar and the strip follow the sitting.
    private func changed() {
        board?.refreshExtraButtons()
        board?.layOutSitStrip()
    }

    func finish() async {
        await step("finish")
        if info?.questions.isEmpty == false { await open(0) }
    }

    // MARK: Mark it

    func open(_ k: Int) async {
        guard let qs = info?.questions, k >= 0, k < qs.count else { return }
        let q = qs[k]
        marking = k
        got = q.got.map(PaperSitting.num) ?? ""
        of = (q.of ?? q.marks).map(PaperSitting.num) ?? ""
        changed()
        board?.showSitQuestion(q)
        if map == nil, let store {
            let folder = store.folder, pdf = paper
            map = .some(await Task.detached(priority: .userInitiated) { try? SharedBackend.shared.call("sheetMap", [("path", .string(pdf))], folder: folder) }.value)
        }
        guard marking == k else { return }
        board?.showSitAnswer(PaperSitting.answer(map ?? nil, q: q.q), fallback: board?.markschemeOf(paper))
    }

    /// The marks typed kept, then the question `next` (nil: Mark it stops, the score shows).
    func save(next: Int?) async {
        guard !busy, let k = marking, let q = info?.questions[safe: k] else { return }
        guard let t = PaperSitting.typed(got: got, of: of) else { board?.toast("Type the marks you got and the marks it is out of", hold: 2); return }
        if t.got != q.got || t.of != q.of {
            busy = true
            var gotV = JSONValue.null
            var ofV = JSONValue.null
            if let g = t.got, let o = t.of { gotV = .number(g); ofV = .number(o) }
            let saved = await call("bankScore", [("q", .string(q.q)), ("got", gotV), ("of", ofV)])
            if saved != nil { wrote() }
            await load()
            busy = false
        }
        if let n = next, n < (info?.questions.count ?? 0) { await open(n); return }
        marking = nil
        board?.split?.closeSide()
        changed()
    }
}

private extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}

/// The strip: the clock while sitting, Mark it after, then the score.
struct SitStripView: View {
    @Bindable var model: SitModel
    @FocusState private var focus: Bool

    var body: some View {
        Group {
            if let c = model.clock {
                if !c.done { clock(c) } else if let k = model.marking, let q = model.info?.questions[safe: k] { mark(k, q) } else { score(c) }
            }
        }
        .font(.subheadline)
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08)))
        .shadow(color: .black.opacity(0.1), radius: 6, y: 2)
        .padding(4)
    }

    private func clock(_ c: PaperSitting.Clock) -> some View {
        let up = model.left <= 0
        return HStack(spacing: 10) {
            Image(systemName: "timer").foregroundStyle(up ? Color.red : Color.secondary)
            Text(up ? "Time is up" : PaperSitting.hms(model.left)).monospacedDigit().bold().foregroundStyle(up ? Color.red : Color.primary)
                .accessibilityIdentifier("sit-left")
            Menu {
                ForEach([30, 45, 60, 75, 90, 120, 150], id: \.self) { m in
                    Button("\(PaperSitting.hm(Double(m) * 60))") { Task { await model.step("time", minutes: m) } }
                }
            } label: { Text("of \(PaperSitting.hm(Double(c.minutes) * 60))").foregroundStyle(.secondary) }
                .accessibilityIdentifier("sit-minutes")
            if !c.running && !up { Text("Paused").foregroundStyle(.secondary) }
            if c.running {
                Button("Pause") { Task { await model.step("pause") } }.accessibilityIdentifier("sit-pause")
            } else {
                Button("Go on") { Task { await model.step("resume") } }.accessibilityIdentifier("sit-resume")
            }
            Button("Finish") { Task { await model.finish() } }.buttonStyle(.borderedProminent).controlSize(.small)
                .accessibilityIdentifier("sit-finish")
            Button { Task { await model.step("clear") } } label: { Image(systemName: "xmark") }
                .foregroundStyle(.secondary).accessibilityLabel("Stop this sitting").accessibilityIdentifier("sit-stop")
        }
    }

    private func mark(_ k: Int, _ q: PaperSitting.Question) -> some View {
        let n = model.info?.questions.count ?? 0
        let last = k + 1 >= n
        return HStack(spacing: 10) {
            Text("Mark it").foregroundStyle(.secondary)
            Text("Question \(BankRow.qName(q.q).replacingOccurrences(of: "Question ", with: ""))").bold().accessibilityIdentifier("sit-q")
            Text("\(k + 1) of \(n)").foregroundStyle(.secondary)
            TextField("got", text: $model.got).keyboardType(.decimalPad).frame(width: 44).textFieldStyle(.roundedBorder)
                .focused($focus).accessibilityIdentifier("sit-got").onSubmit { Task { await model.save(next: k + 1) } }
            Text("of")
            TextField("?", text: $model.of).keyboardType(.decimalPad).frame(width: 44).textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("sit-of")
            Button { Task { await model.save(next: k - 1) } } label: { Image(systemName: "chevron.left") }
                .disabled(k == 0 || model.busy).accessibilityLabel("The question before").accessibilityIdentifier("sit-prev")
            Button(last ? "Done" : "Next") { Task { await model.save(next: k + 1) } }.buttonStyle(.bordered).controlSize(.small)
                .disabled(model.busy).accessibilityIdentifier("sit-next")
            Button("Later") { Task { await model.save(next: nil) } }.disabled(model.busy).accessibilityIdentifier("sit-mark-later")
        }
        .onAppear { focus = true }
    }

    private func score(_ c: PaperSitting.Clock) -> some View {
        let info = model.info
        let qs = info?.questions.count ?? 0
        let marked = info?.marked ?? 0
        let again = marked > 0
        return HStack(spacing: 10) {
            Image(systemName: "checkmark").foregroundStyle(.green)
            if let info, again { Text(info.total).bold().accessibilityIdentifier("sit-total") } else { Text("Not marked yet").bold() }
            Text("\(PaperSitting.hm(c.used)) of \(PaperSitting.hm(Double(c.minutes) * 60))").foregroundStyle(.secondary)
            if let lost = info?.lostMost { Text(lost).foregroundStyle(.secondary).lineLimit(1).accessibilityIdentifier("sit-lost") }
            if marked < qs { Text("\(marked) of \(qs) marked").foregroundStyle(.secondary) }
            if qs > 0 {
                Button(again ? "Mark again" : "Mark it") { Task { await model.open(info?.firstToMark ?? 0) } }
                    .accessibilityIdentifier("sit-mark-go")
            }
            Button { model.putAway() } label: { Image(systemName: "xmark") }
                .foregroundStyle(.secondary).accessibilityLabel("Put the score away").accessibilityIdentifier("sit-close")
        }
    }
}
