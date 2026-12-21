import Foundation

/// Plan geometry shared by the 3D view, the floor plan, the fit check and every export.
/// Mirrors tools/cutaway_ref.py and docs/assets/cutaway.js.
enum Geometry {
    static let wallThickness = 0.10

    static func area(_ p: [Pt]) -> Double {
        guard p.count >= 3 else { return 0 }
        var s = 0.0
        for i in p.indices { let a = p[i], b = p[(i + 1) % p.count]; s += a.x * b.y - b.x * a.y }
        return abs(s) / 2
    }

    static func perimeter(_ p: [Pt]) -> Double {
        guard p.count >= 2 else { return 0 }
        return p.indices.reduce(0) { $0 + p[$1].distance(to: p[($1 + 1) % p.count]) }
    }

    static func contains(_ poly: [Pt], _ q: Pt) -> Bool {
        guard poly.count >= 3 else { return false }
        var hit = false
        var j = poly.count - 1
        for i in poly.indices {
            let a = poly[i], b = poly[j]
            if (a.y > q.y) != (b.y > q.y), q.x < (b.x - a.x) * (q.y - a.y) / (b.y - a.y) + a.x { hit.toggle() }
            j = i
        }
        return hit
    }

    static func bounds(_ pts: [Pt]) -> (min: Pt, max: Pt) {
        guard let f = pts.first else { return (Pt(x: -1, y: -1), Pt(x: 1, y: 1)) }
        var lo = f, hi = f
        for p in pts { lo.x = min(lo.x, p.x); lo.y = min(lo.y, p.y); hi.x = max(hi.x, p.x); hi.y = max(hi.y, p.y) }
        return (lo, hi)
    }

    /// Unit direction along a wall and the unit normal pointing out of the room.
    static func frame(of wall: Wall, in room: Room) -> (d: Pt, n: Pt, length: Double) {
        let d = wall.direction
        var n = Pt(x: -d.y, y: d.x)
        let mid = (wall.a + wall.b) * 0.5
        if room.floor.count >= 3 {
            if contains(room.floor, mid + n * 0.05) { n = n * -1 }
        } else if (mid - room.centre).dot(n) < 0 {
            n = n * -1
        }
        return (d, n, wall.length)
    }

    /// Solid parts of a wall around its openings: (u0, u1, z0, z1) along and up the wall.
    static func wallPieces(_ wall: Wall, _ openings: [Opening]) -> [(u0: Double, u1: Double, z0: Double, z1: Double)] {
        let L = wall.length, H = wall.height
        let cuts = openings
            .map { (max(0, $0.offset - $0.width / 2), min(L, $0.offset + $0.width / 2), max(0, $0.bottom), min(H, $0.bottom + $0.height)) }
            .filter { $0.1 - $0.0 >= 0.01 }
            .sorted { $0.0 < $1.0 }
        var out: [(Double, Double, Double, Double)] = []
        var u = 0.0
        for c in cuts {
            var u0 = c.0
            if u0 > u + 1e-3 { out.append((u, u0, 0, H)) }
            u0 = max(u0, u)
            if c.1 > u0 {
                if c.2 > 1e-3 { out.append((u0, c.1, 0, c.2)) }
                if c.3 < H - 1e-3 { out.append((u0, c.1, c.3, H)) }
            }
            u = max(u, c.1)
        }
        if u < L - 1e-3 { out.append((u, L, 0, H)) }
        return out.map { (u0: $0.0, u1: $0.1, z0: $0.2, z1: $0.3) }
    }

    /// Posts that fill the outside corner where two walls meet.
    static func cornerPosts(_ room: Room) -> [(c: Pt, n1: Pt, n2: Pt, h: Double, wall: Int)] {
        var ends: [(Pt, Pt, Double, Int)] = []
        for (i, w) in room.walls.enumerated() {
            let n = frame(of: w, in: room).n
            ends.append((w.a, n, w.height, i))
            ends.append((w.b, n, w.height, i))
        }
        var out: [(c: Pt, n1: Pt, n2: Pt, h: Double, wall: Int)] = []
        for j in ends.indices {
            for k in ends.indices where k > j {
                let (p1, n1, h1, i1) = ends[j], (p2, n2, h2, i2) = ends[k]
                if i1 == i2 || p1.distance(to: p2) > 0.15 || abs(n1.cross(n2)) < 0.3 { continue }
                out.append((c: (p1 + p2) * 0.5, n1: n1, n2: n2, h: min(h1, h2), wall: i1))
            }
        }
        return out
    }

    // ---------------------------------------------------------------- segments and boxes
    static func segmentsIntersect(_ p1: Pt, _ p2: Pt, _ q1: Pt, _ q2: Pt) -> Bool {
        let r = p2 - p1, s = q2 - q1, denom = r.cross(s)
        if abs(denom) < 1e-12 { return false }
        let t = (q1 - p1).cross(s) / denom, u = (q1 - p1).cross(r) / denom
        return t > 1e-6 && t < 1 - 1e-6 && u > 1e-6 && u < 1 - 1e-6
    }

    static func pointSegmentDistance(_ p: Pt, _ a: Pt, _ b: Pt) -> Double {
        let v = b - a, len2 = v.dot(v)
        let t = len2 > 0 ? max(0, min(1, (p - a).dot(v) / len2)) : 0
        return p.distance(to: a + v * t)
    }

    /// Distance from a point to an item's footprint (0 inside it).
    static func distance(_ p: Pt, toBox it: Item) -> Double {
        let local = (p - it.centre).rotated(by: -it.angle)
        return Pt(x: max(0, abs(local.x) - it.width / 2), y: max(0, abs(local.y) - it.depth / 2)).length
    }

    /// How far a ray from p along dir travels before it meets the outline, or nil if it never does.
    static func rayDistance(from p: Pt, along dir: Pt, to poly: [Pt]) -> Double? {
        var best: Double? = nil
        let n = poly.count
        guard n >= 2 else { return nil }
        for i in 0..<n {
            let a = poly[i], b = poly[(i + 1) % n]
            let e = b - a
            let den = dir.cross(e)
            guard abs(den) > 1e-12 else { continue }
            let t = (a - p).cross(e) / den
            let u = (a - p).cross(dir) / den
            if t > 1e-9 && u >= -1e-9 && u <= 1 + 1e-9 { best = min(best ?? t, t) }
        }
        return best
    }

    static func segmentDistance(_ a1: Pt, _ a2: Pt, _ b1: Pt, _ b2: Pt) -> Double {
        if segmentsIntersect(a1, a2, b1, b2) { return 0 }
        return min(pointSegmentDistance(a1, b1, b2), pointSegmentDistance(a2, b1, b2),
                   pointSegmentDistance(b1, a1, a2), pointSegmentDistance(b2, a1, a2))
    }

    /// Separating-axis test for two convex polygons (here: rotated rectangles).
    static func overlap(_ a: [Pt], _ b: [Pt], margin: Double = 0.005) -> Bool {
        for poly in [a, b] {
            for i in poly.indices {
                let e = poly[(i + 1) % poly.count] - poly[i]
                let axis = Pt(x: -e.y, y: e.x).normalized
                let pa = a.map { $0.dot(axis) }, pb = b.map { $0.dot(axis) }
                if pa.max()! <= pb.min()! + margin || pb.max()! <= pa.min()! + margin { return false }
            }
        }
        return true
    }

    static func selfIntersects(_ p: [Pt]) -> Bool {
        let n = p.count
        for i in 0..<n {
            for j in (i + 1)..<n {
                if j - i <= 1 || (i == 0 && j == n - 1) { continue }
                if segmentsIntersect(p[i], p[(i + 1) % n], p[j], p[(j + 1) % n]) { return true }
            }
        }
        return false
    }

    // ---------------------------------------------------------------- tracing with any iPhone
    // Mirrors tools/trace_math.py line for line; CutawayTests checks the two agree.

    /// The room's main wall direction: walls at right angles agree once their angles are multiplied by four.
    static func mainDirection(_ p: [Pt]) -> Double {
        var sx = 0.0, sy = 0.0
        for i in p.indices {
            let a = p[i], b = p[(i + 1) % p.count]
            let ang = atan2(b.y - a.y, b.x - a.x) * 4
            let length = a.distance(to: b)
            sx += cos(ang) * length
            sy += sin(ang) * length
        }
        return atan2(sy, sx) / 4
    }

    /// Square up a hand-traced outline. Walls within `tolerance` of a right angle to the room's main direction
    /// turn exactly onto it, about their midpoints, and each corner moves to where its two walls now meet.
    /// Walls further off (a bay, a slanted wall) keep their angle. Returns the outline unchanged if a corner would
    /// move more than `maxShift` metres, the area would change by more than a tenth, or the outline would cross itself.
    static func squaredUp(_ p: [Pt], tolerance: Double = 7 * .pi / 180, maxShift: Double = 0.3) -> [Pt] {
        let n = p.count
        guard n >= 3 else { return p }
        let main = mainDirection(p)
        var lines: [(m: Pt, d: Pt)] = []
        for i in 0..<n {
            let a = p[i], b = p[(i + 1) % n]
            let ang = atan2(b.y - a.y, b.x - a.x)
            let q = (ang - main) / (.pi / 2)
            let k = q.rounded()
            let off = (q - k) * (.pi / 2)
            let snapped = abs(off) <= tolerance ? main + k * (.pi / 2) : ang
            lines.append(((a + b) * 0.5, Pt(x: cos(snapped), y: sin(snapped))))
        }
        var out: [Pt] = []
        for j in 0..<n {
            let l1 = lines[(j + n - 1) % n]          // the wall that ends at corner j
            let l2 = lines[j]                        // the wall that starts there
            let den = l1.d.cross(l2.d)
            if abs(den) < 0.2 {                      // nearly straight on: keep the corner, moved onto both walls
                let c = p[j]
                let c1 = l1.m + l1.d * (c - l1.m).dot(l1.d)
                let c2 = l2.m + l2.d * (c - l2.m).dot(l2.d)
                out.append((c1 + c2) * 0.5)
            } else {
                let t = (l2.m - l1.m).cross(l2.d) / den
                out.append(l1.m + l1.d * t)
            }
        }
        for j in 0..<n where out[j].distance(to: p[j]) > maxShift { return p }
        let a0 = area(p), a1 = area(out)
        if a0 <= 0 || abs(a1 - a0) / a0 > 0.1 { return p }
        if selfIntersects(out) { return p }
        return out
    }

    /// Where the camera's centre line meets a wall standing on a traced outline.
    struct WallHit: Equatable {
        var wall: Int
        /// Distance along the wall from its first corner, metres.
        var u: Double
        /// Height above the floor, metres.
        var z: Double
        /// Distance from the camera along the ray.
        var t: Double
    }

    /// origin and direction are ARKit world vectors (x, y up, z). Returns the nearest wall in front of the camera.
    static func wallHit(origin: SIMD3<Double>, direction: SIMD3<Double>, floorY: Double, outline: [Pt],
                        margin: Double = 0.05) -> WallHit? {
        let o = Pt(x: origin.x, y: origin.z), d = Pt(x: direction.x, y: direction.z)
        var best: WallHit? = nil
        let n = outline.count
        for i in 0..<n {
            let a = outline[i], b = outline[(i + 1) % n]
            let length = a.distance(to: b)
            if length < 1e-6 { continue }
            let w = Pt(x: (b.x - a.x) / length, y: (b.y - a.y) / length)
            let nrm = Pt(x: -w.y, y: w.x)
            let nd = nrm.dot(d)
            if abs(nd) < 1e-6 { continue }
            let t = nrm.dot(a - o) / nd
            if t <= 0.05 { continue }
            let h = o + d * t
            let u = (h - a).dot(w)
            if u < -margin || u > length + margin { continue }
            if best == nil || t < best!.t {
                best = WallHit(wall: i, u: max(0, min(length, u)), z: (origin.y + direction.y * t) - floorY, t: t)
            }
        }
        return best
    }

    enum OpeningProblem: Error, Equatable {
        case differentWalls, tooNarrow, tooShort
        var message: String {
            switch self {
            case .differentWalls: return "Both corners need to be on the same wall. Start again from this corner."
            case .tooNarrow: return "That's too narrow for a door or window. Aim at opposite corners."
            case .tooShort: return "That's too short for a window. Aim at a top corner and the opposite bottom corner."
            }
        }
    }

    /// A door or window from two opposite corners aimed at on the same wall. Two corners both down at the
    /// floor make a door of standard height, marked estimated.
    static func opening(from first: WallHit, _ second: WallHit, roomHeight: Double) -> Result<Opening, OpeningProblem> {
        if first.wall != second.wall { return .failure(.differentWalls) }
        let u0 = min(first.u, second.u), u1 = max(first.u, second.u)
        let z0 = max(0, min(first.z, second.z))
        let z1 = min(roomHeight, max(first.z, second.z))
        let width = u1 - u0
        if width < 0.25 { return .failure(.tooNarrow) }
        let doorKind: OpeningKind = width < 2.4 ? .door : .opening
        if z1 < 0.12 {
            let h = min(2.03, roomHeight - 0.05)
            return .success(Opening(kind: doorKind, wall: first.wall, offset: (u0 + u1) / 2, width: width,
                                    bottom: 0, height: h, evidence: .estimated))
        }
        if z1 - z0 < 0.2 { return .failure(.tooShort) }
        if z0 < 0.12 {
            return .success(Opening(kind: doorKind, wall: first.wall, offset: (u0 + u1) / 2, width: width,
                                    bottom: 0, height: z1, evidence: .measured))
        }
        return .success(Opening(kind: .window, wall: first.wall, offset: (u0 + u1) / 2, width: width,
                                bottom: z0, height: z1 - z0, evidence: .measured))
    }

    // ---------------------------------------------------------------- tidying a fresh scan
    /// Turn the room so its main walls line up with the plan's axes, and centre it on the origin.
    static func normalized(_ room: Room) -> Room {
        var r = room
        var sx = 0.0, sy = 0.0
        for w in r.walls {
            let a = atan2(w.b.y - w.a.y, w.b.x - w.a.x) * 4      // walls at right angles agree after ×4
            sx += cos(a) * w.length; sy += sin(a) * w.length
        }
        let turn = (sx == 0 && sy == 0) ? 0 : -atan2(sy, sx) / 4
        func f(_ p: Pt) -> Pt { p.rotated(by: turn) }
        r.floor = r.floor.map(f)
        r.walls = r.walls.map { var w = $0; w.a = f(w.a); w.b = f(w.b); return w }
        r.items = r.items.map { var i = $0; i.centre = f(i.centre); i.angle += turn; return i }
        let (lo, hi) = bounds(r.floor.isEmpty ? r.walls.flatMap { [$0.a, $0.b] } : r.floor)
        let c = (lo + hi) * 0.5
        r.floor = r.floor.map { $0 - c }
        r.walls = r.walls.map { var w = $0; w.a = w.a - c; w.b = w.b - c; return w }
        r.items = r.items.map { var i = $0; i.centre = i.centre - c; return i }
        return r
    }

    /// Floor outline from walls that roughly join end to end, for scans without a floor polygon.
    static func chain(_ walls: [Wall], tolerance: Double = 0.35) -> [Pt]? {
        guard walls.count >= 3 else { return nil }
        var used = Set<Int>([0])
        var poly = [walls[0].a, walls[0].b]
        while used.count < walls.count {
            let end = poly[poly.count - 1]
            var best: (Int, Bool, Double)? = nil
            for (i, w) in walls.enumerated() where !used.contains(i) {
                let da = w.a.distance(to: end), db = w.b.distance(to: end)
                if da < tolerance, da < (best?.2 ?? .infinity) { best = (i, true, da) }
                if db < tolerance, db < (best?.2 ?? .infinity) { best = (i, false, db) }
            }
            guard let b = best else { break }
            used.insert(b.0)
            poly.append(b.1 ? walls[b.0].b : walls[b.0].a)
        }
        if let f = poly.first, let l = poly.last, f.distance(to: l) < tolerance { poly.removeLast() }
        return poly.count >= 3 && area(poly) > 0.5 ? poly : nil
    }

    static func convexHull(_ pts: [Pt]) -> [Pt] {
        let p = pts.sorted { $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x }
        guard p.count >= 3 else { return p }
        func half(_ s: [Pt]) -> [Pt] {
            var h: [Pt] = []
            for q in s {
                while h.count >= 2, (h[h.count - 1] - h[h.count - 2]).cross(q - h[h.count - 2]) <= 0 { h.removeLast() }
                h.append(q)
            }
            return h
        }
        let lower = half(p), upper = half(p.reversed())
        return Array(lower.dropLast()) + Array(upper.dropLast())
    }

    /// Ear-clipping triangulation for simple polygons, for the OBJ floor.
    static func triangulate(_ poly: [Pt]) -> [(Int, Int, Int)] {
        guard poly.count >= 3 else { return [] }
        var idx = Array(poly.indices)
        var s = 0.0
        for i in poly.indices { s += poly[i].cross(poly[(i + 1) % poly.count]) }
        if s < 0 { idx.reverse() }
        var tris: [(Int, Int, Int)] = []
        var guardCount = 0
        while idx.count > 3, guardCount < 10_000 {
            guardCount += 1
            var clipped = false
            for k in idx.indices {
                let i0 = idx[(k + idx.count - 1) % idx.count], i1 = idx[k], i2 = idx[(k + 1) % idx.count]
                let a = poly[i0], b = poly[i1], c = poly[i2]
                if (b - a).cross(c - b) <= 1e-12 { continue }
                let blocked = idx.contains { j in
                    guard j != i0, j != i1, j != i2 else { return false }
                    let p = poly[j]
                    return (b - a).cross(p - a) >= 0 && (c - b).cross(p - b) >= 0 && (a - c).cross(p - c) >= 0
                }
                if blocked { continue }
                tris.append((i0, i1, i2))
                idx.remove(at: k)
                clipped = true
                break
            }
            if !clipped { break }
        }
        if idx.count == 3 { tris.append((idx[0], idx[1], idx[2])) }
        return tris
    }
}
