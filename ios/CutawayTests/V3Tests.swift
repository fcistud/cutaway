import AVFoundation
import SceneKit
import XCTest
@testable import Cutaway

/// The 3D library, standard sizes and how-it-fits, products from shops, and shots with things in them.
final class LibraryTests: XCTestCase {
    func testTheLibraryLoadsWithEveryModelInTheApp() throws {
        XCTAssertGreaterThanOrEqual(Library.items.count, 80)
        XCTAssertFalse(Library.categories.isEmpty)
        for it in Library.items {
            let url = try XCTUnwrap(it.url, it.id)
            XCTAssertTrue(FileManager.default.fileExists(atPath: url.path), "\(it.id) has no model file")
            XCTAssertNotNil(Library.categories.first { $0.id == it.category }, "\(it.id) is in no category")
        }
    }

    func testEveryModelLoadsAndStandsOnTheFloor() {
        for it in Library.items {
            let fish = it.height == 0
            let built = ModelCache.shared.build(it, width: max(it.width, 0.5), depth: fish ? max(it.depth, 0.5) : max(it.depth, 0.5),
                                                height: fish ? 0 : it.height)
            XCTAssertNotNil(built, "\(it.id) didn't load")
            if let b = built {
                let (lo, _) = ModelCache.bounds(of: b.holder)
                XCTAssertEqual(lo.y, 0, accuracy: 0.02, "\(it.id) doesn't stand on the floor")
            }
        }
    }

    func testDinosaursComeRoomSizedWithTheirRealSizeToHand() throws {
        let rex = try XCTUnwrap(Library.item("trex"))
        XCTAssertLessThan(rex.height, 2.0, "a room-sized T. rex fits under a ceiling")
        XCTAssertEqual(rex.real ?? 0, 5.2, accuracy: 0.01, "4 m at the hip, head up a little higher")
        XCTAssertEqual(rex.lengthPerHeight, 2.14, accuracy: 0.05)
        XCTAssertLessThan(try XCTUnwrap(Library.item("raptor")).real ?? 9, 1, "real velociraptors were turkey-sized")
    }

    func testEveryKindOfFurnitureGetsAModelThatExists() {
        for kind in ItemKind.allCases {
            for (w, d, h) in [(0.5, 0.5, 0.5), (1.6, 2.1, 1.0), (2.2, 0.9, 0.85), (1.0, 0.6, 2.0), (0.9, 0.9, 1.4)] {
                if let id = Library.model(for: kind, width: w, depth: d, height: h) {
                    XCTAssertNotNil(Library.item(id), "\(kind) at \(w)×\(d)×\(h) gets \(id), which isn't in the library")
                }
            }
        }
    }

    func testFurnitureStretchesToItsSizeAndAnimalsKeepTheirShape() throws {
        let bed = try XCTUnwrap(Library.item("bed-double"))
        let b = try XCTUnwrap(ModelCache.shared.build(bed, width: 1.6, depth: 2.1, height: 1.0))
        XCTAssertEqual(b.size.x, 1.6, accuracy: 0.01)
        XCTAssertEqual(b.size.y, 2.1, accuracy: 0.01)
        XCTAssertEqual(b.size.z, 1.0, accuracy: 0.01)
        let rex = try XCTUnwrap(Library.item("trex"))
        let r = try XCTUnwrap(ModelCache.shared.build(rex, width: 0, depth: 0, height: 2.3))
        XCTAssertEqual(r.size.z, 2.3, accuracy: 0.02)
        XCTAssertGreaterThan(r.size.y, r.size.x, "a T. rex is longer than it is wide")
        XCTAssertGreaterThanOrEqual(r.content.animationKeys.count, 4, "stand, walk, run and roar")
        // standing on the floor, centred
        let (lo, hi) = ModelCache.bounds(of: r.holder)
        XCTAssertEqual(lo.y, 0, accuracy: 0.02)
        XCTAssertEqual((lo.x + hi.x) / 2, 0, accuracy: 0.02)
    }

    func testANewThingFromTheLibraryHasARealisticFootprint() throws {
        let it = Item.from(try XCTUnwrap(Library.item("horse")))
        XCTAssertEqual(it.height, 2.0, accuracy: 0.001)
        XCTAssertGreaterThan(it.depth, it.width, "a horse is longer than it is wide")
        XCTAssertEqual(it.model, "horse")
        XCTAssertTrue(it.planned)
    }

    func testShareLinksCarryLibraryModels() throws {
        var room = Room.sample
        var it = Item.from(try XCTUnwrap(Library.item("sofa-corner")))
        it.centre = room.centre
        room.items.append(it)
        let url = try XCTUnwrap(ShareCodec.link(for: room))
        let back = try XCTUnwrap(ShareCodec.room(from: url))
        XCTAssertEqual(back.items.last?.model, "sofa-corner")
        XCTAssertEqual(back.items.count, room.items.count)
    }
}

final class SizesTests: XCTestCase {
    func testEveryCategoryHasSizesWithNamesThatDontRepeat() {
        XCTAssertGreaterThanOrEqual(Sizes.categories.count, 14)
        for c in Sizes.categories {
            XCTAssertFalse(c.options.isEmpty, c.id)
            XCTAssertEqual(Set(c.options.map(\.label)).count, c.options.count, "\(c.id) has two sizes called the same")
            for o in c.options { XCTAssertTrue(o.w > 0 && o.d > 0 && o.h > 0, "\(o.label) has no size") }
        }
        XCTAssertGreaterThanOrEqual(Sizes.categories.flatMap(\.options).count, 120)
    }

    func testBedSizesAreTheMattressPlusTheFrame() throws {
        let beds = try XCTUnwrap(Sizes.category("beds"))
        let king = try XCTUnwrap(beds.options.first { $0.label == "King (UK)" })
        XCTAssertEqual(king.w, 1.5 + Sizes.bedFrame, accuracy: 1e-9)
        XCTAssertEqual(king.d, 2.0 + Sizes.bedFrame, accuracy: 1e-9)
        let queen = try XCTUnwrap(beds.options.first { $0.label == "Queen (US)" })
        XCTAssertEqual(queen.w, 60 * 0.0254 + Sizes.bedFrame, accuracy: 1e-9)
        XCTAssertEqual(beds.options(for: .uk).count, 7)
    }

    func testATVsSizeComesFromItsDiagonal() throws {
        let tvs = try XCTUnwrap(Sizes.category("tvs"))
        let tv65 = try XCTUnwrap(tvs.options.first { $0.name == "65-inch TV" })
        XCTAssertEqual(tv65.w, 65 * 0.0254 * 0.8716 + 0.02, accuracy: 1e-9)
    }

    func testSwappingSizesKeepsTheBedsHeadAgainstTheWall() throws {
        let beds = try XCTUnwrap(Sizes.category("beds"))
        var room = ScreenshotMode.bedroomExample
        room.items.removeAll { $0.kind == .bed }
        let double = try XCTUnwrap(beds.options.first { $0.label == "Double (UK)" })
        var it = Sizes.item(double, in: beds)
        let spot = HowItFits.bestSpot(for: it, in: room)
        it.centre = spot.centre; it.angle = spot.angle
        room.items.append(it)
        let back = HowItFits.clearances(it, in: room).first { $0.side == .back }
        XCTAssertLessThan(back?.distance ?? 9, 0.05, "the head of the bed goes against a wall")
        let superKing = try XCTUnwrap(beds.options.first { $0.label == "Super king (UK)" })
        let bigger = HowItFits.resized(it, to: superKing, in: beds)
        let backBefore = it.centre + it.front * (-it.depth / 2), backAfter = bigger.centre + bigger.front * (-bigger.depth / 2)
        XCTAssertEqual(backBefore.distance(to: backAfter), 0, accuracy: 1e-9)
        XCTAssertEqual(bigger.sizeName, "Super king (UK)")
    }

    func testComparingSizesGetsTighterAsTheyGrow() throws {
        let beds = try XCTUnwrap(Sizes.category("beds"))
        var room = ScreenshotMode.bedroomExample
        room.items.removeAll { $0.kind == .bed }
        var it = Sizes.item(try XCTUnwrap(beds.options.first { $0.label == "Single (UK)" }), in: beds)
        let spot = HowItFits.bestSpot(for: it, in: room)
        it.centre = spot.centre; it.angle = spot.angle
        let rows = HowItFits.compare(it, sizes: beds.options(for: .uk), in: beds, room: room, units: .metric)
        XCTAssertEqual(rows.count, 7)
        XCTAssertLessThanOrEqual(rows.first!.2.verdict, rows.last!.2.verdict, "a small single is never worse than an emperor")
    }

    func testSomethingInFrontOfTheDoorIsInTheWay() throws {
        var room = ScreenshotMode.bedroomExample
        room.items.removeAll()
        let door = try XCTUnwrap(room.openings.first { $0.kind == .door })
        let swing = try XCTUnwrap(HowItFits.doorSwing(door, in: room))
        let c = swing.reduce(Pt(x: 0, y: 0)) { $0 + $1 } * (1 / Double(swing.count))
        let box = Item(kind: .storage, label: "Box", x: c.x, y: c.y, bottom: 0, width: 0.3, depth: 0.3, height: 0.5,
                       angle: 0, evidence: .estimated, planned: true)
        room.items.append(box)
        XCTAssertEqual(HowItFits.report(box, in: room, units: .metric).verdict, .blocks)
    }

    func testRugsGoUnderFurniture() throws {
        var room = ScreenshotMode.bedroomExample
        let bed = try XCTUnwrap(room.items.first { $0.kind == .bed })
        // a rug a little smaller than the bed, right under it: inside the room, and under furniture is where rugs go
        var rug = Item(kind: .rug, label: "Rug", x: 0, y: 0, bottom: 0, width: bed.width - 0.2, depth: bed.depth - 0.2, height: 0.01,
                       angle: bed.angle, evidence: .estimated, planned: true)
        rug.centre = bed.centre
        room.items.append(rug)
        let check = FitCheck.evaluate(rug, in: room, units: .metric)
        XCTAssertTrue(check.fits, check.message)
    }

}

final class ProductTests: XCTestCase {
    /// The same cases as tools/dimension_ref.py.
    func testReadingSizesFromShopPages() {
        let cases: [(String, Double?, Double?, Double?)] = [
            ("Width: 200 cm Depth: 90 cm Height: 85 cm", 2.0, 0.9, 0.85),
            ("W 200 x D 90 x H 85 cm", 2.0, 0.9, 0.85),
            ("H85 x W200 x D95cm", 2.0, 0.95, 0.85),
            ("Overall: 33'' H x 89'' W x 38'' D", 2.2606, 0.9652, 0.8382),
            ("Product Dimensions: 35\"D x 80\"W x 34\"H", 2.032, 0.889, 0.8636),
            ("80 x 35 x 34 inches (L x W x H)", 2.032, 0.889, 0.8636),
            ("Item dimensions L x W x H: 80 x 35 x 34 inches", 2.032, 0.889, 0.8636),
            ("200 x 90 x 85 cm", 2.0, 0.9, 0.85),
            ("King size 150x200", 1.5, 2.0, nil),
            ("Size: 5 x 8 ft", 1.524, 2.4384, nil),
            ("Width 160cm, Length 200cm", 1.6, 2.0, nil),
            ("Overall Width - Side to Side: 84''", 2.1336, nil, nil),
            ("Dimensions (cm): W120 D60 H75", 1.2, 0.6, 0.75),
            ("Height: 2 m", nil, nil, 2.0),
            ("Size H85, W200, D90cm", 2.0, 0.9, 0.85),
            ("Mattress size: 135 x 190 cm. Made in Sweden.", 1.35, 1.9, nil),
        ]
        for (text, w, d, h) in cases {
            let s = DimensionParser.parse(text)
            for (got, want, name) in [(s.width, w, "width"), (s.depth, d, "depth"), (s.height, h, "height")] {
                if let want = want {
                    XCTAssertEqual(got ?? -1, want, accuracy: 1e-3, "\(name) of \(text)")
                } else {
                    XCTAssertNil(got, "\(name) of \(text)")
                }
            }
        }
    }

    func testStructuredProductDataWins() {
        let page: [String: Any] = [
            "title": "KIVIK Sofa - IKEA", "image": "https://example.com/sofa.jpg",
            "ld": [["name": "KIVIK 3-seat sofa", "width": ["value": 228, "unitCode": "CMT"], "depth": ["value": 95, "unitCode": "CMT"],
                    "height": ["value": 83, "unitCode": "CMT"], "offers": ["price": 699, "priceCurrency": "GBP"]]],
            "text": "Width: 1 cm", "ar": "https://example.com/sofa.usdz",
        ]
        let d = PageReader.draft(from: page, url: URL(string: "https://www.ikea.com/gb/en/p/kivik"))
        XCTAssertEqual(d.name, "KIVIK 3-seat sofa")
        XCTAssertEqual(d.shop, "ikea.com")
        XCTAssertEqual(d.size.width ?? 0, 2.28, accuracy: 1e-9)
        XCTAssertEqual(d.size.depth ?? 0, 0.95, accuracy: 1e-9)
        XCTAssertEqual(d.size.height ?? 0, 0.83, accuracy: 1e-9)
        XCTAssertEqual(d.price, "GBP 699")
        XCTAssertEqual(d.shopModelURL?.lastPathComponent, "sofa.usdz")
        XCTAssertEqual(Products.guessKind(d.name), .sofa)
        XCTAssertEqual(PageReader.clean("Malm Bed Frame | Shop Name", shop: nil), "Malm Bed Frame")
    }
}

final class ShotTests: XCTestCase {
    /// ARKit's camera is in landscape; the video was turned upright. A point seen at (u, v) in the sensor's picture must
    /// land at (H - v, u) in the upright one.
    func testTheCameraTurnsWithThePicture() {
        let W: Float = 1920, H: Float = 1440, fx: Float = 1450, fy: Float = 1452, cx: Float = 955, cy: Float = 723
        let turn = simd_float4x4(simd_quatf(angle: 0.7, axis: simd_normalize(SIMD3<Float>(0.3, 1, 0.2))))
        let move = simd_float4x4(columns: (SIMD4<Float>(1, 0, 0, 0), SIMD4<Float>(0, 1, 0, 0), SIMD4<Float>(0, 0, 1, 0), SIMD4<Float>(0.4, 1.3, -0.2, 1)))
        let t = move * turn
        let world = SIMD4<Float>(0.9, 0.6, -2.4, 1)
        func project(_ m: simd_float4x4, _ fx: Float, _ fy: Float, _ cx: Float, _ cy: Float) -> SIMD2<Float> {
            let p = m.inverse * world
            return SIMD2<Float>(fx * p.x / -p.z + cx, -fy * p.y / -p.z + cy)
        }
        let sensor = project(t, fx, fy, cx, cy)
        let u = ShotData.upright(t, fx: fx, fy: fy, cx: cx, cy: cy, W: W, H: H, orientation: "portrait")
        let upright = project(u.0, u.1, u.2, u.3, u.4)
        XCTAssertEqual(upright.x, H - sensor.y, accuracy: 0.01)
        XCTAssertEqual(upright.y, sensor.x, accuracy: 0.01)
    }

    func testTheProjectionMatchesTheIntrinsics() {
        let p = ShotData.projection(fx: 640, fy: 640, cx: 270, cy: 480, w: 540, h: 960)
        // a point straight down the middle lands in the middle; one 1 m right at 2 m away lands 320 px right
        let a = p * SIMD4<Float>(0, 0, -2, 1), b = p * SIMD4<Float>(1, 0, -2, 1)
        XCTAssertEqual(a.x / a.w, 0, accuracy: 1e-5)
        XCTAssertEqual((b.x / b.w + 1) / 2 * 540, 270 + 320, accuracy: 0.01)
    }

    func testTheExampleClipLoads() throws {
        let folder = try XCTUnwrap(Bundle.main.url(forResource: "Example", withExtension: nil))
        let d = try XCTUnwrap(ShotData.load(folder))
        XCTAssertEqual(d.size, CGSize(width: 540, height: 960))
        XCTAssertGreaterThan(d.frames.count, 24)
        XCTAssertNotNil(d.occluder, "the example room's walls and furniture hide what's behind them")
        XCTAssertEqual(d.floorY, 0, accuracy: 1e-6)
        XCTAssertTrue(FileManager.default.fileExists(atPath: d.video.path))
    }

    func testVideosAreCroppedToPortrait() {
        XCTAssertEqual(ShotExporter.crop(for: CGSize(width: 1440, height: 1920)), CGRect(x: 180, y: 0, width: 1080, height: 1920))
        XCTAssertEqual(ShotExporter.crop(for: CGSize(width: 540, height: 960)), CGRect(x: 0, y: 0, width: 540, height: 960))
    }

    func testAWalkingThingGetsThereAndStops() {
        var t = ShotThing(model: "trex", x: 0, z: 0, size: 2.3)
        t.action = "walk"; t.toX = 3; t.toZ = 4
        let (mid, yaw) = t.pose(at: 1, duration: 10, speed: 1)
        XCTAssertEqual(simd_length(SIMD2<Float>(mid.x, mid.z)), 1, accuracy: 1e-4)
        XCTAssertEqual(yaw, atan2(3, 4), accuracy: 1e-5)
        let (end, _) = t.pose(at: 9, duration: 10, speed: 1)
        XCTAssertEqual(end.x, 3, accuracy: 1e-4)
        XCTAssertEqual(end.z, 4, accuracy: 1e-4)
    }

    /// The example's T. rex is what the home screen, the App Store pictures and the website show: once the camera has
    /// found it, it must stay in the picture, standing on the floor in front of the camera.
    func testTheExampleTRexStaysInThePicture() throws {
        let folder = try XCTUnwrap(Bundle.main.url(forResource: "Example", withExtension: nil))
        let d = try XCTUnwrap(ShotData.load(folder))
        let rex = ExampleShot.rex
        let lib = try XCTUnwrap(Library.item(rex.model))
        let speed = lib.speed(for: rex.action, size: rex.size)
        var seen = 0, counted = 0
        for f in d.frames where f.time >= 1.2 {
            counted += 1
            let (p, _) = rex.pose(at: f.time, duration: d.duration, speed: speed)
            for h in [Float(0.05), rex.size * 0.9] {            // its feet and its back
                let c = f.transform.inverse * SIMD4<Float>(p.x, d.floorY + h, p.z, 1)
                guard c.z < -0.3 else { continue }
                let u = f.fx * c.x / -c.z + f.cx, v = -f.fy * c.y / -c.z + f.cy
                if u > 0, u < Float(d.size.width), v > 0, v < Float(d.size.height) { seen += 1 }
            }
        }
        XCTAssertGreaterThan(counted, 48)
        XCTAssertGreaterThanOrEqual(Double(seen) / Double(counted * 2), 0.95, "the T. rex leaves the picture")
        // and it ends up roaring at the camera, not walking off
        XCTAssertEqual(rex.animation(at: d.duration - 0.1, speed: speed), "act")
    }

    func testWalkersStopWhenTheyGetThere() {
        var t = ShotThing(model: "trex", x: 0, z: 0, size: 2.3)
        t.action = "walk"; t.toX = 0; t.toZ = 2; t.then = "act"
        XCTAssertEqual(t.animation(at: 1, speed: 1), "walk")
        XCTAssertEqual(t.animation(at: 2.5, speed: 1), "act")
        t.then = nil
        XCTAssertEqual(t.animation(at: 2.5, speed: 1), "stand")
        t.action = "act"
        XCTAssertEqual(t.animation(at: 9, speed: 1), "act")
    }

    /// Makes the example video end to end, as the Share button does: a T. rex walks into the room and roars.
    /// CI saves it beside the screenshots (CUTAWAY_VIDEO_OUT), for the website and for checking by eye.
    func testMakingAVideoOfTheExample() async throws {
        let folder = try XCTUnwrap(Bundle.main.url(forResource: "Example", withExtension: nil))
        let d = try XCTUnwrap(ShotData.load(folder))
        let url = try await ShotExporter.export(d, things: [ExampleShot.rex], endCard: true) { _ in }
        let asset = AVURLAsset(url: url)
        let seconds = try await asset.load(.duration).seconds
        XCTAssertEqual(seconds, Double(d.frames.count) / d.fps + 1, accuracy: 0.15, "the clip and a one-second end card")
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let track = try XCTUnwrap(tracks.first)
        let size = try await track.load(.naturalSize)
        XCTAssertEqual(size, CGSize(width: 1080, height: 1920))
        if let out = ProcessInfo.processInfo.environment["CUTAWAY_VIDEO_OUT"], !out.isEmpty {
            try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
            let dest = URL(fileURLWithPath: out).appendingPathComponent("example-trex.mp4")
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.copyItem(at: url, to: dest)
        }
    }

    func testTheEndCardIsDrawn() throws {
        let card = try XCTUnwrap(EndCard.image(size: CGSize(width: 1080, height: 1920)))
        XCTAssertEqual(card.size.width * card.scale, 1080)
    }
}
