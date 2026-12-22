import SceneKit
import UIKit

/// The live stage: everything you've put in the room, moving, sounding, and remembering what it did while you film.
/// Knows nothing about cameras; the camera tells it where it is, 60 times a second.
@MainActor
final class LiveStage: ObservableObject {
    /// A thing on the stage, as the controls show it.
    struct Member: Identifiable, Equatable {
        let id: UUID
        var model: String
        var name: String
    }

    let scene = StageScene()
    let sound = StageSound()
    @Published private(set) var cast: [Member] = []
    @Published var selected: UUID? { didSet { if let s = selected { focus = s }; mark() } }
    /// Whoever listens when you tap the floor or pinch: the last thing you put in or touched, picked or not.
    @Published private(set) var focus: UUID?
    /// Tape round what's selected; off while filming.
    var showsCorners = true { didSet { mark() } }
    @Published var effects: [StageEffect] = [] { didSet { scene.effects.set(effects) } }
    @Published private(set) var setup: String?
    private(set) var loops: [String] = []

    private var actors: [UUID: StageActor] = [:]
    private var world = StageWorld()
    private var clock: Float = 0
    /// Parts of a scene that haven't come in yet.
    private var waiting: [(at: Float, part: StageSetup.Part, frame: StageFrame)] = []
    private let thump = UIImpactFeedbackGenerator(style: .heavy)
    private let tap = UIImpactFeedbackGenerator(style: .light)
    /// The most things at once: more would slow a phone down.
    static let most = 14

    // filming
    private var tracks: [UUID: Performance] = [:]
    private var filmed: [UUID: ShotThing] = [:]
    private var order: [UUID] = []
    private var cues: [SoundCue] = []
    private(set) var filmTime: Float?

    private func mark() {
        scene.selected = showsCorners ? selected : nil
        if scene.selected == nil { scene.hideCorners() }
    }

    func actor(_ id: UUID?) -> StageActor? { id.flatMap { actors[$0] } }
    var focusActor: StageActor? { actor(selected ?? focus) }
    /// The middle of everything on the stage.
    var middle: SIMD2<Float>? {
        cast.isEmpty ? nil : actors.values.reduce(SIMD2<Float>(0, 0)) { $0 + $1.at } / Float(max(1, actors.count))
    }
    var isEmpty: Bool { cast.isEmpty && waiting.isEmpty }

    // MARK: putting things in and taking them out

    @discardableResult
    func add(_ model: String, at p: SIMD2<Float>, lift: Float? = nil, yaw: Float, size: Float? = nil, entrance: StageActor.Entrance? = nil,
             script: [Cue] = []) -> UUID? {
        if cast.count >= LiveStage.most, let oldest = cast.first { remove(oldest.id) }
        let id = UUID()
        guard scene.add(id, model: model) != nil else { return nil }
        let lib = Library.item(model)
        let usual = StageModels.usualLift(model)
        let balloon = lib == nil && usual > 0
        let a = StageActor(id: id, lib: lib, shape: StageModels.shape(model), at: p, lift: lift ?? usual, yaw: yaw,
                           size: size ?? StageModels.usualSize(model), floats: balloon ? true : nil,
                           entrance: entrance ?? (usual > 0 || model.hasPrefix("tape:") ? .pop : .drop))
        if !model.hasPrefix("tape:"), a.floats || a.lift == 0 {
            let inside = space.goal(p, from: world.you, a.body)
            a.place(at: inside + space.push(a.body, at: inside, yaw: yaw))
        }
        actors[id] = a
        cast.append(Member(id: id, model: model, name: StageModels.name(model)))
        if usual > 0 || balloon { play("pop", gain: 0.8, at: a) }
        if !script.isEmpty { a.play(script) }
        scene.show(id, a.pose)
        focus = id
        return id
    }

    func remove(_ id: UUID) {
        if let t = filmTime, let a = actors[id] { keep(a, leaving: t) }
        scene.remove(id)
        actors[id] = nil
        cast.removeAll { $0.id == id }
        if selected == id { selected = nil }
        if focus == id { focus = cast.last?.id }
    }

    func clear() {
        waiting = []
        for m in cast { remove(m.id) }
        effects = []
        setLoops([])
        setup = nil
        selected = nil
    }

    /// Clears the stage and sets a scene going around `frame`.
    func start(_ s: StageSetup, frame: StageFrame) {
        clear()
        setup = s.id
        effects = s.effects
        setLoops(s.loops)
        scene.effects.centre = frame.middle
        scene.face(frame.looking)
        waiting = s.parts.map { (clock + $0.after, $0, frame) }
        enter()
    }

    private func enter() {
        for w in waiting where w.at <= clock {
            let p = w.part
            add(p.model, at: w.frame.place(SIMD2<Float>(p.x, p.y)), lift: p.lift.map(w.frame.lift), yaw: w.frame.facing + p.turn * .pi / 180,
                size: (p.size ?? StageModels.usualSize(p.model)) * w.frame.scale, script: p.script.map(w.frame.place))
        }
        waiting.removeAll { $0.at <= clock }
    }

    func setLoops(_ l: [String]) {
        loops = l
        sound.setLoops(l)
    }

    /// Swaps a thing for another model where it stands: a bigger bed, a different sofa. Its back edge stays put, as a
    /// bed's head stays against its wall.
    func swap(_ id: UUID, model: String) {
        guard let a = actors[id], let i = cast.firstIndex(where: { $0.id == id }), cast[i].model != model else { return }
        let shape = StageModels.shape(model), size = StageModels.usualSize(model)
        guard scene.add(id, model: model) != nil else { return }
        let grow = (shape.y * size - a.length) / 2
        let b = StageActor(id: id, lib: Library.item(model), shape: shape, at: a.at + SIMD2<Float>(sin(a.yaw), cos(a.yaw)) * grow,
                           lift: a.lift, yaw: a.yaw, size: size)
        actors[id] = b
        cast[i].model = model
        cast[i].name = StageModels.name(model)
        scene.show(id, b.pose)
    }

    /// The camera had to find its place again, so the room has new coordinates. Everything goes back in front of you,
    /// arranged as it was: the middle of it straight ahead, about as far off as before.
    func regroup(from you: SIMD2<Float>, looking was: SIMD2<Float>, to here: SIMD2<Float>, looking now: SIMD2<Float>) {
        guard !isEmpty else { scene.effects.centre = here + now * 2; return }
        let places = actors.values.map(\.at) + waiting.map { $0.frame.place(SIMD2<Float>($0.part.x, $0.part.y)) }
        let mid = places.reduce(SIMD2<Float>(0, 0), +) / Float(places.count)
        let off = mid - you, far = simd_length(off)
        let before = far > 0.3 ? off / far : was
        let turn = Heading.wrap(atan2(now.x, now.y) - atan2(before.x, before.y)), c = cos(turn), s = sin(turn)
        let rotate: (SIMD2<Float>) -> SIMD2<Float> = { SIMD2<Float>($0.x * c + $0.y * s, $0.y * c - $0.x * s) }
        let ahead = here + now * min(9, max(1.4, far))
        let to: (SIMD2<Float>) -> SIMD2<Float> = { ahead + rotate($0 - mid) }
        waiting = waiting.map { w in
            (at: w.at, part: w.part, frame: StageFrame(middle: to(w.frame.middle), looking: rotate(w.frame.looking), scale: w.frame.scale))
        }
        scene.effects.centre = to(scene.effects.centre)
        for a in actors.values {
            a.carry(turn: turn, to)
            scene.show(a.id, a.pose)
        }
    }

    // MARK: being told things

    /// Tapped: it does its trick.
    func perform(_ id: UUID, _ action: String = "act") {
        guard let a = actors[id] else { return }
        handle(a.perform(action), a)
        tap.impactOccurred()
    }

    func go(_ id: UUID, to p: SIMD2<Float>) {
        guard let a = actors[id] else { return }
        // it hurries if it would take a while
        a.go(to: p, run: simd_length(p - a.at) > max(1, 3.2 * a.cruise(run: false)))
        tap.impactOccurred(intensity: 0.6)
    }

    func duplicate(_ id: UUID) {
        guard let a = actors[id], let m = cast.first(where: { $0.id == id }) else { return }
        let side = SIMD2<Float>(cos(a.yaw), -sin(a.yaw)) * (a.radius * 2.2)
        selected = add(m.model, at: a.at + side, lift: a.lift, yaw: a.yaw, size: a.size) ?? selected
    }

    // MARK: every frame

    /// The walls and furniture found so far, which everyone keeps clear of.
    var space: StageSpace {
        get { world.space }
        set { world.space = newValue }
    }

    /// Moves everything on. `film` is how far into a recording this picture is, if one is being made.
    func tick(_ dt: Float, camera: simd_float4x4, film: Double?) {
        let step = min(0.1, max(0, dt))
        clock += step
        world.camera = SIMD3<Float>(camera.columns.3.x, camera.columns.3.y - scene.floorY, camera.columns.3.z)
        let back = camera.columns.2
        let flat = SIMD2<Float>(-back.x, -back.z)
        if simd_length(flat) > 0.05 { world.looking = simd_normalize(flat) }
        world.space.you = world.you
        world.space.floorY = scene.floorY
        world.others = actors.values.map { (id: $0.id, at: $0.at, radius: $0.radius) }
        if !waiting.isEmpty { enter() }
        if let f = film {
            if filmTime == nil { beginFilm() }
            filmTime = Float(f)
        }
        for m in cast {
            guard let a = actors[m.id] else { continue }
            handle(a.step(step, world), a)
            scene.show(m.id, a.pose)
            if let t = filmTime {
                if tracks[m.id] == nil { tracks[m.id] = begin(a, m) }
                tracks[m.id]?.add(a.pose, at: t)
            }
        }
        scene.effects.update(time: clock, camera: camera)
    }

    private func handle(_ events: [StageEvent], _ a: StageActor) {
        for e in events {
            switch e {
            case .voice(let name): play(name, gain: 1, at: a)
            case .step(let name, let weight):
                play(name, gain: 0.25 + 0.75 * weight, at: a)
                if weight > 0.5 { thump.impactOccurred(intensity: CGFloat(min(0.7, weight * near(a)))) }
            case .landed(let weight):
                play(weight > 0.45 ? "drop-huge" : "drop", gain: 0.5 + 0.5 * weight, at: a)
                thump.impactOccurred(intensity: CGFloat(0.4 + 0.6 * weight))
            }
        }
    }

    /// 1 beside you, less further off.
    private func near(_ a: StageActor) -> Float { min(1, 1.6 / max(1, simd_length(a.at - world.you))) }

    private func play(_ name: String, gain: Float, at a: StageActor) {
        let g = gain * near(a)
        sound.play(name, gain: g)
        guard let t = filmTime else { return }
        let to = a.at - world.you, right = SIMD2<Float>(-world.looking.y, world.looking.x)
        let d = simd_length(to)
        cues.append(SoundCue(t: t, name: name, gain: g, pan: d > 0.2 ? max(-1, min(1, simd_dot(to / d, right))) : 0, by: a.id.uuidString.prefix(8).description))
    }

    // MARK: filming

    private func beginFilm() {
        tracks = [:]; filmed = [:]; order = []; cues = []
    }

    private func begin(_ a: StageActor, _ m: Member) -> Performance {
        order.append(a.id)
        filmed[a.id] = ShotThing(id: a.id, model: m.model, x: a.at.x, z: a.at.y, lift: a.lift, yaw: a.yaw, size: a.size)
        return Performance()
    }

    /// It's being taken away mid-film: what it did until now stays in the video.
    private func keep(_ a: StageActor, leaving t: Float) { tracks[a.id]?.leaves = t }

    /// Ends the recording and gives everything that happened in it.
    func endFilm() -> Take {
        defer { filmTime = nil; tracks = [:]; filmed = [:]; order = []; cues = [] }
        var take = Take()
        for id in order {
            guard var thing = filmed[id], let track = tracks[id], !track.isEmpty else { continue }
            thing.filmed = track
            take.things.append(thing)
        }
        take.effects = effects
        take.loops = loops
        take.cues = cues
        return take
    }

    func cancelFilm() { filmTime = nil; beginFilm() }
}
