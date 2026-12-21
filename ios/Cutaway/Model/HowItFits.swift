import Foundation

/// How something fits, not just whether: the space left on each side, what it gets in the way of, and what it needs
/// to be used (a wardrobe's doors, a desk's chair, room to get into bed).
enum HowItFits {
    enum Side: String, CaseIterable, Identifiable {
        case front, left, right, back
        var id: String { rawValue }
        var title: String { rawValue.capitalized }
    }

    struct Clearance: Identifiable {
        var side: Side
        /// Metres to the nearest wall or furniture straight out from that side; nil if more than 3 m.
        var distance: Double?
        /// What's there: "the wall", "the sofa".
        var what: String
        /// Where to draw it on the plan: the point on the item's side, and the point it meets.
        var from: Pt
        var to: Pt
        var id: String { side.rawValue }
        var againstWall: Bool { (distance ?? 9) < 0.04 }
    }

    enum Level: Int, Comparable {
        case good, tight, bad
        static func < (a: Level, b: Level) -> Bool { a.rawValue < b.rawValue }
    }

    struct Note: Hashable {
        var text: String
        var level: Level
    }

    enum Verdict: Int, Comparable {
        case roomy, fits, tight, blocks, doesNotFit
        static func < (a: Verdict, b: Verdict) -> Bool { a.rawValue < b.rawValue }
        var word: String {
            switch self {
            case .roomy: return "Roomy"
            case .fits: return "Fits"
            case .tight: return "Tight"
            case .blocks: return "In the way"
            case .doesNotFit: return "Doesn't fit"
            }
        }
        var symbol: String {
            switch self {
            case .roomy, .fits: return "checkmark.circle.fill"
            case .tight: return "exclamationmark.triangle.fill"
            case .blocks, .doesNotFit: return "xmark.octagon.fill"
            }
        }
    }

    struct Report {
        var fit: FitCheck.Result
        var clearances: [Clearance]
        var notes: [Note]
        var verdict: Verdict
        var headline: String

        /// The closest it comes to a wall or other furniture on an open side.
        var tightest: Double? { clearances.filter { !$0.againstWall }.compactMap(\.distance).min() }

        /// One line: the verdict and the tightest gap, or what's wrong.
        func short(_ units: UnitSystem) -> String {
            switch verdict {
            case .doesNotFit, .blocks: return headline
            default:
                guard let gap = tightest else { return verdict.word }
                return "\(verdict.word): \(Fmt.length(gap, units)) at its closest"
            }
        }
    }

    /// Everything that can be in the way, as closed outlines with names: the room's outline, then other furniture.
    static func obstacles(for item: Item, in room: Room) -> [(outline: [Pt], name: String)] {
        var out: [(outline: [Pt], name: String)] = []
        if room.floor.count >= 3 { out.append((room.floor, "the wall")) }
        for o in room.items where o.id != item.id && !o.kind.liesFlat && !item.kind.liesFlat {
            out.append((o.corners, "the " + o.label.lowercased()))
        }
        return out
    }

    /// The space straight out from each side, the smallest of five rays along it.
    static func clearances(_ item: Item, in room: Room) -> [Clearance] {
        let obs = obstacles(for: item, in: room)
        let right = Pt(x: cos(item.angle), y: sin(item.angle)), front = item.front
        let hw = item.width / 2, hd = item.depth / 2
        func side(_ s: Side) -> (Pt, Pt, Pt) {        // edge start, edge end, outward direction
            let c = item.centre
            switch s {
            case .front: return (c + right * -hw + front * hd, c + right * hw + front * hd, front)
            case .back: return (c + right * -hw + front * -hd, c + right * hw + front * -hd, front * -1)
            case .left: return (c + right * -hw + front * -hd, c + right * -hw + front * hd, right * -1)
            case .right: return (c + right * hw + front * -hd, c + right * hw + front * hd, right)
            }
        }
        return Side.allCases.map { s in
            let (a, b, dir) = side(s)
            var best: (Double, String, Pt)? = nil
            for t in [0.02, 0.1, 0.3, 0.5, 0.7, 0.9, 0.98] {
                let p = a + (b - a) * t + dir * 0.001
                for o in obs {
                    if let d = Geometry.rayDistance(from: p, along: dir, to: o.outline), best == nil || d < best!.0 {
                        best = (d, o.name, p)
                    }
                }
            }
            let mid = a + (b - a) * 0.5
            guard let found = best, found.0 <= 3 else {
                return Clearance(side: s, distance: nil, what: "open floor", from: mid, to: mid + dir * 3)
            }
            return Clearance(side: s, distance: found.0, what: found.1, from: found.2, to: found.2 + dir * found.0)
        }
    }

    /// The quarter circle a door sweeps as it opens into the room.
    static func doorSwing(_ o: Opening, in room: Room) -> [Pt]? {
        guard o.kind == .door, o.wall >= 0, o.wall < room.walls.count else { return nil }
        let w = room.walls[o.wall]
        let (d, n, _) = Geometry.frame(of: w, in: room)
        let u0 = o.offset - o.width / 2
        let hinge = w.a + d * u0, r = o.width
        var pts = [hinge]
        for k in 0...8 {
            let a = Double(k) / 8 * .pi / 2
            pts.append(hinge + d * (r * cos(a)) + n * (-r * sin(a)))
        }
        return pts
    }

    static func report(_ item: Item, in room: Room, units: UnitSystem) -> Report {
        let fit = FitCheck.evaluate(item, in: room, units: units)
        let cl = clearances(item, in: room)
        var notes: [Note] = []
        func d(_ s: Side) -> Double { cl.first { $0.side == s }?.distance ?? 3 }
        let L = { (m: Double) in Fmt.length(m, units) }

        // doors and windows
        if !item.kind.liesFlat {
            for (i, o) in room.openings.enumerated() {
                if let swing = doorSwing(o, in: room), Geometry.overlap(item.corners, swing, margin: 0.01) {
                    let which = room.openings.filter { $0.kind == .door }.count > 1 ? "a door" : "the door"
                    notes.append(Note(text: "It's in the way of \(which): it won't open all the way.", level: .bad))
                }
                if o.kind == .window, item.bottom + item.height > o.bottom + 0.05, o.wall < room.walls.count {
                    let w = room.walls[o.wall]
                    let (dir, _, _) = Geometry.frame(of: w, in: room)
                    let near = item.corners.filter { Geometry.pointSegmentDistance($0, w.a, w.b) < 0.35 }
                    if !near.isEmpty {
                        let us = near.map { ($0 - w.a).dot(dir) }
                        let lo = us.min()!, hi = us.max()!
                        if hi > o.offset - o.width / 2 + 0.05 && lo < o.offset + o.width / 2 - 0.05 {
                            notes.append(Note(text: "It stands in front of a window, above the sill.", level: .tight))
                        }
                    }
                }
            }
        }

        // what it needs to be used
        let name = item.label.lowercased()
        let category = Sizes.category(of: item)?.id
        switch item.kind {
        case .bed:
            let side = max(d(.left), d(.right))
            if side < 0.4 { notes.append(Note(text: "Hard to get into: under \(L(0.4)) beside it on both sides.", level: .tight)) }
            else if min(d(.left), d(.right)) < 0.4 && item.width > 1.3 {
                notes.append(Note(text: "Only one side has room to get in (\(L(side))).", level: .tight))
            }
            if d(.front) < 0.5 { notes.append(Note(text: "Tight at the foot: \(L(d(.front))).", level: .tight)) }
        case .storage:
            let isWardrobe = item.height > 1.5 || category == "wardrobes" || name.contains("wardrobe")
            if isWardrobe && !name.contains("sliding") && !name.contains("rail") {
                let doors = max(1, Int((item.width / 0.5).rounded()))
                let swing = min(0.65, item.width / Double(doors))
                if d(.front) < swing { notes.append(Note(text: "Its doors need about \(L(swing)) in front to open; there's \(L(d(.front))).", level: .tight)) }
            } else if d(.front) < 0.5 && item.height > 0.4 {
                notes.append(Note(text: "Drawers need about \(L(0.5)) in front; there's \(L(d(.front))).", level: .tight))
            }
        case .table:
            if category == "desks" || name.contains("desk") {
                if d(.front) < 0.9 { notes.append(Note(text: "A desk chair needs about \(L(0.9)) behind it; there's \(L(d(.front))).", level: .tight)) }
            } else if category == "dining" || (item.height > 0.65 && max(item.width, item.depth) > 0.9) {
                let short = Side.allCases.filter { d($0) < 0.75 && d($0) > 0.04 }
                if !short.isEmpty {
                    notes.append(Note(text: "Chairs need about \(L(0.75)) to pull out; \(short.map { $0.rawValue }.joined(separator: " and ")) \(short.count > 1 ? "have" : "has") less.", level: .tight))
                }
            }
        case .sofa, .chair:
            if d(.front) < 0.45 { notes.append(Note(text: "Little room for legs in front: \(L(d(.front))).", level: .tight)) }
        case .fridge, .washer, .dishwasher, .stove, .oven:
            let need = item.kind == .fridge ? min(0.9, item.width + 0.1) : 0.6
            if d(.front) < need { notes.append(Note(text: "Its door needs about \(L(need)) in front; there's \(L(d(.front))).", level: .tight)) }
        case .tv:
            let diagonal = (item.width - 0.02) / 0.8716
            if let seat = room.items.filter({ $0.kind == .sofa || ($0.kind == .chair && $0.width > 0.7) }).min(by: { $0.centre.distance(to: item.centre) < $1.centre.distance(to: item.centre) }) {
                let dist = seat.centre.distance(to: item.centre)
                let lo = diagonal * 1.2, hi = diagonal * 1.6
                if dist < lo { notes.append(Note(text: "The \(seat.label.lowercased()) is \(L(dist)) away: close for this size (\(L(lo)) to \(L(hi)) is comfortable).", level: .tight)) }
                else if dist > hi * 1.5 { notes.append(Note(text: "The \(seat.label.lowercased()) is \(L(dist)) away: a bigger screen would suit it.", level: .good)) }
                else { notes.append(Note(text: "The \(seat.label.lowercased()) is \(L(dist)) away: a comfortable distance.", level: .good)) }
            }
        default:
            break
        }
        // a gap too narrow to walk through, where it isn't against something
        if !item.kind.liesFlat, let narrow = cl.filter({ ($0.distance ?? 9) > 0.08 && ($0.distance ?? 9) < 0.45 }).min(by: { ($0.distance ?? 9) < ($1.distance ?? 9) }),
           !notes.contains(where: { $0.level >= .tight }) {
            notes.append(Note(text: "Leaves a \(L(narrow.distance!)) gap on the \(narrow.side.rawValue): too narrow to walk through.", level: .tight))
        }

        var verdict: Verdict
        if !fit.fits { verdict = .doesNotFit }
        else if notes.contains(where: { $0.level == .bad }) { verdict = .blocks }
        else if fit.tight || notes.contains(where: { $0.level == .tight }) { verdict = .tight }
        else {
            let open = cl.filter { !$0.againstWall }.compactMap { $0.distance }
            verdict = (open.min() ?? 3) >= 0.6 ? .roomy : .fits
        }
        let headline: String
        switch verdict {
        case .doesNotFit: headline = fit.message
        case .blocks: headline = notes.first { $0.level == .bad }?.text ?? "It's in the way."
        case .tight: headline = fit.tight ? fit.message : "It fits, but it's tight."
        case .fits: headline = fit.message
        case .roomy: headline = "It fits, with room to move around it."
        }
        return Report(fit: fit, clearances: cl, notes: notes, verdict: verdict, headline: headline)
    }

    /// The same item at another standard size, keeping its back where it was and its middle on the same line.
    static func resized(_ item: Item, to option: SizeOption, in c: SizeCategory) -> Item {
        var it = item
        let back = item.centre + item.front * (-item.depth / 2)
        it.width = option.w; it.depth = option.d; it.height = option.h
        it.centre = back + item.front * (option.d / 2)
        it.label = option.name
        it.sizeName = option.label
        if Products.product(for: item) == nil { it.model = Sizes.model(for: option, in: c) }
        if let k = option.kind { it.kind = k }
        return it
    }

    /// Every size in a list tried in the same spot, for comparing.
    static func compare(_ item: Item, sizes: [SizeOption], in c: SizeCategory, room: Room, units: UnitSystem) -> [(SizeOption, Item, Report)] {
        sizes.map { o in
            let it = resized(item, to: o, in: c)
            var r = room
            if let i = r.items.firstIndex(where: { $0.id == item.id }) { r.items[i] = it } else { r.items.append(it) }
            return (o, it, report(it, in: r, units: units))
        }
    }

    /// Kinds that stand with their back to a wall.
    static func backsOntoWall(_ kind: ItemKind) -> Bool {
        switch kind {
        case .bed, .sofa, .storage, .tv, .fridge, .washer, .stove, .oven, .dishwasher, .sink, .toilet, .fireplace, .bathtub: return true
        default: return false
        }
    }

    /// The best place for something new: back to a wall for beds, sofas, wardrobes and the like, as roomy as it can
    /// be and out of the doors' way; the middle of the floor for rugs; the roomiest spot for anything else.
    static func bestSpot(for item: Item, in room: Room) -> (centre: Pt, angle: Double) {
        guard room.floor.count >= 3 else { return (room.centre, item.angle) }
        if item.kind.liesFlat, let spot = PlanDrawing.roomiestSpot(room) {
            let longest = room.floor.indices.max { a, b in
                room.floor[a].distance(to: room.floor[(a + 1) % room.floor.count]) < room.floor[b].distance(to: room.floor[(b + 1) % room.floor.count])
            } ?? 0
            let e = room.floor[(longest + 1) % room.floor.count] - room.floor[longest]
            var a = atan2(e.y, e.x)
            if item.width < item.depth { a += .pi / 2 }
            return (spot, a)
        }
        guard backsOntoWall(item.kind) else { return FitCheck.bestSpot(for: item, in: room) }
        var best: (centre: Pt, angle: Double, score: Double)? = nil
        let n = room.floor.count
        for i in 0..<n {
            let a = room.floor[i], b = room.floor[(i + 1) % n]
            let L = a.distance(to: b)
            guard L >= item.width + 0.02 else { continue }
            let dir = (b - a).normalized
            var inward = Pt(x: -dir.y, y: dir.x)
            if !Geometry.contains(room.floor, a + dir * (L / 2) + inward * 0.05) { inward = inward * -1 }
            let angle = atan2(-inward.x, inward.y)               // so that its front faces into the room
            var u = item.width / 2 + 0.01
            while u <= L - item.width / 2 - 0.01 + 1e-9 {
                var trial = item
                trial.angle = angle
                trial.centre = a + dir * u + inward * (item.depth / 2 + 0.015)
                var r = room
                if let k = r.items.firstIndex(where: { $0.id == item.id }) { r.items[k] = trial } else { r.items.append(trial) }
                let rep = report(trial, in: r, units: .metric)
                if rep.fit.fits {
                    let cl = rep.clearances
                    func dd(_ s: Side) -> Double { min(1.5, cl.first { $0.side == s }?.distance ?? 1.5) }
                    var score = 10 + dd(.front) + 0.6 * min(dd(.left), dd(.right)) + 0.3 * (dd(.left) + dd(.right))
                    if rep.verdict == .blocks { score -= 8 }
                    if rep.verdict == .tight { score -= 1.5 }
                    score -= 0.15 * abs(u - L / 2) / max(L, 0.1)       // a little preference for the middle of a wall
                    if best == nil || score > best!.score { best = (trial.centre, angle, score) }
                }
                u += 0.1
            }
        }
        if let b = best { return (b.centre, b.angle) }
        return FitCheck.bestSpot(for: item, in: room)
    }
}
