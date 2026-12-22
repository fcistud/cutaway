import Foundation
import GLTFKit2
import SceneKit
import UIKit

/// Loads the library's glTF models into SceneKit, sizes them to real dimensions and plays their animations.
/// Models without animations are loaded once and cloned; animated ones are built fresh for each copy, because a
/// cloned skeleton would still move the first copy's mesh.
final class ModelCache {
    static let shared = ModelCache()

    /// What a sized model is made of. `holder` stands on y = 0 at its centre, front facing +z; move and turn it.
    struct Built {
        let holder: SCNNode
        /// The node that carries the animations.
        let content: SCNNode
        /// Its real width, depth and height in metres, after sizing.
        let size: SIMD3<Double>
        /// Its skeleton, to be posed moment by moment; only if asked for (`posed`).
        var rig: Rig? = nil
    }

    private var assets: [String: GLTFAsset] = [:]
    private var prototypes: [String: SCNNode] = [:]
    private let lock = NSLock()

    private func asset(_ lib: LibraryItem) -> GLTFAsset? {
        lock.lock(); defer { lock.unlock() }
        if let a = assets[lib.id] { return a }
        guard let url = lib.url, let a = try? GLTFAsset(url: url, options: [:]) else { return nil }
        assets[lib.id] = a
        return a
    }

    /// The model's own nodes, with plain matte materials so it sits with the rest of the room.
    private func freshContent(_ lib: LibraryItem, players wantsPlayers: Bool) -> (SCNNode, [String: SCNAnimationPlayer])? {
        guard let asset = asset(lib) else { return nil }
        let source = GLTFSCNSceneSource(asset: asset)
        guard let scene = source.defaultScene else { return nil }
        let content = SCNNode()
        for child in scene.rootNode.childNodes { content.addChildNode(child) }
        content.enumerateHierarchy { node, _ in
            node.castsShadow = true
            for m in node.geometry?.materials ?? [] {
                m.lightingModel = .lambert
                m.isDoubleSided = false
            }
        }
        var players: [String: SCNAnimationPlayer] = [:]
        guard wantsPlayers else { return (content, players) }
        let byName = Dictionary(source.animations.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
        for (action, name) in lib.anims ?? [:] {
            guard let a = byName[name], let anim = a.animationPlayer.animation.copy() as? SCNAnimation else { continue }
            anim.usesSceneTimeBase = false
            anim.repeatCount = .greatestFiniteMagnitude
            anim.blendInDuration = 0.25
            anim.blendOutDuration = 0.25
            players[action] = SCNAnimationPlayer(animation: anim)
        }
        return (content, players)
    }

    /// A library model at a real size. Furniture stretches to exactly width × depth × height; animals, plants and
    /// lamps keep their shape and are scaled by height (by length for fish).
    /// - Parameter posed: true on a stage, where its skeleton is posed for each moment of a video; false to let
    ///   SceneKit play its animations.
    func build(_ lib: LibraryItem, width: Double, depth: Double, height: Double, posed: Bool = false) -> Built? {
        let content: SCNNode
        var players: [String: SCNAnimationPlayer] = [:]
        if lib.animated {
            guard let made = freshContent(lib, players: !posed) else { return nil }
            content = made.0
            players = made.1
        } else {
            lock.lock()
            let proto = prototypes[lib.id]
            lock.unlock()
            if let p = proto {
                content = p.clone()
            } else {
                guard let made = freshContent(lib, players: false) else { return nil }
                lock.lock(); prototypes[lib.id] = made.0; lock.unlock()
                content = made.0.clone()
            }
        }
        content.eulerAngles.y = Float((lib.yaw ?? 0) * .pi / 180)
        let pivot = SCNNode()
        pivot.addChildNode(content)
        let (lo, hi) = ModelCache.bounds(of: pivot)
        let native = hi - lo
        guard native.x > 1e-6, native.y > 1e-6, native.z > 1e-6 else { return nil }
        var s = SIMD3<Float>(repeating: 1)
        if lib.fit == .stretch {
            s = SIMD3<Float>(Float(width) / native.x, Float(height) / native.y, Float(depth) / native.z)
        } else {
            let k = height > 0 ? Float(height) / native.y : Float(max(depth, 0.01)) / native.z
            s = SIMD3<Float>(repeating: k)
        }
        pivot.simdScale = s
        let centre = SIMD3<Float>((lo.x + hi.x) / 2, lo.y, (lo.z + hi.z) / 2)
        pivot.simdPosition = -centre * s
        let holder = SCNNode()
        holder.addChildNode(pivot)
        for (key, p) in players {
            content.addAnimationPlayer(p, forKey: key)
            p.stop()
        }
        let real = SIMD3<Double>(Double(native.x * s.x), Double(native.z * s.z), Double(native.y * s.y))
        ModelShapes.remember(lib.id, SIMD3<Double>(Double(native.x), Double(native.z), Double(native.y)))
        if posed, let file = RigFile.of(lib) {
            let rig = Rig(file: file, content: content)
            rig.pose("stand", 0)
            return Built(holder: holder, content: content, size: real, rig: rig)
        }
        if lib.animated { ModelCache.play(content, "stand") }
        return Built(holder: holder, content: content, size: real)
    }

    /// Plays one of a creature's actions (stand, walk, run, act, jump, wave), fading from what it was doing.
    /// Plays one of a model's animations and stops the rest. Shots switch at once (`blend` 0), as their clock is the video's.
    static func play(_ content: SCNNode, _ action: String, blend: CGFloat = 0.25) {
        for key in content.animationKeys {
            guard let p = content.animationPlayer(forKey: key) else { continue }
            if key == action {
                if p.paused || p.speed == 0 { p.speed = 1 }
                p.play()
            } else if blend > 0 {
                p.stop(withBlendOutDuration: blend)
            } else {
                p.stop()
            }
        }
    }

    /// The corners of everything drawn under `node`, in its own space. Skinned meshes are measured as they stand at rest.
    static func bounds(of node: SCNNode) -> (SIMD3<Float>, SIMD3<Float>) {
        var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude), hi = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)
        node.enumerateHierarchy { child, _ in
            guard let g = child.geometry else { return }
            let (a, b) = g.boundingBox
            for x in [a.x, b.x] { for y in [a.y, b.y] { for z in [a.z, b.z] {
                let p = node.simdConvertPosition(SIMD3<Float>(x, y, z), from: child)
                lo = pointwiseMin(lo, p); hi = pointwiseMax(hi, p)
            } } }
        }
        if lo.x > hi.x { return (.zero, .zero) }
        return (lo, hi)
    }

    // MARK: pictures

    private var pictures: [String: UIImage] = [:]
    private let pictureQueue = DispatchQueue(label: "cutaway.pictures", qos: .userInitiated)
    private lazy var pictureDir: URL = {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        try? FileManager.default.removeItem(at: caches.appendingPathComponent("Thumbs-v1", isDirectory: true))
        let d = caches.appendingPathComponent("Stickers-v4", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    /// A model's picture cut out like a sticker, white edge and all, from in front and a little to one side.
    /// Creatures are caught mid-roar or mid-dance.
    func sticker(_ lib: LibraryItem, done: @escaping (UIImage?) -> Void) {
        lock.lock()
        let cached = pictures[lib.id]
        lock.unlock()
        if let c = cached { done(c); return }
        pictureQueue.async {
            let file = self.pictureDir.appendingPathComponent(lib.id + ".png")
            var image = (try? Data(contentsOf: file)).flatMap { UIImage(data: $0, scale: 3) }
            if image == nil, let made = self.render(lib), let cut = Sticker.edged(made, longest: 330, edge: 0.026, shadow: true), let cg = cut.cgImage {
                image = UIImage(cgImage: cg, scale: 3, orientation: .up)
                if let png = image?.pngData() { try? png.write(to: file) }
            }
            if let i = image { self.lock.lock(); self.pictures[lib.id] = i; self.lock.unlock() }
            DispatchQueue.main.async { done(image) }
        }
    }

    /// A big plain picture on a clear background.
    func plain(_ lib: LibraryItem) -> UIImage? { render(lib, side: 900) }

    private func render(_ lib: LibraryItem, side: CGFloat = 400) -> UIImage? {
        guard let device = MTLCreateSystemDefaultDevice() else { return nil }
        let w = lib.width > 0 ? lib.width : 1, d = lib.depth > 0 ? lib.depth : 1, h = lib.height > 0 ? lib.height : 1
        guard let built = build(lib, width: w, depth: d, height: lib.fit == .uniform && lib.height == 0 ? 0 : h, posed: true) else { return nil }
        if let rig = built.rig {
            let act = lib.category != "animals" && rig.file.clips["act"] != nil
            rig.pose(act ? "act" : "walk", act ? 0.45 : 0.35)
        }
        let scene = SCNScene()
        scene.background.contents = UIColor.clear
        scene.rootNode.addChildNode(built.holder)
        let size = built.size
        let ambient = SCNNode(); ambient.light = SCNLight(); ambient.light!.type = .ambient; ambient.light!.intensity = 700
        scene.rootNode.addChildNode(ambient)
        let sun = SCNNode(); sun.light = SCNLight(); sun.light!.type = .directional; sun.light!.intensity = 780
        sun.eulerAngles = SCNVector3(-0.9, 0.5, 0)
        scene.rootNode.addChildNode(sun)
        let cam = SCNNode(); cam.camera = SCNCamera()
        cam.camera!.usesOrthographicProjection = true
        let r = Float(max(size.x, size.y, size.z))
        cam.camera!.orthographicScale = Double(r) * 0.68
        cam.camera!.zNear = 0.01; cam.camera!.zFar = 200
        let target = SIMD3<Float>(0, Float(size.z) * 0.48, 0)
        let dir = simd_normalize(lib.isCreature ? SIMD3<Float>(0.62, 0.3, 1) : SIMD3<Float>(0.55, 0.5, 1))
        cam.simdPosition = target + dir * r * 4
        cam.simdLook(at: target, up: SIMD3<Float>(0, 1, 0), localFront: SIMD3<Float>(0, 0, -1))
        scene.rootNode.addChildNode(cam)
        let renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = scene
        renderer.pointOfView = cam
        renderer.autoenablesDefaultLighting = false
        return renderer.snapshot(atTime: 0, with: CGSize(width: side, height: side), antialiasingMode: .multisampling4X)
    }
}

/// Things drawn from simple shapes rather than a model: a TV is a rectangle of glass, whatever its size.
enum ShapeModels {
    static func tv(width: Double, depth: Double, height: Double) -> SCNNode {
        let holder = SCNNode()
        let black = SCNMaterial(); black.lightingModel = .blinn; black.diffuse.contents = UIColor(white: 0.07, alpha: 1)
        black.specular.contents = UIColor(white: 0.35, alpha: 1)
        let grey = SCNMaterial(); grey.lightingModel = .lambert; grey.diffuse.contents = UIColor(white: 0.25, alpha: 1)
        // the screen is 16:9; whatever height is left goes to the stand
        let screenH = min(height, width * 9 / 16)
        let standH = max(0, height - screenH)
        let panel = SCNBox(width: CGFloat(width), height: CGFloat(screenH), length: CGFloat(min(0.05, depth)), chamferRadius: 0.006)
        panel.materials = [black]
        let p = SCNNode(geometry: panel)
        p.position = SCNVector3(0, Float(standH + screenH / 2), 0)
        holder.addChildNode(p)
        if standH > 0.01 {
            let neck = SCNBox(width: CGFloat(width * 0.12), height: CGFloat(standH), length: 0.04, chamferRadius: 0.004)
            neck.materials = [grey]
            let n = SCNNode(geometry: neck); n.position = SCNVector3(0, Float(standH / 2), 0)
            holder.addChildNode(n)
            let foot = SCNBox(width: CGFloat(width * 0.35), height: 0.015, length: CGFloat(max(0.12, depth)), chamferRadius: 0.004)
            foot.materials = [grey]
            let f = SCNNode(geometry: foot); f.position = SCNVector3(0, 0.0075, 0)
            holder.addChildNode(f)
        }
        holder.enumerateHierarchy { n, _ in n.castsShadow = true }
        return holder
    }
}
