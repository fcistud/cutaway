import Foundation
import simd

/// What one thing on the stage is doing at one moment.
struct Pose: Equatable {
    /// Metres: x and z on the floor, y above it.
    var at = SIMD3<Float>(0, 0, 0)
    /// How high up whatever it stands on is: 0 for the floor, a table's height on a table.
    var base: Float = 0
    var yaw: Float = 0
    /// Its height in metres (length for fish).
    var size: Float = 1
    /// Which animation, and how many seconds into it.
    var clip = "stand"
    var clipTime: Float = 0
    /// The animation it's fading from, and how far the fade has got (1: finished).
    var from: String? = nil
    var fromTime: Float = 0
    var mix: Float = 1
    /// Somersaults: turned about its own left-right axis, radians.
    var tilt: Float = 0
    /// Squash and stretch: 1 is its own shape, 1.2 taller and thinner.
    var stretch: Float = 1
}

enum Heading {
    static func wrap(_ a: Float) -> Float {
        var x = a.truncatingRemainder(dividingBy: 2 * .pi)
        if x > .pi { x -= 2 * .pi }
        if x < -.pi { x += 2 * .pi }
        return x
    }

    static func mix(_ a: Float, _ b: Float, _ k: Float) -> Float { a + wrap(b - a) * k }

    /// Turns `a` towards `b` by at most `step`.
    static func turn(_ a: Float, towards b: Float, by step: Float) -> Float {
        let d = wrap(b - a)
        return abs(d) <= step ? b : a + (d > 0 ? step : -step)
    }
}

/// How a thing moved while you filmed: its pose, moment by moment. Stored with the video, so the finished clip shows
/// exactly what you saw, and can still be changed afterwards.
struct Performance: Codable, Hashable {
    static let width = 11
    /// Seconds a creature takes to change from one animation to the next.
    static let fade: Float = 0.22

    /// Animation names, in the order the keys number them.
    private(set) var clips: [String] = []
    /// Packed keys: t, x, y, z, yaw, size, tilt, stretch, clip number, clip time, base.
    private(set) var keys: [Float] = []
    /// When it was taken away, if it was: it isn't there from then on.
    var leaves: Float? = nil

    var count: Int { keys.count / Performance.width }
    var isEmpty: Bool { keys.isEmpty }
    var duration: Float { count > 0 ? keys[(count - 1) * Performance.width] : 0 }

    private func key(_ i: Int, _ k: Int) -> Float { keys[i * Performance.width + k] }

    // MARK: writing

    /// Adds a moment. One that carries on exactly as the last two did is left out: standing still costs nothing.
    mutating func add(_ p: Pose, at t: Float) {
        let c: Int
        if let i = clips.firstIndex(of: p.clip) { c = i } else { c = clips.count; clips.append(p.clip) }
        let row: [Float] = [t, p.at.x, p.at.y, p.at.z, p.yaw, p.size, p.tilt, p.stretch, Float(c), p.clipTime, p.base]
        let n = count
        if n > 0, t <= key(n - 1, 0) { return }
        if n > 1, t - key(n - 2, 0) < 1 {
            // would the last key be on the straight line from the one before it to this one?
            let t0 = key(n - 2, 0), t1 = key(n - 1, 0), k = (t1 - t0) / (t - t0)
            var straight = key(n - 2, 8) == Float(c) && key(n - 1, 8) == Float(c)
            for j in 1..<Performance.width where straight && j != 8 {
                let on = key(n - 2, j) + (row[j] - key(n - 2, j)) * k
                straight = abs(on - key(n - 1, j)) < (j == 9 ? 0.004 : 0.0008)
            }
            if straight { keys.removeLast(Performance.width) }
        }
        keys.append(contentsOf: row)
    }

    // MARK: reading

    private func index(at t: Float) -> Int {
        var lo = 0, hi = count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if key(mid, 0) <= t { lo = mid } else { hi = mid - 1 }
        }
        return lo
    }

    /// The pose at a time, between the two nearest keys, with a short fade after each change of animation.
    func pose(at time: Double) -> Pose? {
        guard count > 0 else { return nil }
        let t = Float(time)
        let i = index(at: t)
        var p = Pose()
        // not there yet, or gone
        if (key(0, 0) > 0.1 && t < key(0, 0) - 0.02) || t >= (leaves ?? .infinity) { p.size = 0; return p }
        let c = Int(key(i, 8))
        p.clip = c < clips.count ? clips[c] : "stand"
        let t0 = key(i, 0)
        if i + 1 < count, t > t0 {
            let k = (t - t0) / max(1e-5, key(i + 1, 0) - t0)
            func mix(_ j: Int) -> Float { key(i, j) + (key(i + 1, j) - key(i, j)) * k }
            p.at = SIMD3<Float>(mix(1), mix(2), mix(3))
            p.yaw = Heading.mix(key(i, 4), key(i + 1, 4), k)
            p.size = mix(5)
            p.tilt = mix(6)
            p.stretch = mix(7)
            p.base = mix(10)
            // within one animation its clock runs on; into another, this one just carries on until the change
            p.clipTime = key(i + 1, 8) == key(i, 8) ? mix(9) : key(i, 9) + (t - t0)
        } else {
            p.at = SIMD3<Float>(key(i, 1), key(i, 2), key(i, 3))
            p.yaw = key(i, 4); p.size = key(i, 5); p.tilt = key(i, 6); p.stretch = key(i, 7); p.base = key(i, 10)
            p.clipTime = key(i, 9) + max(0, t - t0)
        }
        // the last change of animation, if it was a moment ago
        var j = i
        while j > 0, key(j, 8) == key(i, 8), t - key(j, 0) < Performance.fade { j -= 1 }
        if key(j, 8) != key(i, 8) {
            let changed = key(j + 1, 0), old = Int(key(j, 8))
            if t - changed < Performance.fade, old < clips.count {
                p.from = clips[old]
                p.fromTime = key(j, 9) + (t - key(j, 0))
                p.mix = Performance.ease((t - changed) / Performance.fade)
            }
        }
        return p
    }

    static func ease(_ x: Float) -> Float { let k = max(0, min(1, x)); return k * k * (3 - 2 * k) }

    // MARK: changing it afterwards

    /// Moves the whole performance across the floor.
    mutating func shift(x: Float, z: Float) {
        for i in 0..<count { keys[i * Performance.width + 1] += x; keys[i * Performance.width + 3] += z }
    }

    /// Makes the thing bigger or smaller throughout.
    mutating func scale(_ k: Float) {
        for i in 0..<count { keys[i * Performance.width + 5] *= k }
    }

    /// Turns the whole performance about the place it is at `time`.
    mutating func turn(_ a: Float, about time: Double) {
        guard let p = pose(at: time) else { return }
        let c = cos(a), s = sin(a)
        for i in 0..<count {
            let o = i * Performance.width
            let dx = keys[o + 1] - p.at.x, dz = keys[o + 3] - p.at.z
            keys[o + 1] = p.at.x + dx * c + dz * s
            keys[o + 3] = p.at.z - dx * s + dz * c
            keys[o + 4] += a
        }
    }

    // MARK: storing: the numbers as bytes, which JSON keeps as base64

    private enum CodingKeys: String, CodingKey { case clips, keys, leaves }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        clips = try c.decode([String].self, forKey: .clips)
        let data = try c.decode(Data.self, forKey: .keys)
        let n = data.count / 4 / Performance.width * Performance.width
        var list = [Float](repeating: 0, count: n)
        data.withUnsafeBytes { raw in
            for i in 0..<n { list[i] = raw.loadUnaligned(fromByteOffset: i * 4, as: Float.self) }
        }
        keys = list.contains { !$0.isFinite } ? [] : list
        leaves = try c.decodeIfPresent(Float.self, forKey: .leaves)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(clips, forKey: .clips)
        try c.encode(keys.withUnsafeBytes { Data($0) }, forKey: .keys)
        try c.encodeIfPresent(leaves, forKey: .leaves)
    }
}
