import Foundation
import simd

/// Where there's room to stand: the walls and furniture the camera has found, as someone walking about sees them.
/// Nobody walks through a wall, and they go round the bed rather than over it.
struct StageSpace {
    var walls: [StageWall] = []
    /// Furniture, as the flat top of it.
    var blocks: [StageShelf] = []
    var floorY: Float = 0
    var you = SIMD2<Float>(0, 0)

    var isEmpty: Bool { walls.isEmpty && blocks.isEmpty }

    /// How much room something takes up.
    struct Body {
        var halfWidth: Float
        var halfLength: Float
        var height: Float
        var lift: Float = 0

        /// How much of its length its feet take up: a long animal's head and tail pass over the bed.
        var feet: Float { min(1, 0.85 * height / max(0.01, 2 * halfLength)) }
    }

    /// How far a body comes out from its middle in the direction `dir`. A head doesn't go into a wall, but the end of
    /// a tail may: `tail` is how much of the back half counts, and `part` how much of the whole.
    static func reach(_ b: Body, yaw: Float, towards dir: SIMD2<Float>, tail: Float, part: Float = 1) -> Float {
        let ahead = simd_dot(dir, SIMD2<Float>(sin(yaw), cos(yaw))), across = abs(simd_dot(dir, SIMD2<Float>(cos(yaw), -sin(yaw))))
        return across * b.halfWidth + (ahead > 0 ? ahead : -ahead * tail) * b.halfLength * part
    }

    /// Whether a piece of furniture is in the way of this body: a dog walks under a table, a T. rex doesn't, and
    /// anything standing on it (or swimming over it) isn't on the floor.
    private func stops(_ s: StageShelf, _ b: Body) -> Bool {
        let top = s.centre.y - floorY
        if b.lift > top - 0.06 { return false }
        return top < 0.62 || b.lift + b.height > top - 0.06
    }

    private struct Rect {
        var centre: SIMD2<Float>
        var x: SIMD2<Float>
        var z: SIMD2<Float>
        var halfX: Float
        var halfZ: Float

        init(_ s: StageShelf, grown: Float = 0) {
            centre = SIMD2<Float>(s.centre.x, s.centre.z)
            x = SIMD2<Float>(cos(s.yaw), -sin(s.yaw))
            z = SIMD2<Float>(sin(s.yaw), cos(s.yaw))
            halfX = s.width / 2 + grown
            halfZ = s.depth / 2 + grown
        }

        func local(_ p: SIMD2<Float>) -> SIMD2<Float> { SIMD2<Float>(simd_dot(p - centre, x), simd_dot(p - centre, z)) }
        func world(_ q: SIMD2<Float>) -> SIMD2<Float> { centre + x * q.x + z * q.y }

        func holds(_ p: SIMD2<Float>) -> Bool { let q = local(p); return abs(q.x) < halfX && abs(q.y) < halfZ }

        /// How far along the line from a to b it first goes in (0 to 1), or nil if it misses.
        func enters(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float? {
            let p = local(a), d = local(b) - p
            var near: Float = 0, far: Float = 1
            for (o, v, h) in [(p.x, d.x, halfX), (p.y, d.y, halfZ)] {
                if abs(v) < 1e-6 { if abs(o) >= h { return nil } else { continue } }
                let t1 = (-h - o) / v, t2 = (h - o) / v
                near = max(near, min(t1, t2)); far = min(far, max(t1, t2))
            }
            return near < far - 1e-4 ? near : nil
        }

        /// Its corners, in order round, a little way out.
        var corners: [SIMD2<Float>] {
            let e: Float = 0.05
            return [(-1, -1), (1, -1), (1, 1), (-1, 1)].map { world(SIMD2<Float>(Float($0.0) * (halfX + e), Float($0.1) * (halfZ + e))) }
        }
    }

    /// A wall's direction into the room you're in.
    private func inward(_ w: StageWall) -> SIMD2<Float> {
        simd_dot(you - SIMD2<Float>(w.centre.x, w.centre.z), w.normal) < 0 ? -w.normal : w.normal
    }

    /// What to move by so that a body standing at `p` is clear of everything. Zero if it already is.
    func push(_ b: Body, at p: SIMD2<Float>, yaw: Float, tail: Float = 0.5) -> SIMD2<Float> {
        guard !isEmpty else { return SIMD2<Float>(0, 0) }
        var q = p
        for _ in 0..<2 {
            for s in blocks where stops(s, b) {
                let r = Rect(s), at = r.local(q), part = s.centre.y - floorY < b.height * 0.6 ? b.feet : 1
                let toX = at.x >= 0 ? -r.x : r.x, toZ = at.y >= 0 ? -r.z : r.z
                let inX = r.halfX + StageSpace.reach(b, yaw: yaw, towards: toX, tail: max(tail, part), part: part) - abs(at.x)
                let inZ = r.halfZ + StageSpace.reach(b, yaw: yaw, towards: toZ, tail: max(tail, part), part: part) - abs(at.y)
                guard inX > 0, inZ > 0 else { continue }
                q -= inX < inZ ? toX * inX : toZ * inZ
            }
            for w in walls {
                let n = inward(w), c = SIMD2<Float>(w.centre.x, w.centre.z), d = simd_dot(q - c, n)
                guard d > -0.9, abs(simd_dot(q - c, SIMD2<Float>(-n.y, n.x))) < w.width / 2 + 0.25 else { continue }
                let need = StageSpace.reach(b, yaw: yaw, towards: -n, tail: tail)
                if d < need { q += n * (need - d) }
            }
        }
        return q - p
    }

    /// How much of a body standing at `p` would be inside walls and furniture, in metres, all added up. (Pushed from two
    /// sides at once, something wedged between them wouldn't move at all, so `push` can't tell you this.)
    func overlap(_ b: Body, at p: SIMD2<Float>, yaw: Float, tail: Float = 0.5) -> Float {
        var total: Float = 0
        for s in blocks where stops(s, b) {
            let r = Rect(s), at = r.local(p), part = s.centre.y - floorY < b.height * 0.6 ? b.feet : 1
            let toX = at.x >= 0 ? -r.x : r.x, toZ = at.y >= 0 ? -r.z : r.z
            let inX = r.halfX + StageSpace.reach(b, yaw: yaw, towards: toX, tail: max(tail, part), part: part) - abs(at.x)
            let inZ = r.halfZ + StageSpace.reach(b, yaw: yaw, towards: toZ, tail: max(tail, part), part: part) - abs(at.y)
            if inX > 0, inZ > 0 { total += min(inX, inZ) }
        }
        for w in walls {
            let n = inward(w), c = SIMD2<Float>(w.centre.x, w.centre.z), d = simd_dot(p - c, n)
            guard d > -0.9, abs(simd_dot(p - c, SIMD2<Float>(-n.y, n.x))) < w.width / 2 + 0.25 else { continue }
            total += max(0, StageSpace.reach(b, yaw: yaw, towards: -n, tail: tail) - d)
        }
        return total
    }

    /// Whether there's a wall between you and a spot.
    private func behind(_ p: SIMD2<Float>) -> Bool {
        walls.contains { w in
            let n = inward(w), c = SIMD2<Float>(w.centre.x, w.centre.z), a = simd_dot(you - c, n), b = simd_dot(p - c, n)
            return a > 0 && b < 0 && simd_length(you + (p - you) * (a / (a - b)) - c) < w.width / 2 + 0.3
        }
    }

    /// A spot someone has pointed at, brought back in front of any wall it's behind and off any furniture it's under.
    func goal(_ p: SIMD2<Float>, from a: SIMD2<Float>, _ b: Body) -> SIMD2<Float> {
        guard !isEmpty else { return p }
        var to = p
        for w in walls {
            let n = inward(w), c = SIMD2<Float>(w.centre.x, w.centre.z)
            let da = simd_dot(a - c, n), dp = simd_dot(to - c, n)
            guard da > 0, dp < 0 else { continue }
            let hit = a + (to - a) * (da / (da - dp))
            if simd_length(hit - c) < w.width / 2 + 0.3 { to = hit }
        }
        let way = to - a
        return to + push(b, at: to, yaw: simd_length(way) > 0.05 ? atan2(way.x, way.y) : 0, tail: 0.3)
    }

    /// Whether a spot is this side of every wall near it.
    private func inside(_ p: SIMD2<Float>) -> Bool {
        !walls.contains { w in
            let n = inward(w), d = p - SIMD2<Float>(w.centre.x, w.centre.z), out = simd_dot(d, n)
            return out > -0.9 && out < 0.12 && abs(simd_dot(d, SIMD2<Float>(-n.y, n.x))) < w.width / 2 + 0.25
        }
    }

    /// The way from `a` to `goal`: straight there if nothing is in between, or else round the corners of the furniture,
    /// the shortest way there is.
    func path(from a: SIMD2<Float>, to goal: SIMD2<Float>, _ b: Body) -> [SIMD2<Float>] {
        let clear = max(b.halfWidth, b.halfLength * b.feet * 0.5) + 0.1
        var wide: [Rect] = [], slim: [Rect] = []
        for s in blocks where stops(s, b) {
            let bare = Rect(s)
            func beyond(_ p: SIMD2<Float>) -> Float { let q = bare.local(p); return max(abs(q.x) - bare.halfX, abs(q.y) - bare.halfZ) }
            let here = beyond(a)
            guard here > 0.02 else { continue }                 // standing on it: just walk off
            wide.append(Rect(s, grown: clear))
            slim.append(Rect(s, grown: max(0, min(clear - 0.1, here - 0.02, beyond(goal) - 0.02))))
        }
        func free(_ p: SIMD2<Float>, _ q: SIMD2<Float>) -> Bool { !slim.contains { $0.enters(p, q) != nil } }
        if free(a, goal) { return [goal] }
        let corners = wide.flatMap(\.corners).filter { c in inside(c) && !slim.contains { $0.holds(c) } }
        let places = [a, goal] + corners
        var far = [Float](repeating: .greatestFiniteMagnitude, count: places.count), from = [Int](repeating: -1, count: places.count)
        var left = Set(places.indices)
        far[0] = 0
        while let i = left.min(by: { far[$0] < far[$1] }), far[i] < .greatestFiniteMagnitude, i != 1 {
            left.remove(i)
            for j in left {
                let d = far[i] + simd_length(places[j] - places[i])
                if d < far[j], free(places[i], places[j]) { far[j] = d; from[j] = i }
            }
        }
        guard far[1] < .greatestFiniteMagnitude else { return [goal] }
        var out: [SIMD2<Float>] = [], i = 1
        while i > 0 { out.append(places[i]); i = from[i] }
        return out.reversed()
    }

    /// The best place for something new to stand: near where you're pointing, clear of walls and furniture, not hidden
    /// behind anything, and all of it in the picture.
    /// - Parameters:
    ///   - closest: how near it may come, so it isn't on your toes.
    ///   - turns: ways it may face, as angles from facing you, the best liked first.
    ///   - half: half the width of the picture a metre away.
    func spot(for b: Body, near ideal: SIMD2<Float>, looking: SIMD2<Float>, closest: Float, turns: [Float], half: Float) -> (at: SIMD2<Float>, yaw: Float) {
        let right = SIMD2<Float>(-looking.y, looking.x), far = max(closest + 0.01, min(4.6, closest + 3))
        var best: (Float, SIMD2<Float>, Float)?
        for d in stride(from: closest, through: far, by: 0.25) {
            for bearing in stride(from: Float(-0.3), through: 0.301, by: 0.1) {
                let p = you + (looking * cos(bearing) + right * sin(bearing)) * d
                let facing = atan2(you.x - p.x, you.y - p.y)
                // on the other side of a wall, or behind the wardrobe, nobody would see it
                var hidden: Float = behind(p) ? 9 : 0
                for s in blocks where s.centre.y - floorY > 0.25 && b.lift < s.centre.y - floorY && Rect(s).enters(you, p) != nil { hidden += 1.1 }
                for (i, t) in turns.enumerated() {
                    // head-on, a long animal is only a face: that's for when nothing else fits
                    let liked = Float(i) * 0.06 + (t == 0 && i > 0 ? 0.5 : 0)
                    let yaw = facing + t
                    let ahead = SIMD2<Float>(sin(yaw), cos(yaw)), side = SIMD2<Float>(cos(yaw), -sin(yaw))
                    // how far a part of it would stick out of the picture; what's nearer looks bigger, so it sticks out sooner
                    func out(_ q: SIMD2<Float>) -> Float { max(0, abs(simd_dot(q - you, right)) - max(0, simd_dot(q - you, looking) - 0.15) * half * 0.86) }
                    // nobody minds a tail that leaves the picture, but the head has to be in it
                    let over = out(p + ahead * (b.halfLength * 1.12)) * 4 + out(p - ahead * (b.halfLength * 0.8)) * 0.7
                        + max(out(p + side * b.halfWidth), out(p - side * b.halfWidth))
                    let score = overlap(b, at: p, yaw: yaw, tail: 0.85) * 4 + hidden + over + simd_length(p - ideal) * 0.4 + liked
                    if score < best?.0 ?? .greatestFiniteMagnitude { best = (score, p, yaw) }
                }
            }
        }
        return best.map { ($0.1, $0.2) } ?? (ideal, atan2(you.x - ideal.x, you.y - ideal.y))
    }

    /// How far it is from `p` in the direction `dir` to a wall, up to `limit`.
    func ahead(of p: SIMD2<Float>, _ dir: SIMD2<Float>, limit: Float = 6) -> Float {
        var best = limit
        for w in walls {
            let n = inward(w), c = SIMD2<Float>(w.centre.x, w.centre.z), facing = simd_dot(dir, n)
            guard facing < -0.15 else { continue }
            let d = simd_dot(c - p, n) / facing
            if d > 0, d < best, simd_length(p + dir * d - c) < w.width / 2 + 0.5 { best = d }
        }
        return best
    }

    /// The nearest edge of any furniture from `p` in the direction `dir`, or nil if there's none within `limit`.
    func furniture(from p: SIMD2<Float>, _ dir: SIMD2<Float>, limit: Float = 4) -> Float? {
        var best: Float?
        for s in blocks {
            guard let t = Rect(s).enters(p, p + dir * limit) else { continue }
            best = min(best ?? .greatestFiniteMagnitude, t * limit)
        }
        return best
    }
}
