import Foundation
import simd

/// What a thing on the stage has in mind.
enum Mind: Equatable {
    case stay
    /// Walk (or run) to a spot, then stay.
    case go(SIMD2<Float>, run: Bool)
    /// Come to whoever is holding the camera, and keep up with them.
    case follow
    /// Potter about within so many metres of a place, stopping to eat or call.
    case wander(SIMD2<Float>, Float)
    /// Go round a place: its centre, the radius, and which way (1 or -1).
    case circle(SIMD2<Float>, Float, Float)
    case dance
}

extension Mind {
    /// The same intention with its places moved.
    func moved(_ to: (SIMD2<Float>) -> SIMD2<Float>) -> Mind {
        switch self {
        case .go(let p, let run): return .go(to(p), run: run)
        case .wander(let c, let r): return .wander(to(c), r)
        case .circle(let c, let r, let way): return .circle(to(c), r, way)
        case .stay, .follow, .dance: return self
        }
    }
}

/// A line of a scene's script: what a thing does, one after another.
enum Cue: Equatable {
    case go(SIMD2<Float>, run: Bool)
    case act(String)
    case wait(Float)
    case mind(Mind)
}

/// Things a moving creature causes that you hear or feel.
enum StageEvent: Equatable {
    case voice(String)
    /// A footfall, and how heavy its owner is (0 to 1).
    case step(String, Float)
    /// It has just come down onto the floor.
    case landed(Float)
}

/// What a creature needs to know to move: where you are, and who else is about.
struct StageWorld {
    var camera = SIMD3<Float>(0, 1.4, 0)
    /// The way the camera points, flattened onto the floor.
    var looking = SIMD2<Float>(0, -1)
    var others: [(id: UUID, at: SIMD2<Float>, radius: Float)] = []
    /// Walls and furniture.
    var space = StageSpace()

    var you: SIMD2<Float> { SIMD2<Float>(camera.x, camera.z) }
}

/// Moves for things with no animation of their own: a sofa hops, a planet spins, a dolphin somersaults.
enum Trick: String, CaseIterable {
    case hop, spin, flip, grow, wobble, dance

    var seconds: Float {
        switch self {
        case .hop: return 0.7
        case .spin: return 1.2
        case .flip: return 1.1
        case .grow: return 0.9
        case .wobble: return 1.0
        case .dance: return 4
        }
    }

    /// Changes a pose as this trick has it, `u` of the way through (0 to 1).
    func apply(_ u: Float, to p: inout Pose) {
        let up = max(0, sin(.pi * u))
        switch self {
        case .hop:
            // crouch, jump, land with a squash
            let air = max(0, min(1, (u - 0.18) / 0.55))
            p.at.y += min(0.45, 0.35 * p.size) * 4 * air * (1 - air)
            if u < 0.18 { p.stretch *= 1 - 0.14 * sin(.pi * u / 0.18) }
            else if u < 0.73 { p.stretch *= 1 + 0.10 * sin(.pi * air) }
            else { p.stretch *= 1 - 0.16 * sin(.pi * (u - 0.73) / 0.27) }
        case .spin:
            p.yaw += 2 * .pi * Performance.ease(u)
            p.stretch *= 1 + 0.06 * up
        case .flip:
            p.tilt -= 2 * .pi * Performance.ease(u)
            p.at.y += min(0.7, 0.45 * p.size) * up
        case .grow:
            p.size *= 1 + 0.3 * sin(.pi * u * 3) * (1 - u)
        case .wobble:
            p.tilt += 0.16 * sin(.pi * 6 * u) * (1 - u)
        case .dance:
            // two bounces a second, turning from side to side
            let beat = u * seconds * 2
            p.at.y += min(0.12, 0.08 * p.size) * abs(sin(.pi * beat))
            p.stretch *= 1 + 0.07 * sin(2 * .pi * beat + .pi / 2)
            p.yaw += 0.35 * sin(.pi * beat / 2)
        }
    }
}

/// One thing on the live stage: where it is, what it's doing, and what it does next. No drawing here, so all of it
/// can be tested.
final class StageActor {
    enum Entrance { case drop, pop, there }

    let id: UUID
    let lib: LibraryItem?
    private let rig: RigFile?
    /// Seconds since it came in.
    private(set) var age: Float = 0
    var mind: Mind = .stay
    /// Lines still to come from a scene's script.
    private(set) var script: [Cue] = []

    var at: SIMD2<Float>
    /// Height above the floor it keeps to: 0 for walkers, up in the air for fish, a table top if put on one.
    var lift: Float
    var yaw: Float
    var size: Float
    /// Its width, length and height for each metre of size.
    let shape: SIMD3<Float>
    let floats: Bool

    private(set) var speed: Float = 0
    private(set) var pose = Pose()
    private var clip = "stand"
    private var clipTime: Float = 0
    private var faded: (from: String, at: Float, since: Float)?
    private var acting: (name: String, trick: Trick?, start: Float, length: Float)?
    private var waiting: Float = 0
    private var rest: Float = 0
    private var hopping: Float = 0
    private let entrance: Entrance
    private var landed = false
    private var dice: UInt64

    init(id: UUID = UUID(), lib: LibraryItem?, shape: SIMD3<Float>? = nil, at: SIMD2<Float>, lift: Float = 0, yaw: Float = 0,
         size: Float, floats: Bool? = nil, entrance: Entrance = .there) {
        self.id = id
        self.lib = lib
        rig = lib.flatMap { RigFile.of($0) }
        self.at = at
        self.lift = lift
        self.yaw = yaw
        self.size = size
        self.floats = floats ?? ((lib?.floats ?? 0) > 0)
        self.shape = shape ?? StageActor.shape(of: lib)
        self.entrance = entrance
        landed = entrance == .there
        var h: UInt64 = 1469598103934665603
        withUnsafeBytes(of: id.uuid) { for b in $0 { h = (h ^ UInt64(b)) &* 1099511628211 } }
        dice = h | 1
        // out of step with its neighbours
        clipTime = random() * 2
        settle()
    }

    static func shape(of lib: LibraryItem?) -> SIMD3<Float> {
        guard let lib = lib, let s = lib.shape, s.count == 3 else { return SIMD3<Float>(0.6, 0.6, 1) }
        if lib.height == 0 { return SIMD3<Float>(Float(s[0] / max(1e-6, s[1])), 1, Float(s[2] / max(1e-6, s[1]))) }
        if lib.fit == .stretch { return SIMD3<Float>(Float(lib.width / lib.height), Float(lib.depth / lib.height), 1) }
        return SIMD3<Float>(Float(s[0] / max(1e-6, s[2])), Float(s[1] / max(1e-6, s[2])), 1)
    }

    /// How much floor it takes up.
    var radius: Float { max(0.12, max(shape.x, shape.y) * size * 0.34) }
    var length: Float { shape.y * size }
    /// The room it needs.
    var body: StageSpace.Body { StageSpace.Body(halfWidth: shape.x * size / 2, halfLength: shape.y * size / 2, height: shape.z * size, lift: lift) }

    private func random() -> Float {
        dice ^= dice << 13; dice ^= dice >> 7; dice ^= dice << 17
        return Float(dice % 10_000) / 10_000
    }

    // MARK: being told what to do

    func has(_ action: String) -> Bool { rig?.clips[action] != nil }

    /// Does one of its actions once: roar, dance, jump. Without an animation for it, a trick instead.
    @discardableResult
    func perform(_ action: String) -> [StageEvent] {
        var events: [StageEvent] = []
        if has(action) {
            acting = (action, nil, age, min(rig?.duration(action) ?? 1, action == "eat" ? 4 : 3))
        } else {
            let trick = (action == "act" ? lib?.trick : nil).flatMap(Trick.init(rawValue:)) ?? Trick(rawValue: action) ?? .hop
            acting = (action, trick, age, trick.seconds)
        }
        if action == "act" || action == "wave" { events.append(.voice(lib?.voice ?? "boing")) }
        else if action == "jump" || action == "hop" { events.append(.voice("whoosh")) }
        return events
    }

    func go(to p: SIMD2<Float>, run: Bool = false) {
        script = []
        sent = nil
        squeezing = false
        acting = nil
        waiting = 0
        mind = .go(p, run: run)
    }

    func play(_ lines: [Cue]) {
        script = lines
        acting = nil
        waiting = 0
        next()
    }

    private func next() {
        guard !script.isEmpty else { return }
        switch script.removeFirst() {
        case .go(let p, let run): mind = .go(p, run: run)
        case .act(let a): pending = a
        case .wait(let s): waiting = s; mind = .stay
        case .mind(let m): mind = m
        }
    }
    private var pending: String?

    // MARK: moving

    func pace(run: Bool) -> Float { lib?.pace(run: run, size: size) ?? 0.7 * max(0.4, size.squareRoot()) }
    func cruise(run: Bool) -> Float { lib?.cruise(run: run, size: size) ?? pace(run: run) * (run ? 1.8 : 1) }

    /// Moves everything on by `dt` seconds.
    func step(_ dt: Float, _ world: StageWorld) -> [StageEvent] {
        var events: [StageEvent] = []
        age += dt
        if let a = pending { pending = nil; events += perform(a) }
        if let a = acting, age - a.start >= a.length {
            acting = nil
            if a.trick == .hop { events.append(.landed(weight * 0.5)) }
            if !script.isEmpty { next() }
        }
        if waiting > 0 { waiting -= dt; if waiting <= 0 { next() } }
        if !landed, entrance == .drop, age >= StageActor.fall { landed = true; events.append(.landed(weight)) }

        var goal: SIMD2<Float>?
        var run = false
        var near = 0.06 + 0.05 * size
        var face: Float?
        let busy = (acting != nil && !(floats && acting?.trick == nil)) || !landed && entrance == .drop
        switch mind {
        case .stay, .dance: break
        case .go(let p, let r): goal = p; run = r
        case .follow:
            // near, but far enough off to be in the picture, feet and all
            let stop = 1.45 + length * 0.5
            var away = at - world.you
            let d = simd_length(away)
            away = d > 0.05 ? away / d : world.looking
            // lost sight of it? it comes round to the front
            if simd_dot(away, world.looking) < 0.35 { away = simd_normalize(world.looking + away * 0.2 + SIMD2<Float>(0.001, 0)) }
            let spot = world.you + away * stop
            let off = simd_length(spot - at)
            if off > 0.35 || speed > 0.1 { goal = spot; run = off > 2.2 }
            face = atan2(world.you.x - at.x, world.you.y - at.y)
        case .wander(let c, let r):
            if rest > 0 {
                rest -= dt
            } else if let t = target, simd_length(t - at) > near + 0.05 {
                goal = t
            } else if target != nil {
                // there: have a rest, graze, or say something
                target = nil
                rest = 1.2 + random() * 2.6
                let k = random()
                if k < 0.5, has("eat") { events += perform("eat"); rest = 4 } else if k < 0.72 { events += perform("act") }
            } else {
                let a = random() * 2 * .pi, q = r * random().squareRoot()
                target = c + SIMD2<Float>(sin(a), cos(a)) * q
            }
        case .circle(let c, let r, let dir):
            let from = at - c
            let a = atan2(from.x, from.y) + dir * min(1.2, max(0.35, 0.7 * cruise(run: false) / max(0.2, r)))
            goal = c + SIMD2<Float>(sin(a), cos(a)) * r
            near = 0
        }

        var wanted: Float = 0
        let was = at
        // room to walk in, unless it's stuck: then it squeezes past
        var space = world.space
        if squeezing { space.blocks = [] }
        if let asked = goal, !busy {
            if near == 0 {
                route = [asked]
            } else if sent == nil || simd_length(sent!.asked - asked) > 0.2 || age - sent!.when > 1.5 {
                // not into a wall or onto the bed; and round whatever is in the way
                sent = (asked, age)
                route = space.path(from: at, to: space.goal(asked, from: at, body), body)
            }
            while route.count > 1, simd_length(route[0] - at) < 0.16 + 0.1 * size { route.removeFirst() }
            let to = (route.first ?? asked) - at, d = simd_length(to) + (route.count > 1 ? 1 : 0)
            if d <= near {
                arrive()
            } else {
                let heading = atan2(to.x, to.y), off = abs(Heading.wrap(heading - yaw))
                let agile = max(1.6, min(6, 2.0 + 1.6 / max(0.15, size)))
                yaw = Heading.turn(yaw, towards: heading, by: agile * dt)
                let v = cruise(run: run)
                wanted = v * (off < 0.5 ? 1 : max(0.08, cos(min(off, 1.5)) * 0.7)) * (near == 0 ? 1 : min(1, d / (0.35 * v + 0.1)))
            }
        } else if let f = face, !busy, abs(Heading.wrap(f - yaw)) > 0.25 {
            yaw = Heading.turn(yaw, towards: f, by: 2.5 * dt)
        }
        speed += (wanted - speed) * min(1, dt * (wanted > speed ? 4 : 7))
        if wanted == 0 && speed < 0.02 { speed = 0 }
        if speed > 0 {
            var by = SIMD2<Float>(sin(yaw), cos(yaw)) * speed * dt
            for o in world.others where o.id != id {
                // don't walk through each other
                let gap = at - o.at, d = simd_length(gap), room = (radius + o.radius) * 0.85
                if d > 1e-3, d < room { by += gap / d * min(0.6 * dt, room - d) }
            }
            at += by
            // room for its body, eased so that it never jumps
            at += space.push(body, at: at, yaw: yaw) * min(1, dt * 7)
        }
        // getting nowhere? Try the next corner, then squeeze past, then leave it at that
        if near > 0, wanted > 0.05, speed > 0.3 * wanted, simd_length(at - was) < 0.35 * speed * dt { stuck += dt } else { stuck = max(0, stuck - dt * 0.5) }
        if stuck > 0.5 {
            stuck = 0
            if route.count > 1 { route.removeFirst() } else if squeezing { arrive() } else { squeezing = true; sent = nil }
        }

        // which animation that calls for
        let before = clipTime
        var now = "stand", rate: Float = 1
        if let a = acting, a.trick == nil {
            now = a.name
        } else if speed > 0.05 {
            let running = run && has("run")
            now = running ? "run" : (has("walk") ? "walk" : "stand")
            rate = max(0.45, min(2.6, speed / max(0.02, pace(run: running))))
            if floats { rate = max(0.8, min(1.8, rate)) }
        } else if mind == .dance, lib?.dances == true, has("act") {
            now = "act"
            // in time with the music: a whole number of half-second beats to each go round
            let own = rig?.duration("act") ?? 1
            rate = own / max(0.5, (own * 2).rounded() / 2)
        }
        if now != clip {
            faded = (clip, clipTime, age)
            clip = now
            clipTime = acting != nil && acting?.trick == nil ? 0 : (now == "act" && mind == .dance ? 0 : random())
        } else {
            clipTime += dt * rate
            if now == "walk" || now == "run", let feet = lib?.feet, let marks = lib?.steps?[now], let T = rig?.duration(now), T > 0 {
                for m in marks where floor(clipTime / T - Float(m)) > floor(before / T - Float(m)) { events.append(.step(feet, weight)) }
            }
        }
        // no legs: it gets about by hopping
        if speed > 0.05, !floats, !has("walk") {
            let was = hopping
            hopping += dt / 0.42
            if floor(hopping) > floor(was) { events.append(.step("step-boot", weight * 0.7)) }
        } else if hopping > 0 {
            hopping = hopping.truncatingRemainder(dividingBy: 1)
            hopping = hopping < 0.02 ? 0 : min(1, hopping + dt / 0.42)
            if hopping >= 1 { hopping = 0 }
        }
        settle()
        return events
    }
    private var target: SIMD2<Float>?

    // the way there: the corners still to go round, then the place itself
    private var route: [SIMD2<Float>] = []
    private var sent: (asked: SIMD2<Float>, when: Float)?
    private var stuck: Float = 0
    private var squeezing = false

    /// It's where it was going, or as near as it can get.
    private func arrive() {
        route = []
        sent = nil
        squeezing = false
        switch mind {
        case .go:
            mind = .stay
            if !script.isEmpty { next() }
        case .wander: target = at
        default: break
        }
    }

    /// Seconds it takes to drop in.
    static let fall: Float = 0.34

    /// 0 for a goldfish, 1 for a full-size T. rex: how much it shakes the floor.
    var weight: Float { max(0.05, min(1, size * size * max(shape.x, 0.4) / 3)) }

    /// Works out the pose to draw.
    private func settle() {
        var p = Pose()
        p.at = SIMD3<Float>(at.x, lift, at.y)
        p.base = floats ? 0 : lift
        p.yaw = yaw
        p.size = size
        p.clip = clip
        p.clipTime = clipTime
        if let f = faded, age - f.since < Performance.fade {
            p.from = f.from
            p.fromTime = f.at + (age - f.since)
            p.mix = Performance.ease((age - f.since) / Performance.fade)
        }
        if floats {
            p.at.y += 0.045 * min(1.4, max(0.4, size)) * sin(age * 1.7 + Float(dice % 628) / 100)
        }
        if hopping > 0 {
            let u = hopping.truncatingRemainder(dividingBy: 1)
            p.at.y += min(0.22, 0.16 * size) * 4 * u * (1 - u)
            p.stretch *= 1 + 0.06 * cos(2 * .pi * u + .pi)
        }
        if let a = acting, let t = a.trick { t.apply(max(0, min(1, (age - a.start) / a.length)), to: &p) }
        if mind == .dance, acting == nil, !(lib?.dances == true && has("act")) {
            let u = (age / Trick.dance.seconds).truncatingRemainder(dividingBy: 1)
            Trick.dance.apply(u, to: &p)
        }
        switch entrance {
        case .there: break
        case .drop where !floats:
            if age < StageActor.fall {
                let u = age / StageActor.fall
                p.at.y += min(1.1, 0.5 + 0.3 * size) * (1 - u * u)
                p.size *= 0.55 + 0.45 * min(1, u * 1.6)
                p.stretch *= 1.08
            } else if age < StageActor.fall + 0.5 {
                let u = (age - StageActor.fall) / 0.5
                p.stretch *= 1 - 0.17 * sin(.pi * 2.2 * u) * (1 - u)
            }
        default:
            if age < 0.5 {
                // grows to a little over its size, then settles
                let u = age / 0.5
                p.size *= max(0.02, 1 + 1.9 * pow(u - 1, 3) + 0.9 * pow(u - 1, 2))
            }
        }
        pose = p
    }

    /// Picked up and moved by hand.
    func place(at p: SIMD2<Float>, lift l: Float? = nil) {
        at = p
        if let l = l { lift = l }
        speed = 0
        settle()
    }

    /// The room has new coordinates: it goes where it is in those, and so does everywhere it was going.
    func carry(turn: Float, _ to: (SIMD2<Float>) -> SIMD2<Float>) {
        at = to(at)
        yaw = Heading.wrap(yaw + turn)
        mind = mind.moved(to)
        script = script.map { c in
            switch c {
            case .go(let p, let run): return .go(to(p), run: run)
            case .mind(let m): return .mind(m.moved(to))
            case .act, .wait: return c
            }
        }
        target = target.map(to)
        route = []
        sent = nil
        squeezing = false
        stuck = 0
        // the table it stood on hasn't been found again
        if !floats { lift = 0 }
        speed = 0
        settle()
    }

    /// A new spot, after which it stands still.
    func hold() {
        script = []
        waiting = 0
        mind = .stay
        speed = 0
    }

    func set(size s: Float) { size = max(0.01, min(30, s)); settle() }
    func set(yaw y: Float) { yaw = Heading.wrap(y); settle() }
}

extension LibraryItem {
    /// Its own walking (or running) speed in metres a second at this size, from the way its feet move.
    func pace(run: Bool, size: Float) -> Float {
        guard let s = speeds, let first = s.first else { return 0.7 * max(0.4, size.squareRoot()) * (run ? 1.8 : 1) }
        let normal = Float(height > 0 ? height : max(depth, 0.1))
        return Float(run ? (s.last ?? first) : first) * max(0.15, size / normal)
    }

    /// How fast it goes on a stage: its own pace, unless that would take for ever or send it through the wall.
    func cruise(run: Bool, size: Float) -> Float {
        let own = pace(run: run, size: size), root = size.squareRoot()
        let low = (run ? 1.9 : 0.55) * root, high = run ? 1.6 * size + 1.6 : 0.8 * size + 0.5
        return min(max(own, min(low, own * 3.6)), high)
    }

    /// How fast to play its walk so its feet keep up with the floor.
    func stride(run: Bool, size: Float) -> Float {
        max(0.45, min(2.6, cruise(run: run, size: size) / max(0.02, pace(run: run, size: size))))
    }
}
