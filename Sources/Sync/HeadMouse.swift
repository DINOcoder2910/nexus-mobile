import SwiftUI
import AVFoundation
import CoreMotion
import NexusCore

/// Where the head's angles come from: the AirPods, or the UI check's pretend ones.
protocol HeadSource: AnyObject {
    /// this iPhone or iPad can read headphones' movement at all
    var supported: Bool { get }
    var access: HeadAccess { get }
    /// sound goes to Bluetooth headphones now (the only way to tell "none connected" from "connected, but they never report movement")
    var headphones: Bool { get }
    /// asks for the permission the first time; samples (yaw and pitch in radians, seconds) and the end come on the main thread
    func begin(sample: @escaping (Double, Double, TimeInterval) -> Void, gone: @escaping () -> Void)
    func stop()
}

enum HeadAccess { case notAsked, allowed, refused }

/// The AirPods through Core Motion: AirPods Pro, Max, and the 3rd generation on report how the head turns.
final class AirPodsHead: NSObject, HeadSource, CMHeadphoneMotionManagerDelegate {
    // (made when first asked for: the Remote makes this whether or not the switch is ever used)
    private lazy var manager = CMHeadphoneMotionManager()
    private var gone: (() -> Void)?

    var supported: Bool { manager.isDeviceMotionAvailable }

    var access: HeadAccess {
        switch CMHeadphoneMotionManager.authorizationStatus() {
        case .notDetermined: return .notAsked
        case .denied, .restricted: return .refused
        default: return .allowed
        }
    }

    var headphones: Bool {
        AVAudioSession.sharedInstance().currentRoute.outputs.contains { out in
            out.portType == .bluetoothA2DP || out.portType == .bluetoothLE || out.portType == .bluetoothHFP
        }
    }

    func begin(sample: @escaping (Double, Double, TimeInterval) -> Void, gone: @escaping () -> Void) {
        self.gone = gone
        manager.delegate = self
        manager.startDeviceMotionUpdates(to: .main) { motion, _ in
            guard let motion else { return }
            sample(motion.attitude.yaw, motion.attitude.pitch, motion.timestamp)
        }
    }

    func stop() {
        gone = nil
        manager.stopDeviceMotionUpdates()
    }

    func headphoneMotionManagerDidDisconnect(_ manager: CMHeadphoneMotionManager) {
        DispatchQueue.main.async { [weak self] in self?.gone?() }
    }
}

/// The UI check's AirPods (`-NexusTestAirpods move|none|old|refused`): "move" turns the head right and a little down, rests, turns
/// back and rests again, over and over, with a small tremble all along.
final class FakeHead: HeadSource {
    private let mode: String
    private var timer: Timer?

    init(mode: String) { self.mode = mode }

    /// the mode the UI check asked for, or nil
    static var asked: String? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-NexusTestAirpods"), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    var supported: Bool { true }
    var access: HeadAccess { mode == "refused" ? .refused : .allowed }
    var headphones: Bool { mode != "none" }

    func begin(sample: @escaping (Double, Double, TimeInterval) -> Void, gone: @escaping () -> Void) {
        guard mode == "move" else { return }
        let start = Date()
        timer = Timer.scheduledTimer(withTimeInterval: 0.04, repeats: true) { _ in
            let t = Date().timeIntervalSince(start)
            let s = t.truncatingRemainder(dividingBy: 9)
            // 0 to 1: how far the turn has come (1.5 s there, 3 s rest, 1.5 s back, 3 s rest)
            let part: Double = s < 1.5 ? s / 1.5 : (s < 4.5 ? 1 : (s < 6 ? (6 - s) / 1.5 : 0))
            let yaw: Double = -12 * part + 0.1 * sin(t * 30)
            let pitch: Double = -5 * part + 0.1 * cos(t * 23)
            sample(yaw * .pi / 180, pitch * .pi / 180, t)
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }
}

/// "Move with AirPods" on the Remote: runs the head's samples through NexusCore's HeadPointer and sends what comes out to the laptop.
/// It reads the AirPods only while the switch is on, the laptop is connected and the AirPods report.
@Observable final class HeadMouse {
    enum State: Equatable {
        /// the switch is off, or the laptop isn't connected
        case idle
        case looking
        case working
        /// this iPhone or iPad can't read headphones' movement
        case unsupported
        case refused
        case noHeadphones
        case noSensors
        /// they worked, then stopped sending
        case quiet
    }

    private(set) var state: State = .idle
    private(set) var recentring = false
    /// the switch
    private(set) var on = false
    @ObservationIgnored var send: (String) -> Void = { _ in }
    @ObservationIgnored private var pointer = HeadPointer()
    @ObservationIgnored private let source: HeadSource = HeadMouse.pick()
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var route: NSObjectProtocol?
    @ObservationIgnored private var since = Date()
    @ObservationIgnored private var seen = false

    private static func pick() -> HeadSource {
        if let mode = FakeHead.asked { return FakeHead(mode: mode) }
        return AirPodsHead()
    }

    /// seconds without a sample before saying that none come
    private static let patience: TimeInterval = 4

    func turn(_ on: Bool, live: Bool) {
        self.on = on
        seen = false
        if on {
            // headphones put on or taken off while this waits
            route = NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] _ in
                self?.routeChanged()
            }
            if live { begin() }
        } else {
            if let route { NotificationCenter.default.removeObserver(route) }
            route = nil
            pause()
        }
    }

    /// the laptop connected, the app came back, or Try again
    func begin() {
        guard on, state != .looking, state != .working else { return }
        guard source.supported else { state = .unsupported; return }
        guard source.access != .refused else { state = .refused; return }
        pointer.reset()
        recentring = false
        since = Date()
        state = .looking
        source.begin(sample: { [weak self] yaw, pitch, at in self?.take(yaw, pitch, at) }, gone: { [weak self] in self?.lost() })
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.check() }
    }

    /// the laptop went away or the app went to the back: no reading until `begin`
    func pause() {
        halt()
        state = .idle
    }

    func set(speed: Double, dwell: Bool) {
        pointer.speed = speed
        pointer.dwell = dwell
    }

    func recentre() {
        guard state == .working else { return }
        pointer.recentre()
        recentring = pointer.recentring
    }

    /// a click by hand
    func click(_ button: Int) {
        pointer.clicked()
        send(PadRemote.click(button, times: 1))
    }

    private var reading: Bool { state == .looking || state == .working }

    private func take(_ yaw: Double, _ pitch: Double, _ at: TimeInterval) {
        // (one already on its way when it was stopped)
        guard reading else { return }
        since = Date()
        seen = true
        if state != .working { state = .working }
        let s = pointer.step(yaw: yaw, pitch: pitch, at: at)
        if recentring != pointer.recentring { recentring = pointer.recentring }
        if s.x != 0 || s.y != 0 { send(PadRemote.move(s.x, s.y)) }
        if s.click { send(PadRemote.click(0, times: 1)) }
    }

    private func check() {
        guard reading else { return }
        switch source.access {
        case .refused:
            halt()
            state = .refused
        case .notAsked:
            // iOS is asking: the wait starts after the answer
            since = Date()
        case .allowed:
            if Date().timeIntervalSince(since) > Self.patience { lost() }
        }
    }

    private func lost() {
        guard reading else { return }
        halt()
        state = !source.headphones ? .noHeadphones : (seen ? .quiet : .noSensors)
    }

    private func routeChanged() {
        guard on, source.headphones, state == .noHeadphones || state == .noSensors || state == .quiet else { return }
        seen = false
        begin()
    }

    private func halt() {
        timer?.invalidate()
        timer = nil
        source.stop()
        pointer.reset()
        recentring = false
    }
}

/// What stands in the touchpad's place while the head moves the pointer: how it is going, a large Click, Right click, and the settings.
struct HeadMousePanel: View {
    let head: HeadMouse
    @Binding var speed: Double
    @Binding var dwell: Bool
    @Environment(\.openURL) private var openURL

    private var device: String { Device.isPhone ? "iPhone" : "iPad" }

    var body: some View {
        VStack(spacing: 10) {
            note
            Button { head.click(0) } label: {
                Text("Click").font(.nx(.title3, .semibold)).foregroundStyle(Kit.ink)
                    .frame(maxWidth: .infinity, minHeight: KeyboardWatch.shared.up ? 60 : 120, maxHeight: .infinity)
                    .kitSurface()
                    .overlay(RoundedRectangle(cornerRadius: Kit.surfaceRadius, style: .continuous).stroke(Kit.line))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("remote-head-click")
            // (typing: only Click stays, so the page fits over the keyboard)
            if !KeyboardWatch.shared.up {
                HStack(spacing: 10) {
                    wide("Right click", id: "remote-head-right") { head.click(2) }
                    wide("Recentre", id: "remote-head-recentre") { head.recentre() }
                        .disabled(head.state != .working)
                }
                HStack(spacing: 12) {
                    Text("Speed").font(.nx(.subheadline)).foregroundStyle(Kit.ink)
                    Slider(value: $speed, in: HeadPointer.speeds) { Text("Speed") }
                        .accessibilityIdentifier("remote-head-speed")
                }
                Toggle("Click by staying still", isOn: $dwell)
                    .font(.nx(.subheadline)).foregroundStyle(Kit.ink)
                    .accessibilityIdentifier("remote-head-dwell")
            }
        }
    }

    private func wide(_ title: String, id: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Text(title).font(.nx(.subheadline, .medium)).frame(maxWidth: .infinity, minHeight: 44)
        }
        .softButton()
        .accessibilityIdentifier(id)
    }

    @ViewBuilder private var note: some View {
        switch head.state {
        case .idle: words("Waiting for the laptop.")
        case .looking: words("Looking for your AirPods…")
        case .working:
            words(head.recentring ? "Turn back to the screen. The pointer waits." : "Working. Turn your head to move the pointer.")
        case .unsupported:
            ProblemNote(what: "This \(device) can't read how AirPods move.", id: "remote-head-note")
        case .refused:
            ProblemNote(what: "Nexus isn't allowed to read motion.", safe: "Turn on Motion & Fitness for Nexus in Settings.",
                        actionLabel: "Open Settings", id: "remote-head-note") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
        case .noHeadphones:
            ProblemNote(what: "No AirPods connected to this \(device).", safe: "Put them in, and pick them in Control Center if the laptop has them.",
                        id: "remote-head-note") { head.begin() }
        case .noSensors:
            ProblemNote(what: "These headphones aren't sending any movement.",
                        safe: "AirPods 1 and 2 have no motion sensors. AirPods 3 and later, Pro and Max do.",
                        id: "remote-head-note") { head.begin() }
        case .quiet:
            ProblemNote(what: "Your AirPods stopped sending movement.", safe: "Put them back in your ears.", id: "remote-head-note") { head.begin() }
        }
    }

    private func words(_ t: String) -> some View {
        Text(t).font(.nx(.subheadline)).foregroundStyle(Kit.muted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("remote-head-note")
    }
}
