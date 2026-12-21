import Foundation

/// A small 3D model for the tests (UITests/ModelTests, Model3DTests): a base with a crank that turns a wheel half as fast the other
/// way, written the way Claude's 3D Builds writes a .glb (millimetres, Z up, one node a part) with its joints beside it, and a beam
/// too long for the printer as a .stl.
public enum ModelSample {
    /// puts "Hand crank.glb", its joints and "Long beam.stl" at the top of the folder, over what a test before left
    public static func put(in folder: URL) {
        try? glb.write(to: folder.appendingPathComponent("Hand crank.glb"))
        try? joints.write(to: folder.appendingPathComponent("Hand crank.joints.json"))
        try? beam.write(to: folder.appendingPathComponent("Long beam.stl"))
    }

    public static var glb: Data {
        let parts: [(name: String, points: [Float], color: [Float])] = [
            ("Base", box([-60, -30, 0], [60, 30, 10]) + box([-34, -4, 10], [-26, 20, 60]) + box([26, -4, 10], [34, 20, 60]), [0.36, 0.42, 0.45]),
            ("Wheel", drum(x: 30, z: 50, radius: 24, from: -16, to: -6, sides: 48), [0.18, 0.56, 0.54]),
            ("Crank", drum(x: -30, z: 50, radius: 12, from: -16, to: -6, sides: 32) + box([-34, -20, 50], [-26, -16, 85]), [0.89, 0.34, 0.17]),
            ("Knob", drum(x: -30, z: 80, radius: 7, from: -42, to: -20, sides: 24), [0.93, 0.7, 0.15]),
        ]
        var bin = Data()
        var nodes: [String] = [], meshes: [String] = [], views: [String] = [], accessors: [String] = [], materials: [String] = []
        for (i, p) in parts.enumerated() {
            let start = bin.count
            for v in p.points { append(v.bitPattern, to: &bin) }
            nodes.append(#"{"name":"\#(p.name)","mesh":\#(i)}"#)
            meshes.append(#"{"primitives":[{"attributes":{"POSITION":\#(i)},"material":\#(i)}]}"#)
            views.append(#"{"buffer":0,"byteOffset":\#(start),"byteLength":\#(bin.count - start)}"#)
            accessors.append(#"{"bufferView":\#(i),"componentType":5126,"count":\#(p.points.count / 3),"type":"VEC3"}"#)
            materials.append(#"{"pbrMetallicRoughness":{"baseColorFactor":[\#(p.color[0]),\#(p.color[1]),\#(p.color[2]),1]}}"#)
        }
        let order = parts.indices.map { String($0) }.joined(separator: ",")
        let fields: [String] = [
            #""asset":{"version":"2.0"}"#,
            #""scene":0"#,
            #""scenes":[{"nodes":[\#(order)]}]"#,
            #""nodes":[\#(nodes.joined(separator: ","))]"#,
            #""meshes":[\#(meshes.joined(separator: ","))]"#,
            #""materials":[\#(materials.joined(separator: ","))]"#,
            #""accessors":[\#(accessors.joined(separator: ","))]"#,
            #""bufferViews":[\#(views.joined(separator: ","))]"#,
            #""buffers":[{"byteLength":\#(bin.count)}]"#,
        ]
        var json = Data("{\(fields.joined(separator: ","))}".utf8)
        while json.count % 4 != 0 { json.append(0x20) }
        var out = Data()
        append(0x4654_6C67, to: &out)
        append(2, to: &out)
        append(UInt32(28 + json.count + bin.count), to: &out)
        append(UInt32(json.count), to: &out)
        append(0x4E4F_534A, to: &out)
        out.append(json)
        append(UInt32(bin.count), to: &out)
        append(0x004E_4942, to: &out)
        out.append(bin)
        return out
    }

    public static let joints = Data("""
    {"version":1,"units":"mm","up":"z","joints":[
     {"name":"Handle","kind":"turn","part":"Crank","origin":[-30,0,50],"axis":[0,1,0],"min":0,"max":360},
     {"name":"Grip","kind":"fixed","part":"Knob","parent":"Crank"},
     {"name":"Wheel","kind":"turn","part":"Wheel","origin":[30,0,50],"axis":[0,1,0],"follows":"Handle","ratio":-0.5}]}
    """.utf8)

    /// 380 mm long: over the bed even corner to corner
    public static var beam: Data { stl(box([0, 0, 0], [380, 20, 20])) }

    /// the crank arm by itself, as it was and made stronger (the Workshop's before and after)
    public static func arm(stronger: Bool) -> Data {
        let hub = drum(x: 0, z: 0, radius: 12, from: 0, to: 10, sides: 32)
        let bar = stronger ? box([-7, 0, 6], [7, 10, 40]) : box([-4, 0, 6], [4, 6, 40])
        return stl(hub + bar)
    }

    private static func stl(_ points: [Float]) -> Data {
        var out = Data(count: 80)
        append(UInt32(points.count / 9), to: &out)
        var i = 0
        while i < points.count {
            for _ in 0..<3 { append(0, to: &out) }
            for k in 0..<9 { append(points[i + k].bitPattern, to: &out) }
            out.append(contentsOf: [0, 0])
            i += 9
        }
        return out
    }

    private static func append(_ v: UInt32, to d: inout Data) {
        for shift in [UInt32(0), 8, 16, 24] { d.append(UInt8(truncatingIfNeeded: v >> shift)) }
    }

    /// a box between two corners, its triangles facing out
    private static func box(_ a: [Float], _ b: [Float]) -> [Float] {
        func at(_ i: Int) -> [Float] { [i & 1 == 0 ? a[0] : b[0], i & 2 == 0 ? a[1] : b[1], i & 4 == 0 ? a[2] : b[2]] }
        let faces: [[Int]] = [[0, 2, 3, 1], [4, 5, 7, 6], [0, 1, 5, 4], [2, 6, 7, 3], [0, 4, 6, 2], [1, 3, 7, 5]]
        var out: [Float] = []
        for f in faces { for i in [f[0], f[1], f[2], f[0], f[2], f[3]] { out += at(i) } }
        return out
    }

    /// a round disc lying along Y
    private static func drum(x: Float, z: Float, radius: Float, from: Float, to: Float, sides: Int) -> [Float] {
        var out: [Float] = []
        for i in 0..<sides {
            let a = Float(i) / Float(sides) * 2 * Float.pi
            let b = Float(i + 1) / Float(sides) * 2 * Float.pi
            let ax = x + radius * cos(a), az = z + radius * sin(a)
            let bx = x + radius * cos(b), bz = z + radius * sin(b)
            out += [ax, from, az, bx, to, bz, bx, from, bz]
            out += [ax, from, az, ax, to, az, bx, to, bz]
            out += [x, from, z, ax, from, az, bx, from, bz]
            out += [x, to, z, bx, to, bz, ax, to, az]
        }
        return out
    }
}
