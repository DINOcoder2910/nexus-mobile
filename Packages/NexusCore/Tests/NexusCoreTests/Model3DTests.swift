import XCTest
@testable import NexusCore

/// Model3D.swift: the 3D files the iPad and iPhone open, the joints beside them, and the printer's bed.
final class Model3DTests: XCTestCase {
    /// a part's corners after its joints moved it
    private func box(_ p: Model3D.Part, _ m: [Double]) -> (low: [Double], high: [Double]) {
        var low: [Double] = [1e9, 1e9, 1e9]
        var high: [Double] = [-1e9, -1e9, -1e9]
        var i = 0
        while i < p.points.count {
            let x = Double(p.points[i]), y = Double(p.points[i + 1]), z = Double(p.points[i + 2])
            for k in 0..<3 {
                let a: Double = m[k] * x + m[4 + k] * y
                let v: Double = a + m[8 + k] * z + m[12 + k]
                low[k] = Swift.min(low[k], v)
                high[k] = Swift.max(high[k], v)
            }
            i += 3
        }
        return (low, high)
    }

    func testAGlbOpensAsItsParts() throws {
        let m = try Model3D.read(ModelSample.glb, name: "Hand crank.glb")
        XCTAssertEqual(m.parts.map { $0.name }, ["Base", "Wheel", "Crank", "Knob"])
        XCTAssertFalse(m.turned, "millimetres with Z up stay as they are")
        let base = m.parts[0]
        XCTAssertEqual(base.size, [120, 60, 60])
        XCTAssertEqual(base.normals.count, base.points.count)
        XCTAssertEqual(Array(base.normals.prefix(3)), [0, 0, -1], "the base's first face is its underside, facing down")
        XCTAssertNotNil(base.color)
    }

    func testTheCrankCarriesItsKnobAndTurnsTheWheelHalfAsFar() throws {
        let m = try Model3D.read(ModelSample.glb, name: "a.glb")
        let joints = ModelJoint.read(ModelSample.joints)
        XCTAssertEqual(joints.filter { $0.movable }.map { $0.name }, ["Handle"])
        let pose = ModelJoint.pose(joints, ["Handle": 90], turned: m.turned)
        let knob = try XCTUnwrap(m.parts.first { $0.name == "Knob" })
        let at = box(knob, try XCTUnwrap(pose["Knob"]))
        // 30 mm above the crank's middle (-30, 50), a quarter turn about +Y takes it 30 mm towards +X
        XCTAssertEqual((at.low[0] + at.high[0]) / 2, 0, accuracy: 0.05)
        XCTAssertEqual((at.low[2] + at.high[2]) / 2, 50, accuracy: 0.05)
        let wheel = try XCTUnwrap(pose["Wheel"])
        XCTAssertEqual(wheel[0], cos(45 * Double.pi / 180), accuracy: 1e-6)
        XCTAssertEqual(wheel[8], -sin(45 * Double.pi / 180), accuracy: 1e-6, "the other way round from the crank")
    }

    func testAPrintFileAndTheBed() throws {
        let m = try Model3D.read(ModelSample.beam, name: "Long beam.stl")
        XCTAssertEqual(m.parts.count, 1)
        XCTAssertEqual(m.parts[0].name, "Long beam")
        XCTAssertEqual(m.parts[0].size, [380, 20, 20])
        XCTAssertEqual(BedFit(m.parts[0].size).words, "Too big for the P1S by 124 mm")
        XCTAssertEqual(BedFit([100, 50, 20]).how, .flat)
        XCTAssertEqual(BedFit([253, 50, 20]).how, .close)
        XCTAssertEqual(BedFit([300, 20, 20]).how, .corner)
    }

    func testAFileThatIsNotAModelSaysSo() {
        XCTAssertThrowsError(try Model3D.read(Data("hello there, this is no model at all".utf8), name: "a.glb")) { XCTAssertEqual($0 as? Model3D.Failure, .notThis("GLB")) }
        XCTAssertThrowsError(try Model3D.read(Data(ModelSample.glb.prefix(4000)), name: "a.glb")) { XCTAssertEqual($0 as? Model3D.Failure, .damaged("it is cut short")) }
        XCTAssertThrowsError(try Model3D.read(Data("hello".utf8), name: "a.3mf"))
        XCTAssertThrowsError(try Model3D.read(Data("hello".utf8), name: "a.stl"))
        XCTAssertFalse(Model3D.opens("plate 1.gcode.3mf"))
        XCTAssertTrue(Model3D.opens("Plate 1.3MF"))
    }
}
