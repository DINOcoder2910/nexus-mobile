import SwiftUI
import SceneKit
import NexusCore

/// A 3D model made of parts, turned with a finger: the iPad and iPhone half of the laptop's ModelView (nexus
/// desktop/src/parts/ModelView): a part picked by a tap, taken apart, hidden, its joints moved. It only shows: what a part is, costs
/// or needs is the screen's beside it. Files opens one with ModelPage; the Workshop's page can use it as it is. It draws only when
/// something changes, so a model at rest costs nothing (`turning` is the one that isn't at rest).
struct ModelView: UIViewRepresentable {
    /// where it is looked at from
    enum Side: String, CaseIterable, Hashable {
        case whole = "Whole", front = "Front", side = "Side", top = "Top"

        /// the way from the middle to the eye, one long
        var eye: SIMD3<Float> {
            switch self {
            case .whole: SIMD3(0.5698, 0.4103, 0.7122) // (1, 0.72, 1.25)
            case .front: SIMD3(0, 0, 1)
            case .side: SIMD3(1, 0, 0)
            case .top: SIMD3(0, 1, 0)
            }
        }
    }

    /// a word that stays beside a part however the model is turned, with a line to it
    struct Tag: Equatable {
        var part: String
        var name: String
        /// what it waits for, quieter after the name
        var words = ""
    }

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
    var faint: Double = 0.2
    /// a colour per part instead of its own (what is ready, what is missing)
    var tints: [String: UIColor] = [:]
    var joints: [ModelJoint] = []
    var values: [String: Double] = [:]
    /// how far a cut goes in from the right, 0 to 1; nil: not cut
    var cut: Double?
    /// looked at from this side; a new `recentre` looks from it again
    var side = Side.whole
    var recentre = 0
    var tag: Tag?
    /// turns slowly by itself and takes no finger (a picture on a front page). Give it only while it is in sight.
    var turning = false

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
        v.delegate = context.coordinator
        v.changed = { [weak s = context.coordinator] in s?.aim(); s?.placeTag() }
        return v
    }

    func updateUIView(_ v: SCNView, context: Context) {
        let s = context.coordinator
        s.onSelect = onSelect
        // what it stands on may be dark in the light theme (`modelGround`): its word and its green go by that, not by the window
        let look: UIUserInterfaceStyle = context.environment.colorScheme == .dark ? .dark : .light
        if v.overrideUserInterfaceStyle != look { v.overrideUserInterfaceStyle = look }
        s.look = look
        s.pose(explode: explode, joints: joints, values: values)
        s.paint(selected: selected, hidden: hidden, focus: focus, tints: tints, faint: faint)
        s.slice(cut)
        if s.centred != recentre || s.side != side { s.centred = recentre; s.side = side; s.aim() }
        s.turn(turning)
        s.say(tag)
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

    @MainActor final class Stage: NSObject, SCNSceneRendererDelegate {
        var onSelect: (String?) -> Void = { _ in }
        var centred = 0
        var side = Side.whole
        var look = UIUserInterfaceStyle.unspecified
        private var tag: Tag?
        private var flag: TagView?
        private let table = SCNNode()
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
            for p in m.parts {
                let n = SCNNode(geometry: Stage.shape(p))
                n.name = p.name
                nodes[p.name] = n
                world.addChildNode(n)
            }
            let lo = m.low, hi = m.high
            let low = SIMD3<Float>(lo[0], lo[1], lo[2]), high = SIMD3<Float>(hi[0], hi[1], hi[2])
            middle = (low + high) / 2
            // what it turns on when it turns by itself: round its own middle
            table.position = SCNVector3(middle.x, 0, -middle.y)
            world.position = SCNVector3(-middle.x, 0, middle.y)
            table.addChildNode(world)
            scene.rootNode.addChildNode(table)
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

        /// the whole of it, from the side asked for
        func aim() {
            guard let v = view else { return }
            let at = SCNVector3(middle.x, middle.z, -middle.y)
            let half = Float(16) * .pi / 180
            var wide: Float = 1
            if v.bounds.height > 0 { wide = Float(v.bounds.width / v.bounds.height) }
            wide = min(1, max(0.4, wide))
            let far: Float = radius * 1.12 / sinf(half) / wide
            let eye = side.eye * far
            camera.position = SCNVector3(at.x + eye.x, at.y + eye.y, at.z + eye.z)
            // straight down, the front is at the foot of the picture
            let up = side == .top ? SCNVector3(0, 0, -1) : SCNVector3(0, 1, 0)
            camera.look(at: at, up: up, localFront: SCNVector3(0, 0, -1))
            v.pointOfView = camera
            v.defaultCameraController.pointOfView = camera
            v.defaultCameraController.target = at
        }

        func turn(_ on: Bool) {
            guard let v = view, on != (table.action(forKey: "turn") != nil) else { return }
            v.allowsCameraControl = !on
            v.isUserInteractionEnabled = !on
            v.preferredFramesPerSecond = on ? 30 : 0
            if on {
                table.runAction(.repeatForever(.rotateBy(x: 0, y: 2 * .pi, z: 0, duration: 36)), forKey: "turn")
            } else {
                table.removeAction(forKey: "turn")
            }
        }

        // MARK: the word beside a part

        func say(_ t: Tag?) {
            guard t != tag, let v = view else { placeTag(); return }
            tag = t
            v.accessibilityValue = t.map { $0.words.isEmpty ? $0.name : "\($0.name), \($0.words)" }
            guard let t else { flag?.removeFromSuperview(); flag = nil; return }
            let f = flag ?? TagView(frame: v.bounds)
            if flag == nil { v.addSubview(f); flag = f }
            f.say(t)
            placeTag()
        }

        func placeTag() {
            guard let v = view, let f = flag, let tag, let n = nodes[tag.part], let p = model?.parts.first(where: { $0.name == tag.part }) else { flag?.isHidden = true; return }
            let mid = p.middle
            let at = v.projectPoint(n.convertPosition(SCNVector3(mid[0], mid[1], mid[2]), to: nil))
            let spot = CGPoint(x: CGFloat(at.x), y: CGFloat(at.y))
            f.isHidden = !(at.z > 0 && at.z < 1 && v.bounds.contains(spot))
            f.frame = v.bounds
            f.point(at: spot)
        }

        /// each picture drawn: he may be turning it, so the word follows
        nonisolated func renderer(_ renderer: any SCNSceneRenderer, didRenderScene scene: SCNScene, atTime time: TimeInterval) {
            DispatchQueue.main.async { [weak self] in self?.placeTag() }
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

        func paint(selected: Set<String>, hidden: Set<String>, focus: Set<String>?, tints: [String: UIColor], faint: Double = 0.2) {
            guard let model else { return }
            let green = Kit.ui.accent.resolvedColor(with: UITraitCollection(userInterfaceStyle: look))
            for p in model.parts {
                guard let n = nodes[p.name], let mat = n.geometry?.firstMaterial else { continue }
                let on = selected.contains(p.name)
                n.isHidden = hidden.contains(p.name) && !on
                let own = p.color.map { UIColor(red: CGFloat($0[0]), green: CGFloat($0[1]), blue: CGFloat($0[2]), alpha: 1) }
                let plain = UIColor(red: 0.73, green: 0.75, blue: 0.79, alpha: 1)
                let fill: UIColor = tints[p.name] ?? own ?? plain
                mat.diffuse.contents = on ? green : fill
                mat.emission.contents = on ? green.withAlphaComponent(0.25) : UIColor.black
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

/// The word and its line, over the model. It takes no touches, and says nothing to VoiceOver: the part's card is on the page.
private final class TagView: UIView {
    private let pill = UIView()
    private let words = UILabel()
    private let line = CAShapeLayer()
    private let dot = CAShapeLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        line.fillColor = nil
        line.lineWidth = 1.5
        layer.addSublayer(line)
        layer.addSublayer(dot)
        pill.layer.cornerRadius = 8
        pill.layer.cornerCurve = .continuous
        addSubview(pill)
        pill.addSubview(words)
    }

    required init?(coder: NSCoder) { fatalError("made in code") }

    func say(_ t: ModelView.Tag) {
        let s = NSMutableAttributedString(string: t.name, attributes: [.font: UIFont.preferredFont(forTextStyle: .subheadline), .foregroundColor: Kit.ui.ink])
        if !t.words.isEmpty {
            s.append(NSAttributedString(string: "  " + t.words, attributes: [.font: UIFont.preferredFont(forTextStyle: .footnote), .foregroundColor: Kit.ui.muted]))
        }
        words.attributedText = s
    }

    /// to the part's left where there is room, else to its right, a little above it
    func point(at p: CGPoint) {
        pill.backgroundColor = Kit.ui.hover
        let most = max(80, bounds.width * 0.6)
        let fit = words.sizeThatFits(CGSize(width: most, height: 40))
        let size = CGSize(width: min(most, ceil(fit.width)) + 20, height: ceil(fit.height) + 14)
        let away = min(90, bounds.width * 0.14)
        let left = p.x - away - size.width >= 8
        let x = left ? p.x - away - size.width : max(8, min(p.x + away, bounds.width - size.width - 8))
        let y = max(8, min(p.y - 46 - size.height / 2, bounds.height - size.height - 8))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        pill.frame = CGRect(x: x, y: y, width: size.width, height: size.height)
        words.frame = pill.bounds.insetBy(dx: 10, dy: 7)
        let path = UIBezierPath()
        path.move(to: CGPoint(x: left ? pill.frame.maxX : pill.frame.minX, y: pill.frame.midY))
        path.addLine(to: p)
        line.path = path.cgPath
        dot.path = UIBezierPath(ovalIn: CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8)).cgPath
        let ink = Kit.ui.ink.resolvedColor(with: traitCollection).cgColor
        line.strokeColor = ink
        dot.fillColor = ink
        CATransaction.commit()
    }
}
