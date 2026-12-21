import Foundation
import SceneKit
import simd

/// A filmed shot, ready to put things in: the camera for every frame, turned to match the upright video, the floor,
/// and what real things are in the room (to hide added things behind them).
struct ShotData {
    struct Frame {
        var time: Double
        /// Camera to world, looking down -z with +y up in the upright picture (as SceneKit's cameras are).
        var transform: simd_float4x4
        /// Focal lengths and centre in upright-picture pixels.
        var fx: Float, fy: Float, cx: Float, cy: Float
        /// ARKit's light estimate: lumens (1000 is neutral) and kelvin.
        var light: Float, kelvin: Float
    }

    var fps: Double
    /// The upright video's size in pixels.
    var size: CGSize
    var frames: [Frame]
    var floorY: Float
    /// Real surfaces, in world space: triangles from the LiDAR mesh, or the example room's walls and furniture.
    var occluder: SCNGeometry?
    var video: URL
    var duration: Double { frames.last.map { $0.time + 1 / fps } ?? 0 }

    /// The frame nearest a time.
    func frame(at t: Double) -> Frame? {
        guard !frames.isEmpty else { return nil }
        let i = min(frames.count - 1, max(0, Int((t * fps).rounded())))
        return frames[i]
    }

    // MARK: reading

    /// Reads a shot folder: camera.json (as ShotRecorder writes it, or the example's), the video, and mesh.bin if any.
    static func load(_ folder: URL) -> ShotData? {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("camera.json")),
              let info = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let raw = info["frames"] as? [[String: Any]] else { return nil }
        let fps = info["fps"] as? Double ?? 30
        let orientation = info["orientation"] as? String ?? "portrait"
        let sensor = (info["sensor"] as? [Double]) ?? (info["size"] as? [Double]) ?? [1920, 1440]
        let W = Float(sensor.count > 0 ? sensor[0] : 1920), H = Float(sensor.count > 1 ? sensor[1] : 1440)
        var size = CGSize(width: CGFloat(W), height: CGFloat(H))
        if orientation.hasPrefix("portrait") { size = CGSize(width: CGFloat(H), height: CGFloat(W)) }
        var frames: [Frame] = []
        for (i, f) in raw.enumerated() {
            guard let m = (f["m"] as? [Double]) ?? (f["m"] as? [NSNumber])?.map(\.doubleValue), m.count == 16,
                  let k = (f["k"] as? [Double]) ?? (f["k"] as? [NSNumber])?.map(\.doubleValue), k.count == 4 else { continue }
            let t = simd_float4x4(columns: (SIMD4<Float>(Float(m[0]), Float(m[1]), Float(m[2]), Float(m[3])),
                                            SIMD4<Float>(Float(m[4]), Float(m[5]), Float(m[6]), Float(m[7])),
                                            SIMD4<Float>(Float(m[8]), Float(m[9]), Float(m[10]), Float(m[11])),
                                            SIMD4<Float>(Float(m[12]), Float(m[13]), Float(m[14]), Float(m[15]))))
            let u = upright(t, fx: Float(k[0]), fy: Float(k[1]), cx: Float(k[2]), cy: Float(k[3]), W: W, H: H, orientation: orientation)
            frames.append(Frame(time: f["t"] as? Double ?? Double(i) / fps, transform: u.0, fx: u.1, fy: u.2, cx: u.3, cy: u.4,
                                light: Float(f["li"] as? Double ?? 1000), kelvin: Float(f["lt"] as? Double ?? 6500)))
        }
        guard !frames.isEmpty else { return nil }
        // re-time to the video's own clock: frame i is at i / fps
        for i in frames.indices { frames[i].time = Double(i) / fps }
        let floorY = Float(((info["floor"] as? [String: Any])?["y"] as? Double) ?? (frames.map { Double($0.transform.columns.3.y) }.min() ?? 0) - 1.4)
        var occluder: SCNGeometry? = nil
        if let room = info["room"] as? [String: Any] { occluder = exampleOccluder(room, things: info["things"] as? [[String: Any]] ?? []) }
        else { occluder = mesh(folder.appendingPathComponent("mesh.bin")) }
        let video = ["shot.mp4", "clip.mp4"].map { folder.appendingPathComponent($0) }.first { FileManager.default.fileExists(atPath: $0.path) }
            ?? folder.appendingPathComponent("shot.mp4")
        return ShotData(fps: fps, size: size, frames: frames, floorY: floorY, occluder: occluder, video: video)
    }

    /// ARKit's camera is in the sensor's landscape orientation; the video was turned upright when it was written.
    /// Turns the camera the same way: about its own z axis, swapping focal lengths and moving the centre.
    static func upright(_ t: simd_float4x4, fx: Float, fy: Float, cx: Float, cy: Float, W: Float, H: Float,
                        orientation: String) -> (simd_float4x4, Float, Float, Float, Float) {
        func turn(_ a: Float) -> simd_float4x4 {
            let c = cos(a), s = sin(a)
            return simd_float4x4(columns: (SIMD4<Float>(c, s, 0, 0), SIMD4<Float>(-s, c, 0, 0), SIMD4<Float>(0, 0, 1, 0), SIMD4<Float>(0, 0, 0, 1)))
        }
        switch orientation {
        case "portrait": return (t * turn(.pi / 2), fy, fx, H - cy, cx)
        case "portraitUpsideDown": return (t * turn(-.pi / 2), fy, fx, cy, W - cx)
        case "landscapeLeft": return (t * turn(.pi), fx, fy, W - cx, H - cy)
        default: return (t, fx, fy, cx, cy)                 // landscapeRight, or already upright
        }
    }

    /// The projection SceneKit needs for a camera with these intrinsics, drawing a picture w × h pixels.
    static func projection(fx: Float, fy: Float, cx: Float, cy: Float, w: Float, h: Float, near n: Float = 0.02, far f: Float = 100) -> simd_float4x4 {
        simd_float4x4(columns: (SIMD4<Float>(2 * fx / w, 0, 0, 0),
                                SIMD4<Float>(0, 2 * fy / h, 0, 0),
                                SIMD4<Float>(1 - 2 * cx / w, 2 * cy / h - 1, -(f + n) / (f - n), -1),
                                SIMD4<Float>(0, 0, -2 * f * n / (f - n), 0)))
    }

    /// LiDAR mesh written by ShotRecorder: a count of vertices, then their world positions as float x, y, z,
    /// a count of triangles, then their corners as uint32.
    static func mesh(_ url: URL) -> SCNGeometry? {
        guard let data = try? Data(contentsOf: url), data.count > 8 else { return nil }
        return data.withUnsafeBytes { raw -> SCNGeometry? in
            let nv = Int(raw.loadUnaligned(fromByteOffset: 0, as: UInt32.self))
            let vBytes = nv * 12
            guard data.count >= 4 + vBytes + 4 else { return nil }
            let nt = Int(raw.loadUnaligned(fromByteOffset: 4 + vBytes, as: UInt32.self))
            guard data.count >= 8 + vBytes + nt * 12 else { return nil }
            let vData = Data(raw[4..<(4 + vBytes)])
            let iData = Data(raw[(8 + vBytes)..<(8 + vBytes + nt * 12)])
            let src = SCNGeometrySource(data: vData, semantic: .vertex, vectorCount: nv, usesFloatComponents: true,
                                        componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 0, dataStride: 12)
            let el = SCNGeometryElement(data: iData, primitiveType: .triangles, primitiveCount: nt, bytesPerIndex: 4)
            return SCNGeometry(sources: [src], elements: [el])
        }
    }

    /// The example room from blender-anything: its walls, floor, ceiling and four pieces of furniture, in metres.
    /// Its numbers are Blender's (z up); they're turned to y up here.
    static func exampleOccluder(_ room: [String: Any], things: [[String: Any]]) -> SCNGeometry {
        var v: [SCNVector3] = [], idx: [Int32] = []
        func B(_ x: Double, _ y: Double, _ z: Double) -> SCNVector3 { SCNVector3(Float(x), Float(z), Float(-y)) }
        func quad(_ a: SCNVector3, _ b: SCNVector3, _ c: SCNVector3, _ d: SCNVector3) {
            let base = Int32(v.count); v += [a, b, c, d]; idx += [base, base + 1, base + 2, base, base + 2, base + 3]
        }
        let corners = (room["corners"] as? [[Double]]) ?? []
        let h = room["height"] as? Double ?? 2.5
        for i in corners.indices {
            let a = corners[i], b = corners[(i + 1) % corners.count]
            quad(B(a[0], a[1], 0), B(b[0], b[1], 0), B(b[0], b[1], h), B(a[0], a[1], h))
        }
        for t in things {
            guard let c = t["centre"] as? [Double], let s = t["size"] as? [Double], c.count == 3, s.count == 3 else { continue }
            let rz = t["rz"] as? Double ?? 0
            func corner(_ dx: Double, _ dy: Double, _ dz: Double) -> SCNVector3 {
                let x = dx * s[0] / 2, y = dy * s[1] / 2
                return B(c[0] + x * cos(rz) - y * sin(rz), c[1] + x * sin(rz) + y * cos(rz), c[2] + dz * s[2] / 2)
            }
            let p = [corner(-1, -1, -1), corner(1, -1, -1), corner(1, 1, -1), corner(-1, 1, -1),
                     corner(-1, -1, 1), corner(1, -1, 1), corner(1, 1, 1), corner(-1, 1, 1)]
            for f in [[0, 1, 2, 3], [4, 5, 6, 7], [0, 1, 5, 4], [1, 2, 6, 5], [2, 3, 7, 6], [3, 0, 4, 7]] {
                quad(p[f[0]], p[f[1]], p[f[2]], p[f[3]])
            }
        }
        return SCNGeometry(sources: [SCNGeometrySource(vertices: v)], elements: [SCNGeometryElement(indices: idx, primitiveType: .triangles)])
    }
}

/// Something put into a shot: which model, where it stands, how big, what it's doing, and where it walks to.
struct ShotThing: Codable, Hashable, Identifiable {
    var id = UUID()
    /// A library id, or "product:<id>".
    var model: String
    var x: Float
    var z: Float
    /// Height above the floor (fish swim).
    var lift: Float = 0
    /// Turned about the vertical, radians; 0 faces +z.
    var yaw: Float = 0
    /// Its height in metres (or length, for fish).
    var size: Float
    /// stand, walk, run, act, jump, wave.
    var action = "stand"
    /// Where it walks or runs to over the clip, if it moves.
    var toX: Float? = nil
    var toZ: Float? = nil
    /// What it does once it gets there (stand, act, jump, wave); standing if not set.
    var then: String? = nil

    var moves: Bool { (action == "walk" || action == "run") && toX != nil && toZ != nil }

    /// Whether, moving at `speed`, it has reached its goal by time t.
    func arrived(at t: Double, speed: Float) -> Bool {
        guard moves, let tx = toX, let tz = toZ else { return false }
        return speed * Float(max(0, t)) >= simd_distance(SIMD2<Float>(x, z), SIMD2<Float>(tx, tz))
    }

    /// The animation playing at time t.
    func animation(at t: Double, speed: Float) -> String {
        arrived(at: t, speed: speed) ? (then ?? "stand") : action
    }

    /// Where it is, and which way it faces, at time t of a clip lasting `duration`.
    func pose(at t: Double, duration: Double, speed: Float) -> (SIMD3<Float>, Float) {
        let start = SIMD3<Float>(x, lift, z)
        guard moves, let tx = toX, let tz = toZ else { return (start, yaw) }
        let end = SIMD3<Float>(tx, lift, tz)
        let dist = simd_distance(start, end)
        guard dist > 0.01 else { return (start, yaw) }
        let travelled = min(dist, speed * Float(max(0, t)))
        let dir = (end - start) / dist
        return (start + dir * travelled, atan2(dir.x, dir.z))
    }
}

extension LibraryItem {
    /// Metres a second for walking or running, scaled with the model's size.
    func speed(for action: String, size: Float) -> Float {
        let base = Float(action == "run" ? (speeds?.last ?? 2.5) : (speeds?.first ?? 1.0))
        let normal = Float(height > 0 ? height : max(depth, 0.1))
        return base * max(0.2, size / normal)
    }
}
