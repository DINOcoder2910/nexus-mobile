import SwiftUI
import SceneKit
import NexusCore

/// A 3D model made of parts, turned with a finger: the iPad and iPhone half of the laptop's ModelView (nexus
/// desktop/src/parts/ModelView): a part picked by a tap, taken apart, hidden, its joints moved. It only shows: what a part is, costs
/// or needs is the screen's beside it. Files opens one with ModelPage; the Workshop's page can use it as it is. It draws only when
/// something changes, so a model at rest costs nothing.
struct ModelView: UIViewRepresentable {
    let model: Model3D
    /// the parts lit up
    var selected: Set<String> = []
    var onSelect: (String?) -> Void = { _ in }
    /// 0 whole, 1 apart
    var explode: Double = 0
    var hidden: Set<String> = []
    /// only these solid, the rest a ghost (a build step's parts)
    var focus: Set<String>?
    /// how solid a ghost is, 0 to 1
    var faint: Double = 0.08
    /// a colour per part instead of its own (what is ready, what is missing)
    var tints: [String: UIColor] = [:]
    var joints: [ModelJoint] = []
    var values: [String: Double] = [:]
    /// how far a cut goes in from the right, 0 to 1; nil: not cut
    var cut: Double?
    /// a new number looks at the whole of it again
    var recentre = 0

    func makeCoordinator() -> Stage { Stage() }

    func makeUIView(context: Context) -> SCNView {
        let v = Sized()
        v.backgroundColor = .clear
        v.antialiasingMode = .multisampling4X
        v.allowsCameraControl = true
        v.defaultCameraController.interactionMode = .orbitTurntable
        v.defaultCameraController.inertiaEnabled = false
        v.isAccessibilityElement = true
        v.accessibilityIdentifier = "model-stage"
        v.accessibilityLabel = "3D model"
        v.addGestureRecognizer(UITapGestureRecognizer(target: context.coordinator, action: #selector(Stage.tapped(_:))))
        context.coordinator.build(model, in: v)
        v.changed = { [weak s = context.coordinator] in s?.aim() }
        return v
    }

    func updateUIView(_ v: SCNView, context: Context) {
        let s = context.coordinator
        s.onSelect = onSelect
        s.pose(explode: explode, joints: joints, values: values)
        s.paint(selected: selected, hidden: hidden, focus: focus, tints: tints, faint: faint)
        s.slice(cut)
        if s.centred != recentre { s.centred = recentre; s.aim() }
    }

    /// says when it got its size (it has none while it is made) or was turned, so the whole model is fitted into the shape it really has
    final class Sized: SCNView {
        var changed: () -> Void = {}
        private var was = CGSize.zero
        override func layoutSubviews() {
            super.layoutSubviews()
            guard bounds.size != was, bounds.height > 0 else { return }
            was = bounds.size
            changed()
        }
    }

    @MainActor final class Stage: NSObject {
        var onSelect: (String?) -> Void = { _ in }
        var centred = 0
        private weak var view: SCNView?
        private var nodes: [String: SCNNode] = [:]
        private var model: Model3D?
        private var middle = SIMD3<Float>(0, 0, 0)
        private var radius: Float = 1
        private let camera = SCNNode()

        func build(_ m: Model3D, in v: SCNView) {
            view = v
            model = m
            let scene = SCNScene()
            // CAD's Z is up; SceneKit's is Y
            let world = SCNNode()
            world.eulerAngles.x = -.pi / 2
            scene.rootNode.addChildNode(world)
            for p in m.parts {
                let n = SCNNode(geometry: Stage.shape(p))
                n.name = p.name
                nodes[p.name] = n
                world.addChildNode(n)
            }
            let lo = m.low, hi = m.high
            let low = SIMD3<Float>(lo[0], lo[1], lo[2]), high = SIMD3<Float>(hi[0], hi[1], hi[2])
            middle = (low + high) / 2
            radius = max(0.001, simd_length(high - low) / 2)
            let c = SCNCamera()
            c.fieldOfView = 32
            c.zNear = Double(radius) / 100
            c.zFar = Double(radius) * 60
            camera.camera = c
            scene.rootNode.addChildNode(camera)
            // a soft light all round and a sun over the shoulder that stays with the eye, so no side is ever black
            let soft = SCNNode()
            soft.light = SCNLight()
            soft.light?.type = .ambient
            soft.light?.intensity = 420
            scene.rootNode.addChildNode(soft)
            let sun = SCNNode()
            sun.light = SCNLight()
            sun.light?.type = .directional
            sun.light?.intensity = 780
            sun.eulerAngles = SCNVector3(-0.7, 0.5, 0)
            camera.addChildNode(sun)
            v.scene = scene
            v.pointOfView = camera
            aim()
        }

        /// the whole of it, from the front corner a little above
        func aim() {
            guard let v = view else { return }
            let at = SCNVector3(middle.x, middle.z, -middle.y)
            let half = Float(16) * .pi / 180
            var wide: Float = 1
            if v.bounds.height > 0 { wide = Float(v.bounds.width / v.bounds.height) }
            wide = min(1, max(0.4, wide))
            let far: Float = radius * 1.12 / sinf(half) / wide
            // (1, 0.72, 1.25) made one long: the way the eye looks from
            let x: Float = at.x + far * 0.5698
            let y: Float = at.y + far * 0.4103
            let z: Float = at.z + far * 0.7122
            camera.position = SCNVector3(x, y, z)
            camera.look(at: at, up: SCNVector3(0, 1, 0), localFront: SCNVector3(0, 0, -1))
            v.pointOfView = camera
            v.defaultCameraController.pointOfView = camera
            v.defaultCameraController.target = at
        }

        func pose(explode k: Double, joints: [ModelJoint], values: [String: Double]) {
            guard let model else { return }
            let moved = joints.isEmpty ? [:] : ModelJoint.pose(joints, values, turned: model.turned)
            let k = Float(k)
            for p in model.parts {
                guard let n = nodes[p.name] else { continue }
                var t = matrix_identity_float4x4
                if let m = moved[p.name], m.count == 16 {
                    let f = m.map { Float($0) }
                    t = simd_float4x4(SIMD4(f[0], f[1], f[2], f[3]), SIMD4(f[4], f[5], f[6], f[7]), SIMD4(f[8], f[9], f[10], f[11]), SIMD4(f[12], f[13], f[14], f[15]))
                }
                if k > 0 {
                    // straight out from the middle, a little more upwards, so it opens like a drawing
                    let mid = p.middle
                    let out = SIMD3<Float>(mid[0], mid[1], mid[2]) - middle
                    let far = out * SIMD3<Float>(1.1, 1.1, 1.35) * k
                    t.columns.3 += SIMD4<Float>(far, 0)
                }
                n.simdTransform = t
            }
        }

        func paint(selected: Set<String>, hidden: Set<String>, focus: Set<String>?, tints: [String: UIColor], faint: Double = 0.08) {
            guard let model else { return }
            for p in model.parts {
                guard let n = nodes[p.name], let mat = n.geometry?.firstMaterial else { continue }
                let on = selected.contains(p.name)
                n.isHidden = hidden.contains(p.name) && !on
                let own = p.color.map { UIColor(red: CGFloat($0[0]), green: CGFloat($0[1]), blue: CGFloat($0[2]), alpha: 1) }
                let plain = UIColor(red: 0.73, green: 0.75, blue: 0.79, alpha: 1)
                let fill: UIColor = tints[p.name] ?? own ?? plain
                mat.diffuse.contents = on ? Kit.ui.accent : fill
                mat.emission.contents = on ? Kit.ui.accent.withAlphaComponent(0.25) : UIColor.black
                let faded = focus.map { !$0.contains(p.name) } ?? false
                let ghost = faded && !on
                n.opacity = ghost ? CGFloat(faint) : 1
                // seen through: what is behind it is drawn too
                mat.writesToDepthBuffer = !ghost
            }
        }

        /// what is right of the cut isn't drawn (SceneKit has no clipping plane: each corner's place in the world decides, on the GPU)
        func slice(_ share: Double?) {
            guard let model else { return }
            let low = model.low[0], high = model.high[0]
            let at: Float = high - (high - low) * Float(share ?? 0)
            for n in nodes.values {
                guard let mat = n.geometry?.firstMaterial else { continue }
                if share == nil {
                    if mat.shaderModifiers != nil { mat.shaderModifiers = nil }
                    continue
                }
                if mat.shaderModifiers == nil { mat.shaderModifiers = [.surface: Stage.cutter] }
                mat.setValue(NSNumber(value: at), forKey: "cutAt")
            }
        }
        private static let cutter = """
        #pragma arguments
        float cutAt;
        #pragma body
        float4 placed = scn_frame.inverseViewTransform * float4(_surface.position, 1.0);
        if (placed.x > cutAt) { discard_fragment(); }
        """

        @objc func tapped(_ g: UITapGestureRecognizer) {
            guard let v = view else { return }
            let hits = v.hitTest(g.location(in: v), options: [.searchMode: SCNHitTestSearchMode.all.rawValue, .ignoreHiddenNodes: true])
            onSelect(hits.first { $0.node.name != nil && $0.node.opacity > 0.5 }?.node.name)
        }

        static func shape(_ p: Model3D.Part) -> SCNGeometry {
            func source(_ v: [Float], _ s: SCNGeometrySource.Semantic) -> SCNGeometrySource {
                let d = v.withUnsafeBufferPointer { Data(buffer: $0) }
                return SCNGeometrySource(data: d, semantic: s, vectorCount: v.count / 3, usesFloatComponents: true, componentsPerVector: 3,
                                         bytesPerComponent: 4, dataOffset: 0, dataStride: 12)
            }
            let count = p.points.count / 3
            let order = [UInt32](0..<UInt32(count))
            let element = SCNGeometryElement(indices: order, primitiveType: .triangles)
            let g = SCNGeometry(sources: [source(p.points, .vertex), source(p.normals, .normal)], elements: [element])
            let m = SCNMaterial()
            m.lightingModel = .blinn
            m.specular.contents = UIColor(white: 0.18, alpha: 1)
            m.shininess = 0.3
            m.isDoubleSided = true
            g.materials = [m]
            return g
        }
    }
}
