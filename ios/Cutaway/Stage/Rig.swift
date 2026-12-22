import Foundation
import SceneKit
import simd

/// The animations inside a .glb, read straight from the file. SceneKit can play them, but only forwards and on its own
/// clock; a video needs the same moment to give the same pose every time, live, scrubbed or drawn frame by frame.
final class RigFile {
    enum Channel { case place, turn, grow }

    struct Track {
        let node: String
        let channel: Channel
        let times: [Float]
        let values: [SIMD4<Float>]
        let steps: Bool

        /// The value at a time, between the two nearest keys.
        func value(at t: Float) -> SIMD4<Float> {
            guard values.count > 1, t > times[0] else { return values.first ?? SIMD4<Float>(0, 0, 0, 1) }
            var lo = 0, hi = times.count - 1
            if t >= times[hi] { return values[hi] }
            while hi - lo > 1 {
                let mid = (lo + hi) / 2
                if times[mid] <= t { lo = mid } else { hi = mid }
            }
            if steps { return values[lo] }
            let span = times[hi] - times[lo]
            let k = span > 0 ? (t - times[lo]) / span : 0
            let a = values[lo]
            var b = values[hi]
            guard channel == .turn else { return a + (b - a) * k }
            if simd_dot(a, b) < 0 { b = -b }
            return simd_normalize(a + (b - a) * k)
        }
    }

    struct Clip {
        let name: String
        let duration: Float
        let tracks: [Track]
    }

    let clips: [String: Clip]

    func duration(_ name: String) -> Float { clips[name]?.duration ?? 0 }

    init?(url: URL) {
        guard let data = try? Data(contentsOf: url), data.count > 28 else { return nil }
        func u32(_ at: Int) -> Int { data.withUnsafeBytes { Int($0.loadUnaligned(fromByteOffset: at, as: UInt32.self)) } }
        guard u32(0) == 0x4654_6C67 else { return nil }                      // "glTF"
        let jsonLength = u32(12)
        guard data.count >= 28 + jsonLength,
              let json = (try? JSONSerialization.jsonObject(with: data.subdata(in: 20..<(20 + jsonLength)))) as? [String: Any]
        else { return nil }
        let bin = 20 + jsonLength + 8
        let accessors = json["accessors"] as? [[String: Any]] ?? []
        let views = json["bufferViews"] as? [[String: Any]] ?? []
        let nodes = json["nodes"] as? [[String: Any]] ?? []

        /// An accessor's numbers as floats, and how many make one element.
        func numbers(_ index: Int) -> (values: [Float], width: Int)? {
            guard index < accessors.count else { return nil }
            let a = accessors[index]
            guard let count = a["count"] as? Int, count > 0, let type = a["type"] as? String,
                  let component = a["componentType"] as? Int, let v = a["bufferView"] as? Int, v < views.count else { return nil }
            let width = ["SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4][type] ?? 1
            let size = [5126: 4, 5122: 2, 5123: 2, 5120: 1, 5121: 1][component] ?? 4
            let stride = (views[v]["byteStride"] as? Int) ?? width * size
            let start = bin + ((views[v]["byteOffset"] as? Int) ?? 0) + ((a["byteOffset"] as? Int) ?? 0)
            guard start + (count - 1) * stride + width * size <= data.count else { return nil }
            var out = [Float](repeating: 0, count: count * width)
            data.withUnsafeBytes { raw in
                for i in 0..<count {
                    for c in 0..<width {
                        let at = start + i * stride + c * size
                        let value: Float
                        switch component {
                        case 5126: value = raw.loadUnaligned(fromByteOffset: at, as: Float.self)
                        case 5122: value = max(-1, Float(raw.loadUnaligned(fromByteOffset: at, as: Int16.self)) / 32767)
                        case 5123: value = Float(raw.loadUnaligned(fromByteOffset: at, as: UInt16.self)) / 65535
                        case 5120: value = max(-1, Float(raw.loadUnaligned(fromByteOffset: at, as: Int8.self)) / 127)
                        default: value = Float(raw.loadUnaligned(fromByteOffset: at, as: UInt8.self)) / 255
                        }
                        out[i * width + c] = value
                    }
                }
            }
            return (out, width)
        }

        var found: [String: Clip] = [:]
        for a in json["animations"] as? [[String: Any]] ?? [] {
            guard let name = a["name"] as? String else { continue }
            let samplers = a["samplers"] as? [[String: Any]] ?? []
            var tracks: [Track] = []
            var duration: Float = 0
            for c in a["channels"] as? [[String: Any]] ?? [] {
                guard let target = c["target"] as? [String: Any], let n = target["node"] as? Int, n < nodes.count,
                      let node = nodes[n]["name"] as? String, let path = target["path"] as? String,
                      let s = c["sampler"] as? Int, s < samplers.count,
                      let input = samplers[s]["input"] as? Int, let output = samplers[s]["output"] as? Int,
                      let times = numbers(input), let values = numbers(output) else { continue }
                let channel: Channel
                switch path {
                case "translation": channel = .place
                case "rotation": channel = .turn
                case "scale": channel = .grow
                default: continue
                }
                let count = min(times.values.count, values.values.count / values.width)
                var packed: [SIMD4<Float>] = []
                packed.reserveCapacity(count)
                for i in 0..<count {
                    var v = SIMD4<Float>(0, 0, 0, 0)
                    for k in 0..<min(4, values.width) { v[k] = values.values[i * values.width + k] }
                    packed.append(v)
                }
                duration = max(duration, times.values.last ?? 0)
                tracks.append(Track(node: node, channel: channel, times: Array(times.values.prefix(count)), values: packed,
                                    steps: (samplers[s]["interpolation"] as? String) == "STEP"))
            }
            found[name] = Clip(name: name, duration: duration, tracks: tracks)
        }
        clips = found
    }

    // MARK: one file per model, kept

    private static let lock = NSLock()
    private static var cache: [String: RigFile] = [:]

    static func of(_ lib: LibraryItem) -> RigFile? {
        guard lib.animated, let url = lib.url else { return nil }
        lock.lock(); defer { lock.unlock() }
        if let r = cache[lib.id] { return r }
        let r = RigFile(url: url)
        cache[lib.id] = r
        return r
    }
}

/// One copy of a creature's skeleton, posed by hand from its RigFile.
final class Rig {
    private struct Joint {
        var p: SIMD3<Float>
        var q: simd_quatf
        var s: SIMD3<Float>
    }

    let file: RigFile
    private let nodes: [SCNNode]
    private let rest: [Joint]
    /// For each clip, which joint each of its tracks moves (-1: none).
    private let slots: [String: [Int]]
    private var a: [Joint] = []
    private var b: [Joint] = []

    init(file: RigFile, content: SCNNode) {
        self.file = file
        var named: [String: SCNNode] = [:]
        content.enumerateHierarchy { node, _ in
            if let n = node.name, named[n] == nil { named[n] = node }
        }
        var index: [String: Int] = [:]
        var joints: [SCNNode] = []
        var resting: [Joint] = []
        var table: [String: [Int]] = [:]
        for clip in file.clips.values {
            var list: [Int] = []
            for t in clip.tracks {
                if let i = index[t.node] { list.append(i); continue }
                guard let node = named[t.node] else { list.append(-1); continue }
                index[t.node] = joints.count
                list.append(joints.count)
                joints.append(node)
                resting.append(Joint(p: node.simdPosition, q: node.simdOrientation, s: node.simdScale))
            }
            table[clip.name] = list
        }
        nodes = joints
        rest = resting
        slots = table
    }

    var jointCount: Int { nodes.count }

    private func fill(_ pose: inout [Joint], _ name: String, _ time: Float) {
        pose = rest
        guard let clip = file.clips[name], let list = slots[name] else { return }
        var t = time
        if clip.duration > 0 {
            t = time.truncatingRemainder(dividingBy: clip.duration)
            if t < 0 { t += clip.duration }
        }
        for (k, track) in clip.tracks.enumerated() where list[k] >= 0 {
            let v = track.value(at: t)
            switch track.channel {
            case .place: pose[list[k]].p = SIMD3<Float>(v.x, v.y, v.z)
            case .turn: pose[list[k]].q = simd_quatf(vector: v)
            case .grow: pose[list[k]].s = SIMD3<Float>(v.x, v.y, v.z)
            }
        }
    }

    /// Poses the skeleton as `clip` has it at `time` seconds (going round again after its end), or part of the way
    /// there from another clip: `mix` 0 is all `from`, 1 is all `clip`.
    func pose(_ clip: String, _ time: Float, from: String? = nil, at fromTime: Float = 0, mix: Float = 1) {
        fill(&a, clip, time)
        if let f = from, mix < 1 {
            fill(&b, f, fromTime)
            for i in a.indices {
                a[i].p = simd_mix(b[i].p, a[i].p, SIMD3<Float>(repeating: mix))
                a[i].q = simd_slerp(b[i].q, a[i].q, mix)
                a[i].s = simd_mix(b[i].s, a[i].s, SIMD3<Float>(repeating: mix))
            }
        }
        for i in nodes.indices {
            let r = simd_float3x3(a[i].q), s = a[i].s, p = a[i].p
            nodes[i].simdTransform = simd_float4x4(columns: (SIMD4<Float>(r.columns.0 * s.x, 0), SIMD4<Float>(r.columns.1 * s.y, 0),
                                                             SIMD4<Float>(r.columns.2 * s.z, 0), SIMD4<Float>(p, 1)))
        }
    }
}
