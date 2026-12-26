import SwiftUI
import UIKit
import NexusCore

/// Apps on the laptop (Settings › Smart home, under Speakers; NC/AppVolumes.swift; the laptop's "Apps on this laptop"): the laptop's
/// own volume, a slider and a mute for each app that uses its sound, and "Lower music while someone talks". Asked through the hub as
/// Speakers is. It looks when the section comes on screen, when the app comes back to the front and on a pull down; nothing polls.
/// `-NexusTestSmartHome` answers from AppVolumesDemo, without a hub.
@MainActor
struct AppVolumesSection: View {
    /// goes up when the page is pulled down
    let pulls: Int
    @State private var model = AppVolumesModel()
    @Environment(\.scenePhase) private var phase

    var body: some View {
        Section {
            if let p = model.problem {
                Text(p).foregroundStyle(.secondary).accessibilityIdentifier("volumes-error")
                Button("Look again") { model.look(now: true) }
                    .softButton()
                    .accessibilityIdentifier("volumes-again")
            } else if let s = model.state {
                if s.available { rows(s) } else {
                    Text("The volume of each app works with a Windows laptop.").foregroundStyle(.secondary).accessibilityIdentifier("volumes-unavailable")
                }
            } else {
                LoadingNote(what: "Asking the laptop")
            }
        } header: {
            Text("Apps on the laptop")
        } footer: {
            Text("When Speakers plays an app, its volume here also changes how loud it is on the speakers. The laptop's own volume doesn't.")
        }
        .onAppear { model.look() }
        .onChange(of: pulls) { _, _ in model.look(now: true) }
        .onChange(of: phase) { _, p in if p == .active { model.look() } }
    }

    @ViewBuilder
    private func rows(_ s: AppVolumes.State) -> some View {
        if let n = model.note {
            Text(n).foregroundStyle(.orange).accessibilityIdentifier("volumes-note")
        }
        if let l = s.laptop {
            AppVolumeRow(id: "laptop", name: "The laptop", note: "", symbol: "laptopcomputer", picture: nil, level: l,
                         onVolume: { model.put(.laptopVolume($0)) }, onMute: { model.put(.laptopMute($0)) })
        }
        ForEach(s.apps) { a in
            AppVolumeRow(id: a.id, name: a.name, note: AppVolumes.note(a), symbol: a.system ? "bell" : "app", picture: model.pictures[a.id], level: a.level,
                         onVolume: { model.put(.volume(app: a.id, $0)) }, onMute: { model.put(.mute(app: a.id, $0)) })
        }
        if s.apps.isEmpty {
            Text("No app on the laptop is using the sound. Play something there, then pull down to look again.")
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("volumes-none")
        }
        Toggle(isOn: Binding(get: { s.dip }, set: { model.put(.dip($0)) })) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Lower music while someone talks")
                Text("The tutor, a call or Live. Spotify and other players drop to a quarter and come back after.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityIdentifier("volumes-dip")
    }
}

/// one volume: its icon and name, a slider, its level, mute
struct AppVolumeRow: View {
    let id: String
    let name: String
    let note: String
    let symbol: String
    let picture: UIImage?
    let level: AppVolumes.Level
    let onVolume: (Int) -> Void
    let onMute: (Bool) -> Void
    /// where the slider is while his finger is on it; nil otherwise, when it shows the laptop's level
    @State private var held: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                icon.accessibilityHidden(true)
                VStack(alignment: .leading) {
                    Text(name)
                    if !note.isEmpty {
                        Text(note).font(.caption).foregroundStyle(.secondary).accessibilityIdentifier("volumes-state-" + id)
                    }
                }
                Spacer()
                Text(level.muted ? "Muted" : "\(shown)")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("volumes-level-" + id)
                Button { onMute(!level.muted) } label: {
                    Image(systemName: level.muted ? "speaker.slash.fill" : "speaker.wave.2")
                        .font(.title3)
                        .foregroundStyle(level.muted ? Color.accentColor : Color.secondary)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(level.muted ? "Unmute \(name)" : "Mute \(name)")
                .accessibilityIdentifier("volumes-mute-" + id)
            }
            Slider(value: Binding(get: { held ?? Double(level.volume) }, set: { move($0) }), in: 0...100, step: 1, onEditingChanged: { editing in
                held = editing ? Double(level.volume) : nil
            })
            .opacity(level.muted ? 0.5 : 1)
            .accessibilityLabel("\(name) volume")
            .accessibilityIdentifier("volumes-slider-" + id)
        }
        .padding(.vertical, 4)
    }

    private var shown: Int { Int((held ?? Double(level.volume)).rounded()) }

    /// every step goes to the model, which shows it at once and sends the newest a few times a second
    private func move(_ to: Double) {
        let n = Int(to.rounded())
        guard n != shown else { return }
        if held != nil { held = to }
        onVolume(n)
    }

    @ViewBuilder
    private var icon: some View {
        if let p = picture {
            Image(uiImage: p).resizable().scaledToFit().frame(width: 28, height: 28)
        } else {
            Image(systemName: symbol).font(.title3).foregroundStyle(.secondary).frame(width: 28, height: 28)
        }
    }
}

/// asks the laptop and keeps what it said (the rules are AppVolumes.Desk's)
@MainActor
@Observable
final class AppVolumesModel {
    /// at most this often while a slider moves
    private static let gap: Duration = .milliseconds(250)

    private var desk = AppVolumes.Desk()
    /// the laptop can't be asked: said in place of the rows
    private(set) var problem: String?
    /// a change that didn't go through: said above them
    private(set) var note: String?
    /// an app's icon doesn't change: asked for once
    private(set) var pictures: [String: UIImage] = [:]
    @ObservationIgnored private var pictured: Set<String> = []
    @ObservationIgnored private var looking = false
    @ObservationIgnored private var lookedAt: ContinuousClock.Instant?

    var state: AppVolumes.State? { desk.state }

    /// how things are on the laptop. Every row of the section says when it comes on screen, so a look just done is enough, unless `now`
    func look(now: Bool = false) {
        guard !looking else { return }
        if !now, let t = lookedAt, ContinuousClock.now - t < .seconds(3) { return }
        guard let mark = desk.look() else { return }
        looking = true
        // its own task: a row scrolled away doesn't cancel it halfway
        Task {
            var r = await ask(AppVolumes.ask(icons: pictured.isEmpty))
            if case .success(let s) = r, !pictured.isEmpty, s.apps.contains(where: { !pictured.contains($0.id) }) {
                r = await ask(AppVolumes.ask(icons: true))
            }
            switch r {
            case .success(let s):
                for (id, png) in s.icons { pictures[id] = UIImage(data: png) }
                pictured.formUnion(s.apps.map(\.id))
                desk.looked(s, mark)
                problem = nil
            case .failure(let e):
                desk.lost(mark)
                if desk.state == nil { problem = e.words }
            }
            lookedAt = .now
            looking = false
            // something was done here meanwhile, so this answer didn't count: once more, unless that one's answer is still to come
            if let new = desk.look(), new != mark { look(now: true) }
        }
    }

    func put(_ c: AppVolumes.Change) {
        desk.put(c)
        guard let first = desk.next() else { return }
        Task { await send(first) }
    }

    private func send(_ first: AppVolumes.Change) async {
        var c = first
        while true {
            let from = ContinuousClock.now
            switch await ask(AppVolumes.ask(c)) {
            case .success(let s):
                note = nil
                // held until the gap is over, so the next one can't go out sooner
                try? await Task.sleep(until: from + Self.gap, clock: .continuous)
                desk.done(s)
            case .failure(let e):
                note = e.words
                desk.failed()
                look(now: true)
                return
            }
            guard let n = desk.next() else { return }
            c = n
        }
    }

    private func ask(_ body: JSONValue) async -> Result<AppVolumes.State, SpeakersError> {
        if SmartHomeView.test {
            try? await Task.sleep(for: .milliseconds(100))
            let a = AppVolumesDemo.shared.answer(body)
            return AppVolumes.state(a.code, a.text)
        }
        switch await LaptopAsk.send(body) {
        case .success(let a): return AppVolumes.state(a.code, a.text)
        case .failure(let e): return .failure(e)
        }
    }
}

/// The laptop's apps as the UI tests see them (-NexusTestSmartHome), as the laptop's own stand-in has them (mixer.rs `Fake`): Spotify
/// playing, Chrome, Discord, Windows' sounds. `-NexusTestVolumes talk` (someone talks: Spotify is lowered), `quiet` (no app uses the
/// sound), `none` (not Windows), `old` (a Nexus that doesn't know the ask), `away` (closed; it is back at the second look).
@MainActor
final class AppVolumesDemo {
    static let shared = AppVolumesDemo()

    private struct One { var id: String; var name: String; var volume: Int; var muted = false; var playing = false }
    private var all: [One] = [
        One(id: "chrome.exe", name: "Google Chrome", volume: 100, playing: true),
        One(id: "discord.exe", name: "Discord", volume: 70),
        One(id: "spotify.exe", name: "Spotify", volume: 80, playing: true),
        One(id: "system", name: "System sounds", volume: 50),
    ]
    private var laptop = AppVolumes.Level(volume: 45, muted: false)
    private var dip = true
    private var mode = UserDefaults.standard.string(forKey: "NexusTestVolumes") ?? ""

    func answer(_ body: JSONValue) -> LaptopAsk.Answer {
        let what = body["what"]?.string ?? ""
        switch mode {
        case "away":
            mode = ""
            return error(503, "Nexus on the laptop isn't connected: it is closed, asleep or offline.")
        case "old": return error(200, "Nexus doesn't answer \(what) for Speakers.")
        case "none": return LaptopAsk.Answer(code: 200, text: "{\"result\":{\"available\":false,\"laptop\":null,\"apps\":[],\"dip\":{\"on\":false,\"active\":false}}}")
        case "quiet": all = []
        default: break
        }
        if what == "appVolumesDo", let a = body["args"] { act(a) }
        return LaptopAsk.Answer(code: 200, text: state())
    }

    private func error(_ code: Int, _ words: String) -> LaptopAsk.Answer {
        LaptopAsk.Answer(code: code, text: JSONValue.object([("error", .string(words))]).text)
    }

    private func act(_ a: JSONValue) {
        let i = all.firstIndex { $0.id == a["app"]?.string }
        let n = Int(a["value"]?.number ?? 0)
        let on = a["value"]?.bool ?? false
        switch a["call"]?.string ?? "" {
        case "volume": if let i { all[i].volume = n; all[i].muted = false }
        case "mute": if let i { all[i].muted = on }
        case "laptopVolume": laptop = AppVolumes.Level(volume: n, muted: false)
        case "laptopMute": laptop.muted = on
        case "dip": dip = on
        default: break
        }
    }

    private func state() -> String {
        let talk = mode == "talk" && dip
        var apps: [JSONValue] = []
        for o in all {
            apps.append(.object([("id", .string(o.id)), ("name", .string(o.name)), ("volume", .number(Double(o.volume))), ("muted", .bool(o.muted)),
                                 ("playing", .bool(o.playing && !o.muted)), ("system", .bool(o.id == "system")), ("lowered", .bool(talk && o.id == "spotify.exe"))]))
        }
        let own: JSONValue = .object([("volume", .number(Double(laptop.volume))), ("muted", .bool(laptop.muted))])
        let r: JSONValue = .object([("available", .bool(true)), ("laptop", own), ("apps", .array(apps)),
                                    ("dip", .object([("on", .bool(dip)), ("active", .bool(talk))]))])
        return JSONValue.object([("result", r)]).text
    }
}
