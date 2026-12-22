import AVFoundation
import SceneKit
import XCTest
@testable import Cutaway

/// Walls and furniture: things stand clear of them, walk round them, and are put where you can see them. And the
/// film behind the stage shows the right part of the right frame.
final class SpaceTests: XCTestCase {
    /// A room 4 m wide and 5 m deep with a bed in the middle of it; you're standing at the near end.
    private var room: StageSpace {
        let walls = [StageWall(centre: SIMD3<Float>(0, 1, -2.5), normal: SIMD2<Float>(0, 1), width: 4), StageWall(centre: SIMD3<Float>(0, 1, 2.5), normal: SIMD2<Float>(0, -1), width: 4),
                     StageWall(centre: SIMD3<Float>(-2, 1, 0), normal: SIMD2<Float>(1, 0), width: 5), StageWall(centre: SIMD3<Float>(2, 1, 0), normal: SIMD2<Float>(-1, 0), width: 5)]
        let bed = StageShelf(centre: SIMD3<Float>(0, 0.5, -0.4), width: 1.2, depth: 1.6, yaw: 0)
        return StageSpace(walls: walls, blocks: [bed], floorY: 0, you: SIMD2<Float>(0, 2.2))
    }

    private func world(_ s: StageSpace) -> StageWorld {
        var w = StageWorld(camera: SIMD3<Float>(s.you.x, 1.5, s.you.y), looking: SIMD2<Float>(0, -1))
        w.space = s
        return w
    }

    func testNobodyWalksThroughAWall() {
        let space = room, a = StageActor(lib: Library.item("trex"), at: SIMD2<Float>(-0.9, 1.4), size: 1.2)
        for goal in [SIMD2<Float>(-3, 1), SIMD2<Float>(5, 1.4), SIMD2<Float>(0, 6)] {
            a.go(to: goal)
            var t: Float = 0
            while t < 7 {
                _ = a.step(1 / 60, world(space)); t += 1 / 60
                XCTAssertLessThan(abs(a.at.x), 2 - a.body.halfWidth + 0.03); XCTAssertLessThan(abs(a.at.y), 2.5 - a.body.halfWidth + 0.03)
            }
            // its head is this side of the wall
            let head = a.at + SIMD2<Float>(sin(a.yaw), cos(a.yaw)) * a.body.halfLength
            XCTAssertLessThan(abs(head.x), 2.1); XCTAssertLessThan(abs(head.y), 2.6)
        }
    }

    func testADogGoesRoundTheBed() {
        let space = room, a = StageActor(lib: Library.item("shiba"), at: SIMD2<Float>(0, 1.2), size: 0.55), goal = SIMD2<Float>(0.1, -1.9)
        a.go(to: goal)
        var t: Float = 0, closest = Float.greatestFiniteMagnitude
        while t < 14 {
            _ = a.step(1 / 60, world(space)); t += 1 / 60
            // how far outside the bed's edges its middle is
            closest = min(closest, max(abs(a.at.x) - 0.6, abs(a.at.y + 0.4) - 0.8))
        }
        XCTAssertGreaterThan(closest, 0.05, "it walked over the bed")
        XCTAssertLessThan(simd_distance(a.at, goal), 0.35, "and it got there")
        // under a table it can go straight
        var table = space
        table.blocks[0].centre.y = 0.75
        let b = StageActor(lib: Library.item("shiba"), at: SIMD2<Float>(0, 1.2), size: 0.55)
        XCTAssertEqual(table.path(from: b.at, to: goal, b.body), [goal])
        XCTAssertEqual(space.path(from: b.at, to: goal, b.body).count, 3, "two corners, then the place itself")
    }

    func testSomethingNewStandsWhereYouCanSeeIt() {
        let space = room
        for (id, size) in [("trex", Float(1.5)), ("shiba", 0.55), ("mech-panda", 1.2)] {
            let a = StageActor(lib: Library.item(id), at: .zero, size: size), b = a.body
            let s = space.spot(for: b, near: SIMD2<Float>(0, 0), looking: SIMD2<Float>(0, -1), closest: 1.4, turns: [0.7, -0.7, 1, -1, 0], half: 0.42)
            XCTAssertLessThan(simd_length(space.push(b, at: s.at, yaw: s.yaw)), 0.3, "\(id) is in the furniture")
            XCTAssertLessThan(abs(s.at.x), 1.8); XCTAssertLessThan(s.at.y, 1.2)
        }
        // an empty floor: right where you point
        let open = StageSpace(you: SIMD2<Float>(0, 2)).spot(for: StageSpace.Body(halfWidth: 0.1, halfLength: 0.2, height: 0.5), near: SIMD2<Float>(0, 0), looking: SIMD2<Float>(0, -1), closest: 0.8, turns: [0], half: 0.42)
        XCTAssertLessThan(simd_length(open.at), 0.2)
    }

    func testTheExampleRoomKnowsItsFurniture() throws {
        let d = try XCTUnwrap(ShotData.load(try XCTUnwrap(Bundle.main.url(forResource: "Example", withExtension: nil))))
        XCTAssertEqual(d.shelves.count, 4)
        let desk = try XCTUnwrap(d.shelves.first { $0.width == 1.4 })
        XCTAssertEqual(desk.centre.y, 0.724, accuracy: 0.001); XCTAssertEqual(desk.centre.z, 0.36, accuracy: 0.001)
    }

    func testFactsSpeakFeetToo() throws {
        let rex = try XCTUnwrap(Library.item("trex"))
        XCTAssertTrue(try XCTUnwrap(rex.fact(in: .metric)).hasPrefix("About 12 m long and 4 m tall"))
        XCTAssertTrue(try XCTUnwrap(rex.fact(in: .imperial)).hasPrefix("About 39 ft long and 13 ft tall"))
        XCTAssertEqual(FactSizes.size("2 to 4 m", .imperial), "7 to 13 ft"); XCTAssertEqual(FactSizes.size("15 mm", .imperial), "0.6 in")
        XCTAssertEqual(FactSizes.size("4 to 7 cm", .imperial), "1.5 to 3 in"); XCTAssertEqual(FactSizes.size("3 km", .imperial), "2 miles")
        for it in Library.items { if let f = it.fact(in: .imperial) { XCTAssertFalse(f.contains("{"), f); XCTAssertFalse(f.contains(" m "), f) } }
    }

    // MARK: the film behind the stage

    /// Four colours, one to a quarter: red, green over blue, white.
    private func quarters(_ w: Int, _ h: Int) throws -> CVPixelBuffer {
        var made: CVPixelBuffer?
        CVPixelBufferCreate(kCFAllocatorDefault, w, h, kCVPixelFormatType_32BGRA,
                            [kCVPixelBufferMetalCompatibilityKey: true, kCVPixelBufferIOSurfacePropertiesKey: [String: Any]()] as CFDictionary, &made)
        let b = try XCTUnwrap(made)
        CVPixelBufferLockBaseAddress(b, [])
        let base = try XCTUnwrap(CVPixelBufferGetBaseAddress(b)).assumingMemoryBound(to: UInt8.self), row = CVPixelBufferGetBytesPerRow(b)
        for y in 0..<h {
            for x in 0..<w {
                let c: (UInt8, UInt8, UInt8) = y < h / 2 ? (x < w / 2 ? (200, 40, 40) : (40, 160, 40)) : (x < w / 2 ? (40, 40, 200) : (128, 128, 128))
                let p = base + y * row + x * 4
                p[0] = c.2; p[1] = c.1; p[2] = c.0; p[3] = 255
            }
        }
        CVPixelBufferUnlockBaseAddress(b, [])
        return b
    }

    @MainActor
    func testTheFilmFillsTheStageTheRightWayUp() throws {
        let scene = SCNScene(), cam = SCNNode()
        cam.camera = SCNCamera()
        scene.rootNode.addChildNode(cam)
        let back = try XCTUnwrap(Backdrop(player: AVPlayer(), scene: scene))
        XCTAssertTrue(back.show(try quarters(64, 96), at: 1.25))
        XCTAssertEqual(back.time, 1.25)
        let r = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        r.scene = scene
        r.pointOfView = cam
        func colour(_ u: Double, _ v: Double) throws -> [Int] {
            let image = r.snapshot(atTime: 0, with: CGSize(width: 60, height: 90), antialiasingMode: .none)
            let cg = try XCTUnwrap(image.cgImage)
            var px = [UInt8](repeating: 0, count: 4)
            let c = try XCTUnwrap(CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            c.draw(cg, in: CGRect(x: -u * Double(cg.width), y: -(1 - v) * Double(cg.height), width: Double(cg.width), height: Double(cg.height)))
            return px.prefix(3).map(Int.init)
        }
        func near(_ a: [Int], _ b: [Int], _ what: String) { for (x, y) in zip(a, b) { XCTAssertEqual(Double(x), Double(y), accuracy: 9, "\(what): \(a)") } }
        near(try colour(0.25, 0.25), [200, 40, 40], "top left"); near(try colour(0.75, 0.25), [40, 160, 40], "top right")
        near(try colour(0.25, 0.75), [40, 40, 200], "bottom left"); near(try colour(0.75, 0.75), [128, 128, 128], "bottom right")
        // only the top right of it
        back.frame(CGRect(x: 32, y: 0, width: 32, height: 48), of: CGSize(width: 64, height: 96))
        for (u, v) in [(0.1, 0.1), (0.9, 0.1), (0.1, 0.9), (0.9, 0.9)] { near(try colour(u, v), [40, 160, 40], "cropped \(u) \(v)") }
        // and a crop that's off centre one way
        back.frame(CGRect(x: 0, y: 24, width: 64, height: 48), of: CGSize(width: 64, height: 96))
        near(try colour(0.25, 0.2), [200, 40, 40], "upper half of the middle"); near(try colour(0.25, 0.8), [40, 40, 200], "lower half of the middle")
    }

    /// Every part of the picture lands where it should: each pixel's colour says where in the picture it is.
    @MainActor
    func testAnyPartOfTheFilmCanFillTheStage() throws {
        var made: CVPixelBuffer?
        CVPixelBufferCreate(kCFAllocatorDefault, 256, 256, kCVPixelFormatType_32BGRA, [kCVPixelBufferMetalCompatibilityKey: true, kCVPixelBufferIOSurfacePropertiesKey: [String: Any]()] as CFDictionary, &made)
        let b = try XCTUnwrap(made)
        CVPixelBufferLockBaseAddress(b, [])
        let base = try XCTUnwrap(CVPixelBufferGetBaseAddress(b)).assumingMemoryBound(to: UInt8.self), row = CVPixelBufferGetBytesPerRow(b)
        for y in 0..<256 { for x in 0..<256 { let p = base + y * row + x * 4; p[0] = 0; p[1] = UInt8(y); p[2] = UInt8(x); p[3] = 255 } }
        CVPixelBufferUnlockBaseAddress(b, [])
        for part in [CGRect(x: 0, y: 0, width: 1, height: 1), CGRect(x: 0, y: 0.25, width: 1, height: 0.5), CGRect(x: 0.5, y: 0, width: 0.4, height: 0.3), CGRect(x: 0.1, y: 0.6, width: 0.25, height: 0.4)] {
            let scene = SCNScene(), cam = SCNNode()
            cam.camera = SCNCamera()
            scene.rootNode.addChildNode(cam)
            let back = try XCTUnwrap(Backdrop(player: AVPlayer(), scene: scene))
            back.show(b, at: 0)
            back.frame(CGRect(x: part.minX * 400, y: part.minY * 400, width: part.width * 400, height: part.height * 400), of: CGSize(width: 400, height: 400))
            let r = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
            r.scene = scene
            r.pointOfView = cam
            let cg = try XCTUnwrap(r.snapshot(atTime: 0, with: CGSize(width: 60, height: 90), antialiasingMode: .none).cgImage)
            for (u, v) in [(0.1, 0.1), (0.9, 0.1), (0.5, 0.5), (0.1, 0.9)] {
                var px = [UInt8](repeating: 0, count: 4)
                let c = try XCTUnwrap(CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                c.draw(cg, in: CGRect(x: -u * Double(cg.width), y: -(1 - v) * Double(cg.height), width: Double(cg.width), height: Double(cg.height)))
                XCTAssertEqual(Double(px[0]) / 255, part.minX + u * part.width, accuracy: 0.03, "\(part) at \(u), \(v)")
                XCTAssertEqual(Double(px[1]) / 255, part.minY + v * part.height, accuracy: 0.03, "\(part) at \(u), \(v)")
            }
        }
    }

    /// Between a wall and a desk, the two pushes cancel out; the overlap doesn't.
    func testWedgedIsNotTheSameAsClear() {
        let wall = StageWall(centre: SIMD3<Float>(-2, 1.2, 0), normal: SIMD2<Float>(1, 0), width: 5)
        let desk = StageShelf(centre: SIMD3<Float>(-0.7, 0.72, 0), width: 1.4, depth: 0.6, yaw: 0)
        let space = StageSpace(walls: [wall], blocks: [desk], floorY: 0, you: SIMD2<Float>(1, 3))
        let chair = StageSpace.Body(halfWidth: 0.42, halfLength: 0.42, height: 0.9)
        XCTAssertLessThan(simd_length(space.push(chair, at: SIMD2<Float>(-1.57, 0), yaw: .pi / 2, tail: 1)), 0.05)
        XCTAssertEqual(space.overlap(chair, at: SIMD2<Float>(-1.57, 0), yaw: .pi / 2, tail: 1), 0.25, accuracy: 0.03)
        XCTAssertEqual(space.overlap(chair, at: SIMD2<Float>(-1.57, 1.2), yaw: .pi / 2, tail: 1), 0, accuracy: 0.001)
    }

    /// A T. rex put in the example room is all in the picture, head first, and clear of the furniture.
    @MainActor
    func testSomethingNewIsInThePicture() throws {
        let folder = try XCTUnwrap(Bundle.main.url(forResource: "Example", withExtension: nil)), d = try XCTUnwrap(ShotData.load(folder))
        let f = try XCTUnwrap(d.frame(at: ExampleShot.still)).transform
        let you = SIMD2<Float>(f.columns.3.x, f.columns.3.z), looking = simd_normalize(SIMD2<Float>(-f.columns.2.x, -f.columns.2.z)), half: Float = 270 / 640
        let walls = try XCTUnwrap(ClipCamera(stage: StageScene())).walls
        let space = StageSpace(walls: walls, blocks: d.shelves, floorY: d.floorY, you: you)
        let shape = StageModels.shape("trex"), s: Float = 1.3
        let body = StageSpace.Body(halfWidth: shape.x * s / 2, halfLength: shape.y * s / 2, height: s)
        let spot = space.spot(for: body, near: you + looking * 2.6, looking: looking, closest: body.halfLength * 0.8 + 1.2, turns: [0.7, -0.7, 1, -1, 0.35, 0], half: half)
        let head = spot.at + SIMD2<Float>(sin(spot.yaw), cos(spot.yaw)) * body.halfLength - you
        XCTAssertLessThan(abs(simd_dot(head, SIMD2<Float>(-looking.y, looking.x))), simd_dot(head, looking) * half, "its head is out of the picture")
        XCTAssertLessThan(space.overlap(body, at: spot.at, yaw: spot.yaw, tail: 0.85), 0.1, "it stands in something")
    }
}
