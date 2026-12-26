import SwiftUI
import NexusCore

/// Speakers on the iPad and iPhone (Settings › Smart home, the last section; NC/Speakers.swift; the laptop's Speakers section):
/// his HomePod Cast app inside Nexus. The laptop plays its sound, or Spotify's, on his HomePods, the Beosound A5 and the Echo; here
/// each speaker plays or stops with a tap, a slider sets its volume, and Play on all / Stop do them all. Asked through the hub
/// (POST /v2/ask, kind "speakers"), answered by Nexus on the laptop while it is open. Study music (Dec 22) picks the speakers his
/// study playlist plays on when a study timer starts, as on the laptop. `-NexusTestSmartHome` answers from
/// SpeakersDemo, without a hub.
@MainActor
struct SpeakersSection: View {
    @State private var state: Speakers.State?
    @State private var problem: String?
    @State private var study: Speakers.Study?
    @State private var studyProblem: String?
    /// what the last pick did, and the picks before it (its Undo)
    @State private var studyDid: String?
    @State private var studyBefore: [String]?

    var body: some View {
        Section {
            if let p = problem {
                Text(p).foregroundStyle(.secondary).accessibilityIdentifier("speakers-error")
            } else if let s = state {
                if let o = s.other {
                    Text("\(o) is still open on the laptop and plays to the same speakers: quit it there, and Nexus takes over.")
                        .foregroundStyle(.orange)
                }
                if !s.nowPlaying.isEmpty {
                    Label(s.nowPlaying, systemImage: "music.note").accessibilityIdentifier("speakers-now")
                }
                if s.speakers.isEmpty {
                    Text("No speakers found yet. Are they on the same Wi-Fi as the laptop?").foregroundStyle(.secondary)
                }
                ForEach(s.speakers) { p in
                    SpeakerRow(speaker: p) { args in Task { await act(args) } }
                }
                HStack {
                    if s.speakers.count > 1 {
                        Button("Play on all") { Task { await act([("call", .string("play")), ("speakers", .string("all"))]) } }
                            .softButton()
                            .accessibilityIdentifier("speakers-all")
                    }
                    if !s.playing.isEmpty {
                        Button("Stop") { Task { await act([("call", .string("stopAll"))]) } }
                            .softButton()
                            .accessibilityIdentifier("speakers-stop")
                    }
                    Spacer()
                }
                .accessibilityElement(children: .contain)
                if !s.speakers.isEmpty { studyRow(s.speakers) }
            } else {
                LoadingNote(what: "Looking for speakers")
            }
        } header: {
            Text("Speakers")
        } footer: {
            Text("The laptop's sound on your AirPlay and Bluetooth speakers. What plays is picked on the laptop (Smart home › Speakers).")
        }
        .task { await load() }
    }

    // ---- study music

    @ViewBuilder private func studyRow(_ speakers: [Speakers.Speaker]) -> some View {
        if let m = study {
            VStack(alignment: .leading, spacing: 10) {
                Label("Study music", systemImage: "music.note.list")
                FlowRow(spacing: 8) {
                    ForEach(speakers) { p in studyChip(p, m) }
                }
                Text(studyDid ?? Speakers.studyWords(m))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("speakers-study-words")
                if !m.error.isEmpty {
                    Text("Last time: \(m.error)").font(.caption).foregroundStyle(.orange)
                }
                if let p = studyProblem {
                    Text(p).font(.caption).foregroundStyle(.orange).accessibilityIdentifier("speakers-study-error")
                }
                if let before = studyBefore {
                    Button("Undo") { Task { await pick(before, undoing: true) } }
                        .softButton()
                        .accessibilityIdentifier("speakers-study-undo")
                } else if !m.on {
                    Button("Turn on study music") { Task { await setStudy([("on", .bool(true))]) } }
                        .softButton()
                        .accessibilityIdentifier("speakers-study-on")
                }
            }
            .padding(.vertical, 4)
            .accessibilityElement(children: .contain)
        } else if let p = studyProblem {
            Text(p).font(.caption).foregroundStyle(.secondary).accessibilityIdentifier("speakers-study-error")
        }
    }

    private func studyChip(_ p: Speakers.Speaker, _ m: Speakers.Study) -> some View {
        let on = m.picked(p)
        return Button { Task { await pick(m.toggled(p)) } } label: {
            Text(p.name).modifier(BankChipLook(on: on))
        }
        .buttonStyle(.borderless)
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

    /// asks the laptop to change study music; false when it couldn't (its words are shown under the speakers)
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
        let d = UserDefaults.standard
        let token = (Keychain.get("hub-token") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard let hub = HTTPSyncTransport.hubURL(d.string(forKey: "sync.hubAddress") ?? ""), !token.isEmpty else {
            return .failure(SpeakersError(words: "Set up sync with the hub first (Settings › Sync)."))
        }
        var r = URLRequest(url: hub.appendingPathComponent("v2/ask"))
        r.httpMethod = "POST"
        r.timeoutInterval = 30
        r.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        r.setValue(d.string(forKey: "sync.deviceName") ?? "iPad", forHTTPHeaderField: "X-Nexus-Device")
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = Data(body.text.utf8)
        do {
            let (data, resp) = try await URLSession.shared.data(for: r)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            let text = String(decoding: data, as: UTF8.self)
            if code != 200 { return .failure(SpeakersError(words: Speakers.unreachable(code, text))) }
            return .success(text)
        } catch {
            return .failure(SpeakersError(words: error.localizedDescription))
        }
    }

    private func load() async {
        switch await ask("speakersState") {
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
            problem = e.words
        }
    }

    private func act(_ args: [(String, JSONValue)]) async {
        switch await ask("speakersDo", args) {
        case .success(let s):
            state = s
            problem = nil
        case .failure(let e):
            problem = e.words
        }
    }
}

/// one speaker: tap to play or stop it, drag for its volume
struct SpeakerRow: View {
    let speaker: Speakers.Speaker
    let act: ([(String, JSONValue)]) -> Void
    @State private var level: Double = 50

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Button {
                    act([("call", .string(speaker.on ? "off" : "on")), ("id", .string(speaker.id))])
                } label: {
                    Image(systemName: speaker.kind == "airplay" ? (speaker.on ? "hifispeaker.fill" : "hifispeaker") : "speaker.wave.2")
                        .font(.title2)
                        .foregroundStyle(speaker.on ? Color.accentColor : Color.secondary)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(speaker.on ? "Stop \(speaker.name)" : "Play on \(speaker.name)")
                .accessibilityIdentifier("speakers-toggle-" + speaker.id)
                VStack(alignment: .leading) {
                    Text(speaker.name)
                    Text(Speakers.words(speaker))
                        .font(.caption)
                        .foregroundStyle(speaker.error.isEmpty || speaker.status == "playing" ? Color.secondary : Color.orange)
                        .accessibilityIdentifier("speakers-state-" + speaker.id)
                }
                Spacer()
            }
            Slider(value: $level, in: 0...100, step: 1, onEditingChanged: { editing in
                if !editing { act([("call", .string("volume")), ("id", .string(speaker.id)), ("value", .number(level.rounded()))]) }
            })
            .accessibilityLabel("\(speaker.name) volume")
        }
        .padding(.vertical, 4)
        .onAppear { level = Double(speaker.volume) }
        .onChange(of: speaker.volume) { _, v in level = Double(v) }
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
        let r: JSONValue = .object([
            ("ready", .bool(true)), ("speakers", .array(list)), ("master", .number(100)), ("app", .string("spotify.exe")), ("appName", .string("Spotify")),
            ("nowPlaying", .object([("app", .string("Spotify")), ("title", .string("Khruangbin - Maria También"))])),
        ])
        return JSONValue.object([("result", r)]).text
    }

    func answer(_ body: JSONValue) -> String {
        let a = body["args"]
        if body["what"]?.string == "studySpeakers" { return study(a) }
        let id = a?["id"]?.string ?? ""
        switch a?["call"]?.string ?? "" {
        case "on": for i in all.indices where all[i].id == id { all[i].on = true }
        case "off": for i in all.indices where all[i].id == id { all[i].on = false }
        case "volume": for i in all.indices where all[i].id == id { all[i].volume = Int(a?["value"]?.number ?? 50) }
        case "play": for i in all.indices { all[i].on = true }
        case "stopAll": for i in all.indices { all[i].on = false }
        default: break
        }
        return result()
    }
}
