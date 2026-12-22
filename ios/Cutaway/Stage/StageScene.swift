import SceneKit
import UIKit

/// Builds whatever a model id names: a library model, a product from a shop, a photo you cut out, or a taped-out size.
enum StageModels {
    struct Built {
        let holder: SCNNode
        let content: SCNNode
        let rig: Rig?
        /// Width, length and height for each metre of size.
        let shape: SIMD3<Float>
        /// How high up it turns about when it tips over: its middle, or its feet for something standing on a base.
        var hinge: Float = 0.5
    }

    static func name(_ model: String) -> String {
        if let lib = Library.item(model) { return lib.name }
        if let p = Products.shared.all.first(where: { $0.itemModelID == model }) { return p.name }
        if let c = Cutouts.shared.cutout(model) { return c.name }
        if let t = TapedSize(model: model) { return t.label }
        return "Thing"
    }

    /// Its proportions, without building it.
    static func shape(_ model: String) -> SIMD3<Float> {
        if let lib = Library.item(model) { return StageActor.shape(of: lib) }
        if let p = Products.shared.all.first(where: { $0.itemModelID == model }), p.height > 0 {
            return SIMD3<Float>(Float(p.width / p.height), Float(p.depth / p.height), 1)
        }
        if let c = Cutouts.shared.cutout(model) { return c.shape }
        if let t = TapedSize(model: model) { return SIMD3<Float>(Float(t.width / t.height), Float(t.depth / t.height), 1) }
        return SIMD3<Float>(0.6, 0.6, 1)
    }

    /// The size it comes in, in metres of height (length for fish).
    static func usualSize(_ model: String) -> Float {
        if let lib = Library.item(model) { return Float(lib.height > 0 ? lib.height : lib.depth) }
        if let p = Products.shared.all.first(where: { $0.itemModelID == model }) { return Float(p.height) }
        if let c = Cutouts.shared.cutout(model) { return c.height }
        if let t = TapedSize(model: model) { return Float(t.height) }
        return 1
    }

    static func usualLift(_ model: String) -> Float {
        if let lib = Library.item(model) { return Float(lib.floats ?? 0) }
        return Cutouts.shared.cutout(model)?.style == .balloon ? 0.35 : 0
    }

    /// Built one metre high (long, for fish), so any size is only a scale.
    static func build(_ model: String) -> Built? {
        if let lib = Library.item(model) {
            let fish = lib.height == 0
            let k = lib.height > 0 ? 1 / lib.height : 1
            guard let b = ModelCache.shared.build(lib, width: lib.width * k, depth: fish ? 1 : lib.depth * k, height: fish ? 0 : 1, posed: true) else { return nil }
            return Built(holder: b.holder, content: b.content, rig: b.rig, shape: SIMD3<Float>(Float(b.size.x), Float(b.size.y), Float(b.size.z)))
        }
        if let p = Products.shared.all.first(where: { $0.itemModelID == model }) {
            guard let n = ProductModels.node(p, width: p.width, depth: p.depth, height: p.height) else { return nil }
            return Built(holder: shrunk(n, by: p.height), content: n, rig: nil, shape: shape(model))
        }
        if let c = Cutouts.shared.cutout(model), let n = CutoutModels.node(c) {
            return Built(holder: n, content: n, rig: nil, shape: c.shape, hinge: c.style == .balloon ? 0.5 : 0)
        }
        if let t = TapedSize(model: model) {
            let n = TapeModels.node(t)
            return Built(holder: shrunk(n, by: t.height), content: n, rig: nil, shape: shape(model), hinge: 0)
        }
        return nil
    }

    /// Something built at its real size, in a holder that makes it one metre high.
    private static func shrunk(_ n: SCNNode, by height: Double) -> SCNNode {
        let holder = SCNNode()
        holder.addChildNode(n)
        holder.simdScale = SIMD3<Float>(repeating: 1 / Float(max(0.01, height)))
        return holder
    }
}

/// The 3D side of the stage, wherever it is: over the live camera, over a video you're editing, or in the finished
/// clip. Holds the things you put in, light from what the phone measured, real surfaces that hide what's behind them,
/// and floors that catch shadows.
class StageScene {
    struct Prop {
        let wrapper: SCNNode      // where it stands and which way it faces
        let hinge: SCNNode        // tips it
        let scale: SCNNode        // sizes and stretches it
        let built: StageModels.Built
        let contact: SCNNode      // the soft dark patch under it
        var model: String
    }

    let scene = SCNScene()
    private(set) var props: [UUID: Prop] = [:]
    let effects = EffectsLayer()
    /// The thing with tape round it.
    var selected: UUID?

    var floorY: Float = 0 { didSet { if floorY != oldValue { moveFloor() } } }
    private let sun = SCNNode()
    private let ambient = SCNNode()
    private let floor = SCNNode()
    private let corners = TapeCorners()
    private var shelves: [SCNNode] = []
    private let world = SCNNode()
    /// Everything that's been put in.
    private let crowd = SCNNode()
    /// Out of sight, while the camera finds its place.
    var away = false { didSet { crowd.isHidden = away; effects.node.isHidden = away } }

    init() {
        scene.background.contents = nil
        scene.rootNode.addChildNode(world)
        scene.rootNode.addChildNode(crowd)

        // the floor shows shadows and nothing else
        floor.geometry = StageScene.shadowCatcher(30, 30)
        floor.eulerAngles.x = -.pi / 2
        floor.castsShadow = false
        scene.rootNode.addChildNode(floor)

        let lamp = SCNLight()
        lamp.type = .directional
        lamp.castsShadow = true
        lamp.shadowMode = .deferred
        lamp.shadowColor = UIColor(white: 0, alpha: 0.42)
        lamp.shadowRadius = 8
        lamp.shadowSampleCount = 12
        lamp.shadowMapSize = CGSize(width: 2048, height: 2048)
        lamp.automaticallyAdjustsShadowProjection = true
        sun.light = lamp
        scene.rootNode.addChildNode(sun)
        face(SIMD2<Float>(0, -1))
        ambient.light = SCNLight()
        ambient.light!.type = .ambient
        scene.rootNode.addChildNode(ambient)
        light(lumens: 1000, kelvin: 6500)

        corners.isHidden = true
        crowd.addChildNode(corners)
        scene.rootNode.addChildNode(effects.node)
        moveFloor()
    }

    private static func shadowCatcher(_ w: CGFloat, _ d: CGFloat) -> SCNPlane {
        let plane = SCNPlane(width: w, height: d)
        let m = SCNMaterial()
        m.lightingModel = .shadowOnly
        m.writesToDepthBuffer = false
        plane.materials = [m]
        return plane
    }

    private func moveFloor() {
        floor.position.y = floorY + 0.002
        effects.floorY = floorY
    }

    // MARK: the real room

    /// Real surfaces, drawn first and into depth only, so they hide what's behind them.
    /// A scanned floor is a little uneven and would cut feet off, so scans are sunk by a few centimetres.
    func setOccluder(_ g: SCNGeometry?, sunk: Float = 0) {
        world.childNodes.forEach { $0.removeFromParentNode() }
        guard let g = g else { return }
        g.materials = [StageScene.invisible()]
        let n = SCNNode(geometry: g)
        n.renderingOrder = -10
        n.castsShadow = false
        n.position.y = -sunk
        world.addChildNode(n)
    }

    static func invisible() -> SCNMaterial {
        let m = SCNMaterial()
        m.colorBufferWriteMask = []
        m.writesToDepthBuffer = true
        m.isDoubleSided = true
        return m
    }

    /// Tables and shelves that things can stand on: each catches shadows too.
    func setShelves(_ list: [StageShelf]) {
        while shelves.count > list.count { shelves.removeLast().removeFromParentNode() }
        while shelves.count < list.count {
            let n = SCNNode()
            n.castsShadow = false
            scene.rootNode.addChildNode(n)
            shelves.append(n)
        }
        for (n, s) in zip(shelves, list) {
            if let p = n.geometry as? SCNPlane, abs(Float(p.width) - s.width) < 0.05, abs(Float(p.height) - s.depth) < 0.05 {} else {
                n.geometry = StageScene.shadowCatcher(CGFloat(s.width), CGFloat(s.depth))
            }
            n.simdPosition = SIMD3<Float>(s.centre.x, s.centre.y + 0.002, s.centre.z)
            n.simdOrientation = StageScene.flat(yaw: s.yaw)
        }
    }

    /// Phones measure how bright a room is, not where its light comes from. So things are lit from over the shoulder
    /// of whoever films, which lights the side you see and lets shadows fall away from you.
    func face(_ direction: SIMD2<Float>) {
        guard simd_length(direction) > 1e-3 else { return }
        let fwd = simd_normalize(direction)
        let turn = Float.pi / 6, down = Float(55) * .pi / 180
        let side = SIMD2<Float>(fwd.x * cos(turn) - fwd.y * sin(turn), fwd.x * sin(turn) + fwd.y * cos(turn))
        let dir = simd_normalize(SIMD3<Float>(side.x * cos(down), -sin(down), side.y * cos(down)))
        sun.simdOrientation = simd_quatf(from: SIMD3<Float>(0, 0, -1), to: dir)
    }

    func light(lumens: Float, kelvin: Float) {
        let l = max(200, min(2500, lumens))
        sun.light?.intensity = CGFloat(l * 0.9)
        ambient.light?.intensity = CGFloat(l * 0.6)
        sun.light?.temperature = CGFloat(kelvin)
        ambient.light?.temperature = CGFloat(kelvin)
    }

    // MARK: things

    /// Puts a thing in, or changes which model it is. Returns its proportions, or nil if there's no such model.
    @discardableResult
    func add(_ id: UUID, model: String) -> SIMD3<Float>? {
        if let p = props[id], p.model == model { return p.built.shape }
        remove(id)
        guard let built = StageModels.build(model) else { return nil }
        let wrapper = SCNNode(), hinge = SCNNode(), scale = SCNNode()
        scale.addChildNode(built.holder)
        hinge.addChildNode(scale)
        wrapper.addChildNode(hinge)
        crowd.addChildNode(wrapper)
        let contact = SCNNode(geometry: StageScene.contactPlane)
        contact.eulerAngles.x = -.pi / 2
        contact.castsShadow = false
        contact.renderingOrder = -1
        contact.isHidden = model.hasPrefix("tape:")
        crowd.addChildNode(contact)
        props[id] = Prop(wrapper: wrapper, hinge: hinge, scale: scale, built: built, contact: contact, model: model)
        return built.shape
    }

    func remove(_ id: UUID) {
        guard let p = props.removeValue(forKey: id) else { return }
        p.wrapper.removeFromParentNode()
        p.contact.removeFromParentNode()
    }

    /// A soft dark patch, darkest in the middle: what tells the eye a thing is touching the floor.
    private static let contactPlane: SCNPlane = {
        let side = 128
        let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { ctx in
            let colours = [UIColor(white: 0, alpha: 0.62).cgColor, UIColor(white: 0, alpha: 0.30).cgColor, UIColor(white: 0, alpha: 0).cgColor] as CFArray
            guard let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colours, locations: [0, 0.5, 1]) else { return }
            let c = CGPoint(x: side / 2, y: side / 2)
            ctx.cgContext.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: CGFloat(side) / 2, options: [])
        }
        let plane = SCNPlane(width: 1, height: 1)
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = image
        m.blendMode = .alpha
        m.writesToDepthBuffer = false
        plane.materials = [m]
        return plane
    }()

    /// Stands a thing as `pose` has it.
    func show(_ id: UUID, _ pose: Pose) {
        guard let p = props[id] else { return }
        let there = pose.size > 0.0005
        p.wrapper.isHidden = !there
        p.contact.isHidden = !there || p.model.hasPrefix("tape:")
        guard there else { if id == selected { corners.isHidden = true }; return }
        let h = pose.size * p.built.shape.z
        p.wrapper.simdPosition = SIMD3<Float>(pose.at.x, floorY + pose.at.y, pose.at.z)
        p.wrapper.eulerAngles.y = pose.yaw
        let pivot = h * p.built.hinge
        p.hinge.simdPosition = SIMD3<Float>(0, pivot, 0)
        p.hinge.eulerAngles.x = pose.tilt
        p.scale.simdPosition = SIMD3<Float>(0, -pivot, 0)
        let wide = 1 / max(0.3, pose.stretch).squareRoot()
        p.scale.simdScale = SIMD3<Float>(pose.size * wide, pose.size * pose.stretch, pose.size * wide)
        p.built.rig?.pose(pose.clip, pose.clipTime, from: pose.from, at: pose.fromTime, mix: pose.mix)
        // fades as it leaves the floor
        let near = max(0, min(1, 1 - (pose.at.y - pose.base) / max(0.25, h * 0.9)))
        p.contact.opacity = CGFloat(0.85 * near)
        p.contact.simdPosition = SIMD3<Float>(pose.at.x, floorY + pose.base + 0.004, pose.at.z)
        p.contact.simdOrientation = StageScene.flat(yaw: pose.yaw)
        let shape = p.built.shape * pose.size
        p.contact.simdScale = SIMD3<Float>(max(0.05, shape.x * 1.25), max(0.05, shape.y * 1.15), 1)
        if id == selected {
            corners.isHidden = false
            corners.simdPosition = SIMD3<Float>(pose.at.x, floorY + pose.base + 0.005, pose.at.z)
            corners.eulerAngles.y = pose.yaw
            // round the feet of a long animal, not its nose and tail; round all of a sofa
            let animal = p.built.rig != nil && shape.y > shape.x * 1.4
            corners.lay(width: shape.x, length: animal ? min(shape.y, max(shape.x * 1.5, shape.z * 0.9)) : shape.y)
        }
    }

    func hideCorners() { corners.isHidden = true }

    /// A cross of tape on the floor where something has been told to go, gone a moment later.
    func mark(_ p: SIMD3<Float>) {
        let n = SCNNode()
        for turn in [Float.pi / 4, -Float.pi / 4] {
            let strip = SCNPlane(width: 0.26, height: 0.045)
            let m = SCNMaterial(); m.lightingModel = .constant; m.diffuse.contents = Theme.uiTape; m.isDoubleSided = true
            strip.materials = [m]
            let s = SCNNode(geometry: strip)
            s.castsShadow = false
            s.simdOrientation = StageScene.flat(yaw: turn)
            s.position.y = turn > 0 ? 0.006 : 0.007
            n.addChildNode(s)
        }
        n.simdPosition = p
        scene.rootNode.addChildNode(n)
        n.runAction(.sequence([.wait(duration: 0.9), .fadeOut(duration: 0.3), .removeFromParentNode()]))
    }

    /// Lying flat on the floor, turned by `yaw`.
    static func flat(yaw: Float) -> simd_quatf {
        simd_quatf(angle: yaw, axis: SIMD3<Float>(0, 1, 0)) * simd_quatf(angle: -.pi / 2, axis: SIMD3<Float>(1, 0, 0))
    }

    /// Which thing is under a point of the view, if any: the nearest one drawn there, or one whose middle is close.
    func thing(at p: CGPoint, in view: SCNView, reach: CGFloat = 34) -> UUID? {
        for hit in view.hitTest(p, options: [.searchMode: SCNHitTestSearchMode.all.rawValue]) {
            var n: SCNNode? = hit.node
            while let node = n {
                if let found = props.first(where: { $0.value.wrapper === node }) { return found.key }
                n = node.parent
            }
        }
        // small or thin things are hard to hit exactly
        var best: (UUID, CGFloat)?
        for (id, prop) in props {
            let mid = prop.wrapper.simdConvertPosition(SIMD3<Float>(0, prop.scale.simdScale.y * prop.built.shape.z * 0.5, 0), to: nil)
            let q = view.projectPoint(SCNVector3(mid.x, mid.y, mid.z))
            guard q.z > 0, q.z < 1 else { continue }
            let d = hypot(CGFloat(q.x) - p.x, CGFloat(q.y) - p.y)
            if d < reach, d < (best?.1 ?? .greatestFiniteMagnitude) { best = (id, d) }
        }
        return best?.0
    }
}

/// A flat surface off the floor that the camera found: a table, a bed, a shelf.
struct StageShelf: Codable, Hashable {
    var centre: SIMD3<Float>
    var width: Float
    var depth: Float
    var yaw: Float

    /// Whether a spot is on it.
    func holds(_ p: SIMD2<Float>, margin: Float = 0) -> Bool {
        let dx = p.x - centre.x, dz = p.y - centre.z, c = cos(yaw), s = sin(yaw)
        let u = dx * c - dz * s, v = dx * s + dz * c
        return abs(u) <= width / 2 - margin && abs(v) <= depth / 2 - margin
    }
}

/// A line from the camera through a point of the picture.
struct StageRay {
    var origin: SIMD3<Float>
    var direction: SIMD3<Float>

    /// Where it comes down to a height.
    func meets(y: Float) -> SIMD3<Float>? {
        guard abs(direction.y) > 1e-5 else { return nil }
        let s = (y - origin.y) / direction.y
        return s > 0 && s < 60 ? origin + direction * s : nil
    }

    /// The first surface it comes down on: a table top it passes through on the way, or the floor.
    /// Gives the spot, and how high above the floor it is.
    func lands(floorY: Float, shelves: [StageShelf]) -> (SIMD3<Float>, Float)? {
        for s in shelves.sorted(by: { $0.centre.y > $1.centre.y }) where s.centre.y < origin.y {
            if let p = meets(y: s.centre.y), s.holds(SIMD2<Float>(p.x, p.z)) { return (p, s.centre.y - floorY) }
        }
        return meets(y: floorY).map { ($0, 0) }
    }
}
