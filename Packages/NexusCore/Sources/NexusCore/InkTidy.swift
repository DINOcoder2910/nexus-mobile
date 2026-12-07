import Foundation

/// Pencil tidying on the iPad board, the laptop's rules (nexus desktop/src/board/scratch.ts and markline.ts) in the same numbers:
/// - Scratch out: a quick back-and-forth written over ink takes that ink away, the scribble with it.
/// - Straight highlighter: a highlighter stroke that runs roughly straight is laid on the line between its ends, level when nearly level.
/// - Turn and size: the lassoed ink turned round, or made bigger or smaller, about the middle of what was picked.
/// Points are in board (or drawing) units; `z` is the zoom, so "how big on screen" reads the same at any zoom.
public enum InkTidy {
    public struct Box: Equatable {
        public var x0, y0, x1, y1: Double
        public init(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double) { self.x0 = x0; self.y0 = y0; self.x1 = x1; self.y1 = y1 }
    }

    /// The scribble's box when `pts` is a scratch-out at zoom `z`, else nil: a zigzag of five or more passes along the way it runs,
    /// no wider across than 1.5 times along (so "www" or "mm" written is never one).
    public static func scratchBox(_ pts: [SIMD2<Double>], z: Double) -> Box? {
        guard pts.count >= 12, z > 0 else { return nil }
        var x0 = Double.infinity, y0 = Double.infinity, x1 = -Double.infinity, y1 = -Double.infinity
        for p in pts { x0 = min(x0, p.x); y0 = min(y0, p.y); x1 = max(x1, p.x); y1 = max(y1, p.y) }
        let w = x1 - x0, h = y1 - y0
        let along = w >= h ? 0 : 1, len = max(w, h), across = min(w, h)
        if len * z < 18 || across > len * 1.5 { return nil }
        // passes along the long side: a turn counts once the pen has gone back a real distance (not a wobble)
        let step = max(3 / z, len * 0.12)
        var dir = 0.0, turns = 0, ref = pts[0][along], travel = 0.0
        for i in 1..<pts.count {
            let v = pts[i][along]
            travel += abs(v - pts[i - 1][along])
            let d = v - ref
            if abs(d) < step { continue }
            let s: Double = d > 0 ? 1 : -1
            if dir != 0 && s != dir { turns += 1 }
            dir = s
            ref = v
        }
        return turns >= 4 && travel >= len * 4 ? Box(x0, y0, x1, y1) : nil
    }

    /// Which of `strokes` (each its points) a scratch over `box` takes: most of their points under it, and not much wider than it.
    public static func scratched(_ box: Box, _ strokes: [[SIMD2<Double>]], z: Double) -> [Int] {
        let pad = 4 / max(z, 0.01)
        let gx = (box.x1 - box.x0) * 0.25 + pad, gy = (box.y1 - box.y0) * 0.25 + pad
        var out: [Int] = []
        for (i, pts) in strokes.enumerated() where !pts.isEmpty {
            var inside = 0
            var sx0 = Double.infinity, sy0 = Double.infinity, sx1 = -Double.infinity, sy1 = -Double.infinity
            for p in pts {
                if p.x >= box.x0 - pad && p.x <= box.x1 + pad && p.y >= box.y0 - pad && p.y <= box.y1 + pad { inside += 1 }
                sx0 = min(sx0, p.x); sy0 = min(sy0, p.y); sx1 = max(sx1, p.x); sy1 = max(sy1, p.y)
            }
            if Double(inside) >= Double(pts.count) * 0.6 && sx0 >= box.x0 - gx && sx1 <= box.x1 + gx
                && sy0 >= box.y0 - gy && sy1 <= box.y1 + gy { out.append(i) }
        }
        return out
    }

    /// The points laid straight (same count, evenly along the line between the ends), or nil when the stroke isn't a straight
    /// run at zoom `z`. Level when within 4 degrees of level, at the stroke's average height.
    public static func straightMark(_ pts: [SIMD2<Double>], z: Double) -> [SIMD2<Double>]? {
        guard pts.count >= 3, z > 0, let a = pts.first, let b = pts.last else { return nil }
        var (ax, ay, bx, by) = (a.x, a.y, b.x, b.y)
        let dx = bx - ax, dy = by - ay, len = hypot(dx, dy)
        if len * z < 24 { return nil }
        // how far it strays from the line between its ends, and whether it ever runs back
        var off = 0.0, back = 0.0, last = 0.0
        for p in pts {
            let px = p.x - ax, py = p.y - ay
            off = max(off, abs(px * dy - py * dx) / len)
            let t = (px * dx + py * dy) / len
            back = max(back, last - t)
            last = max(last, t)
        }
        if off > max(5 / z, len * 0.08) || back > 6 / z { return nil }
        if abs(dy) < abs(dx) * tan(4 * Double.pi / 180) {
            let y = pts.reduce(0) { $0 + $1.y } / Double(pts.count)
            ay = y; by = y
        }
        let n = Double(pts.count - 1)
        return pts.indices.map { i in
            SIMD2<Double>(r2(ax + (bx - ax) * Double(i) / n), r2(ay + (by - ay) * Double(i) / n))
        }
    }

    /// `p` turned by `angle` (radians, clockwise on screen) and sized by `scale` about `c`.
    public static func turn(_ p: SIMD2<Double>, about c: SIMD2<Double>, angle: Double, scale: Double) -> SIMD2<Double> {
        let x = (p.x - c.x) * scale, y = (p.y - c.y) * scale
        return SIMD2<Double>(c.x + x * cos(angle) - y * sin(angle), c.y + x * sin(angle) + y * cos(angle))
    }

    /// The angle a turn grip gives: from where the drag began to where it is now, round `c`, snapped to the nearest 15 degrees
    /// when within 3 of it (so level and square are easy to hit).
    public static func gripAngle(from a: SIMD2<Double>, to b: SIMD2<Double>, about c: SIMD2<Double>) -> Double {
        var t = atan2(b.y - c.y, b.x - c.x) - atan2(a.y - c.y, a.x - c.x)
        while t > Double.pi { t -= 2 * Double.pi }
        while t < -Double.pi { t += 2 * Double.pi }
        let step = Double.pi / 12, snap = (t / step).rounded() * step
        return abs(t - snap) < 3 * Double.pi / 180 ? snap : t
    }

    /// The size a corner grip gives: how much farther from `c` the drag is than where it began, kept between a fifth and six times.
    public static func gripScale(from a: SIMD2<Double>, to b: SIMD2<Double>, about c: SIMD2<Double>) -> Double {
        let d0 = hypot(a.x - c.x, a.y - c.y), d1 = hypot(b.x - c.x, b.y - c.y)
        guard d0 > 1 else { return 1 }
        return min(6, max(0.2, d1 / d0))
    }

    /// The note after a turn or a resize: "Turned 3 strokes 90°", "Made 3 strokes 150%", or both.
    public static func turnText(count: Int, angle: Double, scale: Double) -> String {
        let what = "\(count) stroke\(count == 1 ? "" : "s")"
        let deg = Int((angle * 180 / Double.pi).rounded()), pct = Int((scale * 100).rounded())
        switch (deg != 0, pct != 100) {
        case (true, true): return "Turned \(what) \(deg)° and made them \(pct)%"
        case (true, false): return "Turned \(what) \(deg)°"
        case (false, true): return "Made \(what) \(pct)%"
        default: return "Left \(what) as they were"
        }
    }

    /// The note after a scratch-out: "Scratched out 2 strokes".
    public static func scratchText(count: Int) -> String { "Scratched out \(count) stroke\(count == 1 ? "" : "s")" }

    static func r2(_ v: Double) -> Double { (v * 100).rounded() / 100 }
}
