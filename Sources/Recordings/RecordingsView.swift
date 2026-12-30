import AVFoundation
import AVKit
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import NexusCore

/// The Recordings screen (redrawn Dec 28 2026, the laptop's): every recording by day in a narrow list, and the one picked as the page
/// beside it (Panes, `shape: .reading`); on an iPhone, and on an iPad with no room, the page comes over the list. With nothing picked on a
/// wide iPad the newest to review stands open. The list is the one table (DataTable, page "recordings", the laptop's views): framed, its
/// views behind View. Rows and the bar's own pieces: RecordingRow.swift.
struct RecordingsView: View {
    @Environment(NexusStore.self) private var store
    @Environment(\.horizontalSizeClass) private var across
    @Environment(\.space) private var space
    @State private var rec = RecordingService.shared
    @State private var table = TableState.of("recordings")
    /// the one picked, or asked for from elsewhere (the one box, a nexus://recording link)
    @State private var opened: Opened?
    /// `opened` was picked by the screen itself: it goes again where it would cover the list
    @State private var byItself = false
    @State private var which: RecordingLayout.Which = .all
    @State private var width: CGFloat = 0
    @State private var how: RecordingHow?
    /// Another tab or a recording's page is in front. This list stays alive behind it, and iOS quit the app when a recording's live
    /// card changed the list there ("stuck in a recursive layout loop"), so until he is back it keeps its rows and the card's height.
    @State private var away = false
    @State private var kept: [Recordings.Entry] = []
    @State private var card = CardHeight()

    /// the live card's height as last seen (a class: noting it doesn't draw the list again)
    private final class CardHeight { var seen: CGFloat = 0 }

    struct Opened: Hashable, Identifiable {
        let path: String
        var at: Double? = nil
        /// goes up with each time asked for, so the same words found twice play twice
        var turn = 0
        var id: String { path }
    }

    private var slim: Bool { Device.isPhone || across == .compact }
    /// the table look needs the width: there the page is the narrow one
    private var shape: PanesPlan.Shape { table.asTable && !slim ? .list : .reading }
    /// the list and the page stand side by side
    private var beside: Bool {
        guard !slim, width > 0 else { return false }
        if case .columns = PanesPlan.at(width, slim: false, shape: shape) { return true }
        return false
    }

    var body: some View {
        let _ = rec.version
        let all: [Recordings.Entry] = away ? kept : Recordings.list(store.folder)
        let rows: [RecordingTableRow] = all.filter { which.holds($0.meta.kind) }
            .map { RecordingTableRow(e: $0, title: shownTitle($0), working: rec.working[$0.path]) }
        columns(all, rows)
            .safeAreaInset(edge: .top, spacing: 0) {
                if slim { kinds.padding(.horizontal, space.colPad).padding(.vertical, 8).background(Kit.page) }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .navigationTitle("Recordings")
            .phoneName("Recordings", taken: 156)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { bar(rows) }
            .sheet(item: $how) { RecordingHowSheet(what: $0) }
            .task { RecordingDemo.seed(store); rec.resume(); rec.changed(); takeOpen(); settle() }
            .onChange(of: store.recordingOpen) { _, _ in takeOpen() }
            .onChange(of: beside, initial: true) { _, _ in settle() }
            .onChange(of: table.asTable) { _, _ in settle() }
            .onChange(of: rec.version) { _, _ in settle() }
            .onChange(of: store.snapshot.loadedAt) { _, _ in settle() }
    }

    private func columns(_ all: [Recordings.Entry], _ rows: [RecordingTableRow]) -> some View {
        Panes(picked: $opened, shape: shape) {
            list(all, rows)
                .onAppear { away = false }
                .onDisappear { kept = Recordings.list(store.folder); away = true }
        } side: { o in
            RecordingPage(path: o.path, startAt: o.at, beside: true, close: beside && shape == .reading ? nil : { opened = nil }) { lead in
                // joined into another: that one is picked now, or this one going from the list would pick the newest
                byItself = false
                opened = Opened(path: lead)
            }
        }
    }

    // MARK: the bar

    @ToolbarContentBuilder private func bar(_ rows: [RecordingTableRow]) -> some ToolbarContent {
        if !slim {
            ToolbarItem(placement: .principal) {
                HStack(spacing: 14) {
                    if width >= 1000 { Text("Recordings").font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink) }
                    if width >= 760 { kinds.frame(width: 340) } else { kindMenu }
                }
            }
        }
        ToolbarItem(placement: .topBarTrailing) { TableViewButton(spec: spec([]), rows: rows, slim: slim) }
        // (while one runs its card stands over the list, with Stop)
        if rec.active == nil { ToolbarItem(placement: .topBarTrailing) { RecordMenu(words: !slim) } }
        ToolbarItem(placement: .topBarTrailing) { more }
    }

    private var kinds: some View {
        Picker("Show", selection: $which) {
            ForEach(RecordingLayout.Which.allCases, id: \.self) { Text($0.name).tag($0) }
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("rec-kinds")
    }

    /// where the four don't fit: the one that shows, with the others in its menu
    private var kindMenu: some View {
        Menu {
            Picker("Show", selection: $which) { ForEach(RecordingLayout.Which.allCases, id: \.self) { Text($0.name).tag($0) } }
        } label: {
            HStack(spacing: 5) {
                Text(which == .all ? "Recordings" : which.name).font(.nx(.headline, .semibold))
                Image(systemName: "chevron.down").font(.nx(.caption2, .semibold))
            }
            .foregroundStyle(Kit.ink)
        }
        .accessibilityIdentifier("rec-kinds")
    }

    private var more: some View {
        Menu {
            // a sound from Files (a voice memo, a call recording saved there): made into a recording like one recorded here
            Button { addSound() } label: { Label("Add a sound file", systemImage: "waveform.badge.plus") }
                .accessibilityIdentifier("rec-add-sound")
            Button { how = .sound } label: { Label("What happens to the sound", systemImage: "questionmark.circle") }
                .accessibilityIdentifier("rec-how")
            // phone calls: iOS lets only the Phone app record them; its recording reaches Nexus through Notes' share sheet
            if Device.isPhone {
                Button { how = .calls } label: { Label("Bring in a phone call", systemImage: "phone") }
                    .accessibilityIdentifier("rec-calls")
            }
        } label: { Image(systemName: "ellipsis") }
            .accessibilityLabel("More")
            .accessibilityIdentifier("rec-more")
    }

    // MARK: the list

    private func list(_ all: [Recordings.Entry], _ rows: [RecordingTableRow]) -> some View {
        let q: String = table.q.trimmingCharacters(in: .whitespaces)
        let hits: [RecordingFind.Hit] = q.isEmpty ? [] : RecordingFind.hits(all.filter { which.holds($0.meta.kind) }, q, folder: store.folder)
        let spec = spec(Set(hits.map(\.entry.path)))
        let days: Bool = byDay(spec)
        return DataTable(spec, rows: rows, loaded: !all.isEmpty) {
            if rec.active != nil { live.framedRow(line: false) }
            if !q.isEmpty {
                if !hits.isEmpty {
                    Text("Said in recordings").font(.nx(.subheadline, .semibold)).foregroundStyle(Kit.ink)
                        .padding(.horizontal, space.colPad).frame(maxWidth: .infinity, minHeight: space.row - 12, alignment: .leading)
                        .framedRow(line: false)
                    ForEach(hits) { h in foundRow(h).framedRow(from: space.colPad) }
                }
            } else if all.isEmpty {
                EmptyNote(title: "Record a class or a meeting",
                          detail: "Claude turns it into a summary, tasks and dates for you to check. Nothing is filed until you accept it. What you record on your other devices comes here too.",
                          icon: "mic", tight: true)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("rec-empty")
                    .framedRow(line: false)
            }
        } lead: {
            if rec.active != nil { RecordButtons(big: false) }
        } menu: { r in
            menu(r.e, r.title)
        } row: { r in
            Button { pick(r.id) } label: { RecordingRow(row: r, day: !days, subject: name(of: r), dot: dot(of: r)) }
                .buttonStyle(.plain)
                .contextMenu { menu(r.e, r.title) }
                .accessibilityAddTraits(!slim && opened?.path == r.id ? .isSelected : [])
                .accessibilityIdentifier("rec-row-\(r.title)")
        }
    }

    /// The running recording's card, on top of the list. In a stack of its own, so it is one row whatever it shows: bare, the list was
    /// laid out again at every tick of the clock. At the height its words ask for: given the row's, a line short on the iPhone, it cut one
    /// of them to "…".
    private var live: some View {
        VStack(alignment: .leading, spacing: 0) { RecordButtons(big: false, tight: true) }
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { if !away { card.seen = $0 } }
            .frame(height: away && card.seen > 0 ? card.seen : nil, alignment: .top)
            .padding(.horizontal, space.colPad).padding(.vertical, 8)
    }

    /// the headings are the days: a row then says only its time
    private func byDay(_ spec: TableSpec<RecordingTableRow>) -> Bool {
        let g = table.look(spec).group.first
        return g?.col == "when" && g?.by == "day"
    }

    /// Said in one (its words) or in its name, its subject or its day.
    private func spec(_ said: Set<String>) -> TableSpec<RecordingTableRow> {
        typealias C = DataColumn<RecordingTableRow>
        let states = [TableOption("review", "Ready to review", mark: "green"), TableOption("working", "In progress", mark: "orange"), TableOption("filed", "Filed")]
        let newest = [TableSort("when", desc: true)]
        func only(_ s: String) -> TableFilter { TableFilter(rules: [.one(TableCondition(col: "status", op: "any", v: .list([.text(s)])))]) }
        let columns: [C] = [
            C("title", "Title", .text, width: 320) { .text($0.title) },
            C("status", "Where it stands", .choice, options: states, width: 150) { .text($0.at) },
            C("kind", "Kind", .choice, options: Recordings.Kind.allCases.map { TableOption($0.rawValue, $0.word) }, width: 110) { .text($0.e.meta.kind.rawValue) },
            C("subject", "Subject", .choice, none: "No subject", width: 170, label: { [name(of: $0)] }) { .text($0.e.meta.subject) },
            C("when", "Recorded", .date, width: 120) { $0.e.meta.startedDate.map { .text(Days.today(now: $0)) } ?? .none },
            C("length", "Minutes", .number, width: 100) { .number(($0.e.meta.duration / 60).rounded()) },
            C("device", "Recorded on", .choice, hide: true, width: 140) { .text($0.e.meta.device) },
        ]
        // (the laptop's views, by the same ids: what is saved on one shows on the other)
        let views: [TablePageView] = [
            TablePageView(id: "day", name: "By day", look: TableLook(sort: newest, group: [TableGroup("when", desc: true, by: "day")])),
            TablePageView(id: "stands", name: "By where it stands", look: TableLook(group: [TableGroup("status")])),
            TablePageView(id: "review", name: "To review", look: TableLook(filter: only("review")), empty: "Nothing waits for review."),
            TablePageView(id: "subject", name: "By subject", look: TableLook(sort: newest, group: [TableGroup("subject")])),
            TablePageView(id: "week", name: "By week", look: TableLook(sort: newest, group: [TableGroup("when", desc: true, by: "week")]))]
        return TableSpec(
            page: "recordings", one: "recording", many: "recordings",
            columns: columns, views: views,
            findPrompt: "Find what was said",
            find: { r, q in said.contains(r.id) || q.split(separator: " ").allSatisfy { "\(r.title) \(name(of: r))".localizedCaseInsensitiveContains($0) } },
            open: { pick($0.id) },
            framed: true, picked: opened?.path, lineFrom: space.colPad)
    }

    private func subject(of r: RecordingTableRow) -> Workstream? { r.e.meta.subject.flatMap { store.workstream($0) } }
    private func name(of r: RecordingTableRow) -> String { r.e.meta.subject.map { store.workstream($0)?.name ?? $0 } ?? "" }
    private func dot(of r: RecordingTableRow) -> Color? { subject(of: r).map { Theme.workstream($0.color, key: $0.id) } }

    // MARK: picking

    private func pick(_ path: String, at: Double? = nil) {
        byItself = false
        // (the one already open stays as it is: half a review isn't read again)
        if at == nil, opened?.path == path { return }
        opened = Opened(path: path, at: at, turn: at == nil ? 0 : (opened?.turn ?? 0) + 1)
    }

    /// With the page beside the list something always stands in it; where the page would cover the list, only what he picked.
    private func settle() {
        if let o = opened, !FileManager.default.fileExists(atPath: store.folder.appendingPathComponent(o.path).path) { opened = nil }
        guard beside, shape == .reading else {
            if byItself { opened = nil; byItself = false }
            return
        }
        guard opened == nil, let path = RecordingLayout.first(Recordings.list(store.folder).map { ($0.path, $0.status) }) else { return }
        byItself = true
        opened = Opened(path: path)
    }

    /// Add a sound file: UIKit's Files picker (FilePicker.swift; SwiftUI's `.fileImporter` opened empty on the iPad), a local copy in.
    private func addSound() {
        FilePicker.pick([.audio], multiple: false) { urls in
            guard let url = urls.first else { return }
            Task { if let path = await rec.importShared(url) { store.recordingOpen = path } }
        }
    }

    private func takeOpen() {
        guard let path = store.recordingOpen else { return }
        let at = store.recordingAt
        store.recordingOpen = nil
        store.recordingAt = nil
        pick(path, at: at)
    }

    /// a recording found by its words: its title, then the line where they were said, opening there
    private func foundRow(_ h: RecordingFind.Hit) -> some View {
        Button { pick(h.entry.path, at: h.at) } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(h.title).font(.nx(.body, .medium)).foregroundStyle(Kit.ink).lineLimit(1)
                Text(h.line).font(.nx(.footnote)).foregroundStyle(Kit.muted).lineLimit(2)
            }
            .padding(.horizontal, space.colPad).padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: space.row2, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { menu(h.entry, h.title, at: h.at) }
        .accessibilityIdentifier("rec-found")
    }

    /// A recording's hold menu: what its page offers without its words read first (its page's ⋯ needs them).
    @ViewBuilder
    private func menu(_ e: Recordings.Entry, _ title: String, at: Double? = nil) -> some View {
        Button { pick(e.path, at: at) } label: { Label("Open", systemImage: "arrow.up.right.square") }
            .accessibilityIdentifier("rec-menu-open")
        Button {
            store.capture = .init(workstream: nil, parent: nil, plan: nil, recording: e.path, recordingTitle: title)
        } label: { Label("Capture", systemImage: "plus.bubble") }
            .disabled(store.snapshot.readOnlyReason != nil)
            .accessibilityIdentifier("rec-menu-capture")
        if rec.working[e.path] == nil, rec.problems[e.path] != nil || e.meta.state == "failed" {
            Button { Task { await rec.process(e.path) } } label: { Label("Try again", systemImage: "arrow.clockwise") }
        }
    }

    /// Waiting for review, a recording goes by the title Claude prepared (as on the laptop); its own title is only "Meeting" or
    /// "Class" until it is accepted.
    private func shownTitle(_ e: Recordings.Entry) -> String {
        guard e.status == .review,
              let text = try? FolderAccess.read(store.folder.appendingPathComponent(e.path).appendingPathComponent(Recordings.proposalFile)),
              let v = try? JSONValue.parse(text), let p = Recordings.Proposal(json: v), !p.title.isEmpty else { return e.meta.title }
        return p.title
    }
}

/// The three ways to start: a meeting, a class (sound), a class on film. While one runs, its time and Stop.
struct RecordButtons: View {
    var big: Bool
    /// in a narrow column: pictures without words, as on the iPhone
    var tight = false
    @State private var rec = RecordingService.shared
    @Environment(\.horizontalSizeClass) private var sizeClass

    struct Item: Identifiable { let id: String; let label: String; let icon: String; let kind: Recordings.Kind; let film: Bool }
    static let items = [
        Item(id: "rec-start-meeting", label: "Meeting", icon: "mic.fill", kind: .meeting, film: false),
        Item(id: "rec-start-class", label: "Class", icon: "graduationcap.fill", kind: .lesson, film: false),
        Item(id: "rec-start-film", label: "Film a class", icon: "video.fill", kind: .lesson, film: true),
    ]

    var body: some View {
        if let a = rec.active {
            // the buttons have their words on the iPad and only their pictures on the iPhone, never wrapped
            VStack(alignment: .leading, spacing: 10) {
                running(a, words: roomy)
                // the iPhone's top line has no room for the level or "No sound for 1 min" beside the time and three buttons; both are as
                // tall, so the card keeps its height when one gives way to the other
                if !roomy { RecLevel().frame(height: 16) }
                LiveButtons(big: big)
                if a.meta.kind == .meeting && LiveHelp.shared.running {
                    LiveHelpView()
                } else if rec.listening {
                    Label("Listening for exam tips, homework and what to remember", systemImage: "ear").font(.caption).foregroundStyle(.secondary)
                        .accessibilityIdentifier("rec-listening")
                }
            }
            .padding(.vertical, big ? 8 : 2)
        } else {
            HStack(spacing: 10) {
                ForEach(Self.items) { it in
                    Button { Task { await rec.start(it.kind, film: it.film) } } label: {
                        TileLabel(title: it.label, icon: it.icon, big: big)
                    }
                    .softButton()
                    .tint(it.kind == .meeting ? .red : Theme.accent)
                    .accessibilityIdentifier(it.id)
                }
            }
            .padding(.vertical, 4)
        }
    }

    private var roomy: Bool { sizeClass == .regular && !tight }
    /// the microphone has heard nothing for a minute
    private var silent: Bool { rec.quiet >= RecordingChip.quietAfter }

    private func running(_ a: RecordingService.Active, words: Bool) -> some View {
        let dot = Circle().fill(silent ? Color.secondary : Color.red).frame(width: 10, height: 10)
        let time = Text("\(a.meta.kind.word) · \(Recordings.clock(rec.elapsed))").monospacedDigit()
            .font(big ? .title3.weight(.semibold) : .body.weight(.semibold)).lineLimit(1)
        return HStack {
            if words {
                dot
                time.fixedSize()
                RecLevel()
            } else {
                // never wider than the iPhone: the words shrink before the buttons are pushed out
                HStack { dot; time.minimumScaleFactor(0.7) }.layoutPriority(1)
            }
            Spacer(minLength: 8)
            Button { rec.notesOpen = true } label: {
                let n = rec.notes.isEmpty ? "Notes" : "Notes \(rec.notes.count)"
                if words { Label(n, systemImage: "square.and.pencil").fixedSize() } else { Image(systemName: "square.and.pencil") }
            }
            .softButton()
            .accessibilityLabel("Notes").accessibilityIdentifier("rec-notes")
            Button { rec.snap() } label: {
                if words { Label("Snap", systemImage: "camera").fixedSize() } else { Image(systemName: "camera") }
            }
            .softButton()
            .accessibilityLabel("Snap a picture")
            Button(role: .destructive) { Task { await rec.stop() } } label: {
                if words { Label("Stop", systemImage: "stop.fill").fixedSize() } else { Image(systemName: "stop.fill") }
            }
            .mainButton().tint(.red)
            .accessibilityLabel("Stop")
            .accessibilityIdentifier("rec-stop")
        }
        // a set height: left to the list row, the bordered buttons grew into tall capsules
        .frame(height: 44)
    }
}

/// One recording: play it, read it, and review what Claude prepared (or see what was filed).
struct RecordingPage: View {
    /// the recording it opened on; `moved` is where a Join into one took it (the one that plays: Dec 18 2026, CI train 18 run 6)
    let first: String
    /// where to play from when it opens (a search found the words said there)
    var startAt: Double? = nil
    /// in the Recordings screen, beside its list or over it: the bar is the list's, so the page has its own head (pushed, it has the bar)
    let beside: Bool
    /// puts it away, where it lies over the list
    let close: (() -> Void)?
    /// in the Recordings screen: a Join into one took it to another recording
    let joined: ((String) -> Void)?
    @State private var moved: String?
    private var path: String { moved ?? first }
    init(path: String, startAt: Double? = nil, beside: Bool = false, close: (() -> Void)? = nil, joined: ((String) -> Void)? = nil) {
        self.first = path; self.startAt = startAt; self.beside = beside; self.close = close; self.joined = joined
    }
    @Environment(NexusStore.self) private var store
    @Environment(CalendarStore.self) private var calendar
    @Environment(\.dismiss) private var dismiss
    @State private var rec = RecordingService.shared
    @State private var meta: Recordings.Meta?
    /// the transcript read into the line and the words (RecordingPlayer.swift); nil until it is, or when there are no words yet
    @State private var track = RecTrackData()
    /// when transcript.json last changed: the words are read again only then
    @State private var saidAt: Date?
    @State private var proposal: Recordings.Proposal?
    /// when Claude last summed it up (proposal.json's file time): "Summed up 2 h ago" (his Dec 10 ask)
    @State private var madeAt: Date?
    @State private var filed: Recordings.Filed?
    @State private var covers: ClassCoversSection.Found?
    @State private var player = RecPlayer()
    /// the tab he pressed; nil: the first
    @State private var tab: RecordingLayout.Tab?
    /// the flashcards opened out of their one line
    @State private var showCards = false
    /// the room the page has, from outside it: never from what stands in it (a layout that asks itself goes round and round)
    @State private var room = Room()
    @FocusState private var naming: Bool
    @Environment(\.detailPushed) private var pushed
    @Environment(\.space) private var space
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var dateSheet: Recordings.ProposedDate?
    @State private var bigPicture: Recordings.Picture?
    @State private var notes: [Recordings.Note] = []
    /// Waiting on others' add box, and what it says when the words have no "who:"
    @State private var addingWait = ""
    @State private var waitHint: String?
    /// the promise whose "Pick a day" calendar is open (its place in the list)
    @State private var pickingWait: Int?
    /// Claude's new notes on a filed recording (proposal-update.json) beside what was filed (proposal.json as it is on disk), and
    /// whether this device's core takes them (recordingUpdate): the read-again card (ReadAgainCard.swift)
    @State private var update: JSONValue?
    @State private var filedReading: JSONValue?
    /// counts Accepts here, so the page goes to its top after one
    @State private var accepted = 0
    @State private var canUpdate = false
    /// whether the tutor learns from it (nexus nolearn.rs, the `recording` detail's `learn`): this one, and each person in it
    @State private var learnState: JSONValue?
    /// Capture for this meeting or class (Dec 10 2026): a photo, a scan or a line, sorted by Claude and kept with its notes
    @State private var capturing: NexusStore.CaptureStart?
    /// what it is linked to (Ideas/BrainLinked.swift)
    @State private var links = LinksLoader()

    private var folder: URL { store.folder.appendingPathComponent(path) }

    private struct Room: Equatable {
        var width: CGFloat = 0
        /// room to keep the line on screen while the rest scrolls under it (not a low window, nor over the keyboard)
        var tall = true
    }

    /// title, wave and speakers stay at the top as the rest scrolls
    private var pinned: Bool { room.tall && !typeSize.isAccessibilitySize }
    private var embedded: Bool { beside && !pushed }
    private var reviewing: Bool { filed == nil && proposal != nil }
    /// what to file, as a column of its own beside the words
    private var sideWidth: CGFloat? { RecordingLayout.side(Double(room.width), reviewing: reviewing).map { CGFloat($0) } }

    private func page(_ proxy: ScrollViewProxy) -> some View {
        let least: CGFloat = Device.isPhone ? 600 : 640
        return VStack(spacing: 0) {
            if let m = meta {
                if pinned {
                    top(m, proxy)
                        .padding(.horizontal, space.colPad).padding(.top, 8).padding(.bottom, 6)
                    Kit.line.frame(height: 1)
                }
                HStack(spacing: 0) {
                    main(m, proxy)
                    if let w = sideWidth {
                        Kit.line.frame(width: 1)
                        side.frame(width: w)
                    }
                }
            } else {
                Text("This recording can't be read.").foregroundStyle(Kit.muted).padding(space.colPad)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .background(Kit.page)
        // accepted from far down the review: the page starts at what was filed, not somewhere in the transcript
        .onChange(of: accepted) {
            tab = .file
            // (once the list has its new rows)
            DispatchQueue.main.async { proxy.scrollTo(pinned ? "rec-short" : "rec-top", anchor: .top) }
        }
        .onGeometryChange(for: Room.self) { Room(width: $0.size.width, tall: $0.size.height >= least) } action: { now in
            // (the title is in the part that stays: letting go of that as the keyboard comes would take the title from under him)
            room = naming ? Room(width: now.width, tall: room.tall) : now
        }
    }

    // MARK: the page's columns

    private func main(_ m: Recordings.Meta, _ proxy: ScrollViewProxy) -> some View {
        let all: [RecTabs.Item] = tabs(m)
        let on: RecordingLayout.Tab? = RecordingLayout.open(all.map(\.tab), picked: tab)
        return VStack(spacing: 0) {
            if pinned, let on, all.count > 1 { RecTabs(all: all, on: on) { tab = $0 }.padding(.horizontal, space.colPad) }
            RecRows {
                if !pinned { SwiftUI.Section { top(m, proxy).padding(.horizontal, space.colPad).bareRow().id("rec-top") } }
                film(m)
                working(m)
                // (with nothing to file yet there is no tab for it)
                if proposal == nil { sameMeeting(m) }
                if !pinned, let on, all.count > 1 {
                    SwiftUI.Section { RecTabs(all: all, on: on) { tab = $0 }.padding(.horizontal, space.colPad).bareRow() }
                }
                if let on { shown(on, m) }
            }
            .modifier(RecFollow(player: player, on: on == .said) { i in follow(i, proxy) })
            if reviewing, sideWidth == nil, let p = proposal { acceptBar(p, narrow: room.width < 560).ownFoot() }
        }
    }

    @ViewBuilder
    private var side: some View {
        if let p = proposal {
            VStack(spacing: 0) {
                RecRows { toFile(p) }
                acceptBar(p, narrow: true).ownFoot()
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("rec-side")
        }
    }

    @ViewBuilder
    private func toFile(_ p: Recordings.Proposal) -> some View {
        summarySection(p)
        fileSection(p)
        if let m = meta { sameMeeting(m) }
    }

    @ViewBuilder
    private func film(_ m: Recordings.Meta) -> some View {
        if let v = m.video, let av = player.av, FileManager.default.fileExists(atPath: folder.appendingPathComponent(v).path) {
            Section { VideoPlayer(player: av).frame(height: 220).listRowInsets(EdgeInsets()) }
        }
    }

    @ViewBuilder
    private func sameMeeting(_ m: Recordings.Meta) -> some View {
        if rec.working[path] == nil, m.state != "recording" {
            SameMeetingSection(path: path, meta: m, follow: { lead in
                if let joined { player.close(); joined(lead); return }
                moved = lead; meta = nil; track = RecTrackData(); saidAt = nil; proposal = nil; filed = nil; player.close(); load()
            }) { load() }
        }
    }

    /// what it says in short and what was filed; new notes on it come first
    @ViewBuilder
    private func inShort(_ p: Recordings.Proposal, _ f: Recordings.Filed) -> some View {
        if let u = update, let o = filedReading {
            ReadAgainSection(path: path, old: o, new: u, can: canUpdate) { load() }
                .id(u.pretty)
        }
        filedSection(p, f)
        if let m = meta { sameMeeting(m) }
    }

    /// the paragraph that plays, a third of the way down the list
    private func follow(_ i: Int, _ proxy: ScrollViewProxy) {
        withAnimation(still ? nil : .easeInOut(duration: 0.35)) { proxy.scrollTo("para-\(i)", anchor: UnitPoint(x: 0.5, y: 0.3)) }
    }

    @ViewBuilder
    private var barred: some View {
        if embedded { ScrollViewReader { proxy in page(proxy) } } else { alone }
    }

    /// Capture, for this meeting or class
    private var captureButton: some View {
        Button {
            capturing = .init(workstream: nil, parent: nil, plan: nil, recording: path, recordingTitle: meta?.title ?? "Recording")
        } label: { Label("Capture", systemImage: "plus.bubble") }
            .accessibilityIdentifier("rec-capture")
    }

    /// a page of its own: its name and its buttons in the bar
    private var alone: some View {
        ScrollViewReader { proxy in page(proxy) }
        .navigationTitle(shownTitle)
        .navigationBarTitleDisplayMode(.inline)
        // (it stands on the page, where he can write another; an iPhone's bar would cut it short and say it a second time)
        .modifier(NameOnPage())
        .toolbar {
            ToolbarItem(placement: .primaryAction) { captureButton }
            if learnState?["people"]?.array != nil {
                ToolbarItem(placement: .secondaryAction) { learnMenu }
            }
        }
    }

    /// Claude's title while it waits for review ("Meeting" is only what it was before)
    private var shownTitle: String {
        if reviewing, let t = proposal?.title, !t.isEmpty { return t }
        return meta?.title ?? "Recording"
    }

    /// beside the list: the same buttons at the title's right, and Close where the page lies over it
    private var headButtons: some View {
        HStack(spacing: 0) {
            captureButton.labelStyle(.iconOnly).buttonStyle(.plain).frame(width: 44, height: 44).contentShape(Rectangle())
            if learnState?["people"]?.array != nil {
                learnMenu.labelStyle(.iconOnly).frame(width: 44, height: 44)
            }
            if let close {
                Button(action: close) { Image(systemName: "xmark").frame(width: 44, height: 44).contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityLabel("Close")
                    .accessibilityIdentifier("rec-close")
            }
        }
        .font(.nx(.subheadline, .medium)).foregroundStyle(Kit.muted).tint(Kit.muted)
        .padding(.trailing, -10)
    }

    @ViewBuilder
    private var learnMenu: some View {
        if let l = learnState, let people = l["people"]?.array {
            Menu {
                Section("The tutor learns from it") {
                    let mine = l["recording"]?.bool ?? true
                    Button { flipLearn([("path", .string(path)), ("learn", .bool(!mine))], back: [("path", .string(path)), ("learn", .bool(mine))]) } label: {
                        Label("Don't learn from this recording", systemImage: mine ? "lock.open" : "checkmark")
                    }
                    .accessibilityIdentifier("rec-mi-nolearn")
                    ForEach(Array(people.enumerated()), id: \.offset) { i, p in
                        let who = p["name"]?.string ?? ""
                        let never = p["never"]?.bool ?? false
                        Button { flipLearn([("person", .string(who)), ("learn", .bool(never))], back: [("person", .string(who)), ("learn", .bool(!never))]) } label: {
                            Label("Never learn from \(who)", systemImage: never ? "checkmark" : "person.2")
                        }
                        .accessibilityIdentifier("rec-mi-nolearn-p\(i)")
                    }
                }
            } label: { Label("The tutor learns from it", systemImage: l["on"]?.bool == false ? "lock" : "graduationcap") }
                .accessibilityIdentifier("rec-learn-menu")
        }
    }

    private var tasked: some View {
        barred
        .task(id: "learn|\(path)|\(links.round)") {
            await loadLearn()
            await links.load([("path", .string(path))], folder: store.folder)
        }
        .onAppear { load(); if let at = startAt { seek(at) } }
        .task(id: "\(path)|\(meta?.kind == .lesson)") {
            guard meta?.kind == .lesson else { return }
            covers = await ClassCoversSection.load(path: path, folder: store.folder)
        }
        .onChange(of: rec.version) { _, _ in load() }
        // a snip the laptop put in while this page is open comes with sync
        .onChange(of: store.snapshot.loadedAt) { _, _ in
            if let m = rec.readMeta(path), m.pictures != meta?.pictures { meta = m }
        }
        .task(id: path) {
            let folder = store.folder
            canUpdate = await Task.detached(priority: .utility) { SharedBackend.shared.knows("recordingUpdate", folder: folder) }.value
        }
        .onDisappear { player.pause() }
        .task(id: readKey) { await readWords() }
    }

    var body: some View {
        tasked
        // the one Capture box, kept with this meeting (its own sheet: this page can be in a sheet itself)
        .sheet(item: $capturing, onDismiss: { load() }) { start in CaptureSheet(start: start) }
        .sheet(item: dateItem) { item in heardDate(item) }
        .sheet(item: pictureItem) { item in bigPicturePage(item) }
    }

    private var dateItem: Binding<DateItem?> {
        Binding<DateItem?>(get: { dateSheet.map { DateItem(d: $0) } }, set: { dateSheet = $0?.d })
    }
    private var pictureItem: Binding<PicItem?> {
        Binding<PicItem?>(get: { bigPicture.map { PicItem(p: $0) } }, set: { bigPicture = $0?.p })
    }

    private func heardDate(_ item: DateItem) -> some View {
        HeardDateSheet(store: calendar.ek, date: item.d, calendar: calendar.newEventCalendar) { dateSheet = nil; calendar.reloadCalendars() }
            .ignoresSafeArea()
    }

    private func bigPicturePage(_ item: PicItem) -> some View {
        NavigationStack {
            ScrollView([.horizontal, .vertical]) {
                if let img = UIImage(contentsOfFile: folder.appendingPathComponent(item.p.file).path) { Image(uiImage: img).resizable().scaledToFit() }
            }
            .navigationTitle(Recordings.clock(item.p.at))
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { bigPicture = nil } }
                ToolbarItem(placement: .bottomBar) { Button("Play from here") { bigPicture = nil; seek(item.p.at) } }
            }
        }
    }

    struct DateItem: Identifiable { let d: Recordings.ProposedDate; var id: String { d.what + d.date } }
    struct PicItem: Identifiable { let p: Recordings.Picture; var id: String { p.file } }

    // MARK: parts

    /// what it is, then the recording as one line (RecordingLine.swift), which plays it
    private func top(_ m: Recordings.Meta, _ proxy: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                heading(m).frame(maxWidth: .infinity, alignment: .leading)
                if embedded { headButtons }
            }
            RecordingLine(track: line(m), marks: marks(m), player: player, tint: tint(m), small: Device.isPhone && pinned, stays: pinned, quiet: quiet(m), folder: folder,
                          openPicture: { f in bigPicture = m.pictures.first { $0.file == f } ?? .init(file: f, at: m.pins.first { $0.picture == f }?.at ?? 0) },
                          inWords: track.lines.isEmpty ? nil : { at in show(at, proxy) },
                          pin: m.state == "recording" ? nil : { at, kind in pin(kind, at) })
        }
    }

    private func heading(_ m: Recordings.Meta) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if filed == nil, proposal != nil {
                TextField("Title", text: Binding(get: { proposal?.title ?? "" }, set: { proposal?.title = $0 }), axis: .vertical)
                    .font(.nx(.title2, .semibold)).foregroundStyle(Kit.ink)
                    .lineLimit(Device.isPhone && pinned ? 1...2 : 1...3)
                    .focused($naming)
                    .accessibilityIdentifier("rec-title")
            } else {
                Text(m.title).font(.nx(.title2, .semibold)).foregroundStyle(Kit.ink).lineLimit(Device.isPhone && pinned ? 2 : nil)
            }
            facts(m)
        }
        .padding(.top, 4)
    }

    /// its subject, what it is, when, how long, and where it was recorded
    private func facts(_ m: Recordings.Meta) -> some View {
        let w: Workstream? = workstream(m)
        let kind: String? = m.title != m.kind.word || m.video != nil ? m.kind.word + (m.video != nil ? " (filmed)" : "") : nil
        let from: String? = m.device.isEmpty ? nil : "recorded on \(m.device)"
        let parts: [String?] = [w?.name, kind, m.startedDate.map { RecordingWhen.nice($0) }, Recordings.length(m.duration), from]
        return HStack(alignment: .firstTextBaseline, spacing: 7) {
            if w != nil { Circle().fill(tint(m)).frame(width: 8, height: 8).alignmentGuide(.firstTextBaseline) { $0[.bottom] } }
            Text(parts.compactMap { $0 }.joined(separator: " · ")).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                .accessibilityIdentifier("rec-facts")
        }
    }

    /// the words read, or (none yet) the length alone
    private func line(_ m: Recordings.Meta) -> RecTrackData {
        if !track.wide.isEmpty { return track }
        var t = RecTrackData()
        t.total = RecordingTrack.length(m.duration, [], marks: times(m, proposal))
        t.wide = RecordingTrack.bars([], total: t.total)
        t.narrow = RecordingTrack.bars([], total: t.total, count: 84)
        return t
    }

    /// every time something on the page has (a pin never falls off the line's end)
    private func times(_ m: Recordings.Meta, _ p: Recordings.Proposal?) -> [Double] {
        var out: [Double] = m.pictures.map(\.at) + m.pins.map(\.at)
        guard let p else { return out }
        out += p.tasks.compactMap(\.at) + p.waiting.compactMap(\.at)
        out += p.dates.compactMap(\.at) + p.moments.map(\.at)
        return out
    }

    private func marks(_ m: Recordings.Meta) -> [RecordingTrack.Mark] {
        RecordingTrack.marks(proposal, moments: RecordingTrack.moments(m.pins, proposal?.moments ?? []), pictures: m.pictures, heard: track.heard,
                             day: { Days.label($0) })
    }

    private func workstream(_ m: Recordings.Meta) -> Workstream? {
        store.workstream(filed?.subject ?? proposal?.subject ?? m.subject)
    }

    private func tint(_ m: Recordings.Meta) -> Color {
        guard let w = workstream(m) else { return Theme.accent }
        return Theme.workstream(w.color, key: w.id)
    }

    private func quiet(_ m: Recordings.Meta) -> String {
        if m.state == "recording" || m.state == "transcribing" { return "The sound comes when it is done" }
        return track.lines.isEmpty && !m.pictures.isEmpty ? "Pictures only" : "No sound kept"
    }

    /// the words at a time: the Transcript, scrolled to them
    private func show(_ at: Double, _ proxy: ScrollViewProxy) {
        guard let i = RecordingTrack.said(at: at, starts: track.starts) ?? track.lines.first?.i else { return }
        tab = .said
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { withAnimation { proxy.scrollTo("para-\(i)", anchor: .center) } }
    }

    // MARK: being worked on

    @ViewBuilder
    private func working(_ m: Recordings.Meta) -> some View {
        if let why = rec.working[path] == nil ? rec.problems[path] ?? (m.state == "failed" ? m.problem : nil) : nil {
            Section {
                ProblemNote(what: why, safe: "The recording itself is kept.", action: { Task { await rec.process(path); load() } }).bareRow()
            }
        } else if rec.working[path] != nil || (filed == nil && proposal == nil && m.state != "failed") {
            Section {
                RecSteps(state: m.state, said: !track.lines.isEmpty, now: rec.working[path], here: m.device == Device.name || rec.working[path] != nil, device: m.device)
            }
        }
    }

    private var subjectBinding: Binding<String> {
        Binding(get: { proposal?.subject ?? "" }, set: { proposal?.subject = $0.isEmpty ? nil : $0 })
    }

    private var subjects: [Workstream] {
        store.snapshot.workstreams.values.filter { !$0.parked && !$0.finished }.sorted { $0.name < $1.name }
    }

    /// what it was about, and when Claude said so
    @ViewBuilder
    private func short(_ p: Recordings.Proposal) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(LocalizedStringKey(p.summary)).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("rec-summary")
            if !p.people.isEmpty { Text("With " + p.people.joined(separator: ", ")).font(.nx(.footnote)).foregroundStyle(Kit.muted) }
            if let at = madeAt { MadeAgo(at: at, verb: "Summed up").font(.nx(.footnote)).foregroundStyle(Kit.muted) }
        }
        .frame(maxWidth: 680, alignment: .leading)
        .padding(.vertical, 4)
        .id("rec-short")
    }

    private func summarySection(_ p: Recordings.Proposal) -> some View { Section { short(p) } }

    // MARK: one list of what to file

    private var filesUnder: some View {
        Picker("Files under", selection: subjectBinding) {
            Text("Inbox").tag("")
            ForEach(subjects) { w in Text(w.name).tag(w.id) }
        }
    }

    /// Everything Accept files, in one list: what was decided, the tasks, what others promised, the dates, a class's notes, page and
    /// cards. A tick says whether it goes; its facts sit under its words, and the time plays from there.
    private func fileSection(_ p: Recordings.Proposal) -> some View {
        Section {
            HStack(spacing: 6) {
                Text("To file").font(.nx(.headline, .semibold)).foregroundStyle(Kit.ink).accessibilityAddTraits(.isHeader)
                Text("under").foregroundStyle(Kit.muted)
                if Device.isPhone {
                    // (a menu picker breaks a long name over lines, "Ap-plications": this one stays on one)
                    Menu { filesUnder } label: {
                        HStack(spacing: 5) {
                            Text(subjects.first { $0.id == subjectBinding.wrappedValue }?.name ?? "Inbox").lineLimit(1).minimumScaleFactor(0.8)
                            Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .semibold))
                        }
                        .foregroundStyle(Theme.accent)
                        .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .layoutPriority(1)
                    .accessibilityLabel("Files under, \(subjects.first { $0.id == subjectBinding.wrappedValue }?.name ?? "Inbox")")
                    .accessibilityIdentifier("rec-subject")
                } else {
                    filesUnder
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .layoutPriority(1) // (or the space beside it takes half, and the place's name breaks)
                        .accessibilityIdentifier("rec-subject")
                }
                Spacer(minLength: 0)
            }
            .listRowSeparator(.hidden)
            decisionRows(p.decisions)
            ForEach(p.tasks.indices, id: \.self) { i in taskRow(i, p.tasks[i]) }
            if !p.waiting.isEmpty || p.classNotes == nil { waitRows(p.waiting) }
            ForEach(p.dates.indices, id: \.self) { i in dateRow(p.dates[i]) }
            if let c = p.classNotes, let w = store.workstream(p.subject), w.kind != "inbox" { classRows(p, c, w) }
            Button {
                try? FileManager.default.removeItem(at: folder.appendingPathComponent(Recordings.proposalFile))
                proposal = nil
                Task { await rec.process(path); load() }
            } label: { Label("Ask Claude again", systemImage: "arrow.clockwise").font(.nx(.subheadline)) }
                .accessibilityIdentifier("rec-again")
        } footer: {
            Text("Accept writes the summary beside the recording and adds what is ticked. Undo on the bar takes it back. Nothing goes into your calendar unless you add it here.")
        }
    }

    /// Accept, always in reach.
    private func acceptBar(_ p: Recordings.Proposal, narrow: Bool) -> some View {
        let blank = p.title.trimmingCharacters(in: .whitespaces).isEmpty
        let w = store.workstream(p.subject)
        return VStack(spacing: 6) {
            Button { accept() } label: {
                Label(RecordingTrack.acceptWords(p, subject: w != nil && w?.kind != "inbox"), systemImage: "checkmark")
                    .font(.nx(.body, .semibold)).multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, minHeight: 30)
            }
            .mainButton()
            .disabled(blank)
            .accessibilityIdentifier("rec-accept")
            Label("Claude prepared this. Nothing is filed until you accept.", systemImage: "sparkles")
                .font(.nx(.caption)).foregroundStyle(Theme.claude)
        }
        .padding(.horizontal, narrow ? space.colPad : 64).padding(.vertical, 10) // (the iPad's Ask Claude button floats in the corner)
        .frame(maxWidth: 860).frame(maxWidth: .infinity)
        .background { Kit.page.ignoresSafeArea(edges: .bottom) }
        .overlay(alignment: .top) { Rectangle().fill(Kit.line).frame(height: 1) }
    }

    /// When it was said: press to play from there (its words alone where there is no sound).
    @ViewBuilder
    private func atButton(_ at: Double) -> some View {
        let clock = Recordings.clock(at)
        if player.has {
            Button { player.seek(at) } label: {
                HStack(spacing: 4) { Image(systemName: "play.fill").font(.system(size: 9)); Text(clock).monospacedDigit() }
                    .font(.nx(.footnote)).foregroundStyle(Kit.muted)
                    .frame(minWidth: 52, minHeight: 44, alignment: .trailing).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Play from \(clock)")
            .accessibilityIdentifier("rec-at")
        } else {
            Text(clock).font(.nx(.footnote)).monospacedDigit().foregroundStyle(Kit.muted).frame(minHeight: 44)
        }
    }

    private func tick(_ on: Bool, _ name: String, id: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Image(systemName: on ? "checkmark.circle.fill" : "circle")
                .font(.title3).foregroundStyle(on ? Theme.accent : Kit.faint)
                .frame(width: 32, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityValue(on ? "1" : "0")
        .accessibilityIdentifier(id)
    }

    /// A line of the list: its tick or sign, its words with the facts under them, and when it was said.
    private func fileRow<Lead: View, Words: View>(at: Double?, @ViewBuilder lead: () -> Lead, @ViewBuilder words: () -> Words) -> some View {
        HStack(alignment: .center, spacing: 10) {
            lead()
            VStack(alignment: .leading, spacing: 2) { words() }.frame(maxWidth: .infinity, alignment: .leading)
            if let at { atButton(at) }
        }
        .accessibilityElement(children: .contain)
    }

    private func sign(_ icon: String, _ c: Color) -> some View {
        Image(systemName: icon).font(.system(size: 15, weight: .medium)).foregroundStyle(c).frame(width: 32, height: 44).accessibilityHidden(true)
    }

    private func decisionRows(_ list: [String]) -> some View {
        ForEach(list, id: \.self) { d in
            fileRow(at: track.heard[d]) { sign("flag", Kit.muted) } words: { Text(d).fixedSize(horizontal: false, vertical: true) }
        }
    }

    private func taskRow(_ i: Int, _ t: Recordings.ProposedTask) -> some View {
        fileRow(at: t.at) {
            tick(t.take, "Add the task \(t.title)", id: "rec-task-take-\(i)") { if let p = proposal, i < p.tasks.count { proposal?.tasks[i].take.toggle() } }
        } words: {
            Text(t.title).foregroundStyle(t.take ? Kit.ink : Kit.muted).strikethrough(!t.take)
            if let d = t.due { Text("Due " + Days.label(d)).font(.nx(.caption)).foregroundStyle(Kit.muted) }
        }
    }

    private func dateRow(_ d: Recordings.ProposedDate) -> some View {
        fileRow(at: d.at ?? track.heard[d.what]) { sign("calendar", Theme.soon) } words: {
            Text(d.what)
            Text(Days.label(d.date) + (d.time.map { ", \($0)" } ?? "")).font(.nx(.caption)).foregroundStyle(Kit.muted)
            if calendar.canRead {
                Button("Add to calendar") { dateSheet = d }.softButton().font(.nx(.caption))
            }
        }
    }

    /// A class's three lines: the teaching notes, its page in the notebook, and its flashcards (opened to pick among them).
    @ViewBuilder
    private func classRows(_ p: Recordings.Proposal, _ c: Recordings.ClassNotes, _ w: Workstream) -> some View {
        if !c.teaching.isEmpty {
            fileRow(at: nil) { tick(p.takeTeaching, "Add to \(w.name)'s teaching notes", id: "rec-take-teaching") { proposal?.takeTeaching.toggle() } } words: {
                Text("Add to \(w.name)'s teaching notes")
                Text("The tutor reads them").font(.nx(.caption)).foregroundStyle(Kit.muted)
            }
        }
        fileRow(at: nil) { tick(p.takeBoard, "Put it on a page in \(w.name)", id: "rec-take-board") { proposal?.takeBoard.toggle() } } words: {
            Text("Put it on a page in \(w.name)")
            Text("The notes, the pictures and the transcript").font(.nx(.caption)).foregroundStyle(Kit.muted)
        }
        if !c.cards.isEmpty { cardRows(c, w) }
    }

    @ViewBuilder
    private func cardRows(_ c: Recordings.ClassNotes, _ w: Workstream) -> some View {
        let n = c.cards.filter(\.take).count
        HStack(spacing: 10) {
            tick(n > 0, "Add the flashcards", id: "rec-take-cards") {
                guard var k = proposal?.classNotes else { return }
                for i in k.cards.indices { k.cards[i].take = n == 0 }
                proposal?.classNotes = k
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(n == c.cards.count || n == 0 ? "\(c.cards.count) flashcard\(c.cards.count == 1 ? "" : "s")" : "\(n) of \(c.cards.count) flashcards")
                Text("Into \(w.name)'s “From classes” deck").font(.nx(.caption)).foregroundStyle(Kit.muted)
            }
            Spacer(minLength: 0)
            Button(showCards ? "Hide" : "See them") { showCards.toggle() }
                .font(.nx(.subheadline, .semibold)).foregroundStyle(Theme.accent).buttonStyle(.plain)
                .frame(minWidth: 52, minHeight: 44, alignment: .trailing)
                .accessibilityIdentifier("rec-cards-see")
        }
        .accessibilityElement(children: .contain)
        if showCards {
            ForEach(c.cards.indices, id: \.self) { i in
                Toggle(isOn: Binding(get: { cardTaken(i) }, set: { proposal?.classNotes?.cards[i].take = $0 })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(written: c.cards[i].front, links: false)
                        Text(written: c.cards[i].back, links: false).font(.nx(.caption)).foregroundStyle(Kit.muted)
                    }
                }
                .padding(.leading, 42)
                .accessibilityIdentifier("rec-card")
            }
        }
    }

    private func cardTaken(_ i: Int) -> Bool {
        guard let cards = proposal?.classNotes?.cards, i < cards.count else { return false }
        return cards[i].take
    }

    @ViewBuilder
    private func filedSection(_ p: Recordings.Proposal, _ f: Recordings.Filed) -> some View {
        Section {
            short(p)
            Label("Filed under \(store.workstream(f.subject)?.name ?? "the Inbox")", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.accent)
                .accessibilityIdentifier("rec-filed")
            decisionRows(p.decisions)
        }
        if !f.tasks.isEmpty {
            Section("Tasks added") {
                ForEach(f.tasks.map { $0.id }, id: \.self) { id in
                    if let task = store.task(id) {
                        TaskRow(task: task, showWorkstream: true, compact: true)
                    }
                }
            }
        }
        classFiledSection(f)
        if !p.dates.isEmpty {
            Section { ForEach(p.dates.indices, id: \.self) { i in dateRow(p.dates[i]) } } header: { Text("Dates heard") } footer: {
                Text("Nothing goes into your calendar unless you add it here.")
            }
        }
    }

    /// Waiting on others (the laptop's review, Dec 7; named so in round 5): what others promised, unticked; tick one to file it on
    /// Accept as a task waiting on them. Who can be changed, when they said they'd do it by picked ("Pick a day"), a row swiped
    /// away, and one typed as "Ms K: send the outline fri" is added ticked.
    @ViewBuilder
    private func waitRows(_ waits: [Recordings.ProposedWaiting]) -> some View {
            Text("Waiting on others").font(.nx(.footnote, .semibold)).foregroundStyle(Kit.muted).padding(.top, 6)
            ForEach(waits.indices, id: \.self) { i in
                waitRow(i, waits[i])
            }
            .onDelete { offsets in
                guard var p = proposal else { return }
                p.waiting.remove(atOffsets: offsets)
                proposal = p
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Image(systemName: "plus").foregroundStyle(.secondary)
                    TextField("Add one: “Ms K: send the outline fri”", text: $addingWait)
                        .submitLabel(.done)
                        .onSubmit { addWait() }
                        .accessibilityIdentifier("rec-wait-add")
                }
                if let h = waitHint { Text(h).font(.caption).foregroundStyle(Theme.late) }
            }
    }

    private func waitRow(_ i: Int, _ w: Recordings.ProposedWaiting) -> some View {
        fileRow(at: w.at) {
            tick(w.take, "Wait on \(w.who) for this", id: "rec-wait-take-\(i)") { toggleWait(i) }
        } words: {
            TextField("Who", text: whoBinding(i))
                .font(.nx(.subheadline, .semibold))
                .accessibilityIdentifier("rec-wait-who-\(i)")
            Text(w.title).foregroundStyle(w.take ? Kit.ink : Kit.muted)
            waitDue(i, w)
        }
    }

    /// When they said they'd do it by: the day (changed in a compact calendar, or taken away), or "Pick a day" when none was said,
    /// as the laptop's review row has it.
    @ViewBuilder
    private func waitDue(_ i: Int, _ w: Recordings.ProposedWaiting) -> some View {
        if let d = w.due {
            HStack(spacing: 6) {
                Text("by").font(.caption).foregroundStyle(.secondary)
                DatePicker("When they said they'd do it by", selection: waitDay(i, fallback: d), displayedComponents: .date)
                    .labelsHidden()
                    .accessibilityIdentifier("rec-wait-due-\(i)")
                Button { setWaitDue(i, nil) } label: {
                    Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("No day")
            }
        } else {
            Button { pickingWait = pickingWait == i ? nil : i } label: {
                Label("Pick a day", systemImage: "calendar").font(.caption)
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("rec-wait-pick-\(i)")
            if pickingWait == i {
                DatePicker("When they said they'd do it by", selection: waitDay(i, fallback: store.today), displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                    .frame(maxWidth: 340)
            }
        }
    }

    private func waitDay(_ i: Int, fallback: String) -> Binding<Date> {
        Binding(get: {
            let list: [Recordings.ProposedWaiting] = proposal?.waiting ?? []
            let day: String = i < list.count ? (list[i].due ?? fallback) : fallback
            return Days.date(day) ?? Date()
        }, set: { (d: Date) in
            setWaitDue(i, Days.iso(d))
            pickingWait = nil
        })
    }

    private func setWaitDue(_ i: Int, _ day: String?) {
        guard var p = proposal, i < p.waiting.count else { return }
        p.waiting[i].due = day
        proposal = p
    }

    private func whoBinding(_ i: Int) -> Binding<String> {
        Binding(get: {
            let list: [Recordings.ProposedWaiting] = proposal?.waiting ?? []
            return i < list.count ? list[i].who : ""
        }, set: { v in
            guard var p = proposal, i < p.waiting.count else { return }
            let who = v.trimmingCharacters(in: .whitespaces)
            if who.isEmpty { return }
            p.waiting[i].who = who
            proposal = p
        })
    }

    private func toggleWait(_ i: Int) {
        guard var p = proposal, i < p.waiting.count else { return }
        p.waiting[i].take.toggle()
        proposal = p
    }

    /// "Ms K: send the outline fri": who before the colon, the rest read as the capture box reads it (its day is when they said)
    private func addWait() {
        let text = addingWait.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { waitHint = nil; return }
        let today = store.today
        let got = Recordings.typedWaiting(text) { rest in
            let x = CaptureParse.parseLine(rest, in: nil, today: today)
            let plan: String? = x.facts.plan.first.map { String($0.prefix(10)) }
            return (title: x.title, due: x.facts.due ?? plan)
        }
        guard let w = got, var p = proposal else {
            waitHint = "Say who first: “Ms K: send the outline fri”"
            return
        }
        p.waiting.append(w)
        proposal = p
        addingWait = ""
        waitHint = nil
    }

    // MARK: the rest, one at a time

    private func tabs(_ m: Recordings.Meta) -> [RecTabs.Item] {
        let words = !track.lines.isEmpty
        let written: Int = notes.count + m.boards.count
        let pins: Int = RecordingTrack.moments(m.pins, proposal?.moments ?? []).count
        let has = RecordingLayout.Has(file: proposal != nil, said: words, taught: proposal?.classNotes != nil || (m.kind == .lesson && words),
                                      notes: written > 0, moments: pins + m.pictures.count > 0, linked: !links.groups(skip: []).isEmpty)
        return RecordingLayout.tabs(has, beside: sideWidth != nil).map { t in
            switch t {
            case .file: return .init(tab: t, name: filed == nil ? "To file" : "In short")
            case .said: return .init(tab: t, name: "What was said")
            case .taught: return .init(tab: t, name: "What was taught")
            case .notes: return .init(tab: t, name: "Notes", n: written)
            case .moments: return .init(tab: t, name: pins > 0 ? "Moments" : "Pictures", n: pins + m.pictures.count)
            case .linked: return .init(tab: t, name: "Linked")
            }
        }
    }

    @ViewBuilder
    private func shown(_ on: RecordingLayout.Tab, _ m: Recordings.Meta) -> some View {
        switch on {
        case .file:
            if let p = proposal { if let f = filed { inShort(p, f) } else { toFile(p) } }
        case .said: transcriptSection
        case .taught:
            if let c = proposal?.classNotes { classSection(c) }
            if m.kind == .lesson, !track.lines.isEmpty { ClassCoversSection(path: path, found: $covers) }
            // the Learn lesson and the unit's bank questions this class matches (ClassStudy.swift)
            if proposal?.classNotes != nil { ClassStudySection(path: path, key: filed == nil ? "" : "filed") }
        case .notes: writtenSection(m)
        case .moments:
            if !m.pins.isEmpty || !(proposal?.moments.isEmpty ?? true) { momentsSection(m) }
            if !m.pictures.isEmpty { picturesSection(m) }
        case .linked:
            Section { LinkedRows(title: nil, from: links).padding(.vertical, 4) }
        }
    }

    @ViewBuilder
    private func classSection(_ c: Recordings.ClassNotes) -> some View {
        Section("What was taught" + (c.unit.map { " · \($0)" } ?? "")) {
            Text(LocalizedStringKey(c.taught)).fixedSize(horizontal: false, vertical: true)
            ForEach(c.examples, id: \.self) { e in Label(e, systemImage: "pencil.and.list.clipboard") }
        }
        if !c.teaching.isEmpty {
            Section {
                Text(LocalizedStringKey(c.teaching)).fixedSize(horizontal: false, vertical: true)
            } header: { Text("How it was taught") } footer: { Text("The tutor reads these to explain things the way your class does.") }
        }
    }

    /// A board from this page: the page goes first, then the board (a page pushed by a link covers a board put in its place on
    /// the iPad, as PdfPage's Open does; train 3, Dec 6 2026: the class's page didn't open).
    private func open(board b: String) {
        guard !embedded else { store.openBoard = .init(path: b, focus: nil); return }
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [store] in store.openBoard = .init(path: b, focus: nil) }
    }

    /// Where a filed class went: its page (open it) and how many flashcards went into the deck.
    @ViewBuilder
    private func classFiledSection(_ f: Recordings.Filed) -> some View {
        if f.board != nil || f.cards > 0 {
            Section("Filed in the subject") {
                if let b = f.board {
                    Button { open(board: b) } label: {
                        Label((b as NSString).lastPathComponent.replacingOccurrences(of: ".board", with: ""), systemImage: "book.pages")
                    }
                    .accessibilityIdentifier("rec-class-page")
                }
                if f.cards > 0 {
                    let s: String = f.cards == 1 ? "" : "s"
                    Label("\(f.cards) flashcard\(s) in “From classes”", systemImage: "rectangle.on.rectangle.angled")
                        .accessibilityIdentifier("rec-class-cards")
                }
            }
        }
    }

    /// The pinned moments: what Claude said about each (once it has prepared it), else what was heard; its picture; tap to play.
    /// What was written while it recorded: the notes typed (tap one to play from there) and the boards written on (open one; its
    /// ink plays in step with this recording there).
    private func writtenSection(_ m: Recordings.Meta) -> some View {
        Section {
            ForEach(notes) { n in
                Button { seek(n.at) } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(Recordings.clock(n.at)).font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 52, alignment: .leading)
                        if n.task { Image(systemName: "checkmark.circle").foregroundStyle(Theme.accent).accessibilityLabel("A task") }
                        Text(written: n.text, links: false).foregroundStyle(.primary).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .accessibilityIdentifier("recording-note")
            }
            ForEach(m.boards, id: \.self) { b in
                Button { open(board: b) } label: {
                    Label((b as NSString).lastPathComponent.replacingOccurrences(of: ".board", with: ""), systemImage: "pencil.and.scribble")
                }
                .accessibilityIdentifier("recording-board")
            }
        } header: {
            Text("Written while recording")
        } footer: {
            if !m.boards.isEmpty { Text("On the board, Record › this recording plays it back with the ink appearing in step; tap any stroke to hear that moment.") }
        }
    }

    private func momentsSection(_ m: Recordings.Meta) -> some View {
        let said = proposal?.moments ?? []
        let rows = RecordingTrack.moments(m.pins, said)
        return Section {
            ForEach(rows.indices, id: \.self) { i in
                let r = rows[i]
                Button { seek(r.at) } label: {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: Recordings.pinIcon(r.kind)).foregroundStyle(LiveButtons.tint(r.kind)).frame(width: 22)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(Recordings.pinLabel(r.kind) + " · " + Recordings.clock(r.at) + (r.by == "auto" ? " · found" : ""))
                                .font(.caption.weight(.semibold)).foregroundStyle(LiveButtons.tint(r.kind))
                            Text(LocalizedStringKey(r.text)).foregroundStyle(.primary).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                        if let f = r.picture { RecThumb(url: folder.appendingPathComponent(f), width: 72, height: 48) }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("rec-moment-\(r.kind)")
            }
        } header: { Text("Moments") } footer: {
            Text(said.isEmpty ? "Claude says what was happening at each one when it reads the recording." : "Tap one to play from there. The ones you pinned as Lost me go into the subject's teaching notes, so the tutor knows.")
        }
    }

    private func picturesSection(_ m: Recordings.Meta) -> some View {
        Section("Pictures") {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(m.pictures, id: \.file) { p in
                        Button { bigPicture = p } label: {
                            VStack(spacing: 4) {
                                RecThumb(url: folder.appendingPathComponent(p.file), width: 150, height: 100)
                                HStack(spacing: 4) {
                                    if Recordings.isSnip(p.file) { Image(systemName: "scissors") }
                                    Text(Recordings.clock(p.at) + (p.note.map { " · \($0)" } ?? ""))
                                }
                                .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(Recordings.isSnip(p.file) ? "Your snip" : "Picture") at \(Recordings.clock(p.at))")
                        .accessibilityIdentifier(Recordings.isSnip(p.file) ? "rec-snip" : "rec-picture")
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    /// What he snipped at a moment, in the words there (the laptop's "You snipped this"); a tap shows it whole.
    private func snipsAt(_ snipped: [Recordings.Picture], _ i: Int, _ starts: [Double]) -> some View {
        ForEach(Recordings.snips(snipped, before: i, starts: starts), id: \.file) { s in
            Button { bigPicture = s } label: {
                HStack(alignment: .center, spacing: 10) {
                    Text(Recordings.clock(s.at)).font(.caption.monospacedDigit()).foregroundStyle(Theme.accent).frame(minWidth: 40, alignment: .leading)
                    RecThumb(url: folder.appendingPathComponent(s.file), width: 200, height: 125)
                    HStack(spacing: 4) {
                        Image(systemName: "scissors")
                        Text("You snipped this")
                    }
                    .font(.caption).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("You snipped this at \(Recordings.clock(s.at))")
            .accessibilityIdentifier("rec-snip-at")
        }
    }

    /// The words, made a row at a time as they come on screen; the one being said is marked.
    private var transcriptSection: some View {
        Section {
            let snipped = (meta?.pictures ?? []).filter { Recordings.isSnip($0.file) }
            ForEach(track.lines) { l in
                if !snipped.isEmpty { snipsAt(snipped, l.i, track.starts) }
                RecPara(para: track.paras[l.i], i: l.i, who: RecordingLayout.names(l.i, track.ps) ? track.ps[l.i].who : "", player: player,
                        color: voiceColor(track.ps[l.i].who)) { seek(track.starts[l.i]) }
                    .listRowInsets(EdgeInsets(top: 0, leading: max(0, space.colPad - 10), bottom: 0, trailing: max(0, space.colPad - 10)))
                    .listRowSeparator(.hidden)
            }
            if !snipped.isEmpty { snipsAt(snipped, track.starts.count, track.starts) }
        } footer: { Text("\(track.words) words. Tap a line to play from there.") }
    }

    private func voiceColor(_ who: String) -> Color {
        guard let m = meta, let v = track.voices.first(where: { $0.who == who }) else { return Kit.muted }
        return RecordingLine.color(v, tint: tint(m))
    }

    // MARK: actions

    private func load() {
        meta = rec.readMeta(path)
        func json(_ f: String) -> JSONValue? { (try? FolderAccess.read(folder.appendingPathComponent(f))).flatMap { try? JSONValue.parse($0) } }
        saidAt = (try? FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent(Recordings.transcriptFile).path))?[.modificationDate] as? Date
        notes = Recordings.notes(live: json(Recordings.liveFile))
        filed = json(Recordings.filedFile).flatMap { Recordings.Filed(json: $0) }
        // a proposal being edited stays as edited until it is accepted
        if proposal == nil || filed != nil { proposal = json(Recordings.proposalFile).flatMap { Recordings.Proposal(json: $0) } }
        filedReading = filed == nil ? nil : json(Recordings.proposalFile)
        madeAt = (try? FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent(Recordings.proposalFile).path))?[.modificationDate] as? Date
        update = filed == nil ? nil : json(RecordingUpdate.file)
        if !player.has, let m = meta, m.state != "recording" {
            let media = folder.appendingPathComponent(m.video ?? m.audio)
            let url = FileManager.default.fileExists(atPath: media.path) ? media : folder.appendingPathComponent(m.audio)
            if FileManager.default.fileExists(atPath: url.path) { player.open(url) }
        }
    }

    private func seek(_ at: Double) { player.seek(at) }

    private func pin(_ kind: String, _ at: Double) {
        guard let p = rec.pinAfter(path, kind, at: at, store: store) else { return }
        let path = path
        store.toast = .init(message: "Pinned \(Recordings.clock(p.at))", action: .init(label: "Undo", testId: "rec-pin-undo", run: { [store, rec] in
            rec.unpinAfter(path, p, store: store)
        }))
    }

    /// The words are read again when they, the subject (its colour) or what Claude made of them change; not at every small write.
    private var readKey: String {
        let subject = meta.flatMap { workstream($0) }?.color ?? ""
        return "\(path)|\(saidAt?.timeIntervalSince1970 ?? 0)|\(subject)|\(madeAt?.timeIntervalSince1970 ?? 0)|\(proposal == nil)"
    }

    private func readWords() async {
        guard let m = meta else { return }
        let file = folder.appendingPathComponent(Recordings.transcriptFile), p = proposal, all = times(m, proposal), length = m.duration
        let color = WorkstreamColor.name(workstream(m)?.color)
        let got = await Task.detached(priority: .userInitiated) {
            RecTrackData.read(file, duration: length, proposal: p, marks: all, subject: color)
        }.value
        guard !Task.isCancelled else { return }
        track = got
        player.follow(got.starts)
    }

    private func accept() {
        guard let p = proposal else { return }
        RecordingFiler.accept(path: path, proposal: p, store: store)
        load()
        accepted += 1
    }
}

/// A recording on its way to being ready: the three steps, with the one it is at (the list row's own words for it).
private struct RecSteps: View {
    let state: String
    /// its words are here
    let said: Bool
    /// what this device is doing with it now
    let now: String?
    /// this device does the work
    let here: Bool
    let device: String

    private var at: Int { state == "recording" ? 0 : said ? 2 : 1 }
    private static let names = ["Recorded", "Turned into words", "Summary, tasks and dates"]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(0..<3, id: \.self) { i in
                HStack(spacing: 12) {
                    Group {
                        if i < at { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent) }
                        else if i == at && now != nil { ProgressView().controlSize(.small) }
                        else { Image(systemName: i == at ? "circle.dotted" : "circle").foregroundStyle(i == at ? Theme.accent : Kit.faint) }
                    }
                    .frame(width: 24, height: 24)
                    Text(i == at ? doing : Self.names[i])
                        .font(.nx(.body, i == at ? .semibold : .regular)).foregroundStyle(i == at ? Kit.ink : Kit.muted)
                }
                .accessibilityElement(children: .combine)
            }
            Text(note).font(.nx(.footnote)).foregroundStyle(Kit.muted)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("rec-steps")
    }

    private var doing: String {
        if let now { return now }
        switch at {
        case 0: return "Recording"
        case 1: return "Turning into words"
        default: return "Claude prepares the summary, tasks and dates"
        }
    }

    private var note: String {
        if !here { return "On the \(device.isEmpty ? "device" : device) that recorded it. It comes here when it is done." }
        return at == 0 ? "When you stop, it is turned into words and Claude prepares it for you to check." : "It goes on when you leave this page."
    }
}

/// While recording sound, on every other screen: a floating pill with the time, Snap and Stop, like the running timer's.
/// (A bar along the top was tried first: the navigation bars don't move for it, so it sat under their buttons.)
extension RecordingPage {
    /// the `recording` detail's `learn` (nexus recordings.rs + nolearn.rs); nil when the core has no such part yet
    func loadLearn() async {
        let folder = store.folder
        let p = path
        let v = try? await Task.detached(priority: .utility, operation: { try SharedBackend.shared.call("recording", [("path", .string(p))], folder: folder) }).value
        learnState = v?["learn"].flatMap { $0["people"] == nil ? nil : $0 }
    }

    /// the laptop's learnItems: flip it, then Undo on the toast
    func flipLearn(_ args: [(String, JSONValue)], back: [(String, JSONValue)]) {
        let folder = store.folder
        Task {
            do {
                let r = try await Task.detached(priority: .userInitiated, operation: { try SharedBackend.shared.call("recordingLearn", args, folder: folder) }).value
                await loadLearn()
                store.toast = .init(message: r["message"]?.string ?? "Saved", action: .init(label: "Undo", testId: "rec-learn-undo", run: {
                    Task {
                        _ = try? await Task.detached(priority: .userInitiated, operation: { try SharedBackend.shared.call("recordingLearn", back, folder: folder) }).value
                        await loadLearn()
                    }
                }))
            } catch {
                store.toast = .init(message: "Couldn't change it: \(error.localizedDescription)")
            }
        }
    }
}

struct RecordingPill: View {
    @State private var rec = RecordingService.shared

    var body: some View {
        if let a = rec.active, !a.filming {
            HStack(spacing: 10) {
                // grey when the microphone has heard nothing for a minute (RecordingChip.swift)
                Circle().fill(rec.quiet >= RecordingChip.quietAfter ? Color.secondary : Color.red).frame(width: 10, height: 10)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Recording \(a.meta.kind.word.lowercased())").font(.subheadline.weight(.semibold)).lineLimit(1)
                    Text(Recordings.clock(rec.elapsed) + (a.meta.pins.isEmpty ? "" : " · \(a.meta.pins.count) pinned")).font(.caption).monospacedDigit().foregroundStyle(.secondary)
                }
                RecLevel(compact: true)
                RecMarkButton(round: true)
                Button { rec.notesOpen = true } label: {
                    Image(systemName: "square.and.pencil").font(.subheadline).frame(width: 34, height: 34).background(.thinMaterial, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Notes").accessibilityIdentifier("rec-pill-notes")
                Button { rec.snap() } label: {
                    Image(systemName: "camera.fill").font(.subheadline).frame(width: 34, height: 34).background(.thinMaterial, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Snap a picture")
                Button { Task { await rec.stop() } } label: {
                    Image(systemName: "stop.fill").font(.subheadline).foregroundStyle(.white).frame(width: 34, height: 34).background(.red, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Stop recording").accessibilityIdentifier("rec-pill-stop")
            }
            .padding(.leading, 14).padding(.trailing, 6).padding(.vertical, 6)
            .background(.regularMaterial, in: Capsule())
            .shadow(color: .black.opacity(0.15), radius: 8, y: 3)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("rec-pill")
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}

/// What recording puts over a window: the camera for Snap, the full-screen camera while filming, problems; on the iPad also
/// the pill (`pill`; the iPhone puts it in each tab, above the tab bar).
struct RecordingCovers: ViewModifier {
    var pill: Bool
    @State private var rec = RecordingService.shared

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                // an open board shows the recording on its own bar (with Notes and Stop), so the pill stays off it
                if pill && AppServices.store.openBoard == nil { RecordingPill().padding(.bottom, 20).animation(.snappy, value: rec.active == nil) }
            }
            .overlay(alignment: .top) { MomentPopupView() }
            .sheet(isPresented: Binding(get: { rec.notesOpen }, set: { rec.notesOpen = $0 })) { RecordingNotesSheet() }
            .sheet(isPresented: Binding(get: { rec.snapping }, set: { rec.snapping = $0 })) {
                SnapCamera { img in
                    rec.snapping = false
                    if let img { rec.addPicture(img) }
                }
                .ignoresSafeArea()
            }
            .fullScreenCover(isPresented: Binding(get: { rec.active?.filming == true }, set: { _ in })) {
                ZStack(alignment: .bottom) {
                    if RecordingDemo.on {
                        Color.black.overlay(Text("Camera").foregroundStyle(.white.opacity(0.5)))
                    } else {
                        FilmPreview(session: rec.camera.session)
                    }
                    VStack(spacing: 14) {
                        HStack(spacing: 8) {
                            Circle().fill(.red).frame(width: 10, height: 10)
                            Text("Filming · \(Recordings.clock(rec.elapsed))").monospacedDigit().font(.headline)
                            if let n = rec.active?.marks.count, n > 0 { Text("· \(n) snapped").font(.subheadline) }
                        }
                        .foregroundStyle(.white).padding(.horizontal, 14).padding(.vertical, 8).background(.black.opacity(0.5), in: Capsule())
                        LiveButtons(big: false)
                            .padding(10).background(.black.opacity(0.5), in: RoundedRectangle(cornerRadius: 14))
                            .environment(\.colorScheme, .dark)
                            .frame(maxWidth: 520).padding(.horizontal, 16)
                        HStack(spacing: 40) {
                            Button { rec.snap() } label: { Label("Snap this", systemImage: "camera.viewfinder").font(.headline) }
                                .buttonStyle(.borderedProminent).buttonBorderShape(.roundedRectangle(radius: Kit.controlRadius)).tint(.white).foregroundStyle(.black)
                            Button { Task { await rec.stop() } } label: { Label("Stop", systemImage: "stop.fill").font(.headline) }
                                .mainButton().tint(.red).accessibilityIdentifier("rec-film-stop")
                        }
                        Text("Keep Nexus open while filming: the camera stops when the screen locks.").font(.caption).foregroundStyle(.white.opacity(0.8))
                    }
                    .padding(.bottom, 30)
                }
                .ignoresSafeArea()
                .overlay(alignment: .top) { MomentPopupView() }
            }
            .alert("Recording", isPresented: Binding(get: { rec.problem != nil }, set: { if !$0 { rec.problem = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(rec.problem ?? "") }
    }
}

extension View {
    func recordingCovers(pill: Bool) -> some View { modifier(RecordingCovers(pill: pill)) }
}

/// How many recordings wait for review (the sidebar's number), read again only when the folder or a recording changed.
@MainActor
enum RecordingsCount {
    private struct Key: Equatable { let folder: String; let read: Int; let version: Int }
    private static var cache: (key: Key, n: Int)?

    /// Runs in the sidebar's body, so the key is plain numbers: a Date put into a string is formatted with the locale, and the
    /// first such formatter froze the main thread on the CI simulator (ci-lessons, Nov 21).
    static func review(_ store: NexusStore) -> Int? {
        let key = Key(folder: store.folder.path, read: store.filesRead, version: RecordingService.shared.version)
        if let c = cache, c.key == key { return c.n == 0 ? nil : c.n }
        let n = Recordings.list(store.folder).filter { $0.status == .review }.count
        cache = (key, n)
        return n == 0 ? nil : n
    }
}

/// A recording's start as you'd say it: "Today, 9:34 AM", "Yesterday, 4:00 PM", "Wed, Dec 2, 9:34 AM" (the year only when it isn't
/// this one), as the laptop's Recordings say it (Dec 4 2026 improvement rounds).
enum RecordingWhen {
    static func nice(_ d: Date) -> String {
        let cal = Calendar.current
        let t = d.formatted(date: .omitted, time: .shortened)
        // (the app's own days: one recorded after midnight is still today's)
        let day = Days.today(now: d), today = Days.today()
        if day == today { return "Today, " + t }
        if day == Days.add(today, -1) { return "Yesterday, " + t }
        if cal.component(.year, from: d) == cal.component(.year, from: Date()) {
            return d.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()) + ", " + t
        }
        return d.formatted(date: .abbreviated, time: .shortened)
    }
}

/// Search inside recordings (as the laptop's "Said in recordings"): every word typed must be in the title, the summary or the
/// transcript (case and accents don't matter); the line shown is the first paragraph holding them all, with its clock and speaker.
enum RecordingFind {
    struct Hit: Identifiable {
        let entry: Recordings.Entry
        let title: String
        let line: String
        let at: Double?
        var id: String { entry.path }
    }

    static func fold(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }

    static func hits(_ all: [Recordings.Entry], _ q: String, folder: URL) -> [Hit] {
        let words: [String] = fold(q).split(separator: " ").map(String.init)
        var out: [Hit] = []
        for e in all {
            let dir = folder.appendingPathComponent(e.path)
            func json(_ f: String) -> JSONValue? { (try? FolderAccess.read(dir.appendingPathComponent(f))).flatMap { try? JSONValue.parse($0) } }
            let p = json(Recordings.proposalFile).flatMap { Recordings.Proposal(json: $0) }
            let title = (p?.title).flatMap { $0.isEmpty ? nil : $0 } ?? e.meta.title
            let summary = p?.summary ?? ""
            let paras = json(Recordings.transcriptFile).flatMap { Recordings.Transcript(json: $0) }?.paragraphs() ?? []
            let names = p?.speakers ?? [:]
            var lines: [(Double, String)] = []
            for s in paras {
                let who = s.speaker.map { names[$0] ?? $0 }.map { " \($0):" } ?? ""
                lines.append((s.start, Recordings.clock(s.start) + who + " " + s.text))
            }
            let everything = fold(title + " " + summary + " " + lines.map { $0.1 }.joined(separator: " "))
            guard words.allSatisfy({ everything.contains($0) }) else { continue }
            let said = lines.first { l in let f = fold(l.1); return words.allSatisfy { f.contains($0) } }
            out.append(Hit(entry: e, title: title, line: said?.1 ?? summary, at: said?.0))
        }
        return out
    }
}
