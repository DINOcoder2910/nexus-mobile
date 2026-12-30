import SwiftUI
import UIKit
import Network
import NexusCore

/// The iPad and iPhone as a live remote for the laptop (Dec 17 2026; the laptop's docs/sync.md "The live remote", its
/// src-tauri padlink.rs and backend padremote.rs): a touchpad, typing, keys and
/// shortcuts, play and volume, Nexus's places and the laptop's open windows, and the head as a mouse (HeadMouse.swift).
/// The laptop says in its device file where it listens on Tailscale and this start's key (NexusCore DevicePad); this connects
/// there straight, so the pointer follows the finger with no wait. Without Tailscale the Nexus presses still go through the hub
/// (round 3's Remote, DeviceLinkService.remote), a second or two each. Opened from Settings › Laptop › Open Remote.
@Observable final class PadLink {
    enum State: Equatable {
        case idle
        case connecting
        case live
        case failed(String)
    }

    private(set) var state: State = .idle
    /// the laptop's name, as it says after the key
    private(set) var name = ""
    /// its open windows, as last asked
    private(set) var windows: [PadWindow] = []
    /// how long a line takes there and back, in milliseconds
    private(set) var ms: Int?
    @ObservationIgnored private var conn: NWConnection?
    @ObservationIgnored private var buffer = Data()
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var pings: [Int: Date] = [:]
    @ObservationIgnored private var pingN = 0

    var live: Bool { state == .live }

    func start(name: String, pad: DevicePad, from: String) {
        stop()
        self.name = name
        state = .connecting
        let host = pad.addrs.first ?? ""
        guard let port = NWEndpoint.Port(rawValue: UInt16(clamping: pad.port)) else { fail("The laptop's remote has no port."); return }
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.connectionTimeout = 6
        let c = NWConnection(host: NWEndpoint.Host(host), port: port, using: NWParameters(tls: nil, tcp: tcp))
        conn = c
        c.stateUpdateHandler = { [weak self] st in
            DispatchQueue.main.async {
                guard let self, self.conn === c else { return }
                switch st {
                case .ready:
                    self.raw(PadRemote.hello(key: pad.key, from: from), on: c)
                    self.receive(c)
                case .waiting(let e), .failed(let e):
                    self.fail("Can't reach \(name) (\(e.localizedDescription)). Are Tailscale on here and there, and Nexus open on it?")
                default: break
                }
            }
        }
        c.start(queue: .global(qos: .userInteractive))
    }

    private func receive(_ c: NWConnection) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { [weak self] data, _, done, err in
            DispatchQueue.main.async {
                guard let self, self.conn === c else { return }
                if let data { self.take(data) }
                if err != nil || done {
                    self.fail(self.live ? "\(self.name) ended the remote (Remote turned off there, or Nexus closed)." : "\(self.name) didn't take this device's key. Open Remote again in a moment.")
                    return
                }
                self.receive(c)
            }
        }
    }

    private func take(_ data: Data) {
        buffer.append(data)
        while let i = buffer.firstIndex(of: 10) {
            let lineData = buffer.subdata(in: buffer.startIndex..<i)
            buffer.removeSubrange(buffer.startIndex...i)
            guard let line = String(data: lineData, encoding: .utf8), let reply = PadReply.parse(line) else { continue }
            switch reply {
            case .hi(let n):
                name = n
                state = .live
                Task { @MainActor in WalletModel.shared.closeFor(.remote) }
                ping()
                timer?.invalidate()
                timer = Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] _ in self?.ping() }
            case .windows(let list):
                windows = list
            case .pong(let z):
                if let at = pings.removeValue(forKey: z) { ms = Int((Date().timeIntervalSince(at) * 1000).rounded()) }
            case .focused:
                send(PadRemote.windows())
            }
        }
        if buffer.count > 1 << 20 { buffer.removeAll() }
    }

    private func ping() {
        pingN += 1
        pings = pings.filter { Date().timeIntervalSince($0.value) < 20 }
        pings[pingN] = Date()
        send(PadRemote.ping(pingN))
    }

    /// one line to the laptop (nothing while not connected)
    func send(_ line: String) {
        guard live, let c = conn else { return }
        raw(line, on: c)
    }

    private func raw(_ line: String, on c: NWConnection) {
        c.send(content: Data(line.utf8), completion: .contentProcessed { _ in })
    }

    func fail(_ words: String) {
        stop()
        state = .failed(words)
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        conn?.cancel()
        conn = nil
        buffer.removeAll()
        state = .idle
        ms = nil
    }
}

/// The UI check's laptop (`-NexusTestLaptop`): a listener on this device's loopback that answers as the laptop's padlink.rs does
/// and keeps what kind of line came, so the remote is seen live with nothing outside the simulator.
@Observable final class PadFake {
    static let shared = PadFake()
    let key = String(repeating: "5a", count: 32)
    private(set) var port: UInt16 = 0
    /// each line's kind as it came ("m" a move, "c" a click, "k" a key, "t" typing, "go" a place …)
    private(set) var got: [String] = []
    /// how far the moves that came have taken its pointer from where it started
    private(set) var pointer = (x: 0, y: 0)
    @ObservationIgnored private var listener: NWListener?
    @ObservationIgnored private var conns: [NWConnection] = []
    @ObservationIgnored private var bufs: [ObjectIdentifier: Data] = [:]

    func start(ready: @escaping (UInt16) -> Void) {
        if port != 0 { ready(port); return }
        let params = NWParameters.tcp
        params.requiredInterfaceType = .loopback
        guard let l = try? NWListener(using: params, on: .any) else { return }
        listener = l
        l.newConnectionHandler = { [weak self] c in DispatchQueue.main.async { self?.take(c) } }
        l.stateUpdateHandler = { [weak self] st in
            guard case .ready = st, let p = l.port?.rawValue else { return }
            DispatchQueue.main.async {
                self?.port = p
                ready(p)
            }
        }
        l.start(queue: .main)
    }

    private func take(_ c: NWConnection) {
        conns.append(c)
        c.start(queue: .main)
        read(c)
    }

    private func read(_ c: NWConnection) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { [weak self] data, _, done, err in
            DispatchQueue.main.async {
                guard let self else { return }
                let id = ObjectIdentifier(c)
                var buf = self.bufs[id] ?? Data()
                if let data { buf.append(data) }
                while let i = buf.firstIndex(of: 10) {
                    let one = buf.subdata(in: buf.startIndex..<i)
                    buf.removeSubrange(buf.startIndex...i)
                    self.answer(one, c)
                }
                self.bufs[id] = buf
                if err == nil && !done { self.read(c) }
            }
        }
    }

    private func answer(_ line: Data, _ c: NWConnection) {
        guard let o = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] else { return }
        var reply: String?
        if o["hello"] as? String == key {
            reply = #"{"hi":{"name":"Duo"}}"#
        } else if o["lw"] != nil {
            reply = #"{"windows":[{"hwnd":101,"title":"Nexus","app":"nexus","front":true},{"hwnd":102,"title":"Physics HL notes.pdf - Nexus Browser","app":"nexus"},{"hwnd":103,"title":"Spotify Premium","app":"Spotify"}]}"#
        } else if let z = o["z"] as? NSNumber {
            reply = "{\"z\":\(z.intValue)}"
        } else if o["fw"] != nil {
            reply = #"{"focused":true}"#
        }
        let kind = o.keys.sorted().first(where: { $0 != "n" && $0 != "down" }) ?? "?"
        // (a run of moves is one: the head sends 25 a second, and a click between them has to stay in sight)
        if kind != "z" && o["hello"] == nil && !(kind == "m" && got.last == "m") { got.append(kind) }
        if let m = o["m"] as? [NSNumber], m.count == 2 { pointer = (pointer.x + m[0].intValue, pointer.y + m[1].intValue) }
        if let reply { c.send(content: Data((reply + "\n").utf8), completion: .contentProcessed { _ in }) }
    }
}

/// One key on the remote: its words, its symbol, and what it presses there.
struct RemoteKey: Identifiable {
    let title: String
    let icon: String
    let combo: String
    var id: String { combo }

    static let keys: [RemoteKey] = [
        RemoteKey(title: "Esc", icon: "escape", combo: "esc"), RemoteKey(title: "Tab", icon: "arrow.right.to.line", combo: "tab"),
        RemoteKey(title: "Enter", icon: "return", combo: "enter"), RemoteKey(title: "Delete", icon: "delete.left", combo: "backspace"),
        RemoteKey(title: "Page up", icon: "arrow.up.doc", combo: "pgup"), RemoteKey(title: "Page down", icon: "arrow.down.doc", combo: "pgdn"),
        RemoteKey(title: "Home", icon: "arrow.up.to.line", combo: "home"), RemoteKey(title: "End", icon: "arrow.down.to.line", combo: "end"),
    ]
    static let arrows: [RemoteKey] = [
        RemoteKey(title: "Up", icon: "arrowtriangle.up.fill", combo: "up"), RemoteKey(title: "Left", icon: "arrowtriangle.left.fill", combo: "left"),
        RemoteKey(title: "Down", icon: "arrowtriangle.down.fill", combo: "down"), RemoteKey(title: "Right", icon: "arrowtriangle.right.fill", combo: "right"),
    ]
    static let shortcuts: [RemoteKey] = [
        RemoteKey(title: "Search Nexus", icon: "magnifyingglass", combo: "ctrl+k"), RemoteKey(title: "Launcher", icon: "command", combo: "alt+space"),
        RemoteKey(title: "Last window", icon: "rectangle.2.swap", combo: "alt+tab"), RemoteKey(title: "Desktop", icon: "desktopcomputer", combo: "win+d"),
        RemoteKey(title: "Undo", icon: "arrow.uturn.backward", combo: "ctrl+z"), RemoteKey(title: "Copy", icon: "doc.on.doc", combo: "ctrl+c"),
        RemoteKey(title: "Paste", icon: "doc.on.clipboard", combo: "ctrl+v"), RemoteKey(title: "Close tab", icon: "xmark.square", combo: "ctrl+w"),
        RemoteKey(title: "New tab", icon: "plus.square", combo: "ctrl+t"), RemoteKey(title: "Reopen tab", icon: "arrow.counterclockwise.square", combo: "ctrl+shift+t"),
        RemoteKey(title: "Reload", icon: "arrow.clockwise", combo: "f5"), RemoteKey(title: "Full screen", icon: "arrow.up.left.and.arrow.down.right", combo: "f11"),
    ]
    static let media: [RemoteKey] = [
        RemoteKey(title: "Previous", icon: "backward.fill", combo: "prevtrack"), RemoteKey(title: "Play", icon: "playpause.fill", combo: "playpause"),
        RemoteKey(title: "Next", icon: "forward.fill", combo: "nexttrack"), RemoteKey(title: "Quieter", icon: "speaker.wave.1.fill", combo: "voldown"),
        RemoteKey(title: "Mute", icon: "speaker.slash.fill", combo: "mute"), RemoteKey(title: "Louder", icon: "speaker.wave.3.fill", combo: "volup"),
    ]
    /// round 3's presses: these also work through the hub when the live link can't be had
    static let presses: [RemoteKey] = [
        RemoteKey(title: "Back", icon: "chevron.left", combo: "prev"), RemoteKey(title: "Play", icon: "playpause", combo: "play"),
        RemoteKey(title: "Next", icon: "chevron.right", combo: "next"), RemoteKey(title: "Up", icon: "chevron.up", combo: "up"),
        RemoteKey(title: "Down", icon: "chevron.down", combo: "down"),
    ]
}

/// The Remote screen. On the iPad the touchpad fills the left and the keys sit beside it (like a music app's controller); on
/// the iPhone the four parts are tabs.
struct LaptopRemoteView: View {
    enum Part: String, CaseIterable, Identifiable {
        case pad = "Touchpad"
        case keys = "Keys"
        case nexus = "Nexus"
        case windows = "Windows"
        var id: String { rawValue }
    }

    @Environment(\.dismiss) private var dismiss
    @State private var link = PadLink()
    @State private var part: Part = Device.isPhone ? .pad : .keys
    /// what a press through the hub did (no live link)
    @State private var hubNote: String?
    @Environment(\.scenePhase) private var phase
    /// the AirPods move the pointer: off each time the Remote opens
    @State private var head = HeadMouse()
    @AppStorage("remoteHeadSpeed") private var headSpeed = 1.0
    @AppStorage("remoteHeadDwell") private var headDwell = false
    /// whether the screen was already kept awake (a recording) before the head took over
    @State private var wasAwake: Bool?

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                status
                if Device.isPhone {
                    picker(Part.allCases)
                    phoneBody
                } else {
                    HStack(alignment: .top, spacing: 16) {
                        touchpad.frame(maxWidth: .infinity, maxHeight: .infinity)
                        VStack(spacing: 12) {
                            picker([.keys, .nexus, .windows])
                            ScrollView { side }
                        }
                        .frame(width: 380)
                    }
                }
                if DeviceLinkService.testing {
                    // one row: under the keyboard every line counts
                    HStack(spacing: 14) {
                        Text("Got: " + PadFake.shared.got.suffix(10).joined(separator: " ")).accessibilityIdentifier("remote-got")
                        Text("Pointer at \(PadFake.shared.pointer.x), \(PadFake.shared.pointer.y)").accessibilityIdentifier("remote-pointer")
                    }
                    .font(.nx(.caption)).foregroundStyle(Kit.faint).lineLimit(1).minimumScaleFactor(0.6)
                }
            }
            .padding(16)
            .background(Kit.page)
            .navigationTitle("Remote")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("remote-done")
                }
            }
        }
        .onAppear {
            let l = link
            head.send = { l.send($0) }
            head.set(speed: headSpeed, dwell: headDwell)
            connect()
        }
        .onDisappear {
            head.turn(false, live: false)
            keepAwake(false)
            link.stop()
        }
        .onChange(of: link.live) { _, now in if now { head.begin() } else { head.pause() } }
        .onChange(of: phase) { _, now in
            if now == .background { head.pause() } else if now == .active && link.live { head.begin() }
        }
        .onChange(of: headSpeed) { _, v in head.set(speed: v, dwell: headDwell) }
        .onChange(of: headDwell) { _, v in head.set(speed: headSpeed, dwell: v) }
        // hands off the glass: the screen would lock, and the pointer stop
        .onChange(of: head.state == .working) { _, now in keepAwake(now) }
        // (the keyboard of Type on the laptop goes away with a change of part, so the keys under it can be reached)
        .onChange(of: part) { _, _ in UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
    }

    @ViewBuilder private var phoneBody: some View {
        if part == .pad {
            touchpad
        } else {
            ScrollView { side }
        }
    }

    @ViewBuilder private var side: some View {
        switch part {
        case .pad, .keys: keysPart
        case .nexus: nexusPart
        case .windows: windowsPart
        }
    }

    private func picker(_ parts: [Part]) -> some View {
        Picker("Part", selection: $part) {
            ForEach(parts) { p in Text(p.rawValue).tag(p) }
        }
        .pickerStyle(.segmented)
    }

    // MARK: the line at the top

    private var statusWords: String {
        switch link.state {
        case .idle: return "Not connected"
        case .connecting: return "Connecting to \(link.name)…"
        case .live:
            if let ms = link.ms { return "Live · \(link.name) · \(ms) ms" }
            return "Live · \(link.name)"
        case .failed(let words): return words
        }
    }

    private var status: some View {
        HStack(spacing: 8) {
            Circle().fill(link.live ? Theme.accent : Kit.faint).frame(width: 9, height: 9)
            Text(statusWords).font(.nx(.subheadline)).foregroundStyle(link.live ? Kit.ink : Kit.muted)
                .lineLimit(3).accessibilityIdentifier("remote-status")
            Spacer(minLength: 8)
            if !link.live {
                Button("Try again") { connect() }.softButton().accessibilityIdentifier("remote-retry")
            }
        }
    }

    private func connect() {
        let me = AppServices.sync.thisDevice
        let from = me.isEmpty ? (Device.isPhone ? "iPhone" : "iPad") : me
        if DeviceLinkService.testing {
            let fake = PadFake.shared
            let l = link
            fake.start { port in l.start(name: "Duo", pad: DevicePad(addrs: ["127.0.0.1"], port: Int(port), key: fake.key), from: from) }
            return
        }
        guard let laptop = DeviceLinkService.shared.laptop() else { link.fail(DeviceLinkService.noLaptop); return }
        guard let pad = laptop.pad else {
            link.fail("Live needs Tailscale on \(laptop.device) and Remote on in its Settings › Phone and iPad. Nexus's page keys still work through the hub, a second or two a press.")
            return
        }
        link.start(name: laptop.device, pad: pad, from: from)
    }

    private func keepAwake(_ on: Bool) {
        if on {
            if wasAwake == nil { wasAwake = UIApplication.shared.isIdleTimerDisabled }
            UIApplication.shared.isIdleTimerDisabled = true
        } else if let was = wasAwake {
            UIApplication.shared.isIdleTimerDisabled = was
            wasAwake = nil
        }
    }

    // MARK: the touchpad

    /// While the keyboard is up the pointer's part gives way: a small pad, and the buttons under it wait (a tap on the pad still
    /// clicks). At its full height the page had no room over the keyboard and slid up, Keys, Nexus and Windows under the top bar.
    private var typing: Bool { KeyboardWatch.shared.up }

    /// the pointer: with a finger, or with the head
    private var touchpad: some View {
        VStack(spacing: 10) {
            Toggle(isOn: Binding(get: { head.on }, set: { head.turn($0, live: link.live) })) {
                Label("Move with AirPods", systemImage: "airpodspro")
            }
            .font(.nx(.subheadline)).foregroundStyle(Kit.ink)
            .accessibilityIdentifier("remote-head-switch")
            VStack(spacing: 10) {
                if head.on {
                    HeadMousePanel(head: head, speed: $headSpeed, dwell: $headDwell)
                } else {
                    fingerPad
                }
                typeRow
            }
            .disabled(!link.live)
            .opacity(link.live ? 1 : 0.5)
        }
    }

    private var fingerPad: some View {
        VStack(spacing: 10) {
            TouchpadSurface { link.send($0) }
                .kitSurface()
                .overlay(RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous).stroke(Kit.line))
                .overlay(alignment: .bottom) {
                    if !typing {
                        Text("Tap to click · two fingers to scroll or right-click · hold, then move, to drag")
                            .font(.nx(.caption)).foregroundStyle(Kit.faint).multilineTextAlignment(.center)
                            .padding(12).allowsHitTesting(false)
                    }
                }
                .frame(minHeight: typing ? 60 : (Device.isPhone ? 260 : 80))
            if !typing {
                HStack(spacing: 10) {
                    wideButton("Left click", id: "remote-left") { link.send(PadRemote.click(0, times: 1)) }
                    wideButton("Right click", id: "remote-right") { link.send(PadRemote.click(2, times: 1)) }
                }
            }
        }
    }

    private var typeRow: some View {
        HStack(spacing: 10) {
            TypeField { link.send($0) }
                .frame(height: 40)
            Button {
                link.send(PadRemote.keys("enter"))
            } label: {
                Image(systemName: "return").frame(width: 44, height: 40)
            }
            .softButton()
            .accessibilityLabel("Enter")
            .accessibilityIdentifier("remote-enter")
        }
    }

    private func wideButton(_ title: String, id: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Text(title).font(.nx(.subheadline, .medium)).frame(maxWidth: .infinity, minHeight: 44)
        }
        .softButton()
        .accessibilityIdentifier(id)
    }

    // MARK: keys

    private var keysPart: some View {
        VStack(alignment: .leading, spacing: 14) {
            heading("Keys")
            grid(RemoteKey.keys, columns: 4)
            HStack {
                Spacer()
                arrowPad
                Spacer()
            }
            heading("Shortcuts")
            grid(RemoteKey.shortcuts, columns: 3)
            heading("Play and sound")
            grid(RemoteKey.media, columns: 3)
            Button(role: .destructive) {
                link.send(PadRemote.lock())
            } label: {
                Label("Lock the laptop", systemImage: "lock").frame(maxWidth: .infinity, minHeight: 40)
            }
            .softButton()
            .accessibilityIdentifier("remote-lock")
        }
        .disabled(!link.live)
        .opacity(link.live ? 1 : 0.5)
    }

    private var arrowPad: some View {
        let a = RemoteKey.arrows
        return VStack(spacing: 6) {
            key(a[0], live: true).frame(width: 70)
            HStack(spacing: 6) {
                key(a[1], live: true).frame(width: 70)
                key(a[2], live: true).frame(width: 70)
                key(a[3], live: true).frame(width: 70)
            }
        }
    }

    private func heading(_ t: String) -> some View {
        Text(t).font(.nx(.footnote, .semibold)).foregroundStyle(Kit.muted)
    }

    private func grid(_ list: [RemoteKey], columns: Int) -> some View {
        let cols = Array(repeating: GridItem(.flexible(), spacing: 8), count: columns)
        return LazyVGrid(columns: cols, spacing: 8) {
            ForEach(list) { k in key(k, live: true) }
        }
    }

    /// a key that presses its combo there; `live: false` = one of round 3's presses (through the hub when not connected)
    private func key(_ k: RemoteKey, live: Bool) -> some View {
        Button {
            if live { link.send(PadRemote.keys(k.combo)) } else { press(k.combo) }
        } label: {
            VStack(spacing: 4) {
                Image(systemName: k.icon).font(.system(size: 17, weight: .medium))
                Text(k.title).font(.nx(.caption2)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: 54)
            .kitSurface(radius: Kit.controlRadius)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(k.title)
        .accessibilityIdentifier("remote-key-\(k.combo)")
    }

    // MARK: Nexus

    private func press(_ action: String) {
        if link.live { link.send(PadRemote.action(action)); return }
        Task { hubNote = await DeviceLinkService.shared.remote(action) }
    }

    private var nexusPart: some View {
        VStack(alignment: .leading, spacing: 14) {
            heading("The page open there")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 8) {
                ForEach(RemoteKey.presses) { k in key(k, live: false) }
            }
            if let hubNote, !link.live {
                Text(hubNote).font(.nx(.caption)).foregroundStyle(Kit.muted).accessibilityIdentifier("remote-hub-note")
            }
            heading("Open in Nexus there")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(PadRemote.places) { p in place(p.id, p.name, p.icon) }
            }
        }
    }

    private func place(_ id: String, _ name: String, _ icon: String) -> some View {
        // without the live link only round 3's three places can be opened (through the hub)
        let hub = ["today", "home", "calendar"].contains(id)
        return Button {
            if link.live { link.send(PadRemote.go(id)) } else if hub { press(id) }
        } label: {
            Label(name, systemImage: icon)
                .font(.nx(.subheadline)).lineLimit(1).minimumScaleFactor(0.8)
                .padding(.horizontal, 6)
                .frame(maxWidth: .infinity, minHeight: 44)
                .kitSurface(radius: Kit.controlRadius)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!link.live && !hub)
        .opacity(link.live || hub ? 1 : 0.5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityIdentifier("remote-go-\(id)")
    }

    // MARK: windows

    private var windowsPart: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                heading("Open on \(link.name.isEmpty ? "the laptop" : link.name)")
                Spacer()
                Button {
                    link.send(PadRemote.windows())
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .accessibilityIdentifier("remote-windows-refresh")
            }
            if link.windows.isEmpty {
                Text(link.live ? "Asking for the open windows…" : "Connect to see the laptop's windows.")
                    .font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            }
            ForEach(link.windows) { w in windowRow(w) }
        }
        .disabled(!link.live)
        .onAppear { link.send(PadRemote.windows()) }
        .onChange(of: link.live) { _, now in if now { link.send(PadRemote.windows()) } }
    }

    private func windowRow(_ w: PadWindow) -> some View {
        Button {
            link.send(PadRemote.focus(w.hwnd))
        } label: {
            HStack(spacing: 10) {
                Image(systemName: w.front ? "macwindow.badge.plus" : "macwindow").foregroundStyle(w.front ? Theme.accent : Kit.muted)
                VStack(alignment: .leading, spacing: 2) {
                    Text(w.title).font(.nx(.subheadline)).foregroundStyle(Kit.ink).lineLimit(1)
                    Text(w.front ? "\(w.app) · in front" : w.app).font(.nx(.caption)).foregroundStyle(Kit.muted)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .kitSurface(radius: Kit.controlRadius)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(w.title)
        .accessibilityIdentifier("remote-window-\(w.hwnd)")
    }
}

/// The touchpad: one finger moves the pointer, a tap clicks, two fingers scroll (natural, as on a laptop's touchpad), a
/// two-finger tap right-clicks, and a hold then a move drags. UIKit's gestures, since SwiftUI's can't tell one finger from two.
struct TouchpadSurface: UIViewRepresentable {
    let send: (String) -> Void

    func makeUIView(context: Context) -> UIView {
        let v = UIView()
        v.backgroundColor = .clear
        v.isMultipleTouchEnabled = true
        v.isAccessibilityElement = true
        v.accessibilityLabel = "Touchpad"
        v.accessibilityIdentifier = "remote-pad"
        let c = context.coordinator
        let tap = UITapGestureRecognizer(target: c, action: #selector(Coordinator.tap(_:)))
        let tap2 = UITapGestureRecognizer(target: c, action: #selector(Coordinator.tap2(_:)))
        tap2.numberOfTouchesRequired = 2
        let pan = UIPanGestureRecognizer(target: c, action: #selector(Coordinator.pan(_:)))
        pan.minimumNumberOfTouches = 1
        pan.maximumNumberOfTouches = 1
        let pan2 = UIPanGestureRecognizer(target: c, action: #selector(Coordinator.pan2(_:)))
        pan2.minimumNumberOfTouches = 2
        pan2.maximumNumberOfTouches = 2
        let hold = UILongPressGestureRecognizer(target: c, action: #selector(Coordinator.hold(_:)))
        hold.minimumPressDuration = 0.35
        v.addGestureRecognizer(tap)
        v.addGestureRecognizer(tap2)
        v.addGestureRecognizer(pan)
        v.addGestureRecognizer(pan2)
        v.addGestureRecognizer(hold)
        return v
    }

    func updateUIView(_ v: UIView, context: Context) { context.coordinator.send = send }

    func makeCoordinator() -> Coordinator { Coordinator(send: send) }

    final class Coordinator: NSObject {
        var send: (String) -> Void
        var motion = PadMotion()
        var last: CGPoint = .zero
        var dragging = false

        init(send: @escaping (String) -> Void) { self.send = send }

        @objc func tap(_ g: UITapGestureRecognizer) { send(PadRemote.click(0, times: 1)) }
        @objc func tap2(_ g: UITapGestureRecognizer) { send(PadRemote.click(2, times: 1)) }

        @objc func pan(_ g: UIPanGestureRecognizer) {
            let t = g.translation(in: g.view)
            g.setTranslation(.zero, in: g.view)
            move(Double(t.x), Double(t.y))
        }

        /// natural scrolling: the page follows the fingers; a point is 4 wheel units
        @objc func pan2(_ g: UIPanGestureRecognizer) {
            let t = g.translation(in: g.view)
            g.setTranslation(.zero, in: g.view)
            let dx = Int((-t.x * 4).rounded())
            let dy = Int((-t.y * 4).rounded())
            if dx != 0 || dy != 0 { send(PadRemote.scroll(dx, dy)) }
        }

        @objc func hold(_ g: UILongPressGestureRecognizer) {
            let p = g.location(in: g.view)
            switch g.state {
            case .began:
                last = p
                dragging = true
                send(PadRemote.button(0, down: true))
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            case .changed:
                let dx = Double(p.x - last.x)
                let dy = Double(p.y - last.y)
                last = p
                move(dx, dy)
            case .ended, .cancelled:
                if dragging { send(PadRemote.button(0, down: false)) }
                dragging = false
            default: break
            }
        }

        private func move(_ dx: Double, _ dy: Double) {
            let m = motion.step(dx, dy)
            if m.x != 0 || m.y != 0 { send(PadRemote.move(m.x, m.y)) }
        }
    }
}

/// Typing on the laptop: what the keyboard types here goes there as it is typed (the field itself stays empty), Delete is
/// Backspace there, and Return is Enter.
struct TypeField: UIViewRepresentable {
    let send: (String) -> Void

    func makeUIView(context: Context) -> PadTextField {
        let f = PadTextField()
        f.placeholder = "Type on the laptop"
        f.autocorrectionType = .no
        f.autocapitalizationType = .none
        f.spellCheckingType = .no
        f.smartQuotesType = .no
        f.smartDashesType = .no
        f.smartInsertDeleteType = .no
        f.returnKeyType = .send
        f.borderStyle = .roundedRect
        f.delegate = context.coordinator
        f.accessibilityIdentifier = "remote-type"
        let c = context.coordinator
        f.onBack = { [weak c] in c?.send(PadRemote.keys("backspace")) }
        return f
    }

    func updateUIView(_ f: PadTextField, context: Context) { context.coordinator.send = send }

    func makeCoordinator() -> Coordinator { Coordinator(send: send) }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var send: (String) -> Void
        init(send: @escaping (String) -> Void) { self.send = send }

        func textField(_ textField: UITextField, shouldChangeCharactersIn range: NSRange, replacementString string: String) -> Bool {
            // (Delete comes through deleteBackward: the field is always empty)
            if !string.isEmpty { send(PadRemote.text(string)) }
            return false
        }

        func textFieldShouldReturn(_ textField: UITextField) -> Bool {
            send(PadRemote.keys("enter"))
            return false
        }
    }
}

final class PadTextField: UITextField {
    var onBack: (() -> Void)?
    override func deleteBackward() {
        onBack?()
        super.deleteBackward()
    }
}
