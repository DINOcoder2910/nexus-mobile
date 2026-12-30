import SwiftUI
import NexusCore

/// Speakers on Smart home (NC/Speakers.swift; the laptop's desktop/src/smarthome/Speakers.tsx): his HomePod Cast app inside Nexus. The
/// laptop plays its sound, or one app's, on his HomePods, the Beosound A5 and the Echo. A speaker's icon or Play here starts it, and
/// its volume stands there while it plays; All speakers has the volume of all and opens what plays and the Bluetooth delay; Study music
/// (Dec 22) has its switch and opens the speakers his study playlist plays on. Asked through the hub (POST /v2/ask, kind "speakers"),
/// answered by Nexus on the laptop while it is open. `-NexusTestSmartHome` answers from SpeakersDemo, without a hub.
@MainActor
struct SpeakersSection: View {
    /// goes up when the page is pulled down: the laptop is asked again
    let pulls: Int
    @Environment(\.dynamicTypeSize) private var type
    @State private var state: Speakers.State?
    /// the laptop can't be asked: said in place of the rows
    @State private var problem: String?
    /// a press that didn't go through: said above them
    @State private var wrong: String?
    @State private var apps: [Speakers.App] = []
    @State private var study: Speakers.Study?
    @State private var studyProblem: String?
    /// what the last pick did, and the picks before it (its Undo)
    @State private var studyDid: String?
    @State private var studyBefore: [String]?
    /// Study music's switch just pressed, until the laptop has answered
    @State private var studyPressed: Bool?
    /// "all", "study" or a quiet speaker's id
    @State private var open: String?
    /// the Bluetooth delay he is setting, until it is sent
    @State private var delay: Double?
    @State private var width: CGFloat = 0
    /// goes up with every press: an answer asked for before it is old news
    @State private var acts = 0
    @Environment(\.horizontalSizeClass) private var across
    private var phone: Bool { Device.isPhone && across == .compact }

    /// (an iPhone has no room for both: a name broke in two beside its slider)
    private var beside: CGFloat? { phone ? nil : Speakers.sliderWidth(column: width, large: type.isAccessibilitySize).map { CGFloat($0) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if phone {
                PhoneFold("Speakers", page: "home", id: "speakers", count: state?.playing.isEmpty == false ? "playing" : nil, trail: { buttons(short: true) }) { inside }
            } else {
                head
                inside
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .task(id: pulls) { await load() }
        .task(id: state?.busy == true) { await follow() }
        .task(id: delay) { await sendDelay() }
    }

    @ViewBuilder private var inside: some View {
            if let p = problem {
                said(p, bad: true).accessibilityIdentifier("speakers-error")
            } else if let s = state {
                rows(s)
            } else {
                LoadingNote(what: "Looking for speakers").padding(.vertical, 10)
            }
    }

    private func said(_ words: String, bad: Bool = false) -> some View {
        Text(words).font(.nx(.subheadline)).foregroundStyle(bad ? Theme.soon : Kit.muted)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 10)
    }

    @ViewBuilder private func rows(_ s: Speakers.State) -> some View {
        if let w = wrong { said(w, bad: true).accessibilityIdentifier("speakers-error") }
        if let o = s.other {
            said("\(o) is still open on the laptop and plays to the same speakers: quit it there, and Nexus takes over.", bad: true)
                .accessibilityIdentifier("speakers-other")
        }
        if s.speakers.isEmpty {
            said(s.scanning ? "Looking for your speakers on the network…" : "No speakers found yet. Are they on the same Wi-Fi as the laptop?")
                .accessibilityIdentifier("speakers-none")
        } else {
            ForEach(s.speakers) { p in SpeakerRow(speaker: p, beside: beside, open: opens(p.id), act: act) }
            all(s)
            studyRow(s.speakers)
        }
    }

    private func opens(_ id: String) -> Binding<Bool> {
        Binding(get: { open == id }, set: { open = $0 ? id : nil })
    }

    // ---- the head

    private var head: some View {
        HStack(spacing: 8) {
            Text("Speakers").font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink).lineLimit(1).fixedSize().accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            // whole words, then shorter ones, then a menu: whichever fits beside the name
            ViewThatFits(in: .horizontal) {
                buttons(short: false)
                buttons(short: true)
                HStack(spacing: 0) {
                    if anyPlays { stop(short: true) }
                    menu
                }
            }
            .layoutPriority(1) // (beside a Spacer it would be offered half the room, and shorten too soon)
        }
        .frame(minHeight: 44)
    }

    private var anyPlays: Bool { problem == nil && state?.playing.isEmpty == false }
    private var canPlayAll: Bool {
        guard problem == nil, let s = state else { return false }
        return s.speakers.count > 1 && s.playing.count < s.speakers.count
    }

    private func buttons(short: Bool) -> some View {
        HStack(spacing: short ? 4 : 12) {
            if canPlayAll {
                Button(action: playAll) { word(short ? "Play all" : "Play on all") }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Play on all")
                    .accessibilityIdentifier("speakers-all")
            }
            if anyPlays { stop(short: short) }
            Button(action: again) {
                Image(systemName: "arrow.clockwise").font(.nx(.subheadline)).foregroundStyle(Kit.muted)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(state?.scanning == true)
            .accessibilityLabel("Look for more speakers")
            .accessibilityIdentifier("speakers-scan")
        }
    }

    private func word(_ s: String) -> some View {
        Text(s).font(.nx(.subheadline)).foregroundStyle(Kit.ink).lineLimit(1).fixedSize()
            .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
    }

    private func stop(short: Bool) -> some View {
        Button { Task { await act([("call", .string("stopAll"))]) } } label: {
            HStack(spacing: 6) {
                Image(systemName: "stop.fill").font(.nx(.caption))
                if !short { Text("Stop").font(.nx(.subheadline)).lineLimit(1).fixedSize() }
            }
            .foregroundStyle(Kit.ink)
            .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Stop")
        .accessibilityIdentifier("speakers-stop")
    }

    private var menu: some View {
        Menu {
            if canPlayAll {
                Button(action: playAll) { Label("Play on all", systemImage: "play") }.accessibilityIdentifier("speakers-all")
            }
            Button(action: again) { Label("Look for more speakers", systemImage: "arrow.clockwise") }
                .disabled(state?.scanning == true)
                .accessibilityIdentifier("speakers-scan")
        } label: {
            Image(systemName: "ellipsis").font(.nx(.subheadline)).foregroundStyle(Kit.muted).frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .accessibilityLabel("More for speakers")
        .accessibilityIdentifier("speakers-more")
    }

    private func playAll() { Task { await act([("call", .string("play")), ("speakers", .string("all"))]) } }

    /// asks the laptop again, or, when it answers, has it look for more speakers
    private func again() {
        Task {
            if state == nil { await load() } else { await act([("call", .string("scan"))]) }
        }
    }

    // ---- all of them

    @ViewBuilder private func all(_ s: Speakers.State) -> some View {
        let name = s.speakers.count > 1 ? "All speakers" : "What plays"
        let level = SpeakerLevel(value: s.master, name: "Volume of all the speakers", id: "speakers-master", dim: s.playing.isEmpty) { n in
            await act([("call", .string("master")), ("value", .number(Double(n)))])
        }
        if let w = beside {
            HomeItem(icon: "music.note", lit: !s.nowPlaying.isEmpty, name: name, words: Speakers.allWords(s), id: "speakers-now", open: opens("all")) {
                level.frame(width: w)
            } fold: { source(s) }
        } else {
            HomeItem(icon: "music.note", lit: !s.nowPlaying.isEmpty, name: name, words: Speakers.allWords(s), id: "speakers-now", open: opens("all")) {
                EmptyView()
            } fold: { source(s) }
            level.padding(.leading, HomeItem<EmptyView, EmptyView>.indent)
        }
    }

    /// what plays, and how the speakers keep together
    private func source(_ s: Speakers.State) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text("Plays").font(.nx(.subheadline)).foregroundStyle(Kit.muted).accessibilityHidden(true)
                Spacer(minLength: 0)
                Picker("Plays", selection: Binding(get: { s.app ?? "" }, set: { id in
                    Task { await act([("call", .string("app")), ("id", .string(id))]) }
                })) {
                    Text("Everything on the laptop").tag("")
                    ForEach(Speakers.choices(apps, s)) { a in Text(a.active ? "\(a.name) (playing)" : a.name).tag(a.id) }
                }
                .labelsHidden()
                .accessibilityIdentifier("speakers-app")
            }
            .frame(minHeight: 44)
            if s.speakers.contains(where: { $0.kind == "bluetooth" }) {
                Stepper(value: Binding(get: { delay ?? s.delay }, set: { delay = ($0 * 10).rounded() / 10 }), in: 0...5, step: 0.1) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Bluetooth delay").font(.nx(.subheadline)).foregroundStyle(Kit.ink)
                        Text(String(format: "%.1f seconds", delay ?? s.delay)).font(.nx(.footnote)).monospacedDigit().foregroundStyle(Kit.muted)
                            .accessibilityIdentifier("speakers-delay-words")
                    }
                }
                .frame(minHeight: 44)
                .accessibilityIdentifier("speakers-delay")
            }
            if s.app?.isEmpty == false, s.cable {
                Toggle(isOn: Binding(get: { s.appLocal }, set: { on in Task { await act([("call", .string("appLocal")), ("value", .bool(on))]) } })) {
                    Text("Also on the laptop").font(.nx(.subheadline)).foregroundStyle(Kit.ink)
                }
                .tint(Theme.accent)
                .frame(minHeight: 44)
                .accessibilityIdentifier("speakers-local")
            }
            let place = Speakers.whereWords(s)
            if !place.isEmpty { Text(place).font(.nx(.footnote)).foregroundStyle(Kit.muted).accessibilityIdentifier("speakers-where") }
        }
        .task { await loadApps() }
    }

    /// once he has left the delay alone for a moment
    private func sendDelay() async {
        guard let d = delay else { return }
        try? await Task.sleep(for: .milliseconds(800))
        guard !Task.isCancelled else { return }
        // (a task of its own: the next press ends this one, and must not cut the ask off halfway)
        await Task { await act([("call", .string("delay")), ("value", .number(d))]) }.value
        if delay == d { delay = nil }
    }

    // ---- study music

    @ViewBuilder private func studyRow(_ speakers: [Speakers.Speaker]) -> some View {
        if let m = study {
            HomeItem(icon: "leaf", name: "Study music", words: Speakers.studyLine(m, of: speakers), bad: !m.error.isEmpty, id: "speakers-study", open: opens("study")) {
                Toggle("Study music", isOn: Binding(get: { studyPressed ?? m.on }, set: { on in
                    studyPressed = on
                    Task {
                        await setStudy([("on", .bool(on))])
                        studyPressed = nil
                    }
                }))
                .labelsHidden()
                .tint(Theme.accent)
                .accessibilityIdentifier("speakers-study-on")
            } fold: {
                VStack(alignment: .leading, spacing: 10) {
                    FlowRow(spacing: 8) {
                        ForEach(speakers) { p in studyChip(p, m) }
                    }
                    Text(studyDid ?? Speakers.studyWords(m)).font(.nx(.footnote)).foregroundStyle(Kit.muted)
                        .accessibilityIdentifier("speakers-study-words")
                    if let before = studyBefore {
                        Button("Undo") { Task { await pick(before, undoing: true) } }
                            .softButton()
                            .accessibilityIdentifier("speakers-study-undo")
                    }
                }
            }
        }
        if let p = studyProblem { said(p, bad: true).accessibilityIdentifier("speakers-study-error") }
    }

    private func studyChip(_ p: Speakers.Speaker, _ m: Speakers.Study) -> some View {
        let on = m.picked(p)
        return Button { Task { await pick(m.toggled(p)) } } label: {
            Text(p.name).modifier(BankChipLook(on: on))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(p.name)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("speakers-study-" + p.id)
    }

    private func pick(_ names: [String], undoing: Bool = false) async {
        let before = study?.speakers ?? []
        guard await setStudy([("speakers", .array(names.map { .string($0) }))]) else { return }
        studyDid = undoing ? nil : Speakers.studyPicked(names)
        studyBefore = undoing ? nil : before
    }

    /// asks the laptop to change study music; false when it couldn't (its words are shown under Study music)
    @discardableResult
    private func setStudy(_ args: [(String, JSONValue)] = []) async -> Bool {
        let r: Result<Speakers.Study, SpeakersError>
        switch await send("studySpeakers", args) {
        case .success(let text): r = Speakers.study(text)
        case .failure(let e): r = .failure(e)
        }
        switch r {
        case .success(let m):
            study = m
            studyProblem = nil
            studyDid = nil
            studyBefore = nil
            return true
        case .failure(let e):
            studyProblem = e.words
            return false
        }
    }

    // ---- asking the laptop

    private func ask(_ what: String, _ args: [(String, JSONValue)] = []) async -> Result<Speakers.State, SpeakersError> {
        switch await send(what, args) {
        case .success(let text): return Speakers.state(text)
        case .failure(let e): return .failure(e)
        }
    }

    /// one ask through the hub: the answer's text
    private func send(_ what: String, _ args: [(String, JSONValue)]) async -> Result<String, SpeakersError> {
        let body = Speakers.ask(what, args)
        if SmartHomeView.test { return .success(SpeakersDemo.shared.answer(body)) }
        switch await LaptopAsk.send(body) {
        case .success(let a):
            if a.code != 200 { return .failure(SpeakersError(words: Speakers.unreachable(a.code, a.text))) }
            return .success(a.text)
        case .failure(let e):
            return .failure(e)
        }
    }

    private func load() async {
        let asked = acts
        let r = await ask("speakersState")
        guard asked == acts else { return }
        switch r {
        case .success(let s):
            if !s.ready {
                state = nil
                problem = "Speakers isn't set up on the laptop yet: Smart home › Speakers › Set up, there."
                return
            }
            state = s
            problem = nil
            if !s.speakers.isEmpty { await setStudy() }
        case .failure(let e):
            if !Task.isCancelled { problem = e.words }
        }
    }

    /// while a speaker connects or the laptop looks for some, asks again every few seconds, for two minutes at most
    private func follow() async {
        for _ in 0..<40 {
            guard state?.busy == true else { return }
            try? await Task.sleep(for: .seconds(3))
            if Task.isCancelled { return }
            let asked = acts
            if case .success(let s) = await ask("speakersState"), asked == acts, s.ready { state = s }
        }
    }

    private func loadApps() async {
        if case .success(let text) = await send("speakersApps", []), case .success(let a) = Speakers.apps(text) { apps = a }
    }

    private func act(_ args: [(String, JSONValue)]) async {
        acts += 1
        let mine = acts
        let r = await ask("speakersDo", args)
        switch r {
        case .success(let s):
            // (pressed again since: that press's answer is the newer one)
            if mine == acts { state = s }
            wrong = nil
        case .failure(let e):
            wrong = e.words
        }
    }
}

/// One speaker: its icon or Play here starts it; while it plays its volume stands there (under the name where there is no room), and a
/// press on the icon stops it. A quiet one opens to its volume.
private struct SpeakerRow: View {
    let speaker: Speakers.Speaker
    /// how wide its slider stands beside the name; nil: under it
    let beside: CGFloat?
    let open: Binding<Bool>
    let act: ([(String, JSONValue)]) async -> Void

    private var icon: String { speaker.kind == "airplay" ? (speaker.on ? "hifispeaker.fill" : "hifispeaker") : "speaker.wave.2" }
    private var press: HomePress {
        HomePress(title: speaker.on ? "Stop \(speaker.name)" : "Play on \(speaker.name)", id: "speakers-toggle-" + speaker.id, run: flip)
    }

    var body: some View {
        if !speaker.on {
            HomeItem(icon: icon, press: press, name: speaker.name, words: Speakers.words(speaker), bad: Speakers.wrong(speaker),
                     id: "speakers-state-" + speaker.id, open: open) {
                Button(Device.isPhone ? "Play" : "Play here", action: flip)
                    .softButton()
                    .lineLimit(1)
                    .fixedSize()
                    .accessibilityLabel("Play here, \(speaker.name)")
                    .accessibilityIdentifier("speakers-play-" + speaker.id)
            } fold: { level }
        } else if let w = beside {
            playing { level.frame(width: w) }
        } else {
            VStack(alignment: .leading, spacing: 0) {
                playing { EmptyView() }
                level.padding(.leading, HomeItem<EmptyView, EmptyView>.indent)
            }
        }
    }

    private func playing<End: View>(@ViewBuilder _ end: @escaping () -> End) -> some View {
        HomeItem(icon: icon, lit: true, press: press, name: speaker.name, words: Speakers.words(speaker), bad: Speakers.wrong(speaker),
                 id: "speakers-name-" + speaker.id, wordsID: "speakers-state-" + speaker.id, end: end)
    }

    private var level: some View {
        SpeakerLevel(value: speaker.volume, name: "\(speaker.name) volume", id: "speakers-volume-" + speaker.id) { n in
            await act([("call", .string("volume")), ("id", .string(speaker.id)), ("value", .number(Double(n)))])
        }
    }

    private func flip() {
        open.wrappedValue = false
        Task { await act([("call", .string(speaker.on ? "off" : "on")), ("id", .string(speaker.id))]) }
    }
}

/// A volume: it follows the finger and is sent once, when let go. It then shows what the laptop says again.
private struct SpeakerLevel: View {
    let value: Int
    let name: String
    let id: String
    /// nothing plays: drawn quiet
    var dim = false
    let send: (Int) async -> Void
    /// where the finger left it, until the laptop has answered
    @State private var held: Double?
    /// goes up with each drag: an answer to the one before lets go of nothing
    @State private var drags = 0

    var body: some View {
        Slider(value: Binding(get: { held ?? Double(value) }, set: { held = $0 }), in: 0...100) { editing in
            if editing { drags += 1; return }
            guard let to = held else { return }
            let mine = drags
            Task {
                await send(Int(to.rounded()))
                if mine == drags { held = nil }
            }
        }
        .tint(dim ? Kit.faint : Theme.accent)
        .frame(minHeight: 44)
        .accessibilityLabel(name)
        .accessibilityValue("\(Int((held ?? Double(value)).rounded()))%")
        .accessibilityIdentifier(id)
    }
}

/// The laptop's Speakers as the UI tests see it (-NexusTestSmartHome): his two HomePod minis, the Beosound A5 and the Echo; Spotify
/// playing on Study Room (2).
@MainActor
final class SpeakersDemo {
    static let shared = SpeakersDemo()

    struct One { var id: String; var name: String; var kind: String; var on: Bool; var volume: Int }
    var all: [One] = [
        One(id: "a", name: "Study Room", kind: "airplay", on: false, volume: 40),
        One(id: "b", name: "Study Room (2)", kind: "airplay", on: true, volume: 35),
        One(id: "c", name: "Beosound A5", kind: "airplay", on: false, volume: 30),
        One(id: "bt:echo", name: "Echo Show", kind: "bluetooth", on: false, volume: 50),
    ]

    var master = 100
    var app = "spotify.exe"
    var delay = 1.8
    var appLocal = false
    static let apps = [("spotify.exe", "Spotify", true), ("chrome.exe", "Google Chrome", false)]

    var studyOn = false
    var studyNames: [String] = []

    private func study(_ a: JSONValue?) -> String {
        if let names = a?["speakers"]?.array { studyNames = names.compactMap(\.string) }
        if let on = a?["on"]?.bool { studyOn = on }
        let r: JSONValue = .object([("on", .bool(studyOn)), ("playlist", .bool(true)), ("speakers", .array(studyNames.map { .string($0) })), ("error", .string(""))])
        return JSONValue.object([("result", r)]).text
    }

    private func result() -> String {
        var list: [JSONValue] = []
        for o in all {
            list.append(.object([("id", .string(o.id)), ("name", .string(o.name)), ("kind", .string(o.kind)), ("on", .bool(o.on)),
                                 ("volume", .number(Double(o.volume))), ("status", .string(o.on ? "playing" : "idle")), ("error", .string("")), ("retries", .number(0))]))
        }
        let name = Self.apps.first { $0.0 == app }?.1
        let r: JSONValue = .object([
            ("ready", .bool(true)), ("speakers", .array(list)), ("master", .number(Double(master))), ("app", .string(app)), ("appName", .string(name ?? "")),
            ("delay", .number(delay)), ("cable", .bool(true)), ("appLocal", .bool(appLocal)), ("appStatus", .string(app.isEmpty ? "" : appLocal ? "local" : "parked")),
            ("nowPlaying", .object([("app", .string(name ?? "All apps")), ("title", .string(app == "spotify.exe" ? "Khruangbin - Maria También" : ""))])),
        ])
        return JSONValue.object([("result", r)]).text
    }

    func answer(_ body: JSONValue) -> String {
        let a = body["args"]
        if body["what"]?.string == "studySpeakers" { return study(a) }
        if body["what"]?.string == "speakersApps" {
            let list: [JSONValue] = Self.apps.map { .object([("id", .string($0.0)), ("name", .string($0.1)), ("active", .bool($0.2))]) }
            return JSONValue.object([("result", .array(list))]).text
        }
        let id = a?["id"]?.string ?? ""
        switch a?["call"]?.string ?? "" {
        case "on": for i in all.indices where all[i].id == id { all[i].on = true }
        case "off": for i in all.indices where all[i].id == id { all[i].on = false }
        case "volume": for i in all.indices where all[i].id == id { all[i].volume = Int(a?["value"]?.number ?? 50) }
        case "play": for i in all.indices { all[i].on = true }
        case "stopAll": for i in all.indices { all[i].on = false }
        case "master": master = Int(a?["value"]?.number ?? 100)
        case "app": app = id
        case "delay": delay = a?["value"]?.number ?? 1.8
        case "appLocal": appLocal = a?["value"]?.bool ?? false
        default: break
        }
        return result()
    }
}
