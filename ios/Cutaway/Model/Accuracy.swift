import Foundation

/// How exact each number is, after blender-anything: every size carries a standard error ("a desk that is 1.40 m ± 2 cm
/// and one that is 1.40 m ± 30 cm are different facts"), a walk round a room is checked by finishing where it started,
/// a tape measure beats any scan, and a second measurement is a check rather than something to average away.
/// tools/trace_math.py holds the reference for the maths here.
enum Accuracy {
    // MARK: standard errors

    /// Typical standard errors when nothing more specific is known. LiDAR "measured" follows blender-anything's test
    /// against a survey scanner (iPad LiDAR: 2.2 cm typical on wall-to-wall distances); the others are cautious.
    static func defaultError(_ e: Evidence) -> Double {
        switch e {
        case .measured: return 0.025
        case .estimated: return 0.06
        case .guessed: return 0.15
        }
    }

    /// RoomPlan's own confidence, as a standard error.
    static func lidarError(_ e: Evidence) -> Double {
        switch e {
        case .measured: return 0.025
        case .estimated: return 0.05
        case .guessed: return 0.10
        }
    }

    /// Where a corner tapped on the floor lands, give or take: about a quarter of a degree of wobble in the aim, and
    /// a floor plane 1 cm out, both growing with distance and with how low the ray meets the floor. Close and steep
    /// is exact; far and shallow is weak.
    static func tapError(cameraHeight: Double, distance: Double) -> Double {
        let h = max(0.3, cameraHeight)
        let aim = 0.004 * (h * h + distance * distance) / h
        let floor = 0.01 * distance / h
        return (aim * aim + floor * floor + 0.005 * 0.005).squareRoot()
    }

    /// Above this, a tap is weak, like blender-anything's WEAK DEPTH warning: walk closer.
    static let weakTap = 0.04

    /// A length typed after measuring with a tape.
    static let tapeError = 0.005

    static func wallError(_ w: Wall) -> Double { w.error ?? defaultError(w.evidence) }
    static func openingError(_ o: Opening) -> Double { o.error ?? defaultError(o.evidence) }
    static func itemError(_ i: Item) -> Double { i.planned ? 0 : (i.error ?? defaultError(i.evidence)) }

    static func heightError(_ room: Room) -> Double {
        if let e = room.heightError { return e }
        let ws = room.walls.map(wallError).sorted()
        return ws.isEmpty ? 0.05 : ws[ws.count / 2]
    }

    /// The typical (median) standard error of the walls.
    static func typicalWallError(_ room: Room) -> Double {
        let ws = room.walls.map(wallError).sorted()
        return ws.isEmpty ? defaultError(.estimated) : ws[ws.count / 2]
    }

    /// Standard error of each floor corner: from the tracing where it worked them out, otherwise from the walls (a
    /// wall's length error comes from both its ends, so each end has about 1/√2 of it).
    static func cornerErrors(_ room: Room) -> [Double] {
        if let e = room.floorErrors, e.count == room.floor.count { return e }
        return Array(repeating: typicalWallError(room) / 2.0.squareRoot(), count: room.floor.count)
    }

    /// Standard error of the floor area, from the corners' errors. To first order, moving a corner changes the area
    /// by half the distance between its two neighbours times how far it moves.
    static func areaError(_ room: Room) -> Double {
        areaError(room.floor, cornerErrors(room))
    }

    static func areaError(_ p: [Pt], _ sigmas: [Double]) -> Double {
        let n = p.count
        guard n >= 3, sigmas.count == n else { return 0 }
        var sum = 0.0
        for i in 0..<n {
            let g = 0.5 * p[(i + 1) % n].distance(to: p[(i + n - 1) % n])
            sum += g * g * sigmas[i] * sigmas[i]
        }
        return sum.squareRoot()
    }

    /// The smallest and largest wall errors, for "Walls ± 2 to 4 cm".
    static func wallErrorRange(_ room: Room) -> (Double, Double)? {
        let ws = room.walls.map(wallError)
        guard let lo = ws.min(), let hi = ws.max() else { return nil }
        return (lo, hi)
    }

    /// Every number with its error written in, for files that leave the app.
    static func filledIn(_ room: Room) -> Room {
        var r = room
        r.walls = r.walls.map { var w = $0; w.error = wallError($0); return w }
        r.openings = r.openings.map { var o = $0; o.error = openingError($0); return o }
        r.items = r.items.map { var i = $0; if !i.planned { i.error = itemError($0) }; return i }
        r.heightError = heightError(room)
        r.floorErrors = cornerErrors(room)
        return r
    }

    // MARK: finishing where you started

    /// The surveyor's compass rule. Tapping the first corner again at the end shows how far tracking drifted on the
    /// way round. Each corner moves back by that drift in proportion to how far along the walk it was tapped, so the
    /// outline closes exactly. Returns the corners and the length of the drift found.
    static func closeLoop(_ corners: [Pt], returnedTo q: Pt) -> (corners: [Pt], misclosure: Double) {
        guard corners.count >= 3 else { return (corners, 0) }
        let e = q - corners[0]
        var legs: [Double] = []
        for i in 1..<corners.count { legs.append(corners[i].distance(to: corners[i - 1])) }
        legs.append(q.distance(to: corners[corners.count - 1]))
        let total = legs.reduce(0, +)
        guard total > 1e-9 else { return (corners, e.length) }
        var out = [corners[0]]
        var run = 0.0
        for i in 1..<corners.count {
            run += legs[i - 1]
            out.append(corners[i] - e * (run / total))
        }
        return (out, e.length)
    }

    // MARK: a tape measure

    /// The whole room made larger or smaller by `k`, about its middle. Furniture you are trying keeps the size you
    /// gave it; everything that was measured changes with the room.
    static func scaled(_ room: Room, by k: Double) -> Room {
        var r = room
        r.floor = r.floor.map { $0 * k }
        r.walls = r.walls.map { w in
            var w = w
            w.a = w.a * k; w.b = w.b * k; w.height *= k
            return w
        }
        r.height *= k
        r.openings = r.openings.map { o in
            var o = o
            o.offset *= k; o.width *= k; o.bottom *= k; o.height *= k
            return o
        }
        r.items = r.items.map { it in
            var it = it
            it.x *= k; it.y *= k
            if !it.planned { it.width *= k; it.depth *= k; it.height *= k; it.bottom *= k }
            return it
        }
        return r
    }

    /// The room after checking one size with a tape. `wall` is a wall's index, or nil for the ceiling height.
    /// Correcting a wall scales the whole room; correcting the ceiling sets the height alone.
    static func checked(_ room: Room, wall: Int?, tape: Double, correct: Bool) -> Room {
        let app: Double
        let what: String
        if let i = wall, room.walls.indices.contains(i) {
            app = room.walls[i].length
            what = "Wall \(i + 1)"
        } else {
            app = room.height
            what = "Ceiling"
        }
        guard app > 0, tape > 0 else { return room }
        var r = room
        if correct {
            if let i = wall, room.walls.indices.contains(i) {
                r = scaled(room, by: tape / app)
                r.walls[i].error = tapeError
            } else {
                let k = tape / app
                r.height = tape
                r.walls = r.walls.map { var w = $0; w.height *= k; return w }
                r.openings = r.openings.map { o in
                    var o = o
                    if o.bottom + o.height > tape { o.height = max(0.1, tape - o.bottom) }
                    return o
                }
                r.heightError = tapeError
            }
        }
        r.tapeCheck = TapeCheck(what: what, app: app, tape: tape, applied: correct)
        return r
    }

    // MARK: a second measurement

    /// Pairs the walls of two measurements of one room by their lengths: the turn and direction round the room that
    /// make the lengths agree best. For each wall of `a`, the index of its wall in `b`; nil if the counts differ.
    static func matchWalls(_ a: [Double], _ b: [Double]) -> [Int]? {
        let n = a.count
        guard n == b.count, n > 0 else { return nil }
        var best: (cost: Double, idx: [Int])? = nil
        for reverse in [false, true] {
            let order = reverse ? Array((0..<n).reversed()) : Array(0..<n)
            for s in 0..<n {
                let idx = (0..<n).map { order[($0 + s) % n] }
                let cost = (0..<n).reduce(0.0) { $0 + (a[$1] - b[idx[$1]]) * (a[$1] - b[idx[$1]]) }
                if best == nil || cost < best!.cost - 1e-12 { best = (cost, idx) }
            }
        }
        return best?.idx
    }

    struct Pair: Identifiable {
        var id: String { name }
        var name: String
        var mine: Double
        var theirs: Double
        /// Twice the combined standard error: a difference bigger than this is worth checking with a tape.
        var allowed: Double
        var difference: Double { mine - theirs }
        var check: Bool { abs(difference) > allowed }
    }

    struct Comparison {
        var walls: [Pair]
        var totals: [Pair]
        /// Wall counts, when they differ and only the totals can be compared.
        var counts: (Int, Int)?
        var toCheck: Int { (walls + totals).filter(\.check).count }
        var typicalDifference: Double? {
            let d = walls.map { abs($0.difference) }.sorted()
            return d.isEmpty ? nil : d[d.count / 2]
        }
    }

    /// Two measurements of the same room, side by side, like blender-anything checking a solve against a scan:
    /// differences bigger than both measurements' errors are marked to check, not averaged away.
    static func compare(_ a: Room, with b: Room) -> Comparison {
        func pair(_ name: String, _ x: Double, _ y: Double, _ sx: Double, _ sy: Double) -> Pair {
            Pair(name: name, mine: x, theirs: y, allowed: 2 * (sx * sx + sy * sy).squareRoot())
        }
        var walls: [Pair] = []
        var counts: (Int, Int)? = nil
        if let idx = matchWalls(a.walls.map(\.length), b.walls.map(\.length)) {
            for (i, j) in idx.enumerated() {
                walls.append(pair("Wall \(i + 1)", a.walls[i].length, b.walls[j].length, wallError(a.walls[i]), wallError(b.walls[j])))
            }
        } else {
            counts = (a.walls.count, b.walls.count)
        }
        let perimeterErrorA = (a.walls.map { wallError($0) * wallError($0) }.reduce(0, +)).squareRoot()
        let perimeterErrorB = (b.walls.map { wallError($0) * wallError($0) }.reduce(0, +)).squareRoot()
        let totals = [
            pair("Floor area", a.floorArea, b.floorArea, areaError(a), areaError(b)),
            pair("Around the walls", a.perimeter, b.perimeter, perimeterErrorA, perimeterErrorB),
            pair("Ceiling", a.height, b.height, heightError(a), heightError(b)),
        ]
        return Comparison(walls: walls, totals: totals, counts: counts)
    }
}
