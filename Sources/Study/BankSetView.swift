import SwiftUI
import NexusCore

/// Where a practice set opens (the iPhone's push; the iPad's is Screen.bankSet).
struct BankSetTarget: Hashable, Identifiable {
    var id: String
}

/// A practice set being worked through, as the laptop's PracticeSet.tsx: one whole question at a time with nothing else in the way.
/// Pick a letter, or write your answer and Check it: the markscheme opens beside the question (under it on the iPhone) and each part
/// takes its marks, which are the bank's own, so Mistakes and Cram move with them. On the iPad the question becomes its board where it
/// stands when you tap it, and stays one for the next questions; the iPhone opens the board full screen. After the last one: how it
/// went by unit, the time against exam pace, and what to practise next.
struct BankSetView: View {
    @Environment(NexusStore.self) private var store
    let workstreamId: String
    @State private var run: PracticeRun

    init(workstreamId: String, set: String) {
        self.workstreamId = workstreamId
        _run = State(initialValue: PracticeRun.of(workstreamId, set))
    }

    var body: some View {
        // (a ZStack, not a Group: a Group hands its .task to each child, so it would run again as the child changes)
        ZStack {
            Kit.page.ignoresSafeArea()
            if let s = run.now, run.opened {
                if let it = run.item {
                    PracticeWork(run: run, set: s, item: it)
                } else {
                    PracticeResult(run: run, set: s) { made in run = run.replaced(by: made) }
                }
            } else if let failed = run.failed {
                ProblemNote(what: "This set did not open.", safe: "The marks you gave are in the bank.", details: failed) { Task { await run.open(store) } }
                    .padding(20)
                    .frame(maxWidth: 760, maxHeight: .infinity, alignment: .top)
            } else {
                LoadingNote(what: "Getting your questions", page: true)
            }
        }
        .navigationTitle(run.now?.title ?? "Practice set")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: run.id) { await run.open(store) }
        .onAppear { run.shown(true, store) }
        .onDisappear { run.shown(false, store) }
        .onChange(of: run.id) { _, _ in run.shown(true, store) }
        // on the iPhone the board covers this page, which stays: its new ink shows
        .onChange(of: store.openBoard == nil) { _, closed in
            if closed { Task { await run.open(store) } }
        }
    }
}

// MARK: one question

private struct PracticeWork: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.horizontalSizeClass) private var size
    @Environment(\.pushPage) private var pushPage
    let run: PracticeRun
    let set: PracticeSet
    let item: PracticeSet.Item

    @State private var book = false
    @State private var hasBooklet = false
    /// how wide the question and what is beside it are together
    @State private var room: CGFloat = 0
    @State private var openQuestion: BankTarget?

    private var wide: Bool { size == .regular && !Device.isPhone }
    private var live: Bool { wide && run.live && item.board != nil && !item.gone }
    /// the keys do something here only while no board takes them
    private var keys: Bool { !live && store.openBoard == nil }
    private var checking: Bool { run.isChecking(item) }
    /// the marks and the markscheme show: a letter that marked itself needs neither
    private var marking: Bool { checking && !run.byLetter(item) && !item.gone }

    var body: some View {
        VStack(spacing: 0) {
            PracticePips(run: run, set: set, item: item, keys: keys)
            if wide { besideIt } else { underIt }
        }
        .toolbar { bar }
        .sheet(isPresented: Binding(get: { book && !wide }, set: { if !$0 { book = false } })) {
            BookletPane(subject: run.workstreamId, close: { book = false })
                .presentationDetents([.medium, .large])
                .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        }
        .pageDestinations(pushPage == nil || Device.isPhone) { page in
            page.navigationDestination(item: $openQuestion) { t in BankQuestionView(workstreamId: run.workstreamId, paper: t.paper, q: t.q) }
        }
        .task { hasBooklet = !BookletShelf.list(store, first: run.workstreamId).isEmpty }
        .sensoryFeedback(.selection, trigger: item.n)
        .ownFoot()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("practice-set")
    }

    // MARK: the iPad: the question, and beside it the markscheme or the booklet

    private var besideIt: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                if live, let board = item.board {
                    PracticeMeta(set: set, item: item).padding(.horizontal, 20).padding(.bottom, 8)
                    BoardHost(target: .init(path: board, focus: BankQuestionView.union(item.rects), solve: true), root: store.folder, store: store,
                              onClose: { putAway() }, onSaved: { saved($0) }, isSide: true)
                        .id("\(run.id)|\(item.n)")
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("set-live")
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            PracticeMeta(set: set, item: item)
                            question
                        }
                        .frame(maxWidth: 860)
                        .padding(.horizontal, 20).padding(.bottom, 24)
                        .frame(maxWidth: .infinity)
                    }
                    .id(item.n)
                }
                if item.mcq || (checking && run.byLetter(item)) {
                    VStack(spacing: 10) {
                        if item.mcq { PracticeLetters(run: run, item: item, keys: keys).frame(maxWidth: 460) }
                        if checking && run.byLetter(item) { verdict.frame(maxWidth: 620) }
                    }
                    .padding(.horizontal, 20).padding(.vertical, 12)
                    .frame(maxWidth: .infinity)
                    .background(Kit.page)
                    .overlay(alignment: .top) { Rectangle().fill(Kit.line).frame(height: 1) }
                }
            }
            .frame(maxWidth: .infinity)
            if book || marking {
                Rectangle().fill(Kit.line).frame(width: 1).ignoresSafeArea(edges: .bottom)
                Group {
                    if book {
                        BookletPane(subject: run.workstreamId, close: { withAnimation(Kit.spring) { book = false } })
                    } else {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 20) {
                                PracticeMarks(run: run, item: item, keys: keys)
                                RedPenSetButton(run: run, item: item)
                                PracticeAnswer(run: run, item: item)
                            }
                            .padding(16)
                        }
                    }
                }
                // the question keeps the bigger share: beside an open sidebar half of an 11-inch iPad made its words tiny
                .frame(width: min(440, max(300, room * 0.38)))
                .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .animation(Kit.spring, value: marking)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { room = $0 }
    }

    // MARK: the iPhone (and a narrow window): one page, the letters and the green button under the thumb

    private var underIt: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    PracticeMeta(set: set, item: item)
                    question
                    if marking {
                        PracticeMarks(run: run, item: item, keys: keys).id("marks")
                        RedPenSetButton(run: run, item: item)
                        PracticeAnswer(run: run, item: item)
                    }
                }
                .padding(.horizontal, 14).padding(.bottom, 20)
            }
            .id(item.n)
            .onChange(of: marking) { _, on in
                if on { withAnimation(Kit.spring) { proxy.scrollTo("marks", anchor: .top) } }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 10) {
                if checking && run.byLetter(item) { verdict }
                if item.mcq { PracticeLetters(run: run, item: item, keys: keys) }
                HStack(spacing: 14) {
                    PracticeClock(run: run, item: item)
                    mainButton(fill: true)
                }
            }
            .padding(.horizontal, 14).padding(.top, 10).padding(.bottom, 8)
            .background(Kit.page)
            .overlay(alignment: .top) { Rectangle().fill(Kit.line).frame(height: 1) }
        }
    }

    // MARK: the pieces

    @ViewBuilder private var question: some View {
        if item.gone {
            ProblemNote(what: "This question is no longer in the bank.", safe: "The marks you gave it are kept.")
        } else {
            Button(action: write) { PracticePicture(run: run, item: item, root: store.folder) }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Question \(item.n + 1): tap to write on it")
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("set-clip")
            Label(item.strokes > 0 ? "Tap it to go on writing" : "Tap it to write your answer", systemImage: "pencil.and.scribble")
                .font(.nx(.footnote)).foregroundStyle(Kit.faint)
                .accessibilityHidden(true)
        }
    }

    private var verdict: some View {
        VStack(alignment: .leading, spacing: 10) {
            if run.finding(item) || !item.marked {
                LoadingNote(what: "Checking it against the markscheme")
            } else {
                PracticeVerdict(run: run, item: item)
                PracticeWhys(run: run, item: item)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func mainButton(fill: Bool) -> some View {
        let m = run.main(item)
        let words: String
        let id: String
        switch m.does {
        case .check: words = "Check it"; id = "set-check"
        case .next: words = "Next question"; id = "set-next"
        case .finish: words = "See how it went"; id = "set-next"
        }
        return Button { withAnimation(Kit.spring) { run.press(store) } } label: {
            Text(words).font(.nx(fill ? .body : .callout, .semibold)).lineLimit(1)
                .frame(maxWidth: fill ? .infinity : nil).frame(minHeight: fill ? 34 : nil)
        }
        .mainButton().tint(Theme.accent)
        .disabled(!m.can)
        .setKey(.return, keys)
        .accessibilityIdentifier(id)
    }

    @ToolbarContentBuilder private var bar: some ToolbarContent {
        ToolBarItems {
            if wide { PracticeClock(run: run, item: item) }
            if hasBooklet {
                Button { withAnimation(Kit.spring) { book.toggle() } } label: { Label("Data booklet", systemImage: book ? "book.pages.fill" : "book.pages") }
                    .setKey("d", keys)
                    .accessibilityIdentifier("set-booklet")
            }
            if wide, item.board != nil {
                Button(action: full) { Label("Full screen", systemImage: "arrow.up.left.and.arrow.down.right") }
                    .setKey("f", keys)
                    .accessibilityIdentifier("set-full")
            }
        } claude: {
            Button(action: ask) { Label(item.marked ? "Explain this" : "Give me a hint", systemImage: "sparkles") }
                .tint(Theme.claude)
                .accessibilityIdentifier("set-ask")
        } main: {
            if wide { mainButton(fill: false) }
        } more: {
            Button(action: ownPage) { Label("Open the question's own page", systemImage: "doc.text.magnifyingglass") }
                .accessibilityIdentifier("set-open-q")
            if live {
                Button(action: putAway) { Label("Put the board away", systemImage: "rectangle.on.rectangle.slash") }
                    .accessibilityIdentifier("set-live-off")
            }
            Button { Task { await run.finish(store) } } label: { Label("Finish here and see how it went", systemImage: "flag.checkered") }
                .disabled(set.left == set.items.count)
                .accessibilityIdentifier("set-finish")
        }
    }

    // MARK: what it does

    /// The question's board: where it stands on the iPad, full screen on the iPhone.
    private func write() {
        guard item.board != nil else {
            // its paper's board is still being made: made now, and opened at the paper
            if item.paper.lowercased().hasSuffix(".pdf") { store.writeOn(pdf: item.paper) }
            return
        }
        if wide { withAnimation(Kit.spring) { run.live = true } } else { full() }
    }

    private func full() {
        guard let board = item.board else { return }
        store.openBoard = .init(path: board, focus: BankQuestionView.union(item.rects), solve: true)
    }

    private func putAway() {
        run.live = false
        // the board saves as it goes; then the picture is drawn with it
        Task {
            try? await Task.sleep(for: .milliseconds(400))
            await run.open(store)
        }
    }

    private func saved(_ path: String) {
        store.boardsChanged(touched: [path])
        HandwritingIndex.shared.boardSaved(path, root: store.folder)
    }

    private func ask() {
        let words = BankAsk.words(paper: item.paper, title: item.title, q: item.number, unit: item.topics.first, marks: item.marks, marked: item.marked)
        ClaudeChatSession.open(looking: "Question bank", draft: words)
    }

    private func ownPage() {
        guard let q = item.parts.first?.q else { return }
        if let pushPage, !Device.isPhone { pushPage(.bankQuestion(run.workstreamId, item.paper, q)) } else { openQuestion = BankTarget(paper: item.paper, q: q) }
    }
}

private extension View {
    /// A plain key that presses this, while nothing else takes the keys.
    func setKey(_ k: KeyEquivalent, _ on: Bool) -> some View {
        keyboardShortcut(on ? KeyboardShortcut(k, modifiers: []) : nil)
    }
}

/// The set's questions as numbered places, each in the colour of what it got, with one step back and on at the ends.
private struct PracticePips: View {
    @Environment(NexusStore.self) private var store
    let run: PracticeRun
    let set: PracticeSet
    let item: PracticeSet.Item
    let keys: Bool

    var body: some View {
        HStack(spacing: 4) {
            step(-1, "chevron.left", "Previous question", .leftArrow)
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) { ForEach(set.items) { x in pip(x).id(x.n) } }
                        .padding(.vertical, 4).padding(.horizontal, 3)
                }
                .onAppear { proxy.scrollTo(item.n, anchor: .center) }
                .onChange(of: item.n) { _, n in withAnimation(Kit.spring) { proxy.scrollTo(n, anchor: .center) } }
            }
            step(1, "chevron.right", "Next question", .rightArrow)
        }
        .padding(.horizontal, Device.isPhone ? 4 : 12)
        .padding(.vertical, 4)
        .background(Kit.page)
    }

    private func step(_ by: Int, _ icon: String, _ name: String, _ key: KeyEquivalent) -> some View {
        Button { run.go(item.n + by, store) } label: {
            Image(systemName: icon).font(.system(size: 14, weight: .semibold)).foregroundStyle(Kit.muted)
                .frame(width: 40, height: 40).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!set.items.indices.contains(item.n + by))
        .opacity(set.items.indices.contains(item.n + by) ? 1 : 0.35)
        .setKey(key, keys)
        .accessibilityLabel(name)
        .accessibilityIdentifier(by < 0 ? "set-prev" : "set-skip")
    }

    private func pip(_ x: PracticeSet.Item) -> some View {
        let here = x.n == item.n
        return Button { run.go(x.n, store) } label: {
            PracticeDot(n: x.n + 1, state: x.state)
                .overlay { if here { Circle().stroke(Kit.ink, lineWidth: 2).padding(-3) } }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Question \(x.n + 1)")
        .accessibilityValue(x.state.words)
        .accessibilityAddTraits(here ? .isSelected : [])
        .accessibilityIdentifier("set-pip-\(x.n + 1)")
    }
}

private struct PracticeDot: View {
    let n: Int
    let state: PracticeSet.State

    var body: some View {
        Text("\(n)").font(.nx(.footnote, .semibold)).monospacedDigit()
            .foregroundStyle(state == .open ? Kit.muted : Kit.onAccent)
            .frame(width: 30, height: 30)
            .background(fill, in: Circle())
    }

    private var fill: Color {
        switch state {
        case .open: return Kit.hover
        case .right: return Theme.accent
        case .some: return Theme.soon
        case .wrong: return Theme.late
        }
    }
}

/// Which question it is, its unit and its marks.
private struct PracticeMeta: View {
    let set: PracticeSet
    let item: PracticeSet.Item

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(item.title) · \(BankRow.qName(item.number))").font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink).lineLimit(1)
            Text(facts).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(Device.isPhone ? 2 : 1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("set-meta")
    }

    private var facts: String {
        let units: [String] = item.topics.prefix(2).map { c in [c, set.unitTitle(c) ?? ""].filter { !$0.isEmpty }.joined(separator: " ") }
        return [units.joined(separator: ", "), BankView.plural(item.marks, "mark")].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// The time on this question against exam pace; it stops when the question is marked.
private struct PracticeClock: View {
    let run: PracticeRun
    let item: PracticeSet.Item

    var body: some View {
        let t = run.spent(item), pace = PracticeSets.pace(item.marks) * 60
        HStack(spacing: 3) {
            Text(PracticeSets.clock(t)).foregroundStyle(t > pace ? Theme.late : Kit.ink)
            Text("/ \(PracticeSets.clock(pace))").foregroundStyle(Kit.faint)
        }
        .font(.nx(.footnote, .medium)).monospacedDigit().fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(PracticeSets.clock(t)) on this question, exam pace is \(PracticeSets.clock(pace))")
        .accessibilityIdentifier("set-clock")
    }
}

/// The question as it is on its board when something is written there, else as it is in its paper (drawn off the main thread).
private struct PracticePicture: View {
    let run: PracticeRun
    let item: PracticeSet.Item
    let root: URL
    @State private var picture: UIImage?
    @State private var looked = false

    private var key: String { "set|\(item.paper)#\(item.key)|\(item.board ?? "")|\(item.strokes)|\(item.rects)" }

    var body: some View {
        BankPicture(image: picture, looked: looked, height: 220)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .task(id: "\(key)|\(run.drawn)") { await draw() }
    }

    private func draw() async {
        if item.strokes == 0 || item.board == nil, let from = item.from, let to = item.to, item.paper.lowercased().hasSuffix(".pdf") {
            let got = await BankPart.draw(root: root, path: item.paper, from: from, to: to)
            guard !Task.isCancelled else { return }
            picture = got
        } else if let board = item.board {
            await Task.yield()
            picture = BankClip.remembered(key) {
                let whole = BankClip.image(root: root, board: board, rects: item.rects, width: 900)
                return Device.isPhone ? whole.map { BankClip.trimSides($0) } : whole
            }
        }
        looked = true
    }
}

/// A to D, and after Check it which was right.
private struct PracticeLetters: View {
    let run: PracticeRun
    let item: PracticeSet.Item
    let keys: Bool

    var body: some View {
        HStack(spacing: 10) {
            ForEach(["A", "B", "C", "D"], id: \.self) { l in letter(l) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("set-choices")
    }

    private func letter(_ l: String) -> some View {
        let picked = run.choice[item.n] == l
        let checking = run.isChecking(item)
        let right = checking && item.marked && run.letter(item) == l
        let wrong = checking && item.marked && picked && run.letter(item) != nil && !right
        let fill: Color = right ? Theme.accent : wrong ? Theme.late : picked ? Kit.accentWash : Kit.hover
        let ink: Color = right || wrong ? Kit.onAccent : picked ? Theme.accent : Kit.ink
        return Button { withAnimation(Kit.snap) { run.pick(l, item) } } label: {
            HStack(spacing: 6) {
                Text(l).font(.nx(.title3, .semibold))
                if right { Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)) }
                if wrong { Image(systemName: "xmark").font(.system(size: 13, weight: .bold)) }
            }
            .foregroundStyle(ink)
            .frame(maxWidth: .infinity).frame(height: 50)
            .background(fill, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
            .overlay { if picked && !right && !wrong { RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous).stroke(Theme.accent, lineWidth: 1.5) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(checking)
        .setKey(KeyEquivalent(Character(l.lowercased())), keys && !checking)
        .sensoryFeedback(.selection, trigger: picked)
        .accessibilityAddTraits(picked ? .isSelected : [])
        .accessibilityValue(right ? "right" : wrong ? "wrong" : "")
        .accessibilityIdentifier("set-choice-" + l)
    }
}

/// The letter against the markscheme's.
private struct PracticeVerdict: View {
    let run: PracticeRun
    let item: PracticeSet.Item
    @State private var said = false

    var body: some View {
        let right = item.state == .right
        let letter = run.letter(item) ?? ""
        HStack(spacing: 12) {
            Image(systemName: right ? "checkmark.circle.fill" : "xmark.circle.fill")
                .font(.system(size: 24, weight: .medium)).foregroundStyle(right ? Theme.accent : Theme.late)
            VStack(alignment: .leading, spacing: 1) {
                Text(right ? "\(letter) is right" : "The answer is \(letter)").font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink)
                if !right, let mine = run.choice[item.n] { Text("You chose \(mine)").font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("set-verdict")
            Spacer(minLength: 8)
            // the letter was read off the markscheme: his word when it was read wrong
            Button("Mark it myself") { withAnimation(Kit.spring) { run.markMyself(item) } }
                .buttonStyle(KitButtonStyle(kind: .plain, small: true))
                .accessibilityIdentifier("set-mark-self")
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(right ? Kit.accentWash : Kit.lateWash, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
        .sensoryFeedback(right ? .success : .error, trigger: said)
        .onAppear { said = true }
    }
}

/// Why the parts that lost marks did, a tap each (Cram counts the reasons).
private struct PracticeWhys: View {
    let run: PracticeRun
    let item: PracticeSet.Item

    var body: some View {
        let lost = Array(item.lost.prefix(3))
        ForEach(lost) { p in
            VStack(alignment: .leading, spacing: 0) {
                if lost.count > 1 { Text(BankRow.qName(p.q)).font(.nx(.footnote, .semibold)).foregroundStyle(Kit.ink) }
                WhyPick(workstreamId: run.workstreamId, paper: item.paper, q: p.q, why: p.why)
            }
        }
    }
}

/// Each part's marks, one tap each; the keys 0 to 9 go to the first part without any.
private struct PracticeMarks: View {
    @Environment(NexusStore.self) private var store
    let run: PracticeRun
    let item: PracticeSet.Item
    let keys: Bool

    var body: some View {
        let given = run.marks(item)
        let next = item.parts.first { given[$0.q] == nil }?.q
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(heading).font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink).monospacedDigit()
                    .accessibilityIdentifier("set-marks-head")
                Spacer(minLength: 8)
                if !item.marked, item.parts.count > 1 {
                    Button("Full marks") { withAnimation(Kit.spring) { run.full(item, store) } }
                        .buttonStyle(KitButtonStyle(kind: .tone, small: true))
                        .accessibilityIdentifier("set-all-marks")
                }
            }
            ForEach(item.parts) { p in
                VStack(alignment: .leading, spacing: 6) {
                    if item.parts.count > 1 {
                        HStack(spacing: 6) {
                            Text(BankRow.qName(p.q)).font(.nx(.footnote, .semibold)).foregroundStyle(Kit.ink)
                            Text("of \(PracticeSets.num(p.of))").font(.nx(.footnote)).foregroundStyle(Kit.faint).monospacedDigit()
                        }
                    }
                    FlowRow(spacing: 6) { buttons(p, given[p.q], next: p.q == next) }
                }
            }
            PracticeWhys(run: run, item: item)
        }
        .padding(16)
        .kitSurface()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("set-marks")
    }

    private var heading: String {
        guard let got = item.got, let of = item.of else { return "How many marks?" }
        return "\(PracticeSets.num(got)) of \(PracticeSets.num(of)) marks"
    }

    private func buttons(_ p: PracticeSet.Part, _ got: Double?, next: Bool) -> some View {
        let top = max(1, Int(p.of))
        // one mark is right or wrong; more, a number each
        let all: [Int] = top == 1 ? [1, 0] : Array(0...top)
        return ForEach(all, id: \.self) { n in
            let on = got == Double(n)
            let fill: Color = !on ? Kit.hover : n == top ? Theme.accent : n == 0 ? Theme.late : Theme.soon
            Button { withAnimation(Kit.snap) { run.give(p.q, Double(n), item, store) } } label: {
                Text(top == 1 ? (n == 1 ? "Right" : "Wrong") : "\(n)")
                    .font(.nx(.callout, .semibold)).monospacedDigit()
                    .foregroundStyle(on ? Kit.onAccent : Kit.ink)
                    .padding(.horizontal, top == 1 ? 18 : 0)
                    .frame(minWidth: 44).frame(height: 44)
                    .background(fill, in: RoundedRectangle(cornerRadius: Kit.controlRadius, style: .continuous))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .setKey(KeyEquivalent(Character(String(n % 10))), keys && next && n < 10)
            .accessibilityAddTraits(on ? .isSelected : [])
            .accessibilityIdentifier("set-got-\(p.q)-\(n)")
        }
    }
}

/// The markscheme at this question, or that there is none; the whole of it one tap away.
private struct PracticeAnswer: View {
    @Environment(NexusStore.self) private var store
    let run: PracticeRun
    let item: PracticeSet.Item
    @State private var whole: BankLibrary.Spot?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch run.found[item.n] {
            case .none:
                LoadingNote(what: "Finding its markscheme")
            case .some(.nowhere):
                Text("This paper has no markscheme in your folder, so go by what you know, or ask Claude to check your working.")
                    .font(.nx(.callout)).foregroundStyle(Kit.muted)
                    .accessibilityIdentifier("set-no-ms")
            case .some(.here(let a)):
                HStack {
                    Text("Markscheme").font(.nx(.callout, .semibold)).foregroundStyle(Kit.ink)
                    Spacer(minLength: 8)
                    Button("Open all of it") { whole = .init(path: a.path, q: nil, page: a.from?.page ?? 0, y: a.from?.y ?? 0, to: nil) }
                        .buttonStyle(KitButtonStyle(kind: .plain, small: true))
                        .accessibilityIdentifier("set-open-ms")
                }
                if let from = a.from {
                    BankPart(root: store.folder, path: a.path, from: from, to: a.to ?? PracticeSet.Spot(page: from.page, y: 1), height: 160, near: true)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("The markscheme's answer to this question")
                        .accessibilityIdentifier("set-ms-part")
                } else {
                    Text("Its answer could not be found in the markscheme.").font(.nx(.callout)).foregroundStyle(Kit.muted)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sheet(isPresented: Binding(get: { whole != nil }, set: { if !$0 { whole = nil } })) {
            if let whole { MarkschemePane(root: store.folder, spot: whole, close: { self.whole = nil }) }
        }
    }
}

// MARK: how it went

private struct PracticeResult: View {
    @Environment(NexusStore.self) private var store
    let run: PracticeRun
    let set: PracticeSet
    /// another set was made: it takes this one's place
    let again: (String) -> Void
    @State private var busy = false

    var body: some View {
        let skipped = set.items.filter { !$0.marked }
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                score(skipped)
                if !set.byUnit.isEmpty { units }
                questions
            }
            .frame(maxWidth: 720)
            .padding(.horizontal, Device.isPhone ? 16 : 24).padding(.top, 16).padding(.bottom, 40)
            .frame(maxWidth: .infinity)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("set-result")
    }

    private func score(_ skipped: [PracticeSet.Item]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(PracticeSets.num(set.got)).font(.nx(size: 56, .semibold, display: true)).foregroundStyle(Kit.ink)
                Text("of \(PracticeSets.num(set.of))").font(.nx(size: 24, display: true)).foregroundStyle(Kit.muted)
            }
            .monospacedDigit()
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("set-score")
            Text(set.summary).font(.nx(.body)).foregroundStyle(Kit.muted).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("set-summary")
            FlowRow(spacing: 8) {
                let weak = set.weakest
                if !weak.isEmpty {
                    Button { more(weak) } label: { Label("Practise \(weak.joined(separator: ", "))", systemImage: "play.fill").frame(minHeight: 28) }
                        .mainButton().tint(Theme.accent).disabled(busy)
                        .accessibilityIdentifier("set-more-weak")
                }
                if weak.isEmpty {
                    Button(action: another) { Label("Another set", systemImage: "play.fill").frame(minHeight: 28) }
                        .mainButton().tint(Theme.accent).disabled(busy)
                        .accessibilityIdentifier("set-again")
                } else {
                    Button(action: another) { Label("Another set", systemImage: "arrow.clockwise").frame(minHeight: 28) }
                        .softButton().disabled(busy)
                        .accessibilityIdentifier("set-again")
                }
                if let first = skipped.first {
                    Button { run.go(first.n, store) } label: {
                        Text(skipped.count == 1 ? "Go back to the one you skipped" : "Go back to the \(skipped.count) you skipped").frame(minHeight: 28)
                    }
                    .softButton()
                    .accessibilityIdentifier("set-skipped")
                }
            }
        }
    }

    private var units: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "By unit")
            VStack(spacing: 0) {
                ForEach(set.byUnit) { u in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            if !u.code.isEmpty { Text(u.code).font(.nx(.footnote, .semibold)).foregroundStyle(Kit.muted) }
                            Text(u.title).font(.nx(.callout)).foregroundStyle(Kit.ink).lineLimit(1)
                            Spacer(minLength: 8)
                            Text("\(PracticeSets.num(u.got)) / \(PracticeSets.num(u.of))").font(.nx(.callout, .medium)).foregroundStyle(Kit.ink).monospacedDigit()
                        }
                        PractiseBar(parts: [(Theme.accent, u.got)], of: u.of).frame(height: 6)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 11)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("set-unit-" + u.code)
                }
            }
            .kitSurface()
        }
    }

    private var questions: some View {
        let missed = set.items.filter { $0.marked && $0.state != .right }.count
        return VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "Questions")
            if missed > 0 {
                Text("\(missed) lost marks and \(missed == 1 ? "comes" : "come") back in Mistakes in 3 days.").font(.nx(.footnote)).foregroundStyle(Kit.muted)
            }
            VStack(spacing: 0) {
                ForEach(set.items) { x in
                    if x.n > 0 { Rectangle().fill(Kit.line).frame(height: 1).padding(.leading, 56) }
                    row(x)
                }
            }
            .kitSurface()
        }
    }

    private func row(_ x: PracticeSet.Item) -> some View {
        Button { run.go(x.n, store) } label: {
            HStack(spacing: 12) {
                PracticeDot(n: x.n + 1, state: x.state)
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(x.title) · \(BankRow.qName(x.number))").font(.nx(.callout)).foregroundStyle(Kit.ink).lineLimit(1)
                    Text([x.topics.first ?? "", x.secs.map { PracticeSets.clock($0) } ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.nx(.caption)).foregroundStyle(Kit.faint).monospacedDigit()
                }
                Spacer(minLength: 8)
                Text(x.got.map { "\(PracticeSets.num($0)) / \(PracticeSets.num(x.of ?? 0))" } ?? "skipped")
                    .font(.nx(.callout, .medium)).foregroundStyle(x.marked ? Kit.ink : Kit.faint).monospacedDigit()
            }
            .padding(.horizontal, 14).padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("set-result-q-\(x.n + 1)")
    }

    // MARK: on from here

    private func more(_ weak: [String]) {
        let missed = set.items.filter { $0.marked && $0.state != .right }.count
        make(PracticeSets.Ask(n: max(5, missed), pick: .any, units: weak, title: "More on " + weak.joined(separator: ", ")))
    }

    private func another() { make(PracticeSets.Ask(n: max(1, set.items.count), pick: .fresh, units: set.fromUnits)) }

    private func make(_ a: PracticeSets.Ask) {
        guard !busy else { return }
        busy = true
        Task { @MainActor in
            if let made = await PracticeRun.make(store, run.workstreamId, a) { withAnimation(Kit.spring) { again(made) } }
            busy = false
        }
    }
}
