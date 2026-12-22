import SceneKit
import UIKit

/// Weather and party lights for the stage. Everything is worked out from the clock alone, so the finished video has
/// the same snow you saw while filming.
enum StageEffect: String, Codable, CaseIterable, Identifiable {
    case snow, bubbles, confetti, disco, underwater
    var id: String { rawValue }

    var title: String {
        switch self {
        case .snow: return "Snow"
        case .bubbles: return "Bubbles"
        case .confetti: return "Confetti"
        case .disco: return "Disco"
        case .underwater: return "Underwater"
        }
    }

    var symbol: String {
        switch self {
        case .snow: return "snowflake"
        case .bubbles: return "bubbles.and.sparkles"
        case .confetti: return "party.popper"
        case .disco: return "circle.hexagongrid"
        case .underwater: return "water.waves"
        }
    }
}

final class EffectsLayer {
    let node = SCNNode()
    var floorY: Float = 0
    /// The middle of the stage: weather falls around it.
    var centre = SIMD2<Float>(0, 0)
    private(set) var on: [StageEffect] = []

    private var drifts: [StageEffect: SCNNode] = [:]
    private var ball: SCNNode?
    private var spots: SCNNode?
    private var lamps: [SCNNode] = []
    private var veils: [SCNNode] = []

    func set(_ effects: [StageEffect]) {
        guard effects != on else { return }
        on = effects
        node.childNodes.forEach { $0.removeFromParentNode() }
        drifts = [:]; ball = nil; spots = nil; lamps = []; veils = []
        for e in effects {
            switch e {
            case .bubbles, .confetti:
                add(drift: e)
            case .snow:
                add(drift: e)
                filter(UIColor(red: 0.90, green: 0.95, blue: 1, alpha: 1))
            case .underwater:
                add(drift: .underwater)
                // water swallows red first, and more of it the further you look: the room goes deep blue, and what
                // swims in front of it keeps most of its own colours
                filter(UIColor(red: 0.45, green: 0.80, blue: 0.91, alpha: 1), behind: true)
                filter(UIColor(red: 0.80, green: 0.95, blue: 0.99, alpha: 1))
                haze(UIColor(red: 0, green: 0.38, blue: 0.55, alpha: 1), 0.12)
            case .disco:
                // the lights go down
                filter(UIColor(red: 0.72, green: 0.66, blue: 0.86, alpha: 1))
                let b = DiscoBall.node()
                node.addChildNode(b)
                ball = b
                let s = SCNNode()
                s.castsShadow = false
                s.renderingOrder = 2
                node.addChildNode(s)
                spots = s
                for _ in 0..<3 {
                    let l = SCNNode()
                    l.light = SCNLight()
                    l.light!.type = .omni
                    l.light!.attenuationStartDistance = 0.5
                    l.light!.attenuationEndDistance = 5
                    node.addChildNode(l)
                    lamps.append(l)
                }
            }
        }
    }

    /// Coloured glass in front of the camera: it takes light away from everything behind it. `behind` the things on the
    /// stage, it colours only the room.
    private func filter(_ c: UIColor, behind: Bool = false) {
        let m = veil(c)
        m.blendMode = .multiply
        if behind { veils.last?.renderingOrder = -8 }
    }

    /// Mist in front of the camera: it lies over everything behind it.
    private func haze(_ c: UIColor, _ much: CGFloat) {
        let m = veil(c)
        m.transparency = much
    }

    private func veil(_ c: UIColor) -> SCNMaterial {
        let plane = SCNPlane(width: 1, height: 1)
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = c
        m.readsFromDepthBuffer = false
        m.writesToDepthBuffer = false
        m.isDoubleSided = true
        plane.materials = [m]
        let v = SCNNode(geometry: plane)
        v.renderingOrder = 1000 + veils.count
        v.castsShadow = false
        node.addChildNode(v)
        veils.append(v)
        return m
    }

    private func add(drift e: StageEffect) {
        let n = SCNNode()
        n.castsShadow = false
        n.renderingOrder = 5
        node.addChildNode(n)
        drifts[e] = n
    }

    /// Moves it all to time t, seen by a camera with this transform.
    func update(time t: Float, camera: simd_float4x4) {
        guard !on.isEmpty else { return }
        let right = SIMD3<Float>(camera.columns.0.x, camera.columns.0.y, camera.columns.0.z)
        let up = SIMD3<Float>(camera.columns.1.x, camera.columns.1.y, camera.columns.1.z)
        for (e, n) in drifts {
            n.geometry = Drift.geometry(e, time: t, centre: SIMD3<Float>(centre.x, floorY, centre.y), right: right, up: up)
        }
        for (i, v) in veils.enumerated() {
            var m = matrix_identity_float4x4
            m.columns.3 = SIMD4<Float>(0, 0, -0.12 - 0.001 * Float(i), 1)
            v.simdTransform = camera * m
        }
        if let b = ball {
            b.simdPosition = SIMD3<Float>(centre.x, floorY + 2.15, centre.y)
            b.eulerAngles.y = t * 0.9
        }
        spots?.geometry = Drift.floorSpots(time: t, centre: SIMD3<Float>(centre.x, floorY + 0.006, centre.y))
        // colours change on the beat, 120 a minute
        for (i, l) in lamps.enumerated() {
            let a = t * 0.8 + Float(i) * 2.094
            l.simdPosition = SIMD3<Float>(centre.x + sin(a) * 1.8, floorY + 1.7, centre.y + cos(a) * 1.8)
            let beat = Int(floor(t * 2)) + i * 2
            l.light?.color = Drift.party[((beat % Drift.party.count) + Drift.party.count) % Drift.party.count]
            l.light?.intensity = 900 * CGFloat(0.65 + 0.35 * abs(cos(.pi * t * 2)))
        }
    }
}

/// Flakes, bubbles and paper drawn as one mesh of small squares.
enum Drift {
    static let party: [UIColor] = [
        UIColor(red: 1, green: 0.24, blue: 0.42, alpha: 1), UIColor(red: 1, green: 0.78, blue: 0.17, alpha: 1),
        UIColor(red: 0.18, green: 0.75, blue: 0.95, alpha: 1), UIColor(red: 0.52, green: 0.86, blue: 0.32, alpha: 1),
        UIColor(red: 0.66, green: 0.42, blue: 1, alpha: 1),
    ]

    /// The same "random" number every time for the same speck and purpose.
    static func hash(_ i: Int, _ k: Int) -> Float {
        var x = UInt32(truncatingIfNeeded: i &* 374_761_393 &+ k &* 668_265_263)
        x = (x ^ (x >> 13)) &* 1_274_126_177
        x ^= x >> 16
        return Float(x % 65_536) / 65_536
    }

    static func count(_ e: StageEffect) -> Int {
        switch e {
        case .snow: return 260
        case .confetti: return 170
        case .bubbles, .underwater: return 60
        case .disco: return 0
        }
    }

    /// Where speck i of an effect is at time t, relative to the middle of the stage's floor, and how big it is.
    static func speck(_ e: StageEffect, _ i: Int, _ t: Float) -> (SIMD3<Float>, Float) {
        let a = hash(i, 1), b = hash(i, 2), c = hash(i, 3), d = hash(i, 4)
        let x = (a - 0.5) * 6, z = (b - 0.5) * 6
        switch e {
        case .snow:
            let fall = 0.45 + 0.4 * d, y = 2.9 - (c * 2.9 + t * fall).truncatingRemainder(dividingBy: 2.9)
            return (SIMD3<Float>(x + 0.18 * sin(t * 1.1 + a * 40), y, z + 0.16 * cos(t * 0.9 + b * 40)), 0.012 + 0.016 * d)
        case .confetti:
            let fall = 0.5 + 0.45 * d, y = 2.8 - (c * 2.8 + t * fall).truncatingRemainder(dividingBy: 2.8)
            return (SIMD3<Float>(x * 0.8 + 0.12 * sin(t * 2.3 + a * 40), y, z * 0.8 + 0.12 * cos(t * 2.0 + b * 40)), 0.026 + 0.012 * d)
        default:
            let rise = 0.25 + 0.45 * d, y = (c * 2.6 + t * rise).truncatingRemainder(dividingBy: 2.6)
            return (SIMD3<Float>(x * 0.75 + 0.08 * sin(t * 2 + a * 40), y, z * 0.75 + 0.08 * cos(t * 1.7 + b * 40)), 0.018 + 0.05 * d * d)
        }
    }

    static func geometry(_ e: StageEffect, time t: Float, centre: SIMD3<Float>, right: SIMD3<Float>, up: SIMD3<Float>) -> SCNGeometry {
        var mesh = Mesh()
        for i in 0..<count(e) {
            let (p, r) = speck(e, i, t)
            var u = right * r, v = up * r
            var colour = SIMD4<Float>(1, 1, 1, 1)
            if e == .confetti {
                // paper: turns over as it falls
                let s = t * (2 + 3 * hash(i, 5)) + hash(i, 6) * 6.283
                let tilt = simd_quatf(angle: s, axis: simd_normalize(SIMD3<Float>(hash(i, 7) - 0.5, 0.4, hash(i, 8) - 0.5)))
                u = tilt.act(SIMD3<Float>(r, 0, 0)); v = tilt.act(SIMD3<Float>(0, 0, r * 0.62))
                colour = rgba(party[i % party.count])
            }
            // fades in at the top and out at the floor
            let top: Float = e == .bubbles || e == .underwater ? 2.6 : 2.8
            colour.w = max(0, min(1, min(p.y * 6, (top - p.y) * 3)))
            mesh.square(centre + p, u, v, colour)
        }
        let look = e == .snow ? flake : (e == .confetti ? paper : bubble)
        return mesh.geometry(look)
    }

    /// Spots of light sliding over the floor from a mirror ball.
    static func floorSpots(time t: Float, centre: SIMD3<Float>) -> SCNGeometry {
        var mesh = Mesh()
        for i in 0..<46 {
            let a = hash(i, 1) * 6.283 + t * 0.9, r = 0.35 + 2.6 * hash(i, 2).squareRoot()
            let p = centre + SIMD3<Float>(sin(a) * r, 0, cos(a) * r)
            let s = 0.05 + 0.05 * hash(i, 3)
            let out = simd_normalize(SIMD3<Float>(sin(a), 0, cos(a))), across = SIMD3<Float>(out.z, 0, -out.x)
            var c = rgba(party[(i + Int(floor(t * 2))) % party.count])
            c.w = 0.75 * max(0, 1 - r / 3.1)
            mesh.square(p, across * s, out * s * (1 + r * 0.25), c)
        }
        return mesh.geometry(spot)
    }

    private static func rgba(_ c: UIColor) -> SIMD4<Float> {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.getRed(&r, green: &g, blue: &b, alpha: &a)
        return SIMD4<Float>(Float(r), Float(g), Float(b), Float(a))
    }

    struct Mesh {
        var points: [SIMD3<Float>] = []
        var colours: [SIMD4<Float>] = []
        var uvs: [SIMD2<Float>] = []
        var corners: [UInt32] = []

        mutating func square(_ c: SIMD3<Float>, _ u: SIMD3<Float>, _ v: SIMD3<Float>, _ colour: SIMD4<Float>) {
            let b = UInt32(points.count)
            points += [c - u - v, c + u - v, c + u + v, c - u + v]
            uvs += [SIMD2<Float>(0, 1), SIMD2<Float>(1, 1), SIMD2<Float>(1, 0), SIMD2<Float>(0, 0)]
            colours += [colour, colour, colour, colour]
            corners += [b, b + 1, b + 2, b, b + 2, b + 3]
        }

        func geometry(_ m: SCNMaterial) -> SCNGeometry {
            func source(_ data: Data, _ semantic: SCNGeometrySource.Semantic, _ parts: Int, _ stride: Int) -> SCNGeometrySource {
                SCNGeometrySource(data: data, semantic: semantic, vectorCount: points.count, usesFloatComponents: true,
                                  componentsPerVector: parts, bytesPerComponent: 4, dataOffset: 0, dataStride: stride)
            }
            let g = SCNGeometry(sources: [
                source(points.withUnsafeBytes { Data($0) }, .vertex, 3, MemoryLayout<SIMD3<Float>>.stride),
                source(uvs.withUnsafeBytes { Data($0) }, .texcoord, 2, MemoryLayout<SIMD2<Float>>.stride),
                source(colours.withUnsafeBytes { Data($0) }, .color, 4, MemoryLayout<SIMD4<Float>>.stride),
            ], elements: [SCNGeometryElement(data: corners.withUnsafeBytes { Data($0) }, primitiveType: .triangles,
                                             primitiveCount: corners.count / 3, bytesPerIndex: 4)])
            g.materials = [m]
            return g
        }
    }

    // MARK: what the squares look like

    private static func look(_ image: UIImage?, additive: Bool = false) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = image ?? UIColor.white
        m.isDoubleSided = true
        m.writesToDepthBuffer = false
        m.blendMode = additive ? .add : .alpha
        return m
    }

    private static func soft(_ stops: [(CGFloat, CGFloat)]) -> UIImage {
        let side = 64
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { ctx in
            let colours = stops.map { UIColor(white: 1, alpha: $0.1).cgColor } as CFArray
            guard let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colours, locations: stops.map(\.0)) else { return }
            let c = CGPoint(x: side / 2, y: side / 2)
            ctx.cgContext.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: CGFloat(side) / 2, options: [])
        }
    }

    static let flake = look(soft([(0, 1), (0.45, 0.9), (1, 0)]))
    static let bubble = look(soft([(0, 0.10), (0.7, 0.16), (0.86, 0.85), (0.94, 0.7), (1, 0)]))
    static let spot = look(soft([(0, 0.9), (0.6, 0.55), (1, 0)]))
    static let paper = look(nil)
}

/// A mirror ball on a string.
enum DiscoBall {
    static func node(radius: CGFloat = 0.17) -> SCNNode {
        let holder = SCNNode()
        let glass = SCNSphere(radius: radius)
        glass.isGeodesic = false
        glass.segmentCount = 22
        let m = SCNMaterial()
        m.lightingModel = .blinn
        m.diffuse.contents = tiles
        m.specular.contents = UIColor.white
        m.shininess = 0.7
        glass.materials = [m]
        let ball = SCNNode(geometry: glass)
        ball.castsShadow = true
        holder.addChildNode(ball)
        let string = SCNCylinder(radius: 0.004, height: 0.9)
        let dark = SCNMaterial(); dark.lightingModel = .constant; dark.diffuse.contents = UIColor(white: 0.2, alpha: 1)
        string.materials = [dark]
        let s = SCNNode(geometry: string)
        s.position.y = Float(radius) + 0.45
        s.castsShadow = false
        holder.addChildNode(s)
        return holder
    }

    /// Little mirrors, each a slightly different grey.
    private static let tiles: UIImage = {
        let across = 30, down = 15, k = 10
        return UIGraphicsImageRenderer(size: CGSize(width: across * k, height: down * k)).image { ctx in
            for y in 0..<down {
                for x in 0..<across {
                    let v = 0.45 + 0.55 * CGFloat(Drift.hash(x + y * across, 9))
                    UIColor(red: v, green: v, blue: min(1, v * 1.06), alpha: 1).setFill()
                    ctx.fill(CGRect(x: x * k, y: y * k, width: k, height: k))
                    UIColor(white: 0.25, alpha: 1).setFill()
                    ctx.fill(CGRect(x: x * k, y: y * k, width: k, height: 1))
                    ctx.fill(CGRect(x: x * k, y: y * k, width: 1, height: k))
                }
            }
        }
    }()
}
