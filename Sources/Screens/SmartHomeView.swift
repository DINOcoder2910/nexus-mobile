import SwiftUI
import NexusCore

/// Smart home on the iPad and iPhone (Settings › Smart home; NC/SmartHome.swift; the laptop's Smart home page): his lights straight
/// on the home network through the G14 hub, the wake-up light that comes up before the bed alarm's wake time, schedules with Undo,
/// the Echo through Alexa when the laptop connected it, and the lights' keys once (Access ID and Secret of his Tuya project).
/// The hub is asked straight, with this device's hub token. `-NexusTestSmartHome` answers from SmartHomeDemo, without a hub.
/// Dec 16: the 3D printer is a section at the end (PrinterScreen `embedded`); the printer's place opens it here (`printer: true`).
@MainActor
struct SmartHomeView: View {
    static let test = ProcessInfo.processInfo.arguments.contains("-NexusTestSmartHome")
    /// opened as "3D printer": straight to its section
    let printer: Bool
    /// to another page, for a queued print's project; nil inside Settings
    let go: ((Screen) -> Void)?
    init(printer: Bool = false, go: ((Screen) -> Void)? = nil) { self.printer = printer; self.go = go }

    @State private var status: SmartHome.Status?
    @State private var problem: String?
    @State private var note: String?
    @State private var undo: JSONValue?
    @State private var busy = false
    @State private var showAdd = false
    @State private var keyID = ""
    @State private var keySecret = ""
    @State private var center = "in"
    @State private var say = ""
    @State private var adding = false
    @State private var jump = 0
    /// pulled down to look again: the laptop's volumes too
    @State private var pulls = 0
    @State private var addAt = SmartHomeView.defaultAt()
    @State private var addLight = ""
    @State private var addKind = "off"

    var body: some View {
        ScrollViewReader { proxy in
        List {
            if let p = problem {
                Section { Text(p).foregroundStyle(.secondary).accessibilityIdentifier("smarthome-error") }
            }
            if let s = status {
                Section {
                    Text(SmartHome.lede(s)).accessibilityIdentifier("smarthome-lede").id("smarthome-top")
                    ForEach(s.problems, id: \.self) { p in Text(p).foregroundStyle(.orange) }
                }
                if s.empty || showAdd {
                    addLightsSection
                }
                if !s.empty {
                    lightsSection(s)
                    wakeSection(s)
                    if !s.echos.isEmpty { echoSection(s) }
                    schedulesSection(s)
                    footSection(s)
                }
            } else if problem == nil {
                Section { LoadingNote(what: "Asking your home") }
            }
            SpeakersSection()
            AppVolumesSection(pulls: pulls)
            Section {
                PrinterScreen(embedded: true, go: go).id("smarthome-printer")
            } header: {
                Text("3D printer")
            }
        }
        // what just happened (and its Undo) in a bar at the foot, so it is in sight wherever the list is scrolled (train 12 run 3:
        // a note in the list's first section was off screen below the key fields, so the UI test never found it)
        .safeAreaInset(edge: .bottom) {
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
        .navigationTitle("Smart home")
        .task { await load() }
        .refreshable { await pulled() }
        // the lights just added: back to the top, where they are (the key fields were at the foot)
        .onChange(of: jump) { _, _ in proxy.scrollTo("smarthome-top", anchor: .top) }
        .task {
            guard printer else { return }
            try? await Task.sleep(nanoseconds: 600_000_000)
            withAnimation { proxy.scrollTo("smarthome-printer", anchor: .top) }
        }
        }
    }

    // ---- the parts

    private func lightsSection(_ s: SmartHome.Status) -> some View {
        Section {
            ForEach(s.lights) { l in
                SmartHomeLightRow(light: l) { b in Task { await act(b) } }
            }
            if s.lights.count > 1 {
                HStack {
                    Button("All on") { Task { await act(SmartHome.doBody(light: "all", "on")) } }
                        .softButton()
                        .accessibilityIdentifier("smarthome-all-on")
                    Button("All off") { Task { await act(SmartHome.doBody(light: "all", "off")) } }
                        .softButton()
                        .accessibilityIdentifier("smarthome-all-off")
                }
            }
        } header: {
            Text("Lights")
        } footer: {
            if s.finding { Text("Looking for your lights on the network…") }
        }
    }

    private func wakeWords(_ s: SmartHome.Status) -> String {
        guard let w = s.wakeTime else { return "No wake time from the bed alarm yet." }
        let why = s.wakeWhy.map { " (\($0))" } ?? ""
        if s.wakeOn { return "From \(SmartHome.minus(w, s.wakeMinutes)), full at \(w)\(why)" }
        return "You wake at \(w)\(why)"
    }

    private func wakeSection(_ s: SmartHome.Status) -> some View {
        Section {
            Toggle("Wake-up light", isOn: Binding(get: { s.wakeOn }, set: { on in
                let first: [String]? = on && s.wakeLights.isEmpty ? s.lights.prefix(1).map(\.id) : nil
                Task { await change(SmartHome.wakeBody(on: on, lights: first), on ? "Wake-up light on" : "Wake-up light off") }
            }))
            .accessibilityIdentifier("smarthome-wake-on")
            Text(wakeWords(s)).font(.callout).foregroundStyle(.secondary).accessibilityIdentifier("smarthome-wake-when")
            Picker("Starts", selection: Binding(get: { s.wakeMinutes }, set: { m in
                Task { await change(SmartHome.wakeBody(minutes: m), "Starts \(m) minutes before") }
            })) {
                ForEach(SmartHome.rampMinutes, id: \.self) { m in Text("\(m) min before").tag(m) }
            }
            ForEach(s.lights) { l in
                Button {
                    var picked = s.wakeLights
                    if let i = picked.firstIndex(of: l.id) { picked.remove(at: i) } else { picked.append(l.id) }
                    Task { await change(SmartHome.wakeBody(lights: picked), "Wake-up lights changed") }
                } label: {
                    HStack {
                        Text(l.name).foregroundStyle(.primary)
                        Spacer()
                        if s.wakeLights.contains(l.id) { Image(systemName: "checkmark").foregroundStyle(.tint) }
                    }
                    .contentShape(Rectangle())
                }
            }
        } header: {
            Text("Wake-up light")
        } footer: {
            Text("The lights come up slowly, warm first, and are full at the bed alarm's wake time. Change the time on the laptop's Smart home page.")
        }
    }

    private func echoSection(_ s: SmartHome.Status) -> some View {
        Section {
            TextField("Ask Alexa anything, or type what to announce", text: $say)
                .accessibilityIdentifier("smarthome-say")
            HStack {
                Button("Ask Alexa") { echo(s, "command") }
                    .mainButton()
                    .disabled(say.isEmpty)
                Button("Announce") { echo(s, "announce") }
                    .softButton()
                    .disabled(say.isEmpty)
            }
            ForEach(s.routines, id: \.self) { r in
                Button("Run “\(r)”") {
                    if let e = s.echos.first { Task { await act(SmartHome.echoBody(e.serial, "routine", r)) } }
                }
            }
        } header: {
            Text("Alexa")
        }
    }

    private func echo(_ s: SmartHome.Status, _ kind: String) {
        guard let e = s.echos.first, !say.isEmpty else { return }
        let text = say
        say = ""
        Task { await act(SmartHome.echoBody(e.serial, kind, text)) }
    }

    private func schedulesSection(_ s: SmartHome.Status) -> some View {
        Section {
            ForEach(s.schedules) { sc in
                HStack {
                    Text(sc.at).monospacedDigit().bold()
                    Text(SmartHome.daysWords(sc.days)).foregroundStyle(.secondary)
                    Text(SmartHome.doWords(sc, s)).accessibilityIdentifier("smarthome-sched-" + sc.id)
                    Spacer()
                    Button(role: .destructive) {
                        Task { await change(SmartHome.removeBody(sc.id), "Schedule removed") }
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("smarthome-sched-remove-" + sc.id)
                }
            }
            if adding {
                DatePicker("At", selection: $addAt, displayedComponents: .hourAndMinute)
                Picker("Light", selection: $addLight) {
                    ForEach(s.lights) { l in Text(l.name).tag(l.id) }
                }
                .accessibilityIdentifier("smarthome-add-light")
                Picker("Does", selection: $addKind) {
                    Text("Off").tag("off")
                    Text("On").tag("on")
                }
                .pickerStyle(.segmented)
                Button("Add the schedule") { Task { await addSchedule(s) } }
                    .accessibilityIdentifier("smarthome-add-save")
            } else {
                Button("Add a schedule") {
                    if addLight.isEmpty { addLight = s.lights.last?.id ?? "" }
                    adding = true
                }
                .disabled(s.lights.isEmpty)
                .accessibilityIdentifier("smarthome-add")
            }
        } header: {
            Text("Schedules")
        }
    }

    private func footSection(_ s: SmartHome.Status) -> some View {
        Section {
            if s.localLights > 0 {
                Text("\(s.localFound) of \(s.localLights) lights on your network").accessibilityIdentifier("smarthome-found")
                Button("Find them again") { Task { await local(.object([("call", .string("find"))])) } }
                    .disabled(s.finding || busy)
            }
            Button(showAdd ? "Close Add lights" : "Add lights") { showAdd.toggle() }
            Text(s.alexaSignedIn ? "Alexa: signed in, for your Echo." : "Alexa (for an Echo) is connected on the laptop's Smart home page.")
                .font(.callout).foregroundStyle(.secondary)
        } footer: {
            Text("Everything here runs on the G14, so it works with your other devices off.")
        }
    }

    private var addLightsSection: some View {
        Section {
            Text("Once this is done Nexus talks to each light on your home Wi-Fi itself: no cloud, no Wipro app, no Alexa needed. About 10 minutes, once.")
            Text("1. Move the lights to the free **Smart Life** app: remove each in Wipro Next, then add it in Smart Life (switch it off and on 3 times until it blinks).")
            Text("2. Make a free account at iot.tuya.com, then **Cloud › Create Cloud Project**: industry Smart Home, data center **India**.")
            Link("Open iot.tuya.com", destination: URL(string: "https://iot.tuya.com/")!)
            Text("3. In the project: **Devices › Link App Account**, and scan its code with Smart Life (Me › the scan icon).")
            Text("4. Copy the **Access ID** and **Access Secret** from the project's Overview here. The secret isn't kept.")
            Picker("Data center", selection: $center) {
                ForEach(SmartHome.centers) { c in Text(c.label).tag(c.id) }
            }
            TextField("Access ID", text: $keyID)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityIdentifier("smarthome-key-id")
            SecureField("Access Secret", text: $keySecret)
                .accessibilityIdentifier("smarthome-key-secret")
            Button(busy ? "Getting your lights…" : "Get my lights") {
                Task { await local(SmartHome.keysBody(id: keyID, secret: keySecret, center: center)) }
            }
            .disabled(busy || keyID.isEmpty || keySecret.isEmpty)
            .accessibilityIdentifier("smarthome-keys")
        } header: {
            Text("Add your lights")
        }
    }

    // ---- talking to the hub

    static func defaultAt() -> Date {
        Calendar.current.date(bySettingHour: 22, minute: 30, second: 0, of: Date()) ?? Date()
    }

    private func hm(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm"
        return f.string(from: d)
    }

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
        do {
            let text = try await ask("v1/home", nil)
            guard let s = SmartHome.status(text) else { problem = "The G14's answer didn't read."; return }
            status = s
            problem = nil
            if s.finding {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                await load()
            }
        } catch {
            problem = words(error)
        }
    }

    private func act(_ body: JSONValue) async {
        do { _ = try await ask("v1/home/do", body); await load() } catch { note = words(error); undo = nil }
    }

    private func change(_ body: JSONValue, _ said: String) async {
        do {
            let text = try await ask("v1/home/set", body)
            undo = SmartHome.undoBody(text)
            note = said
            await load()
        } catch {
            note = words(error)
            undo = nil
        }
    }

    private func runUndo() async {
        guard let u = undo else { return }
        undo = nil
        note = nil
        _ = try? await ask("v1/home/set", u)
        await load()
    }

    private func local(_ body: JSONValue) async {
        busy = true
        keySecret = ""
        defer { busy = false }
        do {
            let text = try await ask("v1/home/local", body)
            if let s = SmartHome.status(text) { status = s }
            let added = Int((try? JSONValue.parse(text))?["added"]?.number ?? 0)
            let found = status?.localFound ?? 0
            note = "\(added) lights added · \(found) found on your network"
            undo = nil
            showAdd = false
            jump += 1
        } catch {
            note = words(error)
            undo = nil
        }
    }

    private func addSchedule(_ s: SmartHome.Status) async {
        let light = addLight.isEmpty ? (s.lights.last?.id ?? "") : addLight
        guard !light.isEmpty else { return }
        adding = false
        await change(SmartHome.addBody(at: hm(addAt), light: light, kind: addKind), "Scheduled for \(hm(addAt))")
    }
}

struct SmartHomeError: Error { let words: String }

/// one light: tap the bulb for on or off, drag for brightness, a shade
struct SmartHomeLightRow: View {
    let light: SmartHome.Light
    let act: (JSONValue) -> Void
    @State private var level: Double = 100

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button {
                    act(SmartHome.doBody(light: light.id, light.on ? "off" : "on"))
                } label: {
                    Image(systemName: light.on ? "lightbulb.fill" : "lightbulb")
                        .font(.title2)
                        .foregroundStyle(light.on ? Color.yellow : Color.secondary)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(light.on ? "Turn \(light.name) off" : "Turn \(light.name) on")
                .accessibilityIdentifier("smarthome-toggle-" + light.id)
                VStack(alignment: .leading) {
                    Text(light.name)
                    Text(SmartHome.lightWords(light))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("smarthome-state-" + light.id)
                }
                Spacer()
            }
            Slider(value: $level, in: 1...100, step: 1, onEditingChanged: { editing in
                if !editing { act(SmartHome.doBody(light: light.id, "brightness", .number(level.rounded()))) }
            })
            .accessibilityLabel("\(light.name) brightness")
            HStack {
                ForEach(SmartHome.shades) { sh in
                    Button(sh.label) { act(SmartHome.doBody(light: light.id, "color", .string(sh.id))) }
                        .softButton()
                        .controlSize(.small)
                }
            }
        }
        .padding(.vertical, 4)
        .onAppear { level = Double(light.brightness ?? 100) }
        .onChange(of: light.brightness) { _, b in level = Double(b ?? 100) }
    }
}

/// The hub's Smart home as the UI tests see it (-NexusTestSmartHome): no lights until the Access Secret "test-secret", then two;
/// the wake time 06:30 from the bed alarm; schedules kept here, with `was` for Undo.
@MainActor
final class SmartHomeDemo {
    static let shared = SmartHomeDemo()

    struct Bulb { var id: String; var name: String; var on: Bool; var brightness: Int }
    var bulbs: [Bulb] = []
    var wakeOn = false
    var wakeLights: [String] = []
    var wakeMinutes = 20
    var schedules: [JSONValue] = []

    private func config() -> JSONValue {
        let wake: JSONValue = .object([
            ("on", .bool(wakeOn)), ("lights", .array(wakeLights.map { .string($0) })),
            ("minutes", .number(Double(wakeMinutes))), ("days", .array(SmartHome.days.map { .string($0) })),
        ])
        return .object([("wake", wake), ("schedules", .array(schedules))])
    }

    private func status(added: Int? = nil) -> String {
        var lights: [JSONValue] = []
        for b in bulbs {
            lights.append(.object([("id", .string(b.id)), ("name", .string(b.name)), ("on", .bool(b.on)), ("brightness", .number(Double(b.brightness))), ("via", .string("local")), ("reachable", .bool(true))]))
        }
        var o: [(String, JSONValue)] = [
            ("alexa", .object([("signedIn", .bool(false))])),
            ("local", .object([("lights", .number(Double(bulbs.count))), ("found", .number(Double(bulbs.count))), ("finding", .bool(false))])),
            ("lights", .array(lights)), ("echos", .array([])), ("routines", .array([])),
            ("config", config()),
            ("wake", .object([("day", .string("2026-12-11")), ("wake", .string("06:30")), ("why", .string("your usual time"))])),
        ]
        if let a = added { o.append(("added", .number(Double(a)))) }
        return JSONValue.object(o).text
    }

    private func error(_ words: String) -> String { JSONValue.object([("error", .string(words))]).text }

    func answer(_ route: String, _ body: JSONValue?) -> String {
        switch route {
        case "v1/home":
            return status()
        case "v1/home/local":
            guard body?["call"]?.string == "keys" || body?["call"]?.string == "find" else { return status() }
            if body?["call"]?.string == "find" { return status(added: 0) }
            if body?["secret"]?.string != "test-secret" { return error("Tuya refused the Access ID or Secret: copy both again from the project's Overview.") }
            bulbs = [Bulb(id: "tuya:bfaaaaaaaaaaaa", name: "Bedroom light", on: true, brightness: 40), Bulb(id: "tuya:bfbbbbbbbbbbbb", name: "Desk lamp", on: false, brightness: 100)]
            return status(added: 2)
        case "v1/home/do":
            let which = body?["light"]?.string ?? ""
            let d = body?["do"]
            for i in bulbs.indices where which == "all" || bulbs[i].id == which {
                if d?["on"] != nil { bulbs[i].on = true }
                if d?["off"] != nil { bulbs[i].on = false }
                if let b = d?["brightness"]?.number { bulbs[i].brightness = Int(b) }
            }
            return JSONValue.object([("did", .string("ok"))]).text
        case "v1/home/set":
            let was = config()
            if let w = body?["wake"] {
                if let on = w["on"]?.bool { wakeOn = on }
                if let l = w["lights"]?.array { wakeLights = l.compactMap(\.string) }
                if let m = w["minutes"]?.number { wakeMinutes = Int(m) }
            }
            if let all = body?["schedules"]?.array { schedules = all }
            if let add = body?["add"], var o = add.object {
                o.insert(("id", .string("s\(schedules.count + 1)x")), at: 0)
                schedules.append(.object(o))
            }
            if let gone = body?["remove"]?.string { schedules.removeAll { $0["id"]?.string == gone } }
            return JSONValue.object([("config", config()), ("was", was)]).text
        default:
            return error("no such route")
        }
    }
}
