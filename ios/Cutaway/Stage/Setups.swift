import Foundation
import simd

/// A ready-made scene: one tap and it all happens in your room.
/// Places are in metres from the middle of the stage, as you see it: x to your right, y away from you.
struct StageSetup: Identifiable, Hashable {
    struct Part: Hashable {
        var model: String
        var x: Float = 0
        var y: Float = 0
        /// Its height (length for sea life); nil for the size it usually comes in.
        var size: Float? = nil
        /// Degrees it's turned away from facing you.
        var turn: Float = 0
        var lift: Float? = nil
        /// Seconds before it comes in.
        var after: Float = 0
        /// What it does, in the stage's own places.
        var script: [Cue] = []

        static func == (a: Part, b: Part) -> Bool { a.model == b.model && a.x == b.x && a.y == b.y && a.after == b.after }
        func hash(into h: inout Hasher) { h.combine(model); h.combine(x); h.combine(y); h.combine(after) }
    }

    var id: String
    var title: String
    /// What happens, in a few words.
    var line: String
    /// How far in front of you the middle of the stage is, in metres.
    var distance: Float = 2.2
    var effects: [StageEffect] = []
    var loops: [String] = []
    /// The creatures on its card.
    var cover: [String]
    var parts: [Part]

    static func named(_ id: String?) -> StageSetup? { all.first { $0.id == id } }

    // Phones are held upright, so a picture is narrow: two metres away it's only a metre and a half wide. Everything
    // stands within a third of its distance either side of the middle, with the smaller ones in front.
    static let all: [StageSetup] = [
        StageSetup(id: "visitor", title: "A T. rex drops by", line: "It walks in, roars, then follows you", distance: 2.8, loops: ["air-jungle"], cover: ["trex"], parts: [
            Part(model: "trex", x: -2.3, y: 2.1, turn: -50,
                 script: [.go(SIMD2(-0.35, 0.35), run: false), .act("act"), .wait(0.7), .act("act"), .mind(.follow)]),
        ]),
        StageSetup(id: "dance", title: "Robot dance-off", line: "Four robots, one mirror ball", distance: 2.7, effects: [.disco], loops: ["music-disco"],
                   cover: ["mech-panda", "mech-flamingo", "mech-frog"], parts: [
            Part(model: "mech-panda", x: -0.42, y: -0.15, size: 0.78, turn: 8, script: [.mind(.dance)]),
            Part(model: "mech-flamingo", x: 0.46, y: -0.05, size: 0.86, turn: -8, after: 0.25, script: [.mind(.dance)]),
            Part(model: "mech-frog", x: -0.82, y: 1.05, size: 0.8, turn: 14, after: 0.5, script: [.mind(.dance)]),
            Part(model: "mech-bee", x: 0.92, y: 1.15, size: 0.85, turn: -14, after: 0.75, script: [.mind(.dance)]),
        ]),
        StageSetup(id: "sharks", title: "Shark tank", line: "Your room, underwater", distance: 2.4, effects: [.underwater], loops: ["air-underwater"],
                   cover: ["great-white", "manta"], parts: [
            Part(model: "great-white", x: -1.0, y: 0.6, size: 1.6, turn: 0, lift: 1.05, script: [.mind(.circle(SIMD2(0, 0.6), 1.0, 1))]),
            Part(model: "great-white", x: 1.0, y: 0.8, size: 1.3, turn: 180, lift: 1.65, after: 0.3, script: [.mind(.circle(SIMD2(0, 0.7), 1.05, 1))]),
            Part(model: "manta", y: 1.6, size: 1.0, lift: 0.7, after: 0.5, script: [.mind(.circle(SIMD2(0, 0.9), 0.75, -1))]),
            Part(model: "clownfish", x: 0.3, y: -0.2, size: 0.28, lift: 1.2, after: 0.6, script: [.mind(.circle(SIMD2(0, -0.1), 0.42, 1))]),
            Part(model: "clownfish", x: -0.4, y: -0.1, size: 0.22, lift: 1.08, after: 0.8, script: [.mind(.circle(SIMD2(0, -0.1), 0.5, 1))]),
            Part(model: "blue-tang", x: -0.3, y: 0.2, size: 0.3, lift: 1.42, after: 0.9, script: [.mind(.circle(SIMD2(0.05, 0.1), 0.6, -1))]),
            Part(model: "blue-tang", x: 0.4, y: 0.3, size: 0.24, lift: 0.85, after: 1.1, script: [.mind(.circle(SIMD2(-0.05, 0.1), 0.52, -1))]),
        ]),
        StageSetup(id: "puppies", title: "Puppy pile", line: "Four dogs and a fox who won't leave your side", distance: 2.3,
                   cover: ["shiba", "husky", "fox"], parts: [
            Part(model: "shiba", x: -0.3, y: 0.3, script: [.act("act"), .mind(.follow)]),
            Part(model: "husky", x: 0.42, y: 0.5, after: 0.2, script: [.act("jump"), .mind(.follow)]),
            Part(model: "shiba", x: 0.7, y: 0.0, size: 0.38, after: 0.4, script: [.mind(.follow)]),
            Part(model: "husky", x: -0.75, y: 0.1, size: 0.45, after: 0.6, script: [.act("act"), .mind(.follow)]),
            Part(model: "fox", x: 0.05, y: 1.4, after: 0.9, script: [.mind(.follow)]),
        ]),
        StageSetup(id: "crabs", title: "Crab party", line: "Six crabs who heard music", distance: 1.9, effects: [.confetti], loops: ["music-calypso"],
                   cover: ["crab"], parts: [
            Part(model: "crab", x: 0, y: -0.2, size: 0.42, script: [.mind(.dance)]),
            Part(model: "crab", x: -0.44, y: 0.15, size: 0.3, turn: 12, after: 0.12, script: [.mind(.dance)]),
            Part(model: "crab", x: 0.44, y: 0.15, size: 0.3, turn: -12, after: 0.24, script: [.mind(.dance)]),
            Part(model: "crab", x: -0.68, y: 0.75, size: 0.28, turn: 18, after: 0.36, script: [.mind(.dance)]),
            Part(model: "crab", x: 0.68, y: 0.75, size: 0.28, turn: -18, after: 0.48, script: [.mind(.dance)]),
            Part(model: "crab", x: 0, y: 1.0, size: 0.62, after: 0.6, script: [.mind(.dance)]),
        ]),
        StageSetup(id: "spider", title: "Don't look down", line: "A giant spider crosses the floor to you", distance: 1.9, cover: ["spider"], parts: [
            Part(model: "spider", x: 0.8, y: 1.9, size: 0.42, script: [.go(SIMD2(0, 0), run: false), .act("act"), .wait(0.4), .mind(.follow)]),
        ]),
        StageSetup(id: "farm", title: "Petting zoo", line: "Small animals pottering about and grazing", distance: 2.6, loops: ["air-farm"],
                   cover: ["cow", "alpaca", "donkey"], parts: [
            Part(model: "cow", x: -0.5, y: 0.6, size: 0.95, turn: 40, script: [.mind(.wander(SIMD2(-0.42, 0.55), 0.4))]),
            Part(model: "alpaca", x: 0.6, y: 0.8, size: 1.1, turn: -30, after: 0.25, script: [.mind(.wander(SIMD2(0.55, 0.8), 0.4))]),
            Part(model: "donkey", x: 0.05, y: 1.6, size: 0.9, turn: 80, after: 0.5, script: [.mind(.wander(SIMD2(0, 1.6), 0.6))]),
            Part(model: "shiba", x: 0.15, y: -0.35, size: 0.42, after: 0.75, script: [.mind(.wander(SIMD2(0, -0.15), 0.55))]),
        ]),
        StageSetup(id: "raptors", title: "Raptor pack", line: "They come from both sides", distance: 2.4, loops: ["air-jungle"], cover: ["raptor", "raptor"], parts: [
            Part(model: "raptor", x: -2.4, y: 1.3, size: 0.62, turn: -60, script: [.go(SIMD2(-0.42, 0), run: true), .act("act"), .mind(.follow)]),
            Part(model: "raptor", x: 2.4, y: 1.7, size: 0.66, turn: 60, after: 0.8, script: [.go(SIMD2(0.46, 0.35), run: true), .act("act"), .mind(.follow)]),
            Part(model: "raptor", x: 0.3, y: 2.8, size: 0.58, after: 1.7, script: [.go(SIMD2(0.02, 1.0), run: true), .act("act"), .mind(.follow)]),
        ]),
        StageSetup(id: "moon", title: "Moon landing", line: "A red panda, a frog and a rover", distance: 2.5, cover: ["astro-panda", "planet-blue"], parts: [
            Part(model: "astro-panda", x: -0.32, y: -0.1, size: 1.05, script: [.act("act"), .wait(1.2), .act("jump"), .mind(.wander(SIMD2(-0.28, 0.1), 0.4))]),
            Part(model: "astro-frog", x: 0.5, y: 0.45, size: 1.0, turn: -20, after: 0.4, script: [.act("jump"), .mind(.wander(SIMD2(0.5, 0.55), 0.4))]),
            Part(model: "rover", x: -0.75, y: 1.4, size: 0.9, turn: 35, after: 0.2),
            Part(model: "planet-blue", x: 0.72, y: 1.5, size: 0.5, lift: 1.75, after: 0.7),
        ]),
        StageSetup(id: "snow", title: "Snow day", line: "It's snowing indoors", distance: 2.6, effects: [.snow], loops: ["music-winter"],
                   cover: ["snowman", "stag"], parts: [
            Part(model: "christmas-tree", x: -0.62, y: 0.95, size: 1.7),
            Part(model: "snowman", x: 0.26, y: 0.05, size: 0.85, turn: -8, after: 0.2),
            Part(model: "stag", x: 0.75, y: 1.2, size: 1.35, turn: -50, after: 0.4, script: [.mind(.wander(SIMD2(0.7, 1.25), 0.35))]),
            Part(model: "fox", x: -0.4, y: -0.2, size: 0.42, turn: -30, after: 0.7, script: [.mind(.wander(SIMD2(-0.3, -0.1), 0.45))]),
        ]),
        StageSetup(id: "reef", title: "Living-room reef", line: "A dolphin, and everyone it knows", distance: 2.3, effects: [.bubbles], loops: ["air-underwater"],
                   cover: ["dolphin", "clownfish", "puffer"], parts: [
            Part(model: "dolphin", x: -0.9, y: 0.5, size: 1.2, turn: 0, lift: 1.4, script: [.mind(.circle(SIMD2(0, 0.55), 0.95, 1))]),
            Part(model: "clownfish", x: -0.4, y: 0, size: 0.3, lift: 1.1, after: 0.2, script: [.mind(.circle(SIMD2(0, 0), 0.5, -1))]),
            Part(model: "puffer", x: 0.4, y: 0.2, size: 0.34, lift: 0.85, after: 0.35, script: [.mind(.circle(SIMD2(0.05, 0.1), 0.42, 1))]),
            Part(model: "blobfish", x: 0, y: -0.3, size: 0.36, lift: 0.6, after: 0.5, script: [.mind(.wander(SIMD2(0, 0), 0.4))]),
            Part(model: "koi", x: -0.5, y: 0.6, size: 0.36, lift: 1.65, after: 0.65, script: [.mind(.circle(SIMD2(0, 0.3), 0.65, -1))]),
        ]),
        StageSetup(id: "monsters", title: "Monster disco", line: "A goblin, a skull and a bunny", distance: 2.3, effects: [.disco, .confetti], loops: ["music-disco"],
                   cover: ["goblin", "skull", "bunny"], parts: [
            Part(model: "goblin", x: -0.42, y: 0, turn: 10, script: [.mind(.dance)]),
            Part(model: "skull", x: 0.44, y: 0.05, turn: -10, after: 0.2, script: [.mind(.dance)]),
            Part(model: "bunny", x: 0.02, y: 0.85, size: 1.15, after: 0.4, script: [.act("act"), .mind(.dance)]),
            Part(model: "crab", x: 0.04, y: -0.5, size: 0.28, after: 0.6, script: [.mind(.dance)]),
        ]),
    ]
}

/// The stage laid out in the room: where its middle is, which way you were looking when it was set, and how much
/// smaller everything is than it was drawn up, to fit a small room into the same picture.
struct StageFrame {
    var middle: SIMD2<Float>
    var looking: SIMD2<Float>
    var scale: Float = 1

    /// As far away as the scene was drawn up for, or as far as the room allows: then it's smaller to match, so that it
    /// fills the picture just the same.
    init(_ s: StageSetup, from you: SIMD2<Float>, looking: SIMD2<Float>, room: Float) {
        let away = max(1.3, min(s.distance, room - 0.9))
        self.init(middle: you + looking * away, looking: looking, scale: max(0.55, min(1, away / s.distance)))
    }

    init(middle: SIMD2<Float>, looking: SIMD2<Float>, scale: Float = 1) {
        self.middle = middle
        self.looking = looking
        self.scale = scale
    }

    var right: SIMD2<Float> { SIMD2<Float>(-looking.y, looking.x) }
    /// The yaw that faces whoever set it up.
    var facing: Float { atan2(-looking.x, -looking.y) }

    func place(_ p: SIMD2<Float>) -> SIMD2<Float> { middle + (right * p.x + looking * p.y) * scale }

    /// Heights are drawn in towards eye level.
    func lift(_ h: Float) -> Float { h > 0 ? 1.25 + (h - 1.25) * scale : h }

    func place(_ m: Mind) -> Mind {
        switch m {
        case .go(let p, let run): return .go(place(p), run: run)
        case .wander(let c, let r): return .wander(place(c), r * scale)
        case .circle(let c, let r, let way): return .circle(place(c), r * scale, way)
        case .stay, .follow, .dance: return m
        }
    }

    func place(_ c: Cue) -> Cue {
        switch c {
        case .go(let p, let run): return .go(place(p), run: run)
        case .mind(let m): return .mind(place(m))
        case .act, .wait: return c
        }
    }
}
