import XCTest
import PDFKit
@testable import Cutaway

/// The Swift app checked against the Python references (tools/), through Vectors.swift.
final class ShareLinkTests: XCTestCase {
    func testDecodesTheLinkMadeByPython() throws {
        let room = try XCTUnwrap(ShareCodec.decode(Vectors.sampleLink))
        XCTAssertEqual(room.name, Vectors.sampleName)
        XCTAssertEqual(room.walls.count, Vectors.sampleCounts.walls)
        XCTAssertEqual(room.openings.count, Vectors.sampleCounts.openings)
        XCTAssertEqual(room.items.count, Vectors.sampleCounts.items)
        XCTAssertEqual(room.floorArea, Vectors.sampleArea, accuracy: 1e-6)
        XCTAssertEqual(room.source, .shared)
    }

    func testRoundTripKeepsEveryNumberToTheCentimetre() throws {
        let original = Room.sample
        XCTAssertFalse(original.walls.isEmpty, "sample_room.json should be in the app bundle")
        let link = try XCTUnwrap(ShareCodec.link(for: original))
        XCTAssertTrue(link.absoluteString.hasPrefix(AppConfig.viewerURL.absoluteString + "#1."))
        let back = try XCTUnwrap(ShareCodec.room(from: link))
        XCTAssertEqual(back.name, original.name)
        XCTAssertEqual(back.height, original.height, accuracy: 0.005)
        XCTAssertEqual(back.floor.count, original.floor.count)
        for (a, b) in zip(back.walls, original.walls) {
            XCTAssertEqual(a.a.x, b.a.x, accuracy: 0.005)
            XCTAssertEqual(a.b.y, b.b.y, accuracy: 0.005)
            XCTAssertEqual(a.evidence, b.evidence)
        }
        for (a, b) in zip(back.items, original.items) {
            XCTAssertEqual(a.kind, b.kind)
            XCTAssertEqual(a.label, b.label)
            XCTAssertEqual(a.width, b.width, accuracy: 0.005)
            XCTAssertEqual(a.planned, b.planned)
        }
    }

    func testCustomSchemeLinksAndJunkAreHandled() {
        XCTAssertNotNil(ShareCodec.room(from: URL(string: "cutaway://r#" + Vectors.sampleLink)!))
        XCTAssertNil(ShareCodec.decode("2.abc"))
        XCTAssertNil(ShareCodec.decode("1.not-base64-!!"))
        XCTAssertNil(ShareCodec.room(from: URL(string: "https://fcistud.github.io/cutaway/r/")!))
    }
}

final class GeometryTests: XCTestCase {
    func testWallPiecesMatchPython() throws {
        let room = try XCTUnwrap(ShareCodec.decode(Vectors.sampleLink))
        for (i, expected) in Vectors.samplePieces {
            let pieces = Geometry.wallPieces(room.walls[i], room.openings(onWall: i))
            XCTAssertEqual(pieces.count, expected.count, "wall \(i)")
            for (p, e) in zip(pieces, expected) {
                XCTAssertEqual(p.u0, e.0, accuracy: 1e-6); XCTAssertEqual(p.u1, e.1, accuracy: 1e-6)
                XCTAssertEqual(p.z0, e.2, accuracy: 1e-6); XCTAssertEqual(p.z1, e.3, accuracy: 1e-6)
            }
        }
        XCTAssertEqual(room.paintableWallArea, Vectors.samplePaintableArea, accuracy: 1e-6)
    }

    func testSquaringUpMatchesPython() {
        for (n, (traced, expected)) in Vectors.squareUp.enumerated() {
            let out = Geometry.squaredUp(traced)
            XCTAssertEqual(out.count, expected.count, "case \(n)")
            for (p, e) in zip(out, expected) {
                XCTAssertEqual(p.x, e.x, accuracy: 1e-9, "case \(n)")
                XCTAssertEqual(p.y, e.y, accuracy: 1e-9, "case \(n)")
            }
        }
    }

    func testSquaredRoomsHaveRightAngles() {
        let traced = [Pt(x: 0.01, y: -0.02), Pt(x: 4.03, y: 0.05), Pt(x: 3.98, y: 3.02), Pt(x: -0.03, y: 2.97)]
        let out = Geometry.squaredUp(traced)
        for j in out.indices {
            let a = out[(j + out.count - 1) % out.count], b = out[j], c = out[(j + 1) % out.count]
            XCTAssertEqual((a - b).normalized.dot((c - b).normalized), 0, accuracy: 1e-9)
        }
        XCTAssertFalse(Geometry.selfIntersects(out))
    }

    func testAimingAtWallsMatchesPython() {
        for (n, (o, d, fy, expected)) in Vectors.wallHits.enumerated() {
            let hit = Geometry.wallHit(origin: o, direction: d, floorY: fy, outline: Vectors.hitOutline)
            guard let e = expected else { XCTAssertNil(hit, "case \(n)"); continue }
            guard let h = hit else { XCTFail("case \(n): expected a hit"); continue }
            XCTAssertEqual(h.wall, e.wall, "case \(n)")
            XCTAssertEqual(h.u, e.u, accuracy: 1e-9, "case \(n)")
            XCTAssertEqual(h.z, e.z, accuracy: 1e-9, "case \(n)")
        }
    }

    func testDoorsAndWindowsFromTwoCornersMatchPython() {
        for (n, (a, b, height, expected)) in Vectors.openings.enumerated() {
            let got = Geometry.opening(from: a, b, roomHeight: height)
            switch (got, expected) {
            case (.success(let g), .success(let e)):
                XCTAssertEqual(g.kind, e.kind, "case \(n)")
                XCTAssertEqual(g.wall, e.wall, "case \(n)")
                XCTAssertEqual(g.offset, e.offset, accuracy: 1e-9, "case \(n)")
                XCTAssertEqual(g.width, e.width, accuracy: 1e-9, "case \(n)")
                XCTAssertEqual(g.bottom, e.bottom, accuracy: 1e-9, "case \(n)")
                XCTAssertEqual(g.height, e.height, accuracy: 1e-9, "case \(n)")
                XCTAssertEqual(g.evidence, e.evidence, "case \(n)")
            case (.failure(let g), .failure(let e)):
                XCTAssertEqual(g, e, "case \(n)")
            default:
                XCTFail("case \(n): got \(got), expected \(expected)")
            }
        }
    }

    func testNormalizedLinesUpWallsAndCentres() {
        let turned = [Pt(x: 0, y: 0), Pt(x: 3, y: 1), Pt(x: 2, y: 4), Pt(x: -1, y: 3)]
        let walls = turned.indices.map { Wall(a: turned[$0], b: turned[($0 + 1) % 4], height: 2.4, evidence: .measured) }
        let r = Geometry.normalized(Room(name: "T", source: .traced, height: 2.4, floor: turned, walls: walls, openings: [], items: []))
        for w in r.walls {
            let d = w.direction
            XCTAssertTrue(abs(d.x) < 1e-9 || abs(d.y) < 1e-9, "wall not on an axis: \(d)")
        }
        let (lo, hi) = Geometry.bounds(r.floor)
        XCTAssertEqual(lo.x + hi.x, 0, accuracy: 1e-9)
        XCTAssertEqual(lo.y + hi.y, 0, accuracy: 1e-9)
    }
}

final class FitAndCalculatorTests: XCTestCase {
    private func box(_ room: Room) -> Room {
        let p = [Pt(x: -2, y: -1.5), Pt(x: 2, y: -1.5), Pt(x: 2, y: 1.5), Pt(x: -2, y: 1.5)]
        let walls = p.indices.map { Wall(a: p[$0], b: p[($0 + 1) % 4], height: 2.5, evidence: .measured) }
        var r = room
        r.floor = p; r.walls = walls; r.height = 2.5
        return r
    }

    private func item(_ label: String, x: Double, y: Double, w: Double, d: Double, h: Double = 0.8, planned: Bool) -> Item {
        Item(kind: .box, label: label, x: x, y: y, bottom: 0, width: w, depth: d, height: h, angle: 0, evidence: .estimated, planned: planned)
    }

    func testFitCheck() {
        var room = box(Room(name: "Box", source: .traced, height: 2.5, floor: [], walls: [], openings: [], items: []))
        room.items = [item("Wardrobe", x: -1.5, y: -1.2, w: 1.0, d: 0.6, h: 2.0, planned: false)]
        let sofa = item("Sofa", x: 0.5, y: 0.8, w: 2.1, d: 0.9, planned: true)
        let fits = FitCheck.evaluate(sofa, in: room, units: .metric)
        XCTAssertTrue(fits.fits)
        XCTAssertEqual(fits.clearance ?? -1, 0.25, accuracy: 1e-9)     // 1.5 - (0.8 + 0.45)

        let through = item("Sofa", x: 1.5, y: 0.8, w: 2.1, d: 0.9, planned: true)
        XCTAssertEqual(FitCheck.evaluate(through, in: room, units: .metric).message, "It goes through a wall.")

        let clash = item("Desk", x: -1.2, y: -1.0, w: 1.2, d: 0.6, planned: true)
        XCTAssertEqual(FitCheck.evaluate(clash, in: room, units: .metric).message, "It overlaps the wardrobe.")

        let tall = item("Bookcase", x: 0, y: 0, w: 0.8, d: 0.3, h: 2.6, planned: true)
        XCTAssertEqual(FitCheck.evaluate(tall, in: room, units: .metric).message, "It's taller than the ceiling.")
    }

    func testNewFurnitureGoesWhereItFits() {
        var room = box(Room(name: "Box", source: .traced, height: 2.5, floor: [], walls: [], openings: [], items: []))
        room.items = [item("Wardrobe", x: -1.5, y: -1.2, w: 1.0, d: 0.6, h: 2.0, planned: false)]
        var sofa = item("Sofa", x: 0, y: 0, w: 2.1, d: 0.9, planned: true)
        let spot = FitCheck.bestSpot(for: sofa, in: room)
        sofa.centre = spot.centre
        sofa.angle = spot.angle
        XCTAssertTrue(FitCheck.evaluate(sofa, in: room, units: .metric).fits)
        var table = item("Pool table", x: 0, y: 0, w: 4.5, d: 3.5, planned: true)
        table.centre = FitCheck.bestSpot(for: table, in: room).centre
        XCTAssertFalse(FitCheck.evaluate(table, in: room, units: .metric).fits)
    }

    func testCalculators() {
        let room = box(Room(name: "Box", source: .traced, height: 2.5, floor: [], walls: [], openings: [
            Opening(kind: .door, wall: 0, offset: 1, width: 0.8, bottom: 0, height: 2.0, evidence: .measured),
        ], items: []))
        XCTAssertEqual(room.paintableWallArea, 14 * 2.5 - 1.6, accuracy: 1e-9)      // 33.4 m²
        let paint = Calculators.paint(room, coats: 2, coverage: 10, ceiling: false)
        XCTAssertEqual(paint.litres, 7.0, accuracy: 1e-9)                             // 6.68 rounded up to the next half litre
        XCTAssertEqual(Calculators.flooring(room, wastePercent: 10, packArea: 2).packs, 7)     // 13.2 m² / 2
        let skirting = Calculators.skirting(room, boardLength: 2.4)
        XCTAssertEqual(skirting.length, 13.2, accuracy: 1e-9)
        XCTAssertEqual(skirting.boards, 7)                                            // 14.52 / 2.4
    }

    func testUnits() {
        XCTAssertEqual(Fmt.length(2.4, .metric), "2.40 m")
        XCTAssertEqual(Fmt.length(0.82, .metric), "82 cm")
        XCTAssertEqual(Fmt.length(2.4384, .imperial), "8′")
        XCTAssertEqual(Fmt.length(1.8, .imperial), "5′ 11″")
        XCTAssertEqual(Fmt.area(22.32, .metric), "22.3 m²")
        XCTAssertEqual(Fmt.area(22.32, .imperial), "240 sq ft")
    }
}

final class ExportTests: XCTestCase {
    @MainActor
    func testEveryFormatMakesAFile() throws {
        let room = Room.sample
        for format in Exporters.Format.allCases {
            let urls = try Exporters.export(format, room: room, units: .metric)
            XCTAssertFalse(urls.isEmpty, format.rawValue)
            for url in urls {
                let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
                XCTAssertGreaterThan(size, 100, "\(format.rawValue): \(url.lastPathComponent)")
            }
        }
    }

    @MainActor
    func testReportHasTwoPages() throws {
        let url = try Report.pdf(Room.sample, units: .imperial)
        let doc = try XCTUnwrap(PDFDocument(url: url))
        XCTAssertEqual(doc.pageCount, 2)
        let text = doc.string ?? ""
        XCTAssertTrue(text.contains("Example flat"), "report text: \(text.prefix(200))")
    }

    func testBlenderScriptHasTheRoomInside() throws {
        let url = try Exporters.blenderRoomScript(Room.sample, units: .metric)
        let script = try String(contentsOf: url, encoding: .utf8)
        XCTAssertFalse(script.contains("__CUTAWAY_ROOM_JSON__"))
        XCTAssertTrue(script.contains("\"Example flat\""))
        XCTAssertTrue(script.contains("import bpy"))
    }

    func testSafeFileNames() {
        XCTAssertEqual(Exporters.safeName("Kids' room #2"), "Kids room 2")
        XCTAssertEqual(Exporters.safeName("///"), "Room")
        XCTAssertEqual(Exporters.safeName("Salle à manger"), "Salle à manger")
    }
}
