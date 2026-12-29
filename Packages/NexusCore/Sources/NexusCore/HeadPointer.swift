import Foundation

/// The head as the laptop's mouse (the Remote's "Move with AirPods", Dec 24 2026): the angles the AirPods report in, pointer moves
/// in pixels out. It follows how far the head turned, not how long it stays turned, so a still head is a still pointer. Three
/// things keep it calm: the angles are smoothed (less while the head moves fast, so it doesn't lag); the pointer hangs on a short
/// leash, so a tremble inside the dead zone moves nothing; and the leash's middle creeps to where the head is, so the AirPods'
/// slow drift moves nothing either. No clock and no Core Motion in here: the sample brings its own time.
public struct HeadPointer: Sendable {
    /// what one sample does to the pointer
    public struct Step: Equatable, Sendable {
        public var x: Int
        public var y: Int
        /// staying still long enough clicked
        public var click: Bool

        public init(x: Int = 0, y: Int = 0, click: Bool = false) {
            self.x = x
            self.y = y
            self.click = click
        }
    }

    public static let speeds: ClosedRange<Double> = 0.4...2.5
    /// pixels for a degree of the head at speed 1: about 50 degrees across a 1920 pixel screen
    static let pixelsPerDegree = 38.0
    /// degrees the head may wander before the pointer moves
    static let deadZone = 0.35
    /// seconds the dead zone's middle takes to come to where the head rests
    static let settle = 1.0
    /// a longer gap between samples than this (seconds) starts over from the new one: the pointer never leaps
    static let gap = 0.3
    /// how long the pointer waits after Recentre, while the head turns back to the screen
    public static let recentreWait = 1.5
    /// how long the pointer stays still for a click
    public static let dwellTime = 1.2
    /// pixels the pointer may move and still count as staying still
    static let dwellRadius = 12.0
    /// pixels it has to go from the last click before staying still clicks again
    static let dwellAway = 40.0

    public var speed: Double {
        didSet { speed = Self.clamped(speed) }
    }
    /// click by staying still
    public var dwell: Bool {
        didSet { if dwell != oldValue { disarm() } }
    }

    private var lastAt: Double?
    private var rawYaw = 0.0
    private var rawPitch = 0.0
    private var yaw = Axis()
    private var pitch = Axis()
    private var waitUntil: Double?

    // staying still: armed once the pointer has gone far enough, then the time it has rested at one place
    private var armed = false
    private var awayX = 0.0
    private var awayY = 0.0
    private var restX = 0.0
    private var restY = 0.0
    private var restSince: Double?

    public init(speed: Double = 1, dwell: Bool = false) {
        self.speed = Self.clamped(speed)
        self.dwell = dwell
    }

    private static func clamped(_ v: Double) -> Double {
        v.isFinite ? min(max(v, speeds.lowerBound), speeds.upperBound) : 1
    }

    /// The angle from `a` to `b` the short way round, in degrees: 179 to -179 is 2, not -358.
    public static func turn(from a: Double, to b: Double) -> Double {
        let d = (b - a).truncatingRemainder(dividingBy: 360)
        if d > 180 { return d - 360 }
        if d <= -180 { return d + 360 }
        return d
    }

    /// One sample: yaw and pitch in radians as Core Motion gives them (yaw grows to the left, pitch grows looking up), and its time
    /// in seconds. x grows to the right, y down, as on the laptop.
    public mutating func step(yaw y: Double, pitch p: Double, at t: Double) -> Step {
        guard y.isFinite, p.isFinite, t.isFinite else { return Step() }
        let nowYaw = y * 180 / .pi
        let nowPitch = p * 180 / .pi
        guard let last = lastAt else {
            begin(nowYaw, nowPitch, t)
            return Step()
        }
        let dt = t - last
        if dt == 0 { return Step() }
        // samples that stopped for a while, or a clock that went back
        if dt < 0 || dt > Self.gap {
            begin(nowYaw, nowPitch, t)
            return Step()
        }
        let dYaw = Self.turn(from: rawYaw, to: nowYaw)
        let dPitch = Self.turn(from: rawPitch, to: nowPitch)
        rawYaw = nowYaw
        rawPitch = nowPitch
        lastAt = t
        if let until = waitUntil {
            if t < until { return Step() }
            // Recentre is over: here is the new middle
            waitUntil = nil
            begin(nowYaw, nowPitch, t)
            return Step()
        }
        let gain = Self.pixelsPerDegree * speed
        let x = yaw.step(-dYaw, dt, gain: gain)
        let down = pitch.step(-dPitch, dt, gain: gain)
        return Step(x: x, y: down, click: rested(x, down, t))
    }

    /// Hold the pointer where it is for a moment while the head turns back to the screen; that pose is then the middle.
    public mutating func recentre() {
        // before the first sample there is nothing to wait for
        guard let last = lastAt else { return }
        waitUntil = last + Self.recentreWait
        disarm()
    }

    public var recentring: Bool { waitUntil != nil }

    /// A click by hand: staying still there doesn't click a second time.
    public mutating func clicked() { disarm() }

    /// The motion stopped (the switch, the AirPods, the link): the next sample starts over.
    public mutating func reset() {
        lastAt = nil
        waitUntil = nil
        yaw = Axis()
        pitch = Axis()
        disarm()
    }

    private mutating func begin(_ y: Double, _ p: Double, _ t: Double) {
        rawYaw = y
        rawPitch = p
        lastAt = t
        yaw = Axis()
        pitch = Axis()
        // a Recentre asked for before the gap still gets its wait; the rest starts over
        restSince = nil
    }

    private mutating func disarm() {
        armed = false
        awayX = 0
        awayY = 0
        restX = 0
        restY = 0
        restSince = nil
    }

    private mutating func rested(_ dx: Int, _ dy: Int, _ t: Double) -> Bool {
        guard dwell else { return false }
        if !armed {
            awayX += Double(dx)
            awayY += Double(dy)
            if (awayX * awayX + awayY * awayY).squareRoot() < Self.dwellAway { return false }
            armed = true
        }
        restX += Double(dx)
        restY += Double(dy)
        guard let since = restSince, (restX * restX + restY * restY).squareRoot() <= Self.dwellRadius else {
            restSince = t
            restX = 0
            restY = 0
            return false
        }
        if t - since < Self.dwellTime { return false }
        disarm()
        return true
    }

    /// One direction: smoothing, the leash, and the fractions of a pixel left over.
    private struct Axis: Sendable {
        /// how far the smoothed angle still is behind the head, in degrees
        var behind = 0.0
        /// how far the smoothed angle is from the leash's middle
        var off = 0.0
        /// how fast the head turns, smoothed (degrees a second)
        var pace = 0.0
        var left = 0.0

        mutating func step(_ d: Double, _ dt: Double, gain: Double) -> Int {
            pace += (d / dt - pace) * (1 - exp(-dt / 0.1))
            // 0.14 s behind a still head, down to about 0.03 s behind a fast one
            let tau = 0.14 / (1 + abs(pace) / 12)
            behind += d
            let come = behind * (1 - exp(-dt / tau))
            behind -= come
            off += come
            var moved = 0.0
            if off > HeadPointer.deadZone {
                moved = off - HeadPointer.deadZone
            } else if off < -HeadPointer.deadZone {
                moved = off + HeadPointer.deadZone
            }
            off -= moved
            // (only at rest: while it follows, this would eat part of a slow turn)
            if moved == 0 { off *= exp(-dt / HeadPointer.settle) }
            left += moved * gain
            let whole = left.rounded(.towardZero)
            left -= whole
            // (the laptop takes at most 4000 a line)
            return Int(min(max(whole, -4000), 4000))
        }
    }
}
