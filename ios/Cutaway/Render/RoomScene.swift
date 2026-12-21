import SceneKit
import UIKit
import simd

/// Builds the 3D cutaway of a room in SceneKit. Coordinates: x right, y up, z = plan y (as ARKit).
/// The same geometry rules as the website and the Blender export (see Geometry).
enum RoomScene {
    struct WallFade {
        let node: SCNNode
        let centre: SIMD3<Float>
        let normal: SIMD3<Float>
    }

    final class Built {
        let scene: SCNScene
        let camera: SCNNode
        /// The middle of the room's box, a little above the floor: what the camera turns around.
        let target: SIMD3<Float>
        let radius: Float
        /// The room's outline at floor and ceiling height, for framing.
        let corners: [SIMD3<Float>]
        /// Where the camera looks after `place`: the target, or the point that centres the room on screen.
        var lookAt: SIMD3<Float>
        var walls: [WallFade]
        var outside: [Bool]
        init(scene: SCNScene, camera: SCNNode, target: SIMD3<Float>, radius: Float, corners: [SIMD3<Float>], walls: [WallFade]) {
            self.scene = scene; self.camera = camera; self.target = target; self.radius = radius
            self.corners = corners; self.lookAt = target
            self.walls = walls; self.outside = Array(repeating: false, count: walls.count)
        }
    }

    static let colours: [String: UIColor] = [
        "wall": rgb(238, 234, 226), "floor": rgb(217, 196, 162), "door": rgb(160, 118, 84), "glass": rgb(190, 220, 235),
        "storage": rgb(196, 172, 140), "fridge": rgb(226, 230, 232), "stove": rgb(90, 92, 96), "bed": rgb(150, 170, 200),
        "sink": rgb(214, 220, 224), "washer": rgb(226, 230, 232), "toilet": rgb(240, 240, 238), "bathtub": rgb(240, 240, 238),
        "oven": rgb(90, 92, 96), "dishwasher": rgb(200, 204, 208), "table": rgb(176, 132, 92), "sofa": rgb(120, 140, 160),
        "chair": rgb(170, 120, 90), "fireplace": rgb(150, 110, 100), "tv": rgb(44, 44, 48), "stairs": rgb(180, 160, 130),
        "box": rgb(180, 180, 186), "rug": rgb(176, 120, 96), "planned": Theme.uiTape,
    ]

    static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> UIColor { UIColor(red: r / 255, green: g / 255, blue: b / 255, alpha: 1) }

    static func material(_ key: String, transparency: CGFloat = 1) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .lambert
        m.diffuse.contents = colours[key] ?? colours["box"]
        m.transparency = transparency
        m.isDoubleSided = false
        return m
    }

    /// A box from 8 corners (bottom ring, then top ring), with flat faces. Walls and corner posts are not always rectangular.
    static func hexahedron(_ c: [SIMD3<Float>], material: SCNMaterial) -> SCNGeometry {
        let faces = [[0, 3, 2, 1], [4, 5, 6, 7], [0, 1, 5, 4], [1, 2, 6, 5], [2, 3, 7, 6], [3, 0, 4, 7]]
        let centre = c.reduce(SIMD3<Float>(repeating: 0), +) / 8
        var verts: [SCNVector3] = [], normals: [SCNVector3] = [], idx: [Int32] = []
        for f in faces {
            var q = f.map { c[$0] }
            var n = simd_cross(q[1] - q[0], q[2] - q[0])
            let mid = (q[0] + q[1] + q[2] + q[3]) / 4
            if simd_dot(n, mid - centre) < 0 { q = [q[0], q[3], q[2], q[1]]; n = -n }
            let nn = simd_length(n) > 1e-9 ? simd_normalize(n) : SIMD3<Float>(0, 1, 0)
            let base = Int32(verts.count)
            for p in q { verts.append(SCNVector3(p.x, p.y, p.z)); normals.append(SCNVector3(nn.x, nn.y, nn.z)) }
            idx += [base, base + 1, base + 2, base, base + 2, base + 3]
        }
        let g = SCNGeometry(sources: [SCNGeometrySource(vertices: verts), SCNGeometrySource(normals: normals)],
                            elements: [SCNGeometryElement(indices: idx, primitiveType: .triangles)])
        g.materials = [material]
        return g
    }

    static func build(_ room: Room, selected: UUID? = nil) -> Built {
        let scene = SCNScene()
        scene.background.contents = Theme.uiStageLight
        let root = scene.rootNode
        let H = Float(room.height > 0 ? room.height : 2.5)
        let centre = room.centre
        let P = { (p: Pt, z: Double) -> SIMD3<Float> in SIMD3<Float>(Float(p.x), Float(z), Float(p.y)) }

        // floor slab: drawn in the shape's own plane, then laid flat so plan y becomes world z
        if room.floor.count >= 3 {
            let path = UIBezierPath()
            path.move(to: CGPoint(x: room.floor[0].x, y: -room.floor[0].y))
            for p in room.floor.dropFirst() { path.addLine(to: CGPoint(x: p.x, y: -p.y)) }
            path.close()
            path.flatness = 0.001
            let shape = SCNShape(path: path, extrusionDepth: 0.05)
            shape.materials = [material("floor")]
            let floor = SCNNode(geometry: shape)
            floor.eulerAngles.x = -.pi / 2
            floor.position.y = -0.025
            root.addChildNode(floor)
        }

        // walls, each in its own node so it can fade when it stands between you and the room
        let posts = Geometry.cornerPosts(room)
        var fades: [WallFade] = []
        let T = Geometry.wallThickness
        for (i, w) in room.walls.enumerated() {
            let (d, n, L) = Geometry.frame(of: w, in: room)
            let node = SCNNode()
            let wallMat = material("wall")
            func at(_ u: Double, _ t: Double) -> Pt { w.a + d * u + n * t }
            func slab(_ u0: Double, _ u1: Double, _ z0: Double, _ z1: Double, _ t0: Double, _ t1: Double) -> [SIMD3<Float>] {
                [z0, z1].flatMap { z in [(u0, t0), (u1, t0), (u1, t1), (u0, t1)].map { P(at($0.0, $0.1), z) } }
            }
            let mine = room.openings(onWall: i)
            for piece in Geometry.wallPieces(w, mine) {
                node.addChildNode(SCNNode(geometry: hexahedron(slab(piece.u0, piece.u1, piece.z0, piece.z1, 0, T), material: wallMat)))
            }
            for post in posts where post.wall == i {
                let corners = [0, post.h].flatMap { z in
                    [(0.0, 0.0), (T, 0.0), (T, T), (0.0, T)].map { P(post.c + post.n1 * $0.0 + post.n2 * $0.1, z) }
                }
                node.addChildNode(SCNNode(geometry: hexahedron(corners, material: wallMat)))
            }
            for o in mine {
                let u0 = o.offset - o.width / 2, u1 = o.offset + o.width / 2, c = T / 2
                if o.kind == .door {
                    node.addChildNode(SCNNode(geometry: hexahedron(slab(u0 + 0.01, u1 - 0.01, o.bottom, o.bottom + o.height - 0.01, c - 0.02, c + 0.02), material: material("door"))))
                } else if o.kind == .window {
                    node.addChildNode(SCNNode(geometry: hexahedron(slab(u0, u1, o.bottom, o.bottom + o.height, c - 0.006, c + 0.006), material: material("glass", transparency: 0.45))))
                }
            }
            root.addChildNode(node)
            let mid = at(L / 2, 0)
            fades.append(WallFade(node: node, centre: SIMD3<Float>(Float(mid.x), H / 2, Float(mid.y)), normal: SIMD3<Float>(Float(n.x), 0, Float(n.y))))
        }

        // furniture and planned items, drawn with the library's models where there's one that suits them
        for it in room.items {
            let node = itemNode(it, in: room)
            node.simdPosition = SIMD3<Float>(Float(it.x), Float(it.bottom), Float(it.y))
            node.eulerAngles.y = Float(-it.angle)
            node.name = it.id.uuidString
            root.addChildNode(node)
            if it.planned || it.id == selected {
                root.addChildNode(footprint(it, selected: it.id == selected))
            }
        }

        // light: soft fill plus a sun for shadows
        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light!.type = .ambient
        ambient.light!.intensity = 520
        root.addChildNode(ambient)
        let sun = SCNNode()
        let light = SCNLight()
        light.type = .directional
        light.intensity = 820
        light.color = UIColor(red: 1, green: 0.97, blue: 0.92, alpha: 1)
        light.castsShadow = true
        light.shadowMode = .deferred
        light.shadowRadius = 6
        light.shadowSampleCount = 8
        light.shadowMapSize = CGSize(width: 2048, height: 2048)
        light.shadowColor = UIColor(white: 0, alpha: 0.32)
        light.automaticallyAdjustsShadowProjection = true
        sun.light = light
        sun.eulerAngles = SCNVector3(-1.05, 0.55, 0)
        root.addChildNode(sun)

        // dollhouse camera
        let pts = room.floor.isEmpty ? room.walls.flatMap { [$0.a, $0.b] } : room.floor
        let radius = Float(max(1.5, pts.map { $0.distance(to: centre) }.max() ?? 1.5) + 0.3)
        let camNode = SCNNode()
        let cam = SCNCamera()
        cam.fieldOfView = 32
        cam.zNear = 0.05
        cam.zFar = 200
        camNode.camera = cam
        let (lo, hi) = Geometry.bounds(pts)
        let target = pts.isEmpty ? SIMD3<Float>(Float(centre.x), H * 0.3, Float(centre.y))
                                 : SIMD3<Float>(Float((lo.x + hi.x) / 2), H * 0.3, Float((lo.y + hi.y) / 2))
        let corners = pts.flatMap { p in [P(p, 0), P(p, Double(H))] }
        root.addChildNode(camNode)
        let built = Built(scene: scene, camera: camNode, target: target, radius: radius, corners: corners, walls: fades)
        place(built, aspect: 0.75, azimuth: -135)
        return built
    }

    /// One piece of furniture: its model if the library has one that suits it, a TV drawn to size, or a box.
    /// The model is turned so its long side and its back match the item's (scanned furniture backs onto a wall).
    static func itemNode(_ it: Item, in room: Room, sceneTime: Bool = false) -> SCNNode {
        let holder = SCNNode()
        if it.kind == .tv && it.model == nil {
            holder.addChildNode(ShapeModels.tv(width: it.width, depth: it.depth, height: it.height))
            return holder
        }
        if let product = Products.product(for: it), let node = ProductModels.node(product, width: it.width, depth: it.depth, height: it.height) {
            holder.addChildNode(node)
            return holder
        }
        if let lib = it.libraryModel {
            var w = it.width, d = it.depth
            var turn: Float = 0
            // a model whose long side runs the other way to the item's: swap its sides and turn it a quarter
            if lib.fit == .stretch, lib.width > 0, lib.depth > 0, (lib.width > lib.depth) != (w > d), abs(w - d) > 0.05 {
                swap(&w, &d); turn += .pi / 2
            }
            if !it.planned, let flip = backsOntoWall(it, in: room, turned: turn != 0), flip { turn += .pi }
            if let built = ModelCache.shared.build(lib, width: w, depth: d, height: it.height, sceneTime: sceneTime) {
                built.holder.eulerAngles.y = turn
                holder.addChildNode(built.holder)
                return holder
            }
        }
        let r = CGFloat(max(0.004, min(0.03, min(it.width, it.depth, it.height) / 5)))
        let box = SCNBox(width: CGFloat(it.width), height: CGFloat(it.height), length: CGFloat(it.depth), chamferRadius: r)
        box.chamferSegmentCount = 2
        box.materials = [material(it.planned ? "planned" : it.kind.rawValue)]
        let b = SCNNode(geometry: box)
        b.position.y = Float(it.height / 2)
        holder.addChildNode(b)
        return holder
    }

    /// For scanned furniture, whose front the scan doesn't say: true when the item's front faces the nearer wall,
    /// so its model should be turned round to put its back there. Nil when there's no floor to tell.
    static func backsOntoWall(_ it: Item, in room: Room, turned: Bool) -> Bool? {
        guard room.floor.count >= 3 else { return nil }
        let front = turned ? Pt(x: cos(it.angle), y: sin(it.angle)) : it.front
        let ahead = Geometry.rayDistance(from: it.centre, along: front, to: room.floor)
        let behind = Geometry.rayDistance(from: it.centre, along: front * -1, to: room.floor)
        guard let a = ahead, let b = behind else { return nil }
        return a + 0.05 < b
    }

    /// A tape-yellow outline on the floor under something you're trying, so it reads as yours.
    static func footprint(_ it: Item, selected: Bool) -> SCNNode {
        let plate = SCNBox(width: CGFloat(it.width + 0.06), height: 0.004, length: CGFloat(it.depth + 0.06), chamferRadius: 0.02)
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = Theme.uiTape
        m.transparency = selected ? 0.85 : 0.5
        m.writesToDepthBuffer = false
        plate.materials = [m]
        let n = SCNNode(geometry: plate)
        n.simdPosition = SIMD3<Float>(Float(it.x), 0.003, Float(it.y))
        n.eulerAngles.y = Float(-it.angle)
        n.castsShadow = false
        n.renderingOrder = -1
        return n
    }

    /// Puts the camera on the dollhouse view (56° above the floor, from the plan's lower left unless told otherwise)
    /// with the room's walls filling 90% of the frame. `centred` moves the view so the room sits in the middle, for a
    /// view that stays put; otherwise the framing holds from every side, for views that turn.
    static func place(_ b: Built, aspect: Float, azimuth: Float, elevation: Float = 56, centred: Bool = false) {
        let el = elevation * .pi / 180, az = azimuth * .pi / 180
        let tanV = tan(Float(b.camera.camera?.fieldOfView ?? 32) * .pi / 360)
        let tanH = tanV * max(aspect, 0.1)
        let margin: Float = 0.9
        func axes(_ az: Float) -> (dir: SIMD3<Float>, right: SIMD3<Float>, up: SIMD3<Float>) {
            let dir = SIMD3<Float>(cos(el) * cos(az), sin(el), -cos(el) * sin(az))      // from the room to the camera
            let right = simd_normalize(simd_cross(-dir, SIMD3<Float>(0, 1, 0)))
            return (dir, right, simd_cross(right, -dir))
        }
        /// How far back the camera must be for every corner to fit, looking at `look`.
        func fit(_ a: (dir: SIMD3<Float>, right: SIMD3<Float>, up: SIMD3<Float>), _ look: SIMD3<Float>) -> Float {
            var d: Float = 1
            for p in b.corners {
                let q = p - look
                let along = simd_dot(q, a.dir)
                d = max(d, along + abs(simd_dot(q, a.right)) / (tanH * margin), along + abs(simd_dot(q, a.up)) / (tanV * margin))
            }
            return d
        }
        let a = axes(az)
        var look = b.target
        var dist: Float
        if centred {
            dist = fit(a, look)
            for _ in 0..<3 {                     // move the view to the middle of the room's extent on screen, then refit
                var lo = SIMD2<Float>(repeating: .greatestFiniteMagnitude)
                var hi = SIMD2<Float>(repeating: -.greatestFiniteMagnitude)
                let cam = look + a.dir * dist
                for p in b.corners {
                    let v = p - cam
                    let depth = max(0.01, simd_dot(v, -a.dir))
                    let s = SIMD2<Float>(simd_dot(v, a.right) / depth / tanH, simd_dot(v, a.up) / depth / tanV)
                    lo = pointwiseMin(lo, s)
                    hi = pointwiseMax(hi, s)
                }
                guard lo.x <= hi.x else { break }
                let mid = (lo + hi) / 2
                look += a.right * (mid.x * tanH * dist) + a.up * (mid.y * tanV * dist)
                dist = fit(a, look)
            }
        } else {
            dist = stride(from: Float(0), to: 2 * .pi, by: .pi / 6).map { fit(axes($0), look) }.max() ?? fit(a, look)
        }
        b.lookAt = look
        b.camera.simdPosition = look + a.dir * dist
        b.camera.simdLook(at: look, up: SIMD3<Float>(0, 1, 0), localFront: SIMD3<Float>(0, 0, -1))
    }

    /// The cutaway: walls between the camera and the room fade out. Animated unless `instant`.
    static func updateFade(_ b: Built, camera position: SIMD3<Float>, instant: Bool = false) {
        for (i, w) in b.walls.enumerated() {
            let outside = simd_dot(w.normal, position - w.centre) > 0.05
            if outside == b.outside[i] && !instant { continue }
            b.outside[i] = outside
            if !instant {
                SCNTransaction.begin()
                SCNTransaction.animationDuration = 0.25
            }
            w.node.opacity = outside ? 0.1 : 1
            for child in w.node.childNodes { child.castsShadow = !outside }
            if !instant { SCNTransaction.commit() }
        }
    }

    /// An image of the room from the dollhouse camera, rendered off screen.
    static func snapshot(_ room: Room, size: CGSize, azimuth: Float = -135) -> UIImage? {
        guard let device = MTLCreateSystemDefaultDevice() else { return nil }
        let b = build(room)
        place(b, aspect: Float(size.width / size.height), azimuth: azimuth, centred: true)
        updateFade(b, camera: b.camera.simdPosition, instant: true)
        let renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = b.scene
        renderer.pointOfView = b.camera
        renderer.autoenablesDefaultLighting = false
        return renderer.snapshot(atTime: 0, with: size, antialiasingMode: .multisampling4X)
    }
}
