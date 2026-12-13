import Foundation

/// A line, an arrow, a box or another shape of straight runs, or an oval, picked on its own: the points it can be dragged by
/// (Dec 13 ask). Only ink that is exactly such a shape (Shapes, or a stroke held to snap) gets them, never hand ink. The same rules
/// as the laptop's (nexus desktop/src/board/shapes.ts handlesOf, handlePoints, moveHandle, outlineOf).
public enum ShapeHandles: Equatable {
    case poly([SIMD2<Double>])
    case arrow(SIMD2<Double>, SIMD2<Double>)
    /// x0, y0, x1, y1
    case ellipse(SIMD4<Double>)

    static func near(_ p: SIMD2<Double>, _ q: SIMD2<Double>, _ d: Double = 0.5) -> Bool { abs(p.x - q.x) <= d && abs(p.y - q.y) <= d }

    /// the corners of a run of points that keeps within `tol` of straight lines between them (Douglas-Peucker), at most `max`
    static func corners(_ pts: [SIMD2<Double>], tol: Double, max: Int) -> [SIMD2<Double>]? {
        var keep = [Bool](repeating: false, count: pts.count)
        keep[0] = true; keep[pts.count - 1] = true
        var stack = [(0, pts.count - 1)]
        var n = 2
        while let top = stack.popLast() {
            let (i, j) = top
            let a = pts[i], b = pts[j]
            let len = ((b.x - a.x) * (b.x - a.x) + (b.y - a.y) * (b.y - a.y)).squareRoot()
            var far = -1, fd = tol
            if j > i + 1 {
                for k in (i + 1)..<j {
                    let p = pts[k]
                    let d: Double
                    if len < 1e-6 {
                        d = ((p.x - a.x) * (p.x - a.x) + (p.y - a.y) * (p.y - a.y)).squareRoot()
                    } else {
                        d = abs((b.x - a.x) * (a.y - p.y) - (a.x - p.x) * (b.y - a.y)) / len
                    }
                    if d > fd { fd = d; far = k }
                }
            }
            if far < 0 { continue }
            keep[far] = true
            n += 1
            if n > max { return nil }
            stack.append((i, far))
            stack.append((far, j))
        }
        return pts.indices.filter { keep[$0] }.map { pts[$0] }
    }

    /// the handles a stroke's points (drawing units) have, or nil for hand ink
    public static func of(_ pts: [SIMD2<Double>]) -> ShapeHandles? {
        guard pts.count >= 2 else { return nil }
        var x0 = Double.infinity, y0 = Double.infinity, x1 = -Double.infinity, y1 = -Double.infinity
        for p in pts { x0 = min(x0, p.x); y0 = min(y0, p.y); x1 = Swift.max(x1, p.x); y1 = Swift.max(y1, p.y) }
        guard Swift.max(x1 - x0, y1 - y0) >= 8 else { return nil }
        if let c = corners(pts, tol: 0.35, max: 8) {
            if c.count == 5, near(c[1], c[3]), !near(c[2], c[4]), !near(c[0], c[1]) { return .arrow(c[0], c[1]) }
            return .poly(c)
        }
        let cx = (x0 + x1) / 2, cy = (y0 + y1) / 2, rx = (x1 - x0) / 2, ry = (y1 - y0) / 2
        guard pts.count >= 12, rx >= 4, ry >= 4 else { return nil }
        for p in pts {
            let u = (p.x - cx) / rx, v = (p.y - cy) / ry
            if abs((u * u + v * v).squareRoot() - 1) * min(rx, ry) > 0.8 { return nil }
        }
        return .ellipse(SIMD4<Double>(x0, y0, x1, y1))
    }

    /// where the points to drag are: a corner each (a closed shape's start and end are one), an arrow's ends, an oval's four sides
    public var points: [SIMD2<Double>] {
        switch self {
        case .arrow(let a, let b): return [a, b]
        case .ellipse(let b):
            return [SIMD2((b.x + b.z) / 2, b.y), SIMD2(b.z, (b.y + b.w) / 2), SIMD2((b.x + b.z) / 2, b.w), SIMD2(b.x, (b.y + b.w) / 2)]
        case .poly(let c):
            var out: [SIMD2<Double>] = []
            for p in c where !out.contains(where: { ShapeHandles.near(p, $0) }) { out.append(p) }
            return out
        }
    }

    /// `to` from `from`, level, upright or at 45 degrees
    static func even(_ from: SIMD2<Double>, _ to: SIMD2<Double>) -> SIMD2<Double> {
        let dx = to.x - from.x, dy = to.y - from.y, len = (dx * dx + dy * dy).squareRoot()
        let ang = (atan2(dy, dx) / (Double.pi / 4)).rounded() * (Double.pi / 4)
        return SIMD2(from.x + len * cos(ang), from.y + len * sin(ang))
    }

    /// point `i` dragged to `to` (even: a line's end level, upright or at 45 degrees; an oval round)
    public func moved(_ i: Int, to: SIMD2<Double>, even keep: Bool = false) -> ShapeHandles {
        switch self {
        case .arrow(let a, let b):
            return i == 0 ? .arrow(keep ? ShapeHandles.even(b, to) : to, b) : .arrow(a, keep ? ShapeHandles.even(a, to) : to)
        case .ellipse(var b):
            switch i {
            case 0: b.y = min(to.y, b.w - 4)
            case 1: b.z = Swift.max(to.x, b.x + 4)
            case 2: b.w = Swift.max(to.y, b.y + 4)
            default: b.x = min(to.x, b.z - 4)
            }
            if keep {
                let d = Swift.max(b.z - b.x, b.w - b.y)
                switch i { case 0: b.y = b.w - d; case 3: b.x = b.z - d; case 1: b.z = b.x + d; default: b.w = b.y + d }
            }
            return .ellipse(b)
        case .poly(let c):
            let all = points
            guard all.indices.contains(i) else { return self }
            let at = all[i]
            var p = to
            let others = all.enumerated().filter { $0.offset != i }.map(\.element)
            if keep, others.count == 1 { p = ShapeHandles.even(others[0], to) }
            return .poly(c.map { ShapeHandles.near($0, at) ? p : $0 })
        }
    }

    /// points every `step` units along a path through `pts`
    public static func along(_ pts: [SIMD2<Double>], step: Double = 4) -> [SIMD2<Double>] {
        guard let first = pts.first else { return [] }
        var out = [first]
        for i in pts.indices.dropFirst() {
            let a = pts[i - 1], b = pts[i]
            let n = Swift.max(1, Int((((b.x - a.x) * (b.x - a.x) + (b.y - a.y) * (b.y - a.y)).squareRoot() / step).rounded(.up)))
            for j in 1...n { out.append(a + (b - a) * (Double(j) / Double(n))) }
        }
        return out
    }

    /// the outline the handles make, as points along it (the stroke drawn again through them)
    public var outline: [SIMD2<Double>] {
        switch self {
        case .poly(let c): return ShapeHandles.along(c)
        case .arrow(let a, let b):
            let len = ((b.x - a.x) * (b.x - a.x) + (b.y - a.y) * (b.y - a.y)).squareRoot()
            if len < 1 { return [a, b] }
            let ux = (b.x - a.x) / len, uy = (b.y - a.y) / len, h = min(28, Swift.max(8, len * 0.22))
            let s = sin(Double.pi / 7), c = cos(Double.pi / 7)
            let l = SIMD2(b.x - h * (ux * c - uy * s), b.y - h * (uy * c + ux * s))
            let r = SIMD2(b.x - h * (ux * c + uy * s), b.y - h * (uy * c - ux * s))
            return ShapeHandles.along([a, b, l, b, r])
        case .ellipse(let b):
            let cx = (b.x + b.z) / 2, cy = (b.y + b.w) / 2, rx = abs(b.z - b.x) / 2, ry = abs(b.w - b.y) / 2
            let n = Swift.max(24, min(120, Int(((rx + ry) / 3).rounded(.up))))
            return (0...n).map { i in
                let t = -Double.pi / 2 + 2 * Double.pi * Double(i) / Double(n)
                return SIMD2(cx + rx * cos(t), cy + ry * sin(t))
            }
        }
    }
}
