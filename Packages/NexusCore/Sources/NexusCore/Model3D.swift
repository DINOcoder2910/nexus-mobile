import Foundation

/// A 3D file read into its parts, as the laptop's ModelView does (nexus desktop/src/parts/ModelView/stage.ts): a .glb whose top
/// nodes are the parts, or a print file (.stl one part, .3mf one part per object on the plate). Everything comes out in
/// millimetres with Z up. iOS opens none of the three by itself, so this reads them; the drawing is Sources/Common/ModelView.swift.
public struct Model3D: Sendable {
    public struct Part: Sendable, Identifiable {
        public var id: String { name }
        public let name: String
        /// x y z, x y z, … in millimetres, three corners a triangle (no sharing, so every edge stays crisp)
        public let points: [Float]
        /// 0 to 1; nil: the file brings no colour
        public let color: [Float]?
        public let low: [Float]
        public let high: [Float]
        /// which way each corner faces, for the light; worked out as the file is read, off the main thread
        public internal(set) var normals: [Float] = []
        public var size: [Float] { [high[0] - low[0], high[1] - low[1], high[2] - low[2]] }
        public var middle: [Float] { [(high[0] + low[0]) / 2, (high[1] + low[1]) / 2, (high[2] + low[2]) / 2] }

        init?(name: String, points: [Float], color: [Float]?) {
            guard points.count >= 9 else { return nil }
            var lo: [Float] = [points[0], points[1], points[2]]
            var hi = lo
            var i = 0
            while i + 2 < points.count {
                for k in 0..<3 {
                    let v = points[i + k]
                    guard v.isFinite else { return nil }
                    if v < lo[k] { lo[k] = v }
                    if v > hi[k] { hi[k] = v }
                }
                i += 3
            }
            self.name = name
            self.points = points
            self.color = color
            self.low = lo
            self.high = hi
        }
    }

    public enum Failure: Error, Equatable, CustomStringConvertible {
        case notThis(String), damaged(String), empty, tooBig
        public var description: String {
            switch self {
            case .notThis(let kind): return "what is inside isn’t \(kind)"
            case .damaged(let what): return "it is damaged (\(what))"
            case .empty: return "there is no shape in it"
            case .tooBig: return "it has too many triangles for this device"
            }
        }
    }

    public private(set) var parts: [Part]
    /// a .glb written in metres with Y up, turned and scaled to millimetres (its joints are in the file's own numbers)
    public let turned: Bool

    /// what the 3D view opens (a sliced `.gcode.3mf` holds no shape)
    public static func opens(_ name: String) -> Bool {
        let n = name.lowercased()
        return n.hasSuffix(".glb") || n.hasSuffix(".stl") || (n.hasSuffix(".3mf") && !n.hasSuffix(".gcode.3mf"))
    }
    public static let maxCorners = 9_000_000

    public static func read(_ data: Data, name: String) throws -> Model3D {
        let n = name.lowercased()
        let bytes = [UInt8](data)
        var model: Model3D
        if n.hasSuffix(".stl") {
            model = Model3D(parts: try stl(bytes, name: (name as NSString).deletingPathExtension), turned: false)
        } else if n.hasSuffix(".3mf") {
            model = Model3D(parts: try threeMF(bytes), turned: false)
        } else {
            model = try glb(bytes)
        }
        guard !model.parts.isEmpty else { throw Failure.empty }
        for i in model.parts.indices { model.parts[i].normals = model.parts[i].facing() }
        return model
    }

    /// what the names of the second shape's parts start with (`over`)
    public static let over = "over:"
    /// this shape with another in the same place, its parts named `over:…`: a part before and after a change (the Workshop)
    public func over(_ old: Model3D) -> Model3D {
        var all = parts
        for p in old.parts {
            guard var q = Part(name: Model3D.over + p.name, points: p.points, color: p.color) else { continue }
            q.normals = p.normals
            all.append(q)
        }
        return Model3D(parts: all, turned: turned)
    }

    /// the corners of all of it
    public var low: [Float] { (0..<3).map { k in parts.map { $0.low[k] }.min() ?? 0 } }
    public var high: [Float] { (0..<3).map { k in parts.map { $0.high[k] }.max() ?? 0 } }

    // MARK: numbers in bytes

    static func f32(_ b: [UInt8], _ o: Int) -> Float { Float(bitPattern: UInt32(truncatingIfNeeded: ZipFile.u32(b, o))) }

    /// "Clip", then "Clip 2" when a file names two parts alike
    static func free(_ name: String, _ taken: inout Set<String>) -> String {
        var out = name
        var n = 2
        while taken.contains(out) { out = "\(name) \(n)"; n += 1 }
        taken.insert(out)
        return out
    }
}

// MARK: - STL

extension Model3D {
    static func stl(_ b: [UInt8], name: String) throws -> [Part] {
        var pts: [Float] = []
        let count = b.count >= 84 ? ZipFile.u32(b, 80) : 0
        if b.count >= 84, b.count == 84 + 50 * count {
            guard count * 3 <= maxCorners else { throw Failure.tooBig }
            pts.reserveCapacity(count * 9)
            for t in 0..<count {
                let at = 84 + 50 * t + 12
                for k in 0..<9 { pts.append(f32(b, at + 4 * k)) }
            }
        } else {
            guard String(decoding: b.prefix(200), as: UTF8.self).drop(while: { $0.isWhitespace }).hasPrefix("solid") else { throw Failure.notThis("STL") }
            for line in String(decoding: b, as: UTF8.self).split(whereSeparator: { $0.isNewline }) {
                let w = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
                guard w.count == 4, w[0] == "vertex", let x = Float(w[1]), let y = Float(w[2]), let z = Float(w[3]) else { continue }
                pts.append(x)
                pts.append(y)
                pts.append(z)
                if pts.count > maxCorners * 3 { throw Failure.tooBig }
            }
            guard pts.count % 9 == 0 else { throw Failure.damaged("a triangle is cut short") }
        }
        return Part(name: name, points: pts, color: nil).map { [$0] } ?? []
    }
}

// MARK: - transforms (4 x 4, column by column, as glTF writes them)

struct Mat: Equatable, Sendable {
    var m: [Double] = [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]

    static func * (a: Mat, b: Mat) -> Mat {
        var out = [Double](repeating: 0, count: 16)
        for c in 0..<4 {
            for r in 0..<4 {
                var sum = 0.0
                for k in 0..<4 { sum += a.m[k * 4 + r] * b.m[c * 4 + k] }
                out[c * 4 + r] = sum
            }
        }
        return Mat(m: out)
    }
    func apply(_ x: Double, _ y: Double, _ z: Double) -> (Double, Double, Double) {
        let a = m[0] * x + m[4] * y + m[8] * z + m[12]
        let b = m[1] * x + m[5] * y + m[9] * z + m[13]
        let c = m[2] * x + m[6] * y + m[10] * z + m[14]
        return (a, b, c)
    }
    /// a mirrored part's triangles face the other way
    var mirrors: Bool {
        let a = m[0] * (m[5] * m[10] - m[6] * m[9])
        let b = m[4] * (m[1] * m[10] - m[2] * m[9])
        let c = m[8] * (m[1] * m[6] - m[2] * m[5])
        return a - b + c < 0
    }
    static func move(_ v: [Double]) -> Mat {
        var out = Mat()
        out.m[12] = v[0]
        out.m[13] = v[1]
        out.m[14] = v[2]
        return out
    }
    /// about an axis (a unit vector), by degrees
    static func turn(_ axis: [Double], _ degrees: Double) -> Mat {
        let len = (axis[0] * axis[0] + axis[1] * axis[1] + axis[2] * axis[2]).squareRoot()
        guard len > 0 else { return Mat() }
        let x = axis[0] / len, y = axis[1] / len, z = axis[2] / len
        let a = degrees * Double.pi / 180
        let c = cos(a), s = sin(a), t = 1 - c
        var out = Mat()
        out.m[0] = t * x * x + c
        out.m[1] = t * x * y + s * z
        out.m[2] = t * x * z - s * y
        out.m[4] = t * x * y - s * z
        out.m[5] = t * y * y + c
        out.m[6] = t * y * z + s * x
        out.m[8] = t * x * z + s * y
        out.m[9] = t * y * z - s * x
        out.m[10] = t * z * z + c
        return out
    }
    static func quaternion(_ q: [Double]) -> Mat {
        let x = q[0], y = q[1], z = q[2], w = q[3]
        var out = Mat()
        out.m[0] = 1 - 2 * (y * y + z * z)
        out.m[1] = 2 * (x * y + z * w)
        out.m[2] = 2 * (x * z - y * w)
        out.m[4] = 2 * (x * y - z * w)
        out.m[5] = 1 - 2 * (x * x + z * z)
        out.m[6] = 2 * (y * z + x * w)
        out.m[8] = 2 * (x * z + y * w)
        out.m[9] = 2 * (y * z - x * w)
        out.m[10] = 1 - 2 * (x * x + y * y)
        return out
    }
    static func scale(_ v: [Double]) -> Mat {
        var out = Mat()
        out.m[0] = v[0]
        out.m[5] = v[1]
        out.m[10] = v[2]
        return out
    }
}

// MARK: - GLB

extension Model3D {
    private struct Gltf: Decodable {
        struct Scene: Decodable { var nodes: [Int]? }
        struct Node: Decodable {
            var name: String?
            var children: [Int]?
            var mesh: Int?
            var matrix: [Double]?
            var translation: [Double]?
            var rotation: [Double]?
            var scale: [Double]?
        }
        struct Primitive: Decodable {
            var attributes: [String: Int]
            var indices: Int?
            var material: Int?
            var mode: Int?
        }
        struct Mesh: Decodable { var primitives: [Primitive] }
        struct Accessor: Decodable {
            var bufferView: Int?
            var byteOffset: Int?
            var componentType: Int
            var count: Int
            var type: String
        }
        struct View: Decodable {
            var byteOffset: Int?
            var byteLength: Int
            var byteStride: Int?
        }
        struct Pbr: Decodable { var baseColorFactor: [Float]? }
        struct Material: Decodable { var pbrMetallicRoughness: Pbr? }
        var scene: Int?
        var scenes: [Scene]?
        var nodes: [Node]?
        var meshes: [Mesh]?
        var accessors: [Accessor]?
        var bufferViews: [View]?
        var materials: [Material]?
        var extensionsRequired: [String]?
    }

    static func glb(_ b: [UInt8]) throws -> Model3D {
        guard b.count >= 20, b[0] == 0x67, b[1] == 0x6C, b[2] == 0x54, b[3] == 0x46 else { throw Failure.notThis("GLB") }
        // the chunks: the description (JSON), then the numbers (BIN)
        var json: Data?
        var bin = 0..<0
        var at = 12
        while at + 8 <= b.count {
            let len = ZipFile.u32(b, at), kind = ZipFile.u32(b, at + 4)
            guard at + 8 + len <= b.count else { throw Failure.damaged("it is cut short") }
            let body = (at + 8)..<(at + 8 + len)
            if kind == 0x4E4F_534A, json == nil { json = Data(b[body]) }
            if kind == 0x004E_4942, bin.isEmpty { bin = body }
            at += 8 + len
        }
        guard let json, let g = try? JSONDecoder().decode(Gltf.self, from: json) else { throw Failure.damaged("its description can't be read") }
        if let packed = g.extensionsRequired?.first(where: { $0.contains("draco") || $0.contains("meshopt") }) { throw Failure.damaged("packed with \(packed), which Nexus can't unpack here") }
        let nodes = g.nodes ?? []
        let roots: [Int]
        if let scenes = g.scenes, !scenes.isEmpty { roots = scenes[min(max(0, g.scene ?? 0), scenes.count - 1)].nodes ?? [] } else { roots = Array(nodes.indices) }

        func local(_ n: Gltf.Node) -> Mat {
            if let m = n.matrix, m.count == 16 { return Mat(m: m) }
            var out = Mat()
            if let t = n.translation, t.count == 3 { out = Mat.move(t) }
            if let r = n.rotation, r.count == 4 { out = out * Mat.quaternion(r) }
            if let s = n.scale, s.count == 3 { out = out * Mat.scale(s) }
            return out
        }
        // the parts: the scene's nodes, or the children of its one node (and of that one's, as the laptop's view goes down)
        var tops: [(node: Int, up: Mat)] = roots.filter { nodes.indices.contains($0) }.map { ($0, Mat()) }
        var deep = 0
        while tops.count == 1, deep < 32, let kids = nodes[tops[0].node].children, !kids.isEmpty, nodes[tops[0].node].mesh == nil {
            let up = tops[0].up * local(nodes[tops[0].node])
            tops = kids.filter { nodes.indices.contains($0) }.map { ($0, up) }
            deep += 1
        }

        /// where an accessor's numbers start and how far apart they are
        func span(_ i: Int, _ size: Int) -> (at: Int, step: Int, count: Int)? {
            guard let acc = g.accessors, acc.indices.contains(i), let vi = acc[i].bufferView, let views = g.bufferViews, views.indices.contains(vi) else { return nil }
            let a = acc[i], v = views[vi]
            let step = v.byteStride ?? size
            let start = bin.lowerBound + (v.byteOffset ?? 0) + (a.byteOffset ?? 0)
            guard a.count > 0, step >= size, start >= bin.lowerBound, a.count <= bin.count, start + (a.count - 1) * step + size <= bin.upperBound else { return nil }
            return (start, step, a.count)
        }
        var corners = 0
        func collect(_ i: Int, _ up: Mat, _ out: inout [Float], _ color: inout [Float]?, _ depth: Int) throws {
            guard nodes.indices.contains(i), depth < 64 else { return }
            let world = up * local(nodes[i])
            if let mi = nodes[i].mesh, let meshes = g.meshes, meshes.indices.contains(mi) {
                for p in meshes[mi].primitives where (p.mode ?? 4) == 4 {
                    guard let pi = p.attributes["POSITION"], g.accessors?[safe: pi]?.componentType == 5126, let pos = span(pi, 12) else { throw Failure.damaged("a part's points are missing") }
                    var order: (Int) -> Int = { $0 }
                    var n = pos.count
                    if let ii = p.indices {
                        guard let kind = g.accessors?[safe: ii]?.componentType else { throw Failure.damaged("a part's triangles are missing") }
                        let size = kind == 5125 ? 4 : kind == 5123 ? 2 : 1
                        guard let ix = span(ii, size) else { throw Failure.damaged("a part's triangles are missing") }
                        n = ix.count
                        order = { k in
                            let o = ix.at + k * ix.step
                            return size == 4 ? ZipFile.u32(b, o) : size == 2 ? ZipFile.u16(b, o) : Int(b[o])
                        }
                    }
                    n -= n % 3
                    corners += n
                    guard corners <= maxCorners else { throw Failure.tooBig }
                    out.reserveCapacity(out.count + n * 3)
                    let flip = world.mirrors
                    for k in 0..<n {
                        // a mirrored part: its second and third corners the other way round
                        let j = flip ? (k % 3 == 1 ? k + 1 : k % 3 == 2 ? k - 1 : k) : k
                        let vi = order(j)
                        guard vi >= 0, vi < pos.count else { throw Failure.damaged("a triangle points at nothing") }
                        let o = pos.at + vi * pos.step
                        let w = world.apply(Double(f32(b, o)), Double(f32(b, o + 4)), Double(f32(b, o + 8)))
                        out.append(Float(w.0))
                        out.append(Float(w.1))
                        out.append(Float(w.2))
                    }
                    if color == nil, let mat = p.material, let c = g.materials?[safe: mat]?.pbrMetallicRoughness?.baseColorFactor, c.count >= 3 {
                        // glTF keeps colours in linear light; the screen's are sRGB
                        color = c.prefix(3).map { v in v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055 }
                    }
                }
            }
            for kid in nodes[i].children ?? [] { try collect(kid, world, &out, &color, depth + 1) }
        }
        var raw: [(name: String, pts: [Float], color: [Float]?)] = []
        var taken = Set<String>()
        for (k, t) in tops.enumerated() {
            var pts: [Float] = []
            var color: [Float]?
            try collect(t.node, t.up, &pts, &color, 0)
            guard !pts.isEmpty else { continue }
            let given = nodes[t.node].name ?? ""
            raw.append((free(given.isEmpty ? "Part \(k + 1)" : given, &taken), pts, color))
        }
        let parts = raw.compactMap { Part(name: $0.name, points: $0.pts, color: $0.color) }
        // CAD's files are millimetres with Z up; a small one is ordinary glTF, metres with Y up
        let whole = Model3D(parts: parts, turned: false)
        let lo = whole.low, hi = whole.high
        let span3 = (0..<3).map { hi[$0] - lo[$0] }.max() ?? 0
        guard span3 < 5 else { return whole }
        let stood = raw.compactMap { r -> Part? in
            var p = r.pts
            var i = 0
            while i + 2 < p.count {
                let y = p[i + 1], z = p[i + 2]
                p[i] *= 1000
                p[i + 1] = -z * 1000
                p[i + 2] = y * 1000
                i += 3
            }
            return Part(name: r.name, points: p, color: r.color)
        }
        return Model3D(parts: stood, turned: true)
    }
}

private extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}

// MARK: - 3MF

extension Model3D {
    /// A 3MF is a zip with an XML description: objects (triangles, or other objects put together, in other files for Bambu Studio's
    /// projects) and the plate (`build`), which says which objects are printed and where. Each thing on the plate is a part.
    static func threeMF(_ b: [UInt8]) throws -> [Part] {
        guard let list = try? ZipFile.central(b) else { throw Failure.notThis("3MF") }
        func file(_ path: String) -> [UInt8]? {
            let want = path.hasPrefix("/") ? String(path.dropFirst()) : path
            guard let r = list.first(where: { $0.name.caseInsensitiveCompare(want) == .orderedSame }), r.usize < 600_000_000 else { return nil }
            return (try? ZipFile.body(of: r, in: b)).map { [UInt8]($0) }
        }
        let main = list.first { $0.name.lowercased() == "3d/3dmodel.model" }?.name ?? list.first { $0.name.lowercased().hasSuffix(".model") }?.name
        guard let main, let text = file(main) else { throw Failure.notThis("3MF") }
        var docs: [String: Doc] = [main: Doc(text)]
        func doc(_ path: String?) -> Doc? {
            let p = path.map { $0.hasPrefix("/") ? String($0.dropFirst()) : $0 } ?? main
            if let d = docs[p] { return d }
            guard let t = file(p) else { return nil }
            let d = Doc(t)
            docs[p] = d
            return d
        }
        guard let top = docs[main] else { throw Failure.empty }
        var corners = 0
        func collect(_ id: String, _ path: String?, _ at: Mat, _ out: inout [Float], _ depth: Int) throws {
            guard depth < 16, let o = doc(path)?.objects[id] else { return }
            let n = o.triangles.count - o.triangles.count % 3
            corners += n
            guard corners <= maxCorners else { throw Failure.tooBig }
            let flip = at.mirrors, have = o.vertices.count / 3
            for k in 0..<n {
                let j = flip ? (k % 3 == 1 ? k + 1 : k % 3 == 2 ? k - 1 : k) : k
                let v = Int(o.triangles[j])
                guard v >= 0, v < have else { throw Failure.damaged("a triangle points at nothing") }
                let w = at.apply(Double(o.vertices[v * 3]), Double(o.vertices[v * 3 + 1]), Double(o.vertices[v * 3 + 2]))
                out.append(Float(w.0))
                out.append(Float(w.1))
                out.append(Float(w.2))
            }
            for c in o.components { try collect(c.id, c.path ?? path, at * c.at, &out, depth + 1) }
        }
        // nothing on the plate: every object that has a shape
        let items = top.items.isEmpty ? top.objects.keys.sorted().map { Doc.Place(id: $0, path: nil, at: Mat()) } : top.items
        let scale = Mat.scale([top.unit, top.unit, top.unit])
        var taken = Set<String>()
        var out: [Part] = []
        for (k, i) in items.enumerated() {
            var pts: [Float] = []
            try collect(i.id, i.path, scale * i.at, &pts, 0)
            let given = doc(i.path)?.objects[i.id]?.name ?? ""
            if let p = Part(name: free(given.isEmpty ? "Part \(k + 1)" : given, &taken), points: pts, color: nil) { out.append(p) }
        }
        return out
    }

    /// one .model file, read tag by tag (a plate is hundreds of thousands of tags: XMLParser takes many seconds on it)
    struct Doc {
        struct Place { var id: String; var path: String?; var at: Mat }
        struct Object {
            var name: String?
            var vertices: [Float] = []
            var triangles: [Int32] = []
            var components: [Place] = []
        }
        var objects: [String: Object] = [:]
        var items: [Place] = []
        /// millimetres in one of its units
        var unit = 1.0

        init(_ b: [UInt8]) {
            var cur: Object?
            var curID = ""
            var i = 0
            let n = b.count
            while i < n {
                guard b[i] == 0x3C else { i += 1; continue } // <
                var end = i + 1
                // a comment may hold tags
                if i + 3 < n, b[i + 1] == 0x21, b[i + 2] == 0x2D, b[i + 3] == 0x2D {
                    end = i + 4
                    while end + 2 < n, !(b[end] == 0x2D && b[end + 1] == 0x2D && b[end + 2] == 0x3E) { end += 1 }
                    i = end + 3
                    continue
                }
                while end < n, b[end] != 0x3E { end += 1 }
                let closing = i + 1 < n && b[i + 1] == 0x2F
                var s = i + (closing ? 2 : 1)
                var e = s
                while e < end, b[e] > 0x20, b[e] != 0x2F {
                    if b[e] == 0x3A { s = e + 1 } // its namespace is no matter
                    e += 1
                }
                let tag = Tag(b, s, e, end)
                i = end + 1
                if closing {
                    if tag.named("object"), let o = cur { objects[curID] = o; cur = nil }
                    continue
                }
                if tag.named("vertex") {
                    let v = tag.numbers3("x", "y", "z")
                    cur?.vertices.append(v.0)
                    cur?.vertices.append(v.1)
                    cur?.vertices.append(v.2)
                } else if tag.named("triangle") {
                    let v = tag.numbers3("v1", "v2", "v3")
                    cur?.triangles.append(Int32(exactly: v.0) ?? -1)
                    cur?.triangles.append(Int32(exactly: v.1) ?? -1)
                    cur?.triangles.append(Int32(exactly: v.2) ?? -1)
                } else if tag.named("object") {
                    let a = tag.words()
                    cur = Object(name: a["name"])
                    curID = a["id"] ?? ""
                    if b[max(0, end - 1)] == 0x2F { cur = nil }
                } else if tag.named("component") {
                    let a = tag.words()
                    cur?.components.append(Place(id: a["objectid"] ?? "", path: a["path"], at: Doc.transform(a["transform"])))
                } else if tag.named("item") {
                    let a = tag.words()
                    if a["printable"] != "0" { items.append(Place(id: a["objectid"] ?? "", path: a["path"], at: Doc.transform(a["transform"]))) }
                } else if tag.named("model") {
                    unit = ["micron": 0.001, "centimeter": 10, "inch": 25.4, "foot": 304.8, "meter": 1000][tag.words()["unit"] ?? ""] ?? 1
                }
            }
        }
        /// twelve numbers, row by row, the last column left out
        static func transform(_ t: String?) -> Mat {
            let v = (t ?? "").split(separator: " ").compactMap { Double($0) }
            guard v.count == 12 else { return Mat() }
            return Mat(m: [v[0], v[1], v[2], 0, v[3], v[4], v[5], 0, v[6], v[7], v[8], 0, v[9], v[10], v[11], 1])
        }
    }

    /// one tag's name and attributes, still in the file's bytes
    struct Tag {
        let b: [UInt8]
        let s: Int, e: Int, end: Int
        init(_ b: [UInt8], _ s: Int, _ e: Int, _ end: Int) { self.b = b; self.s = s; self.e = e; self.end = end }

        func named(_ want: StaticString) -> Bool {
            guard e - s == want.utf8CodeUnitCount else { return false }
            for k in 0..<(e - s) where b[s + k] != want.utf8Start[k] { return false }
            return true
        }
        /// each attribute: where its name and its value are (its namespace left out)
        func each(_ f: (Range<Int>, Range<Int>) -> Void) {
            var i = e
            while i < end {
                while i < end, b[i] <= 0x20 || b[i] == 0x2F { i += 1 }
                var ks = i
                while i < end, b[i] != 0x3D, b[i] > 0x20 {
                    if b[i] == 0x3A { ks = i + 1 }
                    i += 1
                }
                let ke = i
                while i < end, b[i] != 0x22, b[i] != 0x27 { i += 1 }
                guard i < end else { return }
                let quote = b[i]
                let vs = i + 1
                i = vs
                while i < end, b[i] != quote { i += 1 }
                f(ks..<max(ks, ke), vs..<i)
                i += 1
            }
        }
        func words() -> [String: String] {
            var out: [String: String] = [:]
            each { k, v in
                let raw = String(decoding: b[v], as: UTF8.self)
                out[String(decoding: b[k], as: UTF8.self)] = raw.contains("&") ? raw.replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&apos;", with: "'")
                    .replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">").replacingOccurrences(of: "&amp;", with: "&") : raw
            }
            return out
        }
        func numbers3(_ x: StaticString, _ y: StaticString, _ z: StaticString) -> (Float, Float, Float) {
            var out: (Float, Float, Float) = (.nan, .nan, .nan)
            each { k, v in
                func same(_ w: StaticString) -> Bool {
                    guard k.count == w.utf8CodeUnitCount else { return false }
                    for j in 0..<k.count where b[k.lowerBound + j] != w.utf8Start[j] { return false }
                    return true
                }
                if same(x) { out.0 = number(v) } else if same(y) { out.1 = number(v) } else if same(z) { out.2 = number(v) }
            }
            return out
        }
        /// a decimal number, read without making a String of it
        func number(_ r: Range<Int>) -> Float {
            var i = r.lowerBound
            let to = r.upperBound
            var sign = 1.0, value = 0.0, digits = 0
            if i < to, b[i] == 0x2D { sign = -1; i += 1 } else if i < to, b[i] == 0x2B { i += 1 }
            while i < to, b[i] >= 0x30, b[i] <= 0x39 { value = value * 10 + Double(b[i] - 0x30); i += 1; digits += 1 }
            var power = 0
            if i < to, b[i] == 0x2E {
                i += 1
                while i < to, b[i] >= 0x30, b[i] <= 0x39 { value = value * 10 + Double(b[i] - 0x30); i += 1; digits += 1; power -= 1 }
            }
            if i < to, b[i] == 0x65 || b[i] == 0x45 {
                i += 1
                var es = 1, ev = 0
                if i < to, b[i] == 0x2D { es = -1; i += 1 } else if i < to, b[i] == 0x2B { i += 1 }
                while i < to, b[i] >= 0x30, b[i] <= 0x39, ev < 400 { ev = ev * 10 + Int(b[i] - 0x30); i += 1 }
                power += es * ev
            }
            guard digits > 0, i == to else { return .nan }
            return Float(sign * value * pow(10, Double(power)))
        }
    }
}

// MARK: - joints

/// `<name>.joints.json` beside a .glb: what turns or slides, as the laptop reads it (stage.ts `Joint`)
public struct ModelJoint: Codable, Sendable, Equatable, Identifiable {
    public var id: String { name }
    public var name: String
    /// turn, slide, or fixed (only rides on its parent)
    public var kind: String
    public var part: String
    public var parent: String?
    public var origin: [Double]?
    public var axis: [Double]?
    public var min: Double?
    public var max: Double?
    public var follows: String?
    public var ratio: Double?
    public var curve: [[Double]]?
    public var with: [String]?

    /// what he can move himself: not what follows another, nor what only rides along
    public var movable: Bool { follows == nil && kind != "fixed" }

    public static func read(_ data: Data) -> [ModelJoint] {
        struct File: Decodable { var joints: [ModelJoint] }
        let d = JSONDecoder()
        return (try? d.decode(File.self, from: data).joints) ?? (try? d.decode([ModelJoint].self, from: data)) ?? []
    }

    /// a joint's value: its own, or worked out from the one it follows (a loop stops at itself)
    static func value(_ j: ModelJoint, _ all: [ModelJoint], _ values: [String: Double], _ seen: Set<String> = []) -> Double {
        guard let lead = j.follows, !seen.contains(j.name), let l = all.first(where: { $0.name == lead }) else { return values[j.name] ?? 0 }
        let x = value(l, all, values, seen.union([j.name]))
        let c = (j.curve ?? []).filter { $0.count == 2 }
        guard let first = c.first, let last = c.last else { return x * (j.ratio ?? 1) }
        guard let i = c.firstIndex(where: { $0[0] >= x }) else { return last[1] }
        if i == 0 { return first[1] }
        let a = c[i - 1], b = c[i]
        let share = (x - a[0]) / (b[0] - a[0])
        return a[1] + (b[1] - a[1]) * share
    }

    /// How each part has moved from where the file has it: 16 numbers, column by column, in millimetres with Z up. A part's movement
    /// is its parent's, times its own turn or slide. `turned`: the model came in metres with Y up, so its joints did too.
    public static func pose(_ joints: [ModelJoint], _ values: [String: Double], turned: Bool) -> [String: [Double]] {
        var by: [String: [ModelJoint]] = [:]
        for j in joints { for n in [j.part] + (j.with ?? []) { by[n, default: []].append(j) } }
        var done: [String: Mat] = [:]
        func world(_ name: String, _ seen: Set<String>) -> Mat {
            if let had = done[name] { return had }
            var m = Mat()
            if seen.contains(name) { return m }
            for j in by[name] ?? [] {
                if let p = j.parent, p != name { m = world(p, seen.union([name])) * m }
                guard j.kind != "fixed", let axis = j.axis, axis.count == 3 else { continue }
                let v = value(j, joints, values)
                let len = (axis[0] * axis[0] + axis[1] * axis[1] + axis[2] * axis[2]).squareRoot()
                guard len > 0 else { continue }
                if j.kind == "slide" {
                    m = m * Mat.move(axis.map { $0 / len * v })
                } else {
                    let o = j.origin?.count == 3 ? j.origin! : [0, 0, 0]
                    m = m * Mat.move(o) * Mat.turn(axis, v) * Mat.move(o.map { -$0 })
                }
            }
            done[name] = m
            return m
        }
        var out: [String: [Double]] = [:]
        let up = Mat.scale([1000, 1000, 1000]) * Mat.turn([1, 0, 0], 90)
        let back = Mat.turn([1, 0, 0], -90) * Mat.scale([0.001, 0.001, 0.001])
        for name in by.keys {
            let w = world(name, [])
            out[name] = (turned ? up * w * back : w).m
        }
        return out
    }
}

// MARK: - the printer's bed

/// Does a part fit his printer? The laptop's files/bed.ts, word for word: the Bambu Lab P1S prints 256 mm each way.
public struct BedFit: Equatable, Sendable {
    public enum How: Sendable { case flat, close, corner, no }
    public let how: How
    public let words: String
    public var ok: Bool { how != .no }

    public static let bed: Double = 256
    public static let printer = "P1S"

    public init(_ size: [Float]) {
        let s = size.map { Double($0) }.sorted()
        guard s.count == 3 else { how = .no; words = ""; return }
        let short = s[0], middle = s[1], long = s[2]
        if long <= BedFit.bed {
            let spare = BedFit.bed - long
            how = spare < 6 ? .close : .flat
            words = spare < 6 ? "Just fits the \(BedFit.printer): \(BedFit.mm(spare)) mm to spare, so no brim" : "Fits the \(BedFit.printer)"
        } else if (long + short) / 2.0.squareRoot() <= BedFit.bed, middle <= BedFit.bed {
            how = .corner
            words = "Fits the \(BedFit.printer) only corner to corner"
        } else {
            how = .no
            words = "Too big for the \(BedFit.printer) by \(BedFit.mm(long - BedFit.bed)) mm"
        }
    }

    /// as he'd read it off callipers: 0.4, 12.5, 128
    public static func mm(_ n: Double) -> String {
        if n >= 100 { return String(Int(n.rounded())) }
        let r = (n * 10).rounded() / 10
        return r == r.rounded() ? String(Int(r)) : String(r)
    }
    public static func dims(_ size: [Float]) -> String { size.map { mm(Double($0)) }.joined(separator: " × ") }
}

// MARK: - light on it

extension Model3D.Part {
    /// a direction per corner for the light: rounded surfaces smooth, real edges (over 32 degrees) kept, as the laptop draws them.
    /// A very fine part keeps its own flat facets, which are too small to see
    func facing() -> [Float] {
        let tris = points.count / 9
        var face = [Float](repeating: 0, count: tris * 3)
        for t in 0..<tris {
            let o = t * 9
            let ax = points[o + 3] - points[o], ay = points[o + 4] - points[o + 1], az = points[o + 5] - points[o + 2]
            let bx = points[o + 6] - points[o], by = points[o + 7] - points[o + 1], bz = points[o + 8] - points[o + 2]
            let nx = ay * bz - az * by
            let ny = az * bx - ax * bz
            let nz = ax * by - ay * bx
            let len = (nx * nx + ny * ny + nz * nz).squareRoot()
            guard len > 0 else { continue }
            face[t * 3] = nx / len
            face[t * 3 + 1] = ny / len
            face[t * 3 + 2] = nz / len
        }
        var out = [Float](repeating: 0, count: tris * 9)
        guard tris <= 150_000 else {
            for t in 0..<tris { for c in 0..<3 { for k in 0..<3 { out[t * 9 + c * 3 + k] = face[t * 3 + k] } } }
            return out
        }
        struct Spot: Hashable { var x: Int32; var y: Int32; var z: Int32 }
        func spot(_ o: Int) -> Spot {
            func q(_ v: Float) -> Int32 { Int32(clamping: Int64((v * 1000).rounded())) }
            return Spot(x: q(points[o]), y: q(points[o + 1]), z: q(points[o + 2]))
        }
        var at: [Spot: [Int32]] = [:]
        at.reserveCapacity(tris)
        for t in 0..<tris { for c in 0..<3 { at[spot(t * 9 + c * 3), default: []].append(Int32(t)) } }
        let edge: Float = 0.848 // cos 32 degrees
        for t in 0..<tris {
            let fx = face[t * 3], fy = face[t * 3 + 1], fz = face[t * 3 + 2]
            for c in 0..<3 {
                var x: Float = 0, y: Float = 0, z: Float = 0
                for n in at[spot(t * 9 + c * 3)] ?? [] {
                    let i = Int(n) * 3
                    let along = face[i] * fx + face[i + 1] * fy + face[i + 2] * fz
                    guard along > edge else { continue }
                    x += face[i]
                    y += face[i + 1]
                    z += face[i + 2]
                }
                let len = (x * x + y * y + z * z).squareRoot()
                let o = t * 9 + c * 3
                out[o] = len > 0 ? x / len : fx
                out[o + 1] = len > 0 ? y / len : fy
                out[o + 2] = len > 0 ? z / len : fz
            }
        }
        return out
    }
}
