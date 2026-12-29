import XCTest
@testable import NexusCore

/// The Remote's "Move with AirPods": what the head's angles do to the laptop's pointer.
final class HeadPointerTests: XCTestCase {
    private let hz = 25.0

    /// Feeds `seconds` of samples; `yaw` and `pitch` in degrees for each time since the start of this stretch.
    private func feed(_ h: inout HeadPointer, from t0: Double, _ seconds: Double, yaw: (Double) -> Double,
                      pitch: (Double) -> Double = { _ in 0 }) -> (x: Int, y: Int, clicks: Int, end: Double) {
        var x = 0
        var y = 0
        var clicks = 0
        let n = Int((seconds * hz).rounded())
        for i in 0..<n {
            let s = Double(i) / hz
            let one = h.step(yaw: yaw(s) * .pi / 180, pitch: pitch(s) * .pi / 180, at: t0 + s)
            x += one.x
            y += one.y
            if one.click { clicks += 1 }
        }
        return (x, y, clicks, t0 + seconds)
    }

    /// a turn of `to` degrees over a second
    private func ramp(_ from: Double, _ to: Double) -> (Double) -> Double {
        { s in from + (to - from) * min(1, s) }
    }

    func testATurnMovesThePointerAndAStillHeadStopsIt() {
        var h = HeadPointer()
        // yaw falls turning right, pitch falls looking down: right and down on the screen
        let a = feed(&h, from: 0, 2, yaw: ramp(0, -20), pitch: ramp(0, -10))
        XCTAssertEqual(Double(a.x), 20 * HeadPointer.pixelsPerDegree, accuracy: 30)
        XCTAssertEqual(Double(a.y), 10 * HeadPointer.pixelsPerDegree, accuracy: 30)
        // the head stays turned: the pointer stays where it is
        let b = feed(&h, from: a.end, 5, yaw: { _ in -20 }, pitch: { _ in -10 })
        XCTAssertEqual(b.x, 0)
        XCTAssertEqual(b.y, 0)
        // and back again, left and up
        let c = feed(&h, from: b.end, 2, yaw: ramp(-20, 0), pitch: ramp(-10, 0))
        XCTAssertEqual(Double(c.x), -20 * HeadPointer.pixelsPerDegree, accuracy: 30)
        XCTAssertLessThan(c.y, 0)
    }

    func testATrembleAndASlowDriftMoveNothing() {
        var h = HeadPointer(speed: 2.5)
        let tremble = feed(&h, from: 0, 10, yaw: { s in 0.25 * sin(s * 40) }, pitch: { s in 0.25 * cos(s * 31) })
        XCTAssertEqual(tremble.x, 0)
        XCTAssertEqual(tremble.y, 0)
        // the AirPods' own drift: 6 degrees a minute
        var g = HeadPointer(speed: 2.5)
        let drift = feed(&g, from: 0, 60, yaw: { s in s * 0.1 })
        XCTAssertEqual(drift.x, 0)
    }

    func testSpeed() {
        var slow = HeadPointer(speed: 0.5)
        var fast = HeadPointer(speed: 2)
        let a = feed(&slow, from: 0, 2, yaw: ramp(0, -15))
        let b = feed(&fast, from: 0, 2, yaw: ramp(0, -15))
        XCTAssertEqual(Double(b.x) / Double(a.x), 4, accuracy: 0.1)
        XCTAssertEqual(HeadPointer(speed: 99).speed, HeadPointer.speeds.upperBound)
        XCTAssertEqual(HeadPointer(speed: .nan).speed, 1)
        fast.speed = 0
        XCTAssertEqual(fast.speed, HeadPointer.speeds.lowerBound)
    }

    func testAngleWrapsTheShortWayRound() {
        XCTAssertEqual(HeadPointer.turn(from: 179, to: -179), 2, accuracy: 1e-9)
        XCTAssertEqual(HeadPointer.turn(from: -179, to: 179), -2, accuracy: 1e-9)
        XCTAssertEqual(HeadPointer.turn(from: 10, to: -20), -30, accuracy: 1e-9)
        // the same turn across the seam goes as far as one away from it
        var plain = HeadPointer()
        var seam = HeadPointer()
        let a = feed(&plain, from: 0, 2, yaw: ramp(0, 20))
        let b = feed(&seam, from: 0, 2, yaw: { s in
            let v = 170 + 20 * min(1, s)
            return v > 180 ? v - 360 : v
        })
        XCTAssertEqual(Double(a.x), Double(b.x), accuracy: 1)
    }

    func testDroppedSamplesDontLeap() {
        var h = HeadPointer()
        let a = feed(&h, from: 0, 1, yaw: { _ in 0 })
        // two seconds with nothing, the head somewhere else by then
        let b = feed(&h, from: a.end + 2, 1, yaw: { _ in -60 })
        XCTAssertEqual(b.x, 0)
        // one sample missed out of a turn costs nothing
        var whole = HeadPointer()
        var holed = HeadPointer()
        var x = 0
        var hx = 0
        for i in 0..<50 {
            let t = Double(i) / hz
            let yaw = -20 * min(1, t) * .pi / 180
            x += whole.step(yaw: yaw, pitch: 0, at: t).x
            if i != 10 { hx += holed.step(yaw: yaw, pitch: 0, at: t).x }
        }
        XCTAssertEqual(Double(x), Double(hx), accuracy: 5)
        // nonsense and a clock going back move nothing
        XCTAssertEqual(h.step(yaw: .nan, pitch: 0, at: 9), HeadPointer.Step())
        XCTAssertEqual(h.step(yaw: 1, pitch: 0, at: 0.5), HeadPointer.Step())
    }

    func testRecentreHoldsThePointerWhileTheHeadTurnsBack() {
        var h = HeadPointer()
        let a = feed(&h, from: 0, 2, yaw: ramp(0, -30))
        h.recentre()
        XCTAssertTrue(h.recentring)
        let back = feed(&h, from: a.end, 2, yaw: ramp(-30, 0))
        XCTAssertEqual(back.x, 0)
        XCTAssertFalse(h.recentring)
        let on = feed(&h, from: back.end, 2, yaw: ramp(0, -10))
        XCTAssertGreaterThan(on.x, 300)
    }

    func testStayingStillClicksOnceAndOnlyWhenOn() {
        // off by default
        var off = HeadPointer()
        XCTAssertFalse(off.dwell)
        let none = feed(&off, from: 0, 5, yaw: ramp(0, -10))
        XCTAssertEqual(none.clicks, 0)
        // on: nothing before the pointer has gone anywhere, then one click for a rest, however long
        var h = HeadPointer(dwell: true)
        let still = feed(&h, from: 0, 5, yaw: { _ in 0 })
        XCTAssertEqual(still.clicks, 0)
        let a = feed(&h, from: still.end, 6, yaw: ramp(0, -10))
        XCTAssertEqual(a.clicks, 1)
        // moving on and resting again clicks again
        let b = feed(&h, from: a.end, 4, yaw: ramp(-10, 5))
        XCTAssertEqual(b.clicks, 1)
        // a click by hand takes the rest's place
        let c = feed(&h, from: b.end, 1.2, yaw: ramp(5, -10))
        XCTAssertEqual(c.clicks, 0)
        h.clicked()
        let d = feed(&h, from: c.end, 4, yaw: { _ in -10 })
        XCTAssertEqual(d.clicks, 0)
    }

    func testStartingOverAfterAStop() {
        var h = HeadPointer(dwell: true)
        let a = feed(&h, from: 0, 1, yaw: ramp(0, -20))
        h.reset()
        let b = feed(&h, from: a.end, 3, yaw: { _ in 40 })
        XCTAssertEqual(b.x, 0)
        XCTAssertEqual(b.clicks, 0)
    }
}
