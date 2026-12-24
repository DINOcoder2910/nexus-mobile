import AVFoundation
import AVKit
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import NexusCore

/// The Recordings screen: start one, and every recording by state (recording, being worked on, ready to review, filed).
struct RecordingsView: View {
    @Environment(NexusStore.self) private var store
    @State private var rec = RecordingService.shared
    @State private var find = ""
    @State private var allFiled = false
    /// A recording asked for from elsewhere (the one box, a nexus://recording link): its page, pushed over the list.
    @State private var opened: Opened?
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
        var id: String { path }
    }

    var body: some View {
        let _ = rec.version
        let all = away ? kept : Recordings.list(store.folder)
        List {
            if !find.trimmingCharacters(in: .whitespaces).isEmpty {
                let hits = RecordingFind.hits(all, find, folder: store.folder)
                Section {
                    ForEach(hits) { h in foundRow(h) }
                    if hits.isEmpty { Text("Nothing said in a recording has that.").foregroundStyle(.secondary) }
                } header: { Text("Said in recordings") }
            } else {
            Section {
                // in a stack of its own, so it is one row whatever it shows: bare, the list was laid out again at every tick of the clock
                // at the height its words ask for: given the row's, a line short on the iPhone, it cut one of them to "…"
                VStack(alignment: .leading, spacing: 0) { RecordButtons(big: false) }
                    .fixedSize(horizontal: false, vertical: true)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { if !away { card.seen = $0 } }
                    .frame(height: away && card.seen > 0 ? card.seen : nil, alignment: .top)
                // a sound from Files (a voice memo, a call recording saved there): made into a recording like one recorded here
                Button { addSound() } label: { Label("Add a sound file", systemImage: "waveform.badge.plus") }
                    .accessibilityIdentifier("rec-add-sound")
                Fold(title: "What happens to the sound", icon: "questionmark.circle", id: "rec-how") {
                    Text("The sound is turned into words on this \(Device.name), then Claude prepares a summary, tasks and dates for you to review. Nothing is filed until you accept it.")
                        .font(.nx(.callout)).foregroundStyle(Kit.muted)
                }
                // phone calls: iOS lets only the Phone app record them; its recording reaches Nexus through Notes' share sheet
                if Device.isPhone {
                    Fold(title: "Bring in a phone call", icon: "phone", id: "rec-calls") {
                        Text("Press record in the Phone app during the call (it tells the other person). Then in Notes › Call Recordings, open it and choose ⋯ › Share Audio › Nexus. WhatsApp calls can't be recorded on the iPhone: take them in Nexus on the laptop.")
                            .font(.nx(.callout)).foregroundStyle(Kit.muted)
                            .accessibilityIdentifier("rec-calls-hint")
                    }
                }
            }
            let review = all.filter { $0.status == .review }
            if !review.isEmpty {
                Section("Ready to review") { ForEach(review) { row($0) } }
            }
            let busy = all.filter { [.recording, .transcribing, .preparing, .failed].contains($0.status) }
            if !busy.isEmpty {
                Section("In progress") { ForEach(busy) { row($0) } }
            }
            let filed = all.filter { $0.status == .filed }
            if !filed.isEmpty {
                // a term of classes files a lot: the newest twelve, the rest a tap away (Find what was said reaches every one)
                Section("Filed") {
                    ForEach(allFiled ? filed : Array(filed.prefix(12))) { row($0) }
                    if !allFiled && filed.count > 12 {
                        Button("Show \(filed.count - 12) older") { allFiled = true }
                            .accessibilityIdentifier("rec-filed-more")
                    }
                }
            }
            if all.isEmpty {
                Section { Text("No recordings yet.").foregroundStyle(.secondary) }
            }
            }
        }
        .onAppear { away = false }
        .onDisappear { kept = Recordings.list(store.folder); away = true }
        .navigationTitle("Recordings")
        .searchable(text: $find, prompt: "Find what was said")
        .task { RecordingDemo.seed(store); rec.resume(); rec.changed(); takeOpen() }
        .onChange(of: store.recordingOpen) { _, _ in takeOpen() }
        .navigationDestination(item: $opened) { o in RecordingPage(path: o.path, startAt: o.at) }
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
        opened = Opened(path: path, at: at)
    }

    /// a recording found by its words: its title, then the line where they were said, opening there
    private func foundRow(_ h: RecordingFind.Hit) -> some View {
        NavigationLink {
            RecordingPage(path: h.entry.path, startAt: h.at)
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(h.title).font(.body.weight(.semibold)).lineLimit(1)
                Text(h.line).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
        }
        .accessibilityIdentifier("rec-found")
    }

    private func row(_ e: Recordings.Entry) -> some View {
        NavigationLink {
            RecordingPage(path: e.path)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: e.meta.video != nil ? "video" : e.meta.kind.icon)
                    .foregroundStyle(e.status == .review ? Theme.accent : .secondary)
                    .frame(width: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(shownTitle(e)).font(.body.weight(e.status == .review ? .semibold : .regular)).lineLimit(Device.isPhone ? 2 : 1)
                    Text(subtitle(e)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 4)
                if let w = rec.working[e.path] {
                    ProgressView().controlSize(.small).accessibilityLabel(w)
                } else if e.status == .review {
                    Text("Review").font(.caption.weight(.semibold)).padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Theme.accent.opacity(0.15), in: Capsule()).foregroundStyle(Theme.accent)
                }
            }
        }
        .accessibilityIdentifier("rec-row-\(shownTitle(e))")
    }

    /// Waiting for review, a recording goes by the title Claude prepared (as on the laptop); its own title is only "Meeting" or
    /// "Class" until it is accepted.
    private func shownTitle(_ e: Recordings.Entry) -> String {
        guard e.status == .review,
              let text = try? FolderAccess.read(store.folder.appendingPathComponent(e.path).appendingPathComponent(Recordings.proposalFile)),
              let v = try? JSONValue.parse(text), let p = Recordings.Proposal(json: v), !p.title.isEmpty else { return e.meta.title }
        return p.title
    }

    private func subtitle(_ e: Recordings.Entry) -> String {
        var parts: [String] = []
        if let d = e.meta.startedDate { parts.append(RecordingWhen.nice(d)) }
        parts.append(Recordings.length(e.meta.duration))
        if let s = e.meta.subject, let w = store.workstream(s) { parts.append(w.name) }
        parts.append(rec.working[e.path] ?? e.status.label)
        return parts.joined(separator: " · ")
    }
}

/// The three ways to start: a meeting, a class (sound), a class on film. While one runs, its time and Stop.
struct RecordButtons: View {
    var big: Bool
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
                running(a, words: sizeClass == .regular)
                // the iPhone's top line has no room for the level or "No sound for 1 min" beside the time and three buttons; both are as
                // tall, so the card keeps its height when one gives way to the other
                if sizeClass != .regular { RecLevel().frame(height: 16) }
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
    @State private var moved: String?
    private var path: String { moved ?? first }
    init(path: String, startAt: Double? = nil) { self.first = path; self.startAt = startAt }
    @Environment(NexusStore.self) private var store
    @Environment(CalendarStore.self) private var calendar
    @Environment(\.dismiss) private var dismiss
    @State private var rec = RecordingService.shared
    @State private var meta: Recordings.Meta?
    @State private var transcript: Recordings.Transcript?
    @State private var proposal: Recordings.Proposal?
    /// when Claude last summed it up (proposal.json's file time): "Summed up 2 h ago" (his Dec 10 ask)
    @State private var madeAt: Date?
    @State private var filed: Recordings.Filed?
    @State private var covers: ClassCoversSection.Found?
    @State private var player: AVPlayer?
    @State private var playing = false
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
    @State private var canUpdate = false
    /// whether the tutor learns from it (nexus nolearn.rs, the `recording` detail's `learn`): this one, and each person in it
    @State private var learnState: JSONValue?
    /// Capture for this meeting or class (Dec 10 2026): a photo, a scan or a line, sorted by Claude and kept with its notes
    @State private var capturing: NexusStore.CaptureStart?

    private var folder: URL { store.folder.appendingPathComponent(path) }

    var body: some View {
        List {
            if let m = meta {
                header(m)
                if let w = rec.working[path] {
                    Section { LoadingNote(what: w, now: true) }
                } else if let why = rec.problems[path] ?? (m.state == "failed" ? m.problem : nil) {
                    Section {
                        ProblemNote(what: why, safe: "The recording itself is kept.", action: { Task { await rec.process(path); load() } }).bareRow()
                    }
                }
                if filed == nil, proposal != nil { review }
                if let f = filed, let p = proposal { filedSection(p, f) }
                if filed != nil, let u = update, let o = filedReading {
                    ReadAgainSection(path: path, old: o, new: u, can: canUpdate) { load() }
                        .id(u.pretty)
                }
                if !notes.isEmpty || !m.boards.isEmpty { writtenSection(m) }
                if m.kind == .lesson, transcript != nil { ClassCoversSection(path: path, found: $covers) }
                if !m.pins.isEmpty || !(proposal?.moments.isEmpty ?? true) { momentsSection(m) }
                if !m.pictures.isEmpty { picturesSection(m) }
                if rec.working[path] == nil, m.state != "recording" { SameMeetingSection(path: path, meta: m, follow: { lead in moved = lead; meta = nil; transcript = nil; proposal = nil; filed = nil; player = nil; load() }) { load() } }
                if let t = transcript { transcriptSection(t) }
            } else {
                Text("This recording can't be read.").foregroundStyle(.secondary)
            }
        }
        .navigationTitle(meta?.title ?? "Recording")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    capturing = .init(workstream: nil, parent: nil, plan: nil, recording: path, recordingTitle: meta?.title ?? "Recording")
                } label: { Label("Capture", systemImage: "plus.bubble") }
                    .accessibilityIdentifier("rec-capture")
            }
            if let l = learnState, let people = l["people"]?.array {
                ToolbarItem(placement: .secondaryAction) {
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
        }
        .task(id: "learn|\(path)") { await loadLearn() }
        // the one Capture box, kept with this meeting (its own sheet: this page can be in a sheet itself)
        .sheet(item: $capturing, onDismiss: { load() }) { start in CaptureSheet(start: start) }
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
        .onDisappear { player?.pause() }
        .sheet(item: Binding(get: { dateSheet.map { DateItem(d: $0) } }, set: { dateSheet = $0?.d })) { item in
            HeardDateSheet(store: calendar.ek, date: item.d, calendar: calendar.newEventCalendar) { dateSheet = nil; calendar.reloadCalendars() }.ignoresSafeArea()
        }
        .sheet(item: Binding(get: { bigPicture.map { PicItem(p: $0) } }, set: { bigPicture = $0?.p })) { item in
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
    }

    struct DateItem: Identifiable { let d: Recordings.ProposedDate; var id: String { d.what + d.date } }
    struct PicItem: Identifiable { let p: Recordings.Picture; var id: String { p.file } }

    // MARK: parts

    @ViewBuilder
    private func header(_ m: Recordings.Meta) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                // (a recording not named yet is called by its kind: said once)
                if m.title != m.kind.word || m.video != nil {
                    Label(m.kind.word + (m.video != nil ? " (filmed)" : ""), systemImage: m.video != nil ? "video" : m.kind.icon)
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Text(m.title).font(.title2.weight(.semibold))
                Text([m.startedDate.map { RecordingWhen.nice($0) }, Recordings.length(m.duration), m.device].compactMap { $0 }.joined(separator: " · "))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if let v = m.video, FileManager.default.fileExists(atPath: folder.appendingPathComponent(v).path), let player {
                VideoPlayer(player: player).frame(height: 220).listRowInsets(EdgeInsets())
            } else if player != nil {
                HStack {
                    Button { toggle() } label: { Image(systemName: playing ? "pause.circle.fill" : "play.circle.fill").font(.largeTitle) }
                        .buttonStyle(.plain).accessibilityLabel(playing ? "Pause" : "Play")
                    Text(playing ? "Playing" : "Play the recording").foregroundStyle(.secondary)
                }
            }
        }
    }

    private var subjectBinding: Binding<String> {
        Binding(get: { proposal?.subject ?? "" }, set: { proposal?.subject = $0.isEmpty ? nil : $0 })
    }

    private var subjects: [Workstream] {
        store.snapshot.workstreams.values.filter { !$0.parked && !$0.finished }.sorted { $0.name < $1.name }
    }

    @ViewBuilder
    private var review: some View {
        if let p = proposal {
            Section {
                TextField("Title", text: Binding(get: { proposal?.title ?? "" }, set: { proposal?.title = $0 }))
                    .font(.headline)
                Picker("Files under", selection: subjectBinding) {
                    Text("Inbox").tag("")
                    ForEach(subjects) { w in Text(w.name).tag(w.id) }
                }
                .accessibilityIdentifier("rec-subject")
            } header: {
                Label("Claude prepared this. Check it, then accept.", systemImage: "sparkles").foregroundStyle(Theme.claude).textCase(nil)
            }
            Section {
                Text(LocalizedStringKey(p.summary)).fixedSize(horizontal: false, vertical: true)
                if !p.people.isEmpty { Text("With " + p.people.joined(separator: ", ")).font(.footnote).foregroundStyle(.secondary) }
                ForEach(p.decisions, id: \.self) { d in Label(d, systemImage: "checkmark.seal") }
            } header: {
                HStack { Text("Summary"); Spacer(); if let at = madeAt { MadeAgo(at: at, verb: "Summed up").font(.nx(.footnote)).foregroundStyle(Kit.muted).textCase(nil) } }
            }
            if !p.tasks.isEmpty {
                Section {
                    ForEach(p.tasks.indices, id: \.self) { i in
                        Toggle(isOn: Binding(get: { proposal?.tasks[i].take ?? false }, set: { proposal?.tasks[i].take = $0 })) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.tasks[i].title)
                                Text([p.tasks[i].due.map { "Due " + Days.label($0) }, p.tasks[i].at.map { "said at " + Recordings.clock($0) }].compactMap { $0 }.joined(separator: " · "))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                } header: { Text("Tasks to add to \(store.workstream(p.subject)?.name ?? "the Inbox")") }
            }
            if !p.waiting.isEmpty || p.classNotes == nil { waitsSection(p.waiting) }
            if !p.dates.isEmpty { datesSection(p.dates) }
            if let c = p.classNotes { classSection(c, teachingToggle: true) }
            // the Learn lesson and the unit's bank questions this class matches (ClassStudy.swift)
            if p.classNotes != nil { ClassStudySection(path: path) }
            Section {
                Button { accept() } label: {
                    Label("Accept and file", systemImage: "tray.and.arrow.down.fill").frame(maxWidth: .infinity).font(.headline)
                }
                .mainButton().listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
                .accessibilityIdentifier("rec-accept")
                Button("Ask Claude again") {
                    try? FileManager.default.removeItem(at: folder.appendingPathComponent(Recordings.proposalFile))
                    proposal = nil
                    Task { await rec.process(path); load() }
                }
            } footer: {
                Text("Accepting writes the summary beside the recording, adds the ticked tasks" + (p.classNotes != nil ? ", the teaching notes, the class's page and its ticked flashcards" : "") + ". Undo on the bar takes it back.")
            }
        }
    }

    @ViewBuilder
    private func filedSection(_ p: Recordings.Proposal, _ f: Recordings.Filed) -> some View {
        Section {
            Label("Filed under \(store.workstream(f.subject)?.name ?? "the Inbox")", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.accent)
            if let at = madeAt { MadeAgo(at: at, verb: "Summed up").font(.footnote).foregroundStyle(.secondary) }
            Text(LocalizedStringKey(p.summary)).fixedSize(horizontal: false, vertical: true)
            ForEach(p.decisions, id: \.self) { d in Label(d, systemImage: "checkmark.seal") }
        } header: { Text("Summary") }
        if !f.tasks.isEmpty {
            Section("Tasks added") {
                ForEach(f.tasks.map { $0.id }, id: \.self) { id in
                    if let task = store.task(id) {
                        TaskRow(task: task, showWorkstream: true, compact: true)
                    }
                }
            }
        }
        if !p.dates.isEmpty { datesSection(p.dates) }
        if let c = p.classNotes { classSection(c, teachingToggle: false) }
        if p.classNotes != nil { ClassStudySection(path: path, key: "filed") }
        classFiledSection(f)
    }

    /// Waiting on others (the laptop's review, Dec 7; named so in round 5): what others promised, unticked; tick one to file it on
    /// Accept as a task waiting on them. Who can be changed, when they said they'd do it by picked ("Pick a day"), a row swiped
    /// away, and one typed as "Ms K: send the outline fri" is added ticked.
    private func waitsSection(_ waits: [Recordings.ProposedWaiting]) -> some View {
        Section {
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
        } header: {
            Text("Waiting on others")
        } footer: {
            Text("What others promised you. Tick one to wait on them: Accept files it as a task waiting on them, due when they said, and it shows on their page.")
        }
    }

    private func waitRow(_ i: Int, _ w: Recordings.ProposedWaiting) -> some View {
        let facts: String = w.at.map { "said at " + Recordings.clock($0) } ?? ""
        return HStack(alignment: .top, spacing: 10) {
            Button { toggleWait(i) } label: {
                Image(systemName: w.take ? "checkmark.circle.fill" : "circle")
                    .font(.title3).foregroundStyle(w.take ? Theme.accent : Color.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Wait on \(w.who) for this")
            .accessibilityValue(w.take ? "1" : "0")
            .accessibilityIdentifier("rec-wait-take-\(i)")
            VStack(alignment: .leading, spacing: 2) {
                TextField("Who", text: whoBinding(i))
                    .font(.subheadline.weight(.semibold))
                    .accessibilityIdentifier("rec-wait-who-\(i)")
                Text(w.title).foregroundStyle(w.take ? .primary : .secondary)
                waitDue(i, w)
                if !facts.isEmpty { Text(facts).font(.caption).foregroundStyle(.secondary) }
            }
        }
        .accessibilityElement(children: .contain)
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

    private func datesSection(_ dates: [Recordings.ProposedDate]) -> some View {
        Section {
            ForEach(dates, id: \.what) { d in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(d.what)
                        Text(Days.label(d.date) + (d.time.map { ", \($0)" } ?? "")).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if calendar.canRead {
                        Button("Add to calendar") { dateSheet = d }.softButton().font(.caption)
                    }
                }
            }
        } header: { Text("Dates heard") } footer: { Text("Nothing goes into your calendar unless you add it here.") }
    }

    @ViewBuilder
    private func classSection(_ c: Recordings.ClassNotes, teachingToggle: Bool) -> some View {
        Section("What was taught" + (c.unit.map { " · \($0)" } ?? "")) {
            Text(LocalizedStringKey(c.taught)).fixedSize(horizontal: false, vertical: true)
            ForEach(c.examples, id: \.self) { e in Label(e, systemImage: "pencil.and.list.clipboard") }
        }
        if !c.teaching.isEmpty {
            Section {
                Text(LocalizedStringKey(c.teaching)).fixedSize(horizontal: false, vertical: true)
                if teachingToggle, let w = store.workstream(proposal?.subject) {
                    Toggle("Add to \(w.name)'s teaching notes", isOn: Binding(get: { proposal?.takeTeaching ?? true }, set: { proposal?.takeTeaching = $0 }))
                }
            } header: { Text("How it was taught") } footer: { Text("The tutor reads these to explain things the way your class does.") }
        }
        if teachingToggle, let w = store.workstream(proposal?.subject), w.kind != "inbox" {
            classPageSection(c, w)
        }
    }

    /// A class's page in its subject's notebook and its flashcards (as the laptop's, Dec 2): tick the cards to keep.
    @ViewBuilder
    private func classPageSection(_ c: Recordings.ClassNotes, _ w: Workstream) -> some View {
        if !c.cards.isEmpty {
            Section {
                ForEach(c.cards.indices, id: \.self) { i in
                    Toggle(isOn: Binding(get: { proposal?.classNotes?.cards[i].take ?? false }, set: { proposal?.classNotes?.cards[i].take = $0 })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(c.cards[i].front)
                            Text(c.cards[i].back).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityIdentifier("rec-card")
                }
            } header: { Text("Flashcards") } footer: { Text("The ticked ones go into \(w.name)'s “From classes” deck, tagged with the unit.") }
        }
        Section {
            Toggle("Put it on a page in \(w.name)", isOn: Binding(get: { proposal?.takeBoard ?? true }, set: { proposal?.takeBoard = $0 }))
                .accessibilityIdentifier("rec-take-board")
        } footer: { Text("A page in the subject's notebook, under Classes: the notes, the pictures and the transcript.") }
    }

    /// A board from this page: the page goes first, then the board (a page pushed by a link covers a board put in its place on
    /// the iPad, as PdfPage's Open does; train 3, Dec 6 2026: the class's page didn't open).
    private func open(board b: String) {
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
                        Text(n.text).foregroundStyle(.primary).frame(maxWidth: .infinity, alignment: .leading)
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
        let rows = Self.momentRows(m.pins, said)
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
                        if let f = r.picture, let img = UIImage(contentsOfFile: folder.appendingPathComponent(f).path) {
                            Image(uiImage: img).resizable().scaledToFill().frame(width: 72, height: 48).clipped().clipShape(RoundedRectangle(cornerRadius: 6))
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("rec-moment-\(r.kind)")
            }
        } header: { Text("Moments") } footer: {
            Text(said.isEmpty ? "Claude says what was happening at each one when it reads the recording." : "Tap one to play from there. The ones you pinned as Lost me go into the subject's teaching notes, so the tutor knows.")
        }
    }

    struct MomentRow { var at: Double; var kind: String; var text: String; var by: String?; var picture: String? }

    /// Claude's moments with each one's pin (its picture, who pinned it); before Claude has read it, the pins with what was heard.
    static func momentRows(_ pins: [Recordings.Pin], _ said: [Recordings.Moment]) -> [MomentRow] {
        if said.isEmpty {
            return pins.map { MomentRow(at: $0.at, kind: $0.kind, text: $0.said.map { "“\($0)”" } ?? "Pinned with the button", by: $0.by, picture: $0.picture) }
        }
        return said.map { s in
            let near = pins.filter { abs($0.at - s.at) < 5 }.min { abs($0.at - s.at) < abs($1.at - s.at) }
            return MomentRow(at: s.at, kind: s.kind, text: s.what, by: near?.by, picture: near?.picture)
        }
    }

    private func picturesSection(_ m: Recordings.Meta) -> some View {
        Section("Pictures") {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(m.pictures, id: \.file) { p in
                        Button { bigPicture = p } label: {
                            VStack(spacing: 4) {
                                if let img = UIImage(contentsOfFile: folder.appendingPathComponent(p.file).path) {
                                    Image(uiImage: img).resizable().scaledToFill().frame(width: 150, height: 100).clipped().clipShape(RoundedRectangle(cornerRadius: 8))
                                } else {
                                    RoundedRectangle(cornerRadius: 8).fill(.quaternary).frame(width: 150, height: 100)
                                }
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
    private func snipsAt(_ i: Int, _ starts: [Double]) -> some View {
        ForEach(Recordings.snips(meta?.pictures ?? [], before: i, starts: starts), id: \.file) { s in
            Button { bigPicture = s } label: {
                HStack(alignment: .center, spacing: 10) {
                    Text(Recordings.clock(s.at)).font(.caption.monospacedDigit()).foregroundStyle(Theme.accent).frame(minWidth: 40, alignment: .leading)
                    if let img = UIImage(contentsOfFile: folder.appendingPathComponent(s.file).path) {
                        Image(uiImage: img).resizable().scaledToFit().frame(maxWidth: 220, maxHeight: 130, alignment: .leading)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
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

    private func transcriptSection(_ t: Recordings.Transcript) -> some View {
        let said = t.paragraphs()
        let starts: [Double] = said.map(\.start)
        return Section {
            ForEach(Array(said.enumerated()), id: \.offset) { i, p in
                snipsAt(i, starts)
                Button { seek(p.start) } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(Recordings.clock(p.start)).font(.caption.monospacedDigit()).foregroundStyle(Theme.accent).frame(minWidth: 40, alignment: .leading)
                        VStack(alignment: .leading, spacing: 2) {
                            if let s = p.speaker { Text(proposal?.speakers[s] ?? s).font(.caption.weight(.semibold)).foregroundStyle(.secondary) }
                            Text(p.text).foregroundStyle(.primary).fixedSize(horizontal: false, vertical: true)
                            if let f = p.from { Text("heard on \(f)").font(.caption2).foregroundStyle(.secondary).accessibilityIdentifier("rec-para-from") }
                        }
                    }
                }
                .buttonStyle(.plain)
            }
            snipsAt(starts.count, starts)
        } header: { Text("Transcript") } footer: { Text("\(t.words) words. Tap a line to play from there.") }
    }

    // MARK: actions

    private func load() {
        meta = rec.readMeta(path)
        func json(_ f: String) -> JSONValue? { (try? FolderAccess.read(folder.appendingPathComponent(f))).flatMap { try? JSONValue.parse($0) } }
        transcript = json(Recordings.transcriptFile).flatMap { Recordings.Transcript(json: $0) }
        notes = Recordings.notes(live: json(Recordings.liveFile))
        filed = json(Recordings.filedFile).flatMap { Recordings.Filed(json: $0) }
        // a proposal being edited stays as edited until it is accepted
        if proposal == nil || filed != nil { proposal = json(Recordings.proposalFile).flatMap { Recordings.Proposal(json: $0) } }
        filedReading = filed == nil ? nil : json(Recordings.proposalFile)
        madeAt = (try? FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent(Recordings.proposalFile).path))?[.modificationDate] as? Date
        update = filed == nil ? nil : json(RecordingUpdate.file)
        if player == nil, let m = meta {
            let media = folder.appendingPathComponent(m.video ?? m.audio)
            let url = FileManager.default.fileExists(atPath: media.path) ? media : folder.appendingPathComponent(m.audio)
            if FileManager.default.fileExists(atPath: url.path) { player = AVPlayer(url: url) }
        }
    }

    private func toggle() {
        guard let player else { return }
        if playing { player.pause() } else { try? AVAudioSession.sharedInstance().setCategory(.playback); player.play() }
        playing.toggle()
    }

    private func seek(_ at: Double) {
        guard let player else { return }
        player.seek(to: CMTime(seconds: at, preferredTimescale: 600))
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        player.play()
        playing = true
    }

    private func accept() {
        guard let p = proposal else { return }
        RecordingFiler.accept(path: path, proposal: p, store: store)
        load()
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
    private struct Key: Equatable { let folder: String; let loaded: Double; let version: Int }
    private static var cache: (key: Key, n: Int)?

    /// Runs in the sidebar's body, so the key is plain numbers: a Date put into a string is formatted with the locale, and the
    /// first such formatter froze the main thread on the CI simulator (ci-lessons, Nov 21).
    static func review(_ store: NexusStore) -> Int? {
        let key = Key(folder: store.folder.path, loaded: store.snapshot.loadedAt.timeIntervalSince1970, version: RecordingService.shared.version)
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
        if cal.isDateInToday(d) { return "Today, " + t }
        if cal.isDateInYesterday(d) { return "Yesterday, " + t }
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
