import AVFoundation
import SceneKit
import XCTest
@testable import Cutaway

/// The live stage: how things move, sound and are remembered; cutouts, scenes and taped sizes; and a whole recording.
final class StageTests: XCTestCase {
    func testEverythingInTheLibraryHasItsSoundsAndFeet() {
        XCTAssertGreaterThanOrEqual(Library.items.count, 111)
        for it in Library.items {
            if let v = it.voice { XCTAssertNotNil(SoundBank.info(v), "\(it.id) says \(v), which isn't a sound") }
            if let f = it.feet { XCTAssertNotNil(SoundBank.info(f), "\(it.id) walks on \(f), which isn't a sound") }
            if it.isCreature { XCTAssertNotNil(it.voice, "\(it.id) has no voice") }
            if it.feet != nil, it.anims?["walk"] != nil, it.id != "crab", it.id != "goblin", it.id != "skull" { XCTAssertFalse((it.steps?["walk"] ?? []).isEmpty, "\(it.id) walks without a footfall") }
            if let t = it.trick { XCTAssertNotNil(Trick(rawValue: t), "\(it.id) does \(t), which isn't a trick") }
        }
        for name in SoundBank.names { XCTAssertGreaterThan(SoundBank.samples(name).count, 500, "\(name) is silent") }
    }

    /// Furniture vanished from Cutaway 3's videos because it was built with no width. Never again.
    @MainActor
    func testEverythingShowsUpOnAStage() throws {
        for it in Library.items {
            let b = try XCTUnwrap(StageModels.build(it.id), it.id)
            let (lo, hi) = ModelCache.bounds(of: b.holder)
            let size = hi - lo
            XCTAssertGreaterThan(min(size.x, size.z), 0.004, "\(it.id) is flat")
            XCTAssertGreaterThan(size.y, 0.004, "\(it.id) has no height")
            XCTAssertEqual(lo.y, 0, accuracy: 0.03, "\(it.id) doesn't stand on the floor")
            if it.animated { XCTAssertGreaterThan(b.rig?.jointCount ?? 0, 1, "\(it.id)'s skeleton wasn't found") }
        }
    }

    func testASkeletonStrikesTheSamePoseForTheSameMoment() throws {
        let b = try XCTUnwrap(StageModels.build("trex")), rig = try XCTUnwrap(b.rig)
        func pose(_ clip: String, _ t: Float) -> [simd_float4x4] {
            rig.pose(clip, t)
            var all: [simd_float4x4] = []
            b.content.enumerateHierarchy { n, _ in all.append(n.simdTransform) }
            return all
        }
        let a = pose("walk", 0.4), roar = pose("act", 0.5), again = pose("walk", 0.4), round = pose("walk", 0.4 + rig.file.duration("walk"))
        XCTAssertEqual(a.count, again.count)
        XCTAssertTrue(zip(a, again).allSatisfy { simd_almost_equal_elements($0, $1, 1e-5) })
        XCTAssertTrue(zip(a, round).allSatisfy { simd_almost_equal_elements($0, $1, 1e-3) }, "a walk goes round and round")
        XCTAssertFalse(zip(a, roar).allSatisfy { simd_almost_equal_elements($0, $1, 1e-3) }, "a roar isn't a walk")
    }

    private func run(_ a: StageActor, _ seconds: Float, _ world: StageWorld = StageWorld(), each: ((StageActor) -> Void)? = nil) -> [StageEvent] {
        var events: [StageEvent] = [], t: Float = 0
        while t < seconds { events += a.step(1 / 60, world); each?(a); t += 1 / 60 }
        return events
    }

    func testItWalksWhereItsToldAndStops() {
        let a = StageActor(lib: Library.item("trex"), at: .zero, size: 1.5)
        a.go(to: SIMD2<Float>(2, 1))
        var clips = Set<String>()
        let events = run(a, 8) { clips.insert($0.pose.clip) }
        XCTAssertLessThan(simd_distance(a.at, SIMD2<Float>(2, 1)), 0.25)
        XCTAssertEqual(a.mind, .stay)
        XCTAssertTrue(clips.contains("walk"))
        XCTAssertEqual(a.pose.clip, "stand")
        let steps = events.filter { if case .step = $0 { return true }; return false }
        XCTAssertGreaterThan(steps.count, 2, "a T. rex makes a noise when it walks")
    }

    func testItsFeetDontSlide() throws {
        // on a straight run the floor passes under it exactly as fast as its feet push back
        for id in ["trex", "cow", "shiba", "astro-panda"] {
            let lib = try XCTUnwrap(Library.item(id)), size = Float(lib.height)
            let speed = lib.cruise(run: false, size: size), own = lib.pace(run: false, size: size) * lib.stride(run: false, size: size)
            XCTAssertEqual(speed, own, accuracy: speed * 0.12, id)
        }
    }

    func testItFollowsYou() {
        let a = StageActor(lib: Library.item("shiba"), at: SIMD2<Float>(0, -1.5), size: 0.55)
        a.mind = .follow
        var w = StageWorld()
        w.camera = SIMD3<Float>(4, 1.4, 3)
        w.looking = simd_normalize(SIMD2<Float>(-1, -1))
        _ = run(a, 9, w)
        let d = simd_distance(a.at, w.you)
        XCTAssertLessThan(d, 2.2, "it caught up")
        XCTAssertGreaterThan(d, 0.6, "it isn't standing on your feet")
        let facing = SIMD2<Float>(sin(a.yaw), cos(a.yaw)), to = simd_normalize(w.you - a.at)
        XCTAssertGreaterThan(simd_dot(facing, to), 0.6, "it's looking at you")
    }

    func testWanderersStayNearAndSwimmersGoRound() {
        let cow = StageActor(lib: Library.item("cow"), at: .zero, size: 1)
        cow.mind = .wander(.zero, 1.2)
        _ = run(cow, 40) { XCTAssertLessThan(simd_length($0.at), 2.0) }
        let shark = StageActor(lib: Library.item("great-white"), at: SIMD2<Float>(1.5, 0), lift: 1.2, size: 1.9)
        shark.mind = .circle(.zero, 1.5, 1)
        _ = run(shark, 6)
        var turned: Float = 0, last = atan2(shark.at.x, shark.at.y)
        _ = run(shark, 14) { s in
            XCTAssertEqual(simd_length(s.at), 1.5, accuracy: 0.6)
            let now = atan2(s.at.x, s.at.y)
            turned += Heading.wrap(now - last); last = now
        }
        XCTAssertGreaterThan(abs(turned), 3, "round and round")
    }

    func testAThingWithoutLegsHopsAndLandsBackOnTheFloor() {
        let sofa = StageActor(lib: Library.item("sofa-three"), at: .zero, size: 0.85)
        let up = sofa.perform("act")
        XCTAssertEqual(up, [.voice("boing")])
        var top: Float = 0
        _ = run(sofa, 1.5) { top = max(top, $0.pose.at.y) }
        XCTAssertGreaterThan(top, 0.1)
        XCTAssertEqual(sofa.pose.at.y, 0, accuracy: 1e-4)
        XCTAssertEqual(sofa.pose.stretch, 1, accuracy: 1e-3)
    }

    func testDroppingInMakesAThud() {
        let a = StageActor(lib: Library.item("trex"), at: .zero, size: 1.5, entrance: .drop)
        XCTAssertGreaterThan(a.pose.at.y, 0.3)
        let e = run(a, 1.2)
        XCTAssertTrue(e.contains { if case .landed = $0 { return true }; return false })
        XCTAssertEqual(a.pose.at.y, 0, accuracy: 1e-4)
        XCTAssertEqual(a.pose.size, 1.5, accuracy: 1e-3)
    }

    // MARK: remembering

    func testAPerformanceReplaysWhatHappened() throws {
        let a = StageActor(lib: Library.item("raptor"), at: .zero, size: 1)
        a.play([.go(SIMD2<Float>(1.5, 1), run: true), .act("act"), .wait(0.5), .mind(.dance)])
        var track = Performance(), seen: [(Float, Pose)] = []
        for i in 0..<360 {
            let t = Float(i) / 60
            _ = a.step(1 / 60, StageWorld())
            track.add(a.pose, at: t)
            if i % 7 == 0 { seen.append((t, a.pose)) }
        }
        XCTAssertLessThan(track.count, 360, "standing still costs nothing")
        let copy = try JSONDecoder().decode(Performance.self, from: JSONEncoder().encode(track))
        XCTAssertEqual(copy, track)
        for (t, was) in seen {
            let now = try XCTUnwrap(copy.pose(at: Double(t)))
            XCTAssertLessThan(simd_distance(now.at, was.at), 0.01, "at \(t)")
            XCTAssertLessThan(abs(Heading.wrap(now.yaw - was.yaw)), 0.02, "at \(t)")
            XCTAssertEqual(now.clip, was.clip, "at \(t)")
            XCTAssertEqual(now.clipTime, was.clipTime, accuracy: 0.03, "at \(t)")
        }
    }

    func testThingsArentThereBeforeTheyComeOrAfterTheyGo() throws {
        var t = Performance()
        for i in 60..<180 { t.add(Pose(at: SIMD3<Float>(1, 0, 0), size: 1), at: Float(i) / 30) }
        t.leaves = 5
        XCTAssertEqual(try XCTUnwrap(t.pose(at: 1)).size, 0)
        XCTAssertEqual(try XCTUnwrap(t.pose(at: 3)).size, 1)
        XCTAssertEqual(try XCTUnwrap(t.pose(at: 5.5)).size, 0)
    }

    func testAPerformanceCanBeMovedTurnedAndSized() throws {
        var t = Performance()
        for i in 0..<60 { t.add(Pose(at: SIMD3<Float>(Float(i) / 60, 0, 0), yaw: .pi / 2, size: 1), at: Float(i) / 30) }
        t.shift(x: 2, z: 1); t.scale(3)
        let p = try XCTUnwrap(t.pose(at: 1))
        XCTAssertEqual(p.at.x, 2.5, accuracy: 0.01); XCTAssertEqual(p.at.z, 1, accuracy: 0.001); XCTAssertEqual(p.size, 3, accuracy: 1e-4)
        t.turn(.pi / 2, about: 1)
        XCTAssertLessThan(simd_distance(try XCTUnwrap(t.pose(at: 1)).at, p.at), 0.001, "it turns where it stands")
        XCTAssertGreaterThan(abs(try XCTUnwrap(t.pose(at: 0)).at.z - 1), 0.3, "and its path turns with it")
    }

    func testVideosFromCutawayThreeStillOpen() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let old = #"[{"id":"6B29FC40-CA47-1067-B31D-00DD010662DA","model":"trex","x":1,"z":2,"lift":0,"yaw":0.5,"size":1.5,"action":"walk","toX":2,"toZ":3,"then":"act"}]"#
        try Data(old.utf8).write(to: folder.appendingPathComponent("things.json"))
        let t = Take.load(folder)
        XCTAssertEqual(t.things.count, 1)
        XCTAssertEqual(t.things.first?.then, "act")
        XCTAssertNil(t.things.first?.filmed)
    }

    // MARK: scenes

    func testEveryScenePlays() throws {
        XCTAssertGreaterThanOrEqual(StageSetup.all.count, 12)
        XCTAssertEqual(Set(StageSetup.all.map(\.id)).count, StageSetup.all.count)
        for s in StageSetup.all {
            for l in s.loops { XCTAssertEqual(SoundBank.info(l)?.loop, true, "\(s.id) plays \(l)") }
            for c in s.cover { XCTAssertNotNil(Library.item(c), "\(s.id)'s cover") }
            let frame = StageFrame(middle: SIMD2<Float>(0, -s.distance), looking: SIMD2<Float>(0, -1))
            XCTAssertEqual(frame.place(SIMD2<Float>(1, 0)).x, 1, accuracy: 1e-5, "right is right")
            XCTAssertEqual(frame.place(SIMD2<Float>(0, 1)).y, -s.distance - 1, accuracy: 1e-5, "away is away")
            for p in s.parts {
                let lib = try XCTUnwrap(Library.item(p.model), "\(s.id) needs \(p.model)")
                let a = StageActor(lib: lib, at: frame.place(SIMD2<Float>(p.x, p.y)), lift: p.lift ?? Float(lib.floats ?? 0), yaw: frame.facing,
                                   size: p.size ?? StageModels.usualSize(p.model))
                a.play(p.script.map(frame.place))
                _ = run(a, 25) { XCTAssertTrue($0.at.x.isFinite && $0.pose.size.isFinite && simd_length($0.at) < 9, "\(p.model) left \(s.id)") }
            }
        }
    }

    /// Phones are held upright: what isn't near the middle isn't in the picture.
    func testScenesFitAnUprightPicture() {
        for s in StageSetup.all {
            for p in s.parts {
                // where it ends up: the last place it goes, or where it starts
                var x = p.x, y = p.y, round: Float = 0
                for c in p.script {
                    switch c {
                    case .go(let to, _): x = to.x; y = to.y
                    case .mind(.circle(let c, let r, _)), .mind(.wander(let c, let r)): x = c.x; y = c.y; round = r
                    default: break
                    }
                }
                XCTAssertLessThanOrEqual(abs(x) + round * 0.7, 0.37 * (s.distance + y) + 0.03, "\(p.model) leaves the picture in \(s.id)")
                XCTAssertGreaterThan(s.distance + y - round, 0.9, "\(p.model) comes too close in \(s.id)")
            }
        }
        // in a small room it's all closer, and smaller to match
        let s = StageSetup.all[1], big = StageFrame(s, from: .zero, looking: SIMD2<Float>(0, -1), room: 9), small = StageFrame(s, from: .zero, looking: SIMD2<Float>(0, -1), room: 2.6)
        XCTAssertEqual(big.scale, 1); XCTAssertEqual(-big.middle.y, s.distance, accuracy: 1e-4)
        XCTAssertEqual(-small.middle.y, 1.7, accuracy: 1e-4); XCTAssertEqual(small.scale, 1.7 / s.distance, accuracy: 1e-4)
        let a = big.place(SIMD2<Float>(0.5, 0.3)), b = small.place(SIMD2<Float>(0.5, 0.3))
        XCTAssertEqual(a.x / -a.y, b.x / -b.y, accuracy: 1e-4, "the same place in the picture")
    }

    // MARK: cutouts

    private func disc(_ n: Int) -> [Float] {
        (0...n).flatMap { y in (0...n).map { x in
            let dx = Float(x) / Float(n) - 0.5, dy = Float(y) / Float(n) - 0.5
            return max(0, min(1, 0.5 + (0.4 - (dx * dx + dy * dy).squareRoot()) * Float(n)))
        } }
    }

    func testAnOutlineBecomesAMesh() {
        let m = MaskMesh(solid: disc(60), columns: 60, rows: 60, aspect: 1)
        XCTAssertEqual(m.area, .pi * 0.16, accuracy: 0.01)
        // the rim is one closed loop: every corner on it is left once and reached once
        XCTAssertEqual(Set(m.rim.map(\.0)), Set(m.rim.map(\.1)))
        XCTAssertGreaterThan(m.rim.count, 60)
        // blown up, a disc is a ball
        XCTAssertEqual(m.puff.max() ?? 0, 0.4, accuracy: 0.03)
        XCTAssertEqual(m.points.count, m.puff.count)
        XCTAssertTrue(MaskMesh(solid: [Float](repeating: 0, count: 100), columns: 9, rows: 9, aspect: 1).triangles.isEmpty)
    }

    private func dot(_ colour: UIColor = .red) -> UIImage {
        let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = false
        return UIGraphicsImageRenderer(size: CGSize(width: 300, height: 400), format: f).image { _ in
            colour.setFill(); UIBezierPath(ovalIn: CGRect(x: 60, y: 100, width: 180, height: 240)).fill()
        }
    }

    func testACutoutBecomesCardboardOrABalloon() async throws {
        let store = Cutouts.shared, before = store.all.count
        let lifted = try await CutoutMaker.lift(dot())
        XCTAssertLessThan(lifted.size.width, 200, "trimmed to what's solid")
        let c = try XCTUnwrap(store.add(lifted, name: "Dot"))
        defer { store.delete(c) }
        XCTAssertEqual(store.all.count, before + 1)
        XCTAssertEqual(c.aspect, 0.76, accuracy: 0.05)
        for style in Cutout.Style.allCases {
            let id = c.with(style).model
            XCTAssertEqual(store.cutout(id)?.style, style)
            let b = try XCTUnwrap(StageModels.build(id))
            let (lo, hi) = ModelCache.bounds(of: b.holder)
            XCTAssertEqual(hi.y, 1, accuracy: 0.06)
            if style == .balloon { XCTAssertGreaterThan(hi.z - lo.z, 0.25, "a balloon is fat") }
        }
        // its edge is white all round
        let image = try XCTUnwrap(store.image(c)?.cgImage)
        XCTAssertTrue(Sticker.hasClearBackground(image))
    }

    // MARK: shops

    @MainActor
    func testTheShopBrowserKnowsWhichSiteItIsOn() {
        XCTAssertEqual(Site.name("www.ikea.com"), "ikea.com")
        XCTAssertEqual(Site.name("m.johnlewis.co.uk"), "johnlewis.co.uk")
        XCTAssertEqual(Site.name("shop.example.com.au"), "example.com.au")
        XCTAssertEqual(Site.name("made.com"), "made.com")
        XCTAssertNotEqual(Site.name("www.google.com"), Site.name("www.ikea.com"))
        XCTAssertNotEqual(Site.name("evil-ikea.com"), Site.name("ikea.com"))
        // and is asked before it goes anywhere
        XCTAssertTrue(BrowserModel().responds(to: NSSelectorFromString("webView:decidePolicyForNavigationAction:decisionHandler:")))
    }

    // MARK: taped sizes

    func testATapedSizeSurvivesBeingWrittenDown() throws {
        let beds = try XCTUnwrap(Sizes.category("beds")), all = beds.options(for: .uk)
        for (i, o) in all.enumerated() {
            let t = TapedSize(o, in: beds, shown: i % 2 == 0, comparing: all)
            let back = try XCTUnwrap(TapedSize(model: t.model))
            XCTAssertEqual(back.label, o.label); XCTAssertEqual(back.width, o.w, accuracy: 0.001); XCTAssertEqual(back.depth, o.d, accuracy: 0.001)
            XCTAssertEqual(back.others.count, all.count - 1); XCTAssertEqual(back.shown, i % 2 == 0)
            XCTAssertNotNil(StageModels.build(t.model))
        }
        XCTAssertNil(TapedSize(model: "tape:1x0x1:beds:1:Nothing"))
        for c in Sizes.categories { for o in c.options { XCTAssertNotNil(TapedSize(model: TapedSize(o, in: c).model), o.label) } }
    }

    func testGapsToTheWalls() throws {
        // a room 4 m wide and 3 m deep, a bed 1.6 × 2.1 against the back wall, facing +z
        let walls = [StageWall(centre: SIMD3<Float>(0, 1, -1.5), normal: SIMD2<Float>(0, 1), width: 4), StageWall(centre: SIMD3<Float>(0, 1, 1.5), normal: SIMD2<Float>(0, -1), width: 4),
                     StageWall(centre: SIMD3<Float>(-2, 1, 0), normal: SIMD2<Float>(1, 0), width: 3), StageWall(centre: SIMD3<Float>(2, 1, 0), normal: SIMD2<Float>(-1, 0), width: 3)]
        let snapped = try XCTUnwrap(WallGap.nearestBehind(SIMD2<Float>(0.4, -0.35), yaw: 0.2, depth: 2.1, walls: walls))
        XCTAssertEqual(snapped.at.y, -0.45, accuracy: 1e-4); XCTAssertEqual(snapped.yaw, 0, accuracy: 1e-4)
        let gaps = Dictionary(uniqueKeysWithValues: WallGap.around(snapped.at, yaw: snapped.yaw, width: 1.6, depth: 2.1, space: StageSpace(walls: walls)).map { ($0.side, $0.metres) })
        XCTAssertEqual(gaps[.right] ?? -1, 0.8, accuracy: 0.011); XCTAssertEqual(gaps[.left] ?? -1, 1.6, accuracy: 0.011)
        XCTAssertEqual(gaps[.front] ?? -1, 0.9, accuracy: 0.011); XCTAssertEqual(gaps[.back] ?? -1, 0, accuracy: 0.011)
        XCTAssertNil(WallGap.nearestBehind(SIMD2<Float>(0, 0.4), yaw: 0, depth: 2.1, walls: walls), "too far from the wall to jump to it")
        // a chest of drawers beside it is nearer than the wall
        let drawers = StageShelf(centre: SIMD3<Float>(1.7, 0.9, -0.6), width: 0.4, depth: 0.9, yaw: 0)
        let with = WallGap.around(snapped.at, yaw: snapped.yaw, width: 1.6, depth: 2.1, space: StageSpace(walls: walls, blocks: [drawers]))
        XCTAssertEqual(with.first { $0.side == .right }?.metres ?? -1, 0.3, accuracy: 0.011)
        XCTAssertEqual(with.first { $0.side == .right }?.furniture, true)
        XCTAssertEqual(with.first { $0.side == .left }?.furniture, false)
    }

    func testATableHoldsWhatsOnIt() throws {
        let table = StageShelf(centre: SIMD3<Float>(1, 0.75, -2), width: 1.2, depth: 0.6, yaw: 0.5)
        let ray = StageRay(origin: SIMD3<Float>(1, 1.5, 0), direction: simd_normalize(SIMD3<Float>(0, -0.375, -1)))
        let (p, up) = try XCTUnwrap(ray.lands(floorY: 0, shelves: [table]))
        XCTAssertEqual(up, 0.75, accuracy: 1e-5); XCTAssertEqual(p.y, 0.75, accuracy: 1e-5)
        XCTAssertEqual(try XCTUnwrap(ray.lands(floorY: 0, shelves: [])).1, 0)
    }

    // MARK: sound

    func testAVideosSoundHasEverythingInIt() throws {
        let cues = [SoundCue(t: 0.5, name: "roar"), SoundCue(t: 2, name: "step-huge", gain: 0.6, pan: 1)]
        let (l, r) = SoundMix.render(cues: cues, loops: ["air-jungle"], voice: nil, seconds: 3.5)
        XCTAssertEqual(l.count, Int(3.5 * 44_100))
        XCTAssertLessThanOrEqual((l + r).map(abs).max() ?? 2, 1)
        func loud(_ x: [Float], _ a: Double, _ b: Double) -> Float { let s = x[Int(a * 44_100)..<Int(b * 44_100)]; return (s.reduce(0) { $0 + $1 * $1 } / Float(s.count)).squareRoot() }
        XCTAssertGreaterThan(loud(l, 0.6, 1.6), loud(l, 0, 0.4) * 2, "the roar is louder than the jungle")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("mix-test.m4a")
        try SoundMix.write(l, r, to: url)
        let back = try XCTUnwrap(SoundBank.read(url))
        XCTAssertEqual(Double(back.count) / 44_100, 3.5, accuracy: 0.1)
    }

    // MARK: people in the way

    func testPeopleAreKeptUprightAndPutBack() throws {
        // the same turn the camera's numbers get
        let W: Float = 256, H: Float = 192
        for o in ["portrait", "portraitUpsideDown", "landscapeLeft", "landscapeRight"] {
            let cam = ShotData.upright(matrix_identity_float4x4, fx: 200, fy: 200, cx: 100.5, cy: 60.5, W: W, H: H, orientation: o)
            let (x, y) = People.sensorPixel(Int(cam.3), Int(cam.4), w: 256, h: 192, orientation: o)
            XCTAssertEqual(x, 100, accuracy: 1, o); XCTAssertEqual(y, 60, accuracy: 1, o)
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("people-test.bin")
        let w = try XCTUnwrap(People.Writer(url: url, width: 48, height: 64))
        let mask = (0..<48 * 64).map { UInt8($0 % 48 > 20 ? 255 : 0) }, depth = mask.map { $0 > 0 ? UInt8(64) : 0 }
        w.add(mask: mask, depth: depth); w.add(mask: nil, depth: nil); w.add(mask: mask, depth: depth); w.close()
        let r = try XCTUnwrap(People.Reader(url: url))
        XCTAssertEqual(r.count, 3)
        XCTAssertEqual(r.frame(0)?.mask, mask); XCTAssertNil(r.frame(1)); XCTAssertEqual(r.frame(2)?.depth, depth)
    }

    /// Someone 2 m away on the right of the picture hides the right half of a red wall 3 m away, and nothing else.
    func testSomeoneInFrontHidesWhatsBehind() throws {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        let mask = (0..<192 * 256).map { UInt8($0 % 192 >= 96 ? 255 : 0) }, depth = mask.map { $0 > 0 ? UInt8(2 / People.reach * 254 + 1) : 0 }
        let frame = ShotData.Frame(time: 0, transform: matrix_identity_float4x4, fx: 640, fy: 640, cx: 270, cy: 480, light: 1000, kelvin: 6500)
        let size = CGSize(width: 540, height: 960)
        let relief = try XCTUnwrap(People.relief(People.Frame(width: 192, height: 256, mask: mask, depth: depth), camera: frame, video: size))
        let scene = SCNScene()
        scene.background.contents = UIColor.clear
        let person = SCNNode(geometry: relief); person.renderingOrder = -9; scene.rootNode.addChildNode(person)
        let red = SCNMaterial(); red.lightingModel = .constant; red.diffuse.contents = UIColor.red; red.isDoubleSided = true
        for (z, order) in [(Float(-3), 0)] {
            let wall = SCNNode(geometry: SCNPlane(width: 12, height: 12)); wall.geometry!.materials = [red]; wall.position.z = z; wall.renderingOrder = order
            scene.rootNode.addChildNode(wall)
        }
        let eye = SCNNode(); eye.camera = SCNCamera(); eye.camera!.projectionTransform = SCNMatrix4(ShotData.projection(fx: 640, fy: 640, cx: 270, cy: 480, w: 540, h: 960))
        scene.rootNode.addChildNode(eye)
        let r = SCNRenderer(device: device, options: nil); r.scene = scene; r.pointOfView = eye
        let shot = try XCTUnwrap(r.snapshot(atTime: 0, with: size, antialiasingMode: .none).cgImage)
        let a = Sticker.solidity(shot, columns: 20, rows: 20)
        XCTAssertGreaterThan(a[10 * 20 + 4], 0.9, "the wall shows on the left")
        XCTAssertLessThan(a[10 * 20 + 15], 0.1, "and is hidden behind them on the right")
    }

    // MARK: weather

    func testWeatherStaysInTheRoom() {
        for e in StageEffect.allCases where Drift.count(e) > 0 {
            for t: Float in [0, 3.3, 47] {
                for i in 0..<Drift.count(e) {
                    let (p, r) = Drift.speck(e, i, t)
                    XCTAssertTrue(p.y >= -0.01 && p.y <= 3 && abs(p.x) < 3.5 && abs(p.z) < 3.5 && r > 0, "\(e.rawValue) \(i) at \(t)")
                }
            }
        }
    }
}

/// The camera screen from opening to a finished video, with the example clip standing in for the camera.
final class CameraFlowTests: XCTestCase {
    @MainActor
    private func wait(_ seconds: Double, until done: () -> Bool = { false }) async {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end && !done() { try? await Task.sleep(nanoseconds: 30_000_000) }
    }

    @MainActor
    func testFilmingAThingAndGettingItBack() async throws {
        let store = RoomStore(), before = store.shots.count
        let model = CameraModel(start: .thing("raptor"))
        model.open(store)
        let view = try XCTUnwrap(model.camera?.view, "the example clip stands in for the camera")
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 360, height: 640))
        window.rootViewController = UIViewController()
        window.makeKeyAndVisible()
        view.frame = window.bounds
        window.rootViewController!.view.addSubview(view)
        view.layoutIfNeeded()
        await wait(10) { model.phase == .ready && !model.stage.cast.isEmpty }
        XCTAssertEqual(model.stage.cast.map(\.model), ["raptor"])
        await wait(0.8)

        model.toggleFilm()
        XCTAssertTrue(model.recording)
        await wait(5) { model.stage.filmTime != nil }
        let id = try XCTUnwrap(model.stage.cast.first?.id)
        model.stage.perform(id)
        model.add("shiba")
        await wait(20) { model.seconds > 1.3 }          // by the film's own clock: a busy Mac films fewer pictures
        model.toggleFilm()
        await wait(10) { model.review != nil || model.problem != nil }
        let studio = try XCTUnwrap(model.review, model.problem ?? "no video")
        XCTAssertEqual(store.shots.count, before + 1)

        // both are in it, with what they did, and the raptor can be heard
        XCTAssertEqual(Set(studio.take.things.map(\.model)), ["raptor", "shiba"])
        let raptor = try XCTUnwrap(studio.take.things.first { $0.model == "raptor" })
        XCTAssertGreaterThan(raptor.filmed?.count ?? 0, 3)
        XCTAssertTrue(studio.take.cues.contains { $0.name == "screech" })
        XCTAssertGreaterThan(studio.data.duration, 1)

        // told to do something else, and put back
        studio.viewSize = CGSize(width: 270, height: 480)
        studio.selected = raptor.id
        studio.setAction("jump"); studio.pause()
        XCTAssertNil(studio.selectedThing?.filmed)
        studio.setAction("filmed"); studio.pause()
        XCTAssertNotNil(studio.selectedThing?.filmed)

        // and the finished file has a picture and a sound
        let url = try await ShotExporter.export(studio.data, take: studio.take, endCard: false) { _ in }
        let asset = AVURLAsset(url: url)
        let pictures = try await asset.loadTracks(withMediaType: .video), sounds = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertEqual(pictures.count, 1); XCTAssertEqual(sounds.count, 1)
        let seconds = try await asset.load(.duration).seconds
        XCTAssertEqual(seconds, studio.data.duration, accuracy: 0.2)

        studio.close()
        model.close()
        if let made = store.shots.first(where: { $0.folder.lastPathComponent == studio.folder.lastPathComponent }) { store.delete(made) }
        window.isHidden = true
    }

    /// Makes a clip of a scene with weather and music, for the website and for checking by eye (CUTAWAY_VIDEO_OUT).
    func testASceneMakesAVideo() async throws {
        let folder = try XCTUnwrap(Bundle.main.url(forResource: "Example", withExtension: nil))
        let d = try XCTUnwrap(ShotData.load(folder))
        var mech = ShotThing(model: "mech-panda", x: -3.05, z: 1.35, yaw: 0.75, size: 1.2); mech.action = "act"
        var dog = ShotThing(model: "shiba", x: -2.55, z: 1.95, yaw: 0.6, size: 0.5); dog.action = "act"
        let take = Take(things: [mech, dog], effects: [.disco], loops: ["music-disco"])
        let url = try await ShotExporter.export(d, take: take, endCard: true) { _ in }
        let asset = AVURLAsset(url: url)
        let sounds = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertEqual(sounds.count, 1)
        if let out = ProcessInfo.processInfo.environment["CUTAWAY_VIDEO_OUT"], !out.isEmpty {
            try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
            let dest = URL(fileURLWithPath: out).appendingPathComponent("example-disco.mp4")
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.copyItem(at: url, to: dest)
        }
    }
}
