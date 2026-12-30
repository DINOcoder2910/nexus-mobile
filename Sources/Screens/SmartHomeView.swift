import SwiftUI
import NexusCore

/// Smart home on the iPad and iPhone (Go anywhere, the iPhone's Go, Settings › Smart home; NC/SmartHome.swift; the laptop's Smart home
/// page): his lights straight on the home network through the G14 hub, as a room with a lamp for each (SmartHomeRoom), and under it the
/// speakers, what happens by itself (SmartHomeByItself: the wake-up light, schedules) and the printer's part. Adding lights and saying
/// something through the Echo open as sheets (SmartHomeSheets). The hub is asked straight, with this device's hub token.
/// `-NexusTestSmartHome` and `-NexusTestSmartHomeFull` answer from SmartHomeDemo, without a hub.
@MainActor
struct SmartHomeView: View {
    static let full = ProcessInfo.processInfo.arguments.contains("-NexusTestSmartHomeFull")
    static let test = full || ProcessInfo.processInfo.arguments.contains("-NexusTestSmartHome")
    /// to another page; nil inside Settings, where this page is pushed and opens its next page itself
    let go: ((Screen) -> Void)?
    init(go: ((Screen) -> Void)? = nil) { self.go = go }

    @Environment(\.space) private var space
    @Environment(\.horizontalSizeClass) private var across
    @State private var status: SmartHome.Status?
    @State private var problem: String?
    @State private var note: String?
    @State private var undo: JSONValue?
    @State private var sheet: Side?
    /// pulled down to look again: the speakers and the laptop's volumes too
    @State private var pulls = 0
    @State private var width: CGFloat = 0
    @State private var printer = false
    /// goes up with every press: an answer asked for before it is old news
    @State private var acts = 0

    private enum Side: String, Identifiable {
        case lights, hand, say
        var id: String { rawValue }
    }

    private var lights: [SmartHome.Light] { status?.lights ?? [] }
    private var echos: [SmartHome.Echo] { status?.echos ?? [] }
    /// no room in the bar for words: All on and All off come first in the menu
    private var slim: Bool { Device.isPhone || across == .compact }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                SmartHomeRoom(lights: lights, said: SmartHome.said(status, failed: problem != nil), width: width, act: press) { notes } empty: { empty }
                HomeColumns(columns: SmartHome.homeColumns(min(width, 1400)), gap: space.partGap) {
                    speakers
                    if let s = status, !s.lights.isEmpty || !s.echos.isEmpty {
                        SmartHomeByItself(status: s, change: change)
                    }
                    PrinterPart(go: open)
                }
                .padding(.horizontal, space.colPad)
                .padding(.top, space.partGap)
                // (the last row scrolls clear of what floats at the foot, as on every page of columns)
                .padding(.bottom, Device.isPhone ? PhonePlus.room : space.partGap + 56)
                .frame(maxWidth: 1400)
                .frame(maxWidth: .infinity)
            }
        }
        .scrollDismissesKeyboard(.immediately)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .background(Kit.page)
        // what just happened (and its Undo) in a bar at the foot, so it is in sight wherever the page is scrolled
        .safeAreaInset(edge: .bottom) { foot }
        .navigationTitle("Smart home")
        .navigationBarTitleDisplayMode(.inline)
        .phoneName("Smart home", taken: 60)
        .toolbar { ToolbarItemGroup(placement: .topBarTrailing) { bar } }
        .navigationDestination(isPresented: $printer) { PrinterScreen(go: { PagePushes.ask($0) }) }
        .sheet(item: $sheet) { side($0) }
        .task { await load() }
        // while the hub sweeps the network for a light, look again every few seconds
        .task(id: status?.finding == true) {
            while status?.finding == true, !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                if !Task.isCancelled { await load() }
            }
        }
        .refreshable { await pulled() }
    }

    // ---- the parts

    @ViewBuilder private var notes: some View {
        if let p = problem { Text(p).accessibilityIdentifier("smarthome-error") }
        ForEach(status?.problems ?? [], id: \.self) { p in Text(p).foregroundStyle(Theme.soon).accessibilityIdentifier("smarthome-problem") }
        if status?.finding == true { Text("Looking for your lights on the network…").accessibilityIdentifier("smarthome-finding") }
    }

    @ViewBuilder private var empty: some View {
        if problem != nil {
            Button("Try again") { Task { await load() } }.softButton().accessibilityIdentifier("smarthome-again")
        } else if status != nil {
            Button { sheet = .lights } label: { Label("Add lights", systemImage: "plus") }.softButton().accessibilityIdentifier("smarthome-add-first")
        }
    }

    /// the speakers, and the laptop's app volumes as their last row
    private var speakers: some View {
        VStack(alignment: .leading, spacing: 0) {
            SpeakersSection(pulls: pulls)
            AppVolumesSection(pulls: pulls)
        }
        .padding(.horizontal, space.colPad)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .kitSurface()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("smarthome-speakers")
    }

    @ViewBuilder private var foot: some View {
        if let n = note {
            HStack {
                Text(n).accessibilityIdentifier("smarthome-note")
                Spacer()
                if undo != nil {
                    Button("Undo") { Task { await runUndo() } }
                        .softButton()
                        .accessibilityIdentifier("smarthome-undo")
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.bar)
            .ownFoot() // (the feedback button covered its Undo)
        }
    }

    @ViewBuilder private var bar: some View {
        if !slim {
            if !echos.isEmpty { Button("Announce") { sheet = .say }.accessibilityIdentifier("smarthome-announce-open") }
            all
        }
        Menu {
            if slim { all }
            if !echos.isEmpty {
                Button { sheet = .say } label: { Label("Say or ask Alexa…", systemImage: "speaker.wave.2") }.accessibilityIdentifier("smarthome-say-open")
            }
            SwiftUI.Section {
                Button { sheet = .lights } label: { Label("Add lights…", systemImage: "plus") }.accessibilityIdentifier("smarthome-add-lights-open")
                Button { sheet = .hand } label: { Label("Add one light by hand…", systemImage: "lightbulb") }.accessibilityIdentifier("smarthome-hand-open")
            }
            if let s = status, s.localLights > 0 {
                SwiftUI.Section {
                    Button { Task { await find() } } label: {
                        Label("Find the lights again", systemImage: "magnifyingglass")
                        Text("\(s.localFound) of \(s.localLights) found on your network")
                    }
                    .disabled(s.finding)
                    .accessibilityIdentifier("smarthome-find")
                }
            }
            if let s = status {
                SwiftUI.Section { Text(s.alexaSignedIn ? "Alexa: signed in, for your Echo" : "Alexa is connected on the laptop’s Smart home page") }
            }
        } label: { Label("More", systemImage: "ellipsis.circle") }
            .accessibilityIdentifier("smarthome-more")
    }

    @ViewBuilder private var all: some View {
        if lights.count > 1 {
            Button("All on") { press("all", "on", .bool(true)) }.accessibilityIdentifier("smarthome-all-on")
            Button("All off") { press("all", "off", .bool(true)) }.accessibilityIdentifier("smarthome-all-off")
        }
    }

    @ViewBuilder private func side(_ s: Side) -> some View {
        switch s {
        case .lights: AddLightsSheet(hand: false, send: addLights)
        case .hand: AddLightsSheet(hand: true, send: addLights)
        case .say: if let st = status { SayAlexaSheet(status: st, send: act) }
        }
    }

    /// (Settings pushed this page: `go` from there is dropped on the iPad, docs/ci-lessons.md, so the printer is pushed on top here)
    private func open(_ s: Screen) {
        if let go { go(s) } else if s == .printer { printer = true } else { PagePushes.ask(s) }
    }

    // ---- talking to the hub

    private func ask(_ route: String, _ body: JSONValue?) async throws -> String {
        if Self.test {
            let text = SmartHomeDemo.shared.answer(route, body)
            if let msg = (try? JSONValue.parse(text))?["error"]?.string { throw SmartHomeError(words: msg) }
            return text
        }
        let d = UserDefaults.standard
        let token = (Keychain.get("hub-token") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard let hub = HTTPSyncTransport.hubURL(d.string(forKey: "sync.hubAddress") ?? ""), !token.isEmpty else {
            throw SmartHomeError(words: "Set up sync with the hub first (Settings › Sync): Smart home runs on the G14.")
        }
        var r = URLRequest(url: hub.appendingPathComponent(route))
        r.httpMethod = body == nil ? "GET" : "POST"
        r.timeoutInterval = route.hasSuffix("local") ? 70 : 30
        r.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        r.setValue(d.string(forKey: "sync.deviceName") ?? "iPad", forHTTPHeaderField: "X-Nexus-Device")
        if let b = body {
            r.httpBody = Data(b.text.utf8)
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, resp) = try await URLSession.shared.data(for: r)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        let text = String(decoding: data, as: UTF8.self)
        if code == 404 { throw SmartHomeError(words: "The hub can't do Smart home yet: update it on the G14.") }
        if code == 401 { throw SmartHomeError(words: "The hub refused this device's token. Check it in Settings › Sync.") }
        if let msg = (try? JSONValue.parse(text))?["error"]?.string { throw SmartHomeError(words: msg) }
        if code != 200 { throw SmartHomeError(words: "The hub answered with an error (\(code)).") }
        return text
    }

    private func words(_ e: Error) -> String { (e as? SmartHomeError)?.words ?? e.localizedDescription }

    private func pulled() async {
        pulls += 1
        await load()
    }

    private func load() async {
        let asked = acts
        do {
            let text = try await ask("v1/home", nil)
            // (a lamp was pressed since: that press asks again itself, and this answer would put the lamp back for a moment)
            guard asked == acts else { return }
            guard let s = SmartHome.status(text) else { problem = "The G14's answer didn't read."; return }
            status = s
            problem = nil
        } catch {
            if !Task.isCancelled { problem = words(error) }
        }
    }

    /// a lamp, its slider, a colour, All on: the room answers at once, the hub has the last word
    private func press(_ light: String, _ kind: String, _ value: JSONValue) {
        acts += 1
        if var s = status {
            let what: JSONValue = .object([(kind, value)])
            for i in s.lights.indices where light == "all" || s.lights[i].id == light { s.lights[i] = SmartHome.lit(s.lights[i], what) }
            status = s
        }
        Task {
            if let wrong = await act(SmartHome.doBody(light: light, kind, value)) {
                note = wrong
                undo = nil
            }
        }
    }

    /// one thing now; what went wrong, in words
    private func act(_ body: JSONValue) async -> String? {
        var wrong: String?
        do { _ = try await ask("v1/home/do", body) } catch { wrong = words(error) }
        await load()
        return wrong
    }

    private func change(_ body: JSONValue, _ said: String) async -> Bool {
        do {
            let text = try await ask("v1/home/set", body)
            undo = SmartHome.undoBody(text)
            note = said
            await load()
            return true
        } catch {
            note = words(error)
            undo = nil
            return false
        }
    }

    private func runUndo() async {
        guard let u = undo else { return }
        undo = nil
        note = nil
        do { _ = try await ask("v1/home/set", u) } catch { note = words(error) }
        await load()
    }

    /// his lights' keys, or one by hand: what went wrong, for the sheet; nil when they came, and the sheet goes
    private func addLights(_ body: JSONValue) async -> String? {
        do {
            let text = try await ask("v1/home/local", body)
            if let s = SmartHome.status(text) { status = s }
            let added = Int((try? JSONValue.parse(text))?["added"]?.number ?? 0)
            note = "\(added) light\(added == 1 ? "" : "s") added · \(status?.localFound ?? 0) found on your network"
            undo = nil
            sheet = nil
            return nil
        } catch {
            return words(error)
        }
    }

    private func find() async {
        undo = nil
        do {
            let text = try await ask("v1/home/local", .object([("call", .string("find"))]))
            if let s = SmartHome.status(text) { status = s }
            note = "\(status?.localFound ?? 0) of \(status?.localLights ?? 0) found"
        } catch {
            note = words(error)
        }
    }
}

struct SmartHomeError: Error { let words: String }
