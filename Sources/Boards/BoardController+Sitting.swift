import SwiftUI
import UIKit
import NexusCore

/// Sit it on a paper's board, as on the laptop (nexus desktop/src/board/sitting.tsx): a Sit it button in the top row (a paper
/// whose subject has a question bank) starts a clock at the time on its cover, the Markscheme button stays open to him (his Dec 13
/// ask: no lock), then Mark it goes question by question (the board at the question, its answer beside it) and the score shows.
/// The clock is a panel (his Dec 13 ask: "not a small popup that resets when I close it"): dragged anywhere on the board (kept on
/// this device), Hide shrinks it to the time alone (the clock runs on), Edit changes the time left or allowed and restarts it, and
/// Stop is in Edit and asks first. The sitting and the marks are the subject's `study/question-marks.yaml` (backend bank.rs
/// bankSit / bankScore / bankSitting).
extension BoardController {
    /// The Sit it button (nil while a sitting's strip is up, or when the paper isn't in a subject's bank).
    func sitBarButton(_ pdf: String) -> UIButton? {
        guard !readOnly, let model = sitModel(pdf), let info = model.info else { return nil }
        if info.clock != nil && !model.away { return nil }
        let again = info.clock?.done == true
        let b = extraButton("timer", again ? "Sit it again" : "Sit it") { [weak self] in self?.startSitting() }
        b.accessibilityIdentifier = "sit-it"
        b.toolTip = "Do this paper as in the exam: timed, then mark it question by question"
        return b
    }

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
            host.view.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(sitPanned(_:))))
            sitHost = host
        }
        let size = host.sizeThatFits(in: CGSize(width: min(view.bounds.width - 24, 760), height: 200))
        let room = sitRoom(size)
        var at = CGPoint(x: (view.bounds.width - size.width) / 2, y: topInset + 8) // top centre until he drags it
        if let p = UserDefaults.standard.array(forKey: SitModel.posKey) as? [Double], p.count == 2 {
            at = CGPoint(x: room.minX + CGFloat(min(1, max(0, p[0]))) * room.width, y: room.minY + CGFloat(min(1, max(0, p[1]))) * room.height)
        }
        host.view.frame = CGRect(origin: at, size: size)
        view.bringSubviewToFront(host.view)
    }

    /// Where the panel's top-left corner can go: on the board, under its top row.
    func sitRoom(_ size: CGSize) -> CGRect {
        CGRect(x: 8, y: topInset + 8, width: max(0, view.bounds.width - 16 - size.width), height: max(0, view.bounds.height - topInset - 16 - size.height))
    }

    /// The panel dragged: it follows the finger inside the board, and its place is kept on this device (as a share of the room,
    /// so it stays on the board when the window changes size).
    @objc func sitPanned(_ g: UIPanGestureRecognizer) {
        guard let v = g.view else { return }
        let t = g.translation(in: view)
        g.setTranslation(.zero, in: view)
        let room = sitRoom(v.bounds.size)
        let x = min(room.maxX, max(room.minX, v.frame.minX + t.x)), y = min(room.maxY, max(room.minY, v.frame.minY + t.y))
        v.frame.origin = CGPoint(x: x, y: y)
        let fx = room.width > 0 ? (x - room.minX) / room.width : 0.5, fy = room.height > 0 ? (y - room.minY) / room.height : 0
        UserDefaults.standard.set([Double(fx), Double(fy)], forKey: SitModel.posKey)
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
    /// the panel's place on the board ([x, y], a share of the room) and whether it is hidden to the time alone: this device's
    static let posKey = "nexus.sit.pos"
    static let smallKey = "nexus.sit.small"
    var small = UserDefaults.standard.bool(forKey: SitModel.smallKey)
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
        livePaper()
    }

    /// The Live Activity shows the paper's time left while its clock runs (the laptop island's paper chip, Dec 15).
    private func livePaper() {
        let key = id + "|" + paper
        if let c = clock, c.running, !c.done {
            let name = (paper as NSString).lastPathComponent.replacingOccurrences(of: ".pdf", with: "", options: .caseInsensitive)
                .replacingOccurrences(of: "_", with: " ")
            LiveActivities.paper = .init(key: key, name: name, end: readAt.addingTimeInterval(c.left))
        } else if LiveActivities.paper?.key == key {
            LiveActivities.paper = nil
        } else {
            return
        }
        LiveActivities.refresh()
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

    /// Hide: the time alone (the clock runs on); shown again by its arrow.
    func setSmall(_ v: Bool) {
        small = v
        UserDefaults.standard.set(v, forKey: SitModel.smallKey)
        changed()
    }

    /// Edit: 5 minutes more or less (the time allowed moves, so the time left does).
    func nudge(_ d: Int) async {
        guard let c = clock else { return }
        await step("time", minutes: max(1, c.minutes + d))
    }

    /// Edit: the minutes left typed (used + left = allowed).
    func setLeft(_ minutes: Double) async {
        guard minutes >= 0 else { return }
        await step("time", minutes: max(1, Int((used / 60).rounded(.up)) + Int(minutes.rounded())))
    }

    /// Edit: the clock again from the time allowed (what is written on the board stays).
    func restart() async {
        guard let c = clock else { return }
        await step("start", minutes: c.minutes)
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
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: false) // its whole width: the Edit menu's label and Finish were cut to "E…" and "Fin…"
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
            Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary)
                .accessibilityLabel("Drag to move it").accessibilityIdentifier("sit-grip")
            Image(systemName: "timer").foregroundStyle(up ? Color.red : Color.secondary)
            Text(up ? "Time is up" : PaperSitting.hms(model.left)).monospacedDigit().bold().foregroundStyle(up ? Color.red : Color.primary)
                .accessibilityIdentifier("sit-left")
            if model.small {
                if !c.running && !up { Text("Paused").foregroundStyle(.secondary) }
                Button { model.setSmall(false) } label: { Image(systemName: "chevron.down") }
                    .foregroundStyle(.secondary).accessibilityLabel("Show the clock's buttons").accessibilityIdentifier("sit-show")
            } else {
                full(c, up: up)
            }
        }
        .alert("Time left", isPresented: $askLeft) {
            TextField("Minutes", text: $typed).keyboardType(.numberPad)
            Button("Set") { if let m = Double(typed.trimmingCharacters(in: .whitespaces)) { Task { await model.setLeft(m) } } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Minutes left on the clock") }
        .alert("Time allowed", isPresented: $askAllowed) {
            TextField("Minutes", text: $typed).keyboardType(.numberPad)
            Button("Set") { if let m = Int(typed.trimmingCharacters(in: .whitespaces)), m > 0 { Task { await model.step("time", minutes: m) } } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Minutes for this paper") }
        .alert("Restart the clock?", isPresented: $askRestart) {
            Button("Restart") { Task { await model.restart() } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("It starts again from \(PaperSitting.hm(Double(c.minutes) * 60)). What you wrote on the board stays.") }
        .alert("Stop this sitting?", isPresented: $askStop) {
            Button("Stop it", role: .destructive) { Task { await model.step("clear") } }
            Button("Keep it", role: .cancel) {}
        } message: { Text("The clock goes and nothing is marked. What you wrote on the board stays.") }
    }

    @State private var askLeft = false
    @State private var askAllowed = false
    @State private var askRestart = false
    @State private var askStop = false
    @State private var typed = ""

    /// The clock's buttons (not hidden): the time allowed, Pause or Go on, Edit, Finish, Hide.
    @ViewBuilder private func full(_ c: PaperSitting.Clock, up: Bool) -> some View {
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
            Menu {
                Button { Task { await model.nudge(5) } } label: { Label("5 minutes more", systemImage: "plus") }
                Button { Task { await model.nudge(-5) } } label: { Label("5 minutes less", systemImage: "minus") }
                Button { typed = "\(max(0, Int((model.left / 60).rounded())))"; askLeft = true } label: { Label("Time left…", systemImage: "timer") }
                Button { typed = "\(c.minutes)"; askAllowed = true } label: { Label("Time allowed…", systemImage: "clock") }
                Divider()
                Button { askRestart = true } label: { Label("Restart the clock", systemImage: "arrow.counterclockwise") }
                Button(role: .destructive) { askStop = true } label: { Label("Stop sitting…", systemImage: "stop") }
            } label: { Label("Edit", systemImage: "pencil") }
                .accessibilityIdentifier("sit-edit")
            Button("Finish") { Task { await model.finish() } }.buttonStyle(.borderedProminent).controlSize(.small)
                .accessibilityIdentifier("sit-finish")
            Button { model.setSmall(true) } label: { Image(systemName: "minus") }
                .foregroundStyle(.secondary).accessibilityLabel("Hide it to the time alone").accessibilityIdentifier("sit-hide")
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
