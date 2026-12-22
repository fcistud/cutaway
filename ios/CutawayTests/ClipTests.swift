import AVFoundation
import SceneKit
import XCTest
@testable import Cutaway

/// Makes the short videos used on the website and in the App Store preview, with the app's own stage and exporter:
/// the scenes played on the example clip, frame by frame, so they come out smooth however slow the computer is.
/// And a sheet of stills of every scene, to check by eye that each fits an upright picture from start to end.
/// Only runs when asked to (CUTAWAY_CLIPS_OUT); see the "clips" job in .github/workflows/ios.yml.
final class ClipTests: XCTestCase {
    private struct Clip {
        var name: String
        var scene: String? = nil
        var thing: (model: String, size: Float?, at: SIMD2<Float>, yaw: Float)? = nil
        /// Seconds of the scene to let go by before filming.
        var lead: Float = 0
        /// When the thing does its trick.
        var acts: [Float] = []
    }

    private func outFolder() throws -> URL {
        guard let out = ProcessInfo.processInfo.environment["CUTAWAY_CLIPS_OUT"], !out.isEmpty else { throw XCTSkip("only for making videos") }
        let u = URL(fileURLWithPath: out)
        try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    /// Every scene as whoever taps it sees it: standing still, at six moments.
    @MainActor
    func testDrawsEveryScene() async throws {
        let out = try outFolder().appendingPathComponent("sheets")
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let folder = try XCTUnwrap(Bundle.main.url(forResource: "Example", withExtension: nil))
        let d = try XCTUnwrap(ShotData.load(folder))
        let walls = try XCTUnwrap(ClipCamera(stage: StageScene())).walls
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        let last = Double(d.frames.count - 2) / d.fps
        let f = try XCTUnwrap(d.frame(at: last))
        let maker = AVAssetImageGenerator(asset: AVURLAsset(url: d.video))
        maker.requestedTimeToleranceBefore = .zero; maker.requestedTimeToleranceAfter = .zero
        let still = try await maker.image(at: CMTime(seconds: last, preferredTimescale: 600)).image
        let you = SIMD2<Float>(f.transform.columns.3.x, f.transform.columns.3.z)
        let looking = simd_normalize(SIMD2<Float>(-f.transform.columns.2.x, -f.transform.columns.2.z))
        let tile = CGSize(width: 270, height: 480), moments: [Float] = [0.7, 1.6, 2.8, 4.2, 6, 8.5]
        for s in StageSetup.all {
            let stage = LiveStage()
            stage.sound.on = false
            stage.scene.floorY = d.floorY
            stage.scene.setOccluder(d.occluder)
            stage.scene.setShelves(d.shelves)
            stage.scene.light(lumens: f.light, kelvin: f.kelvin)
            stage.space = StageSpace(walls: walls, blocks: d.shelves, floorY: d.floorY, you: you)
            let eye = SCNNode()
            let cam = SCNCamera()
            cam.zNear = 0.02; cam.zFar = 100
            let kx = Float(tile.width / d.size.width), ky = Float(tile.height / d.size.height)
            cam.projectionTransform = SCNMatrix4(ShotData.projection(fx: f.fx * kx, fy: f.fy * ky, cx: f.cx * kx, cy: f.cy * ky, w: Float(tile.width), h: Float(tile.height)))
            eye.camera = cam
            eye.simdTransform = f.transform
            stage.scene.scene.rootNode.addChildNode(eye)
            let back = try XCTUnwrap(Backdrop(scene: stage.scene.scene))
            back.show(still, at: 0)
            back.frame(CGRect(origin: .zero, size: d.size), of: d.size)
            let r = SCNRenderer(device: device, options: nil)
            r.scene = stage.scene.scene
            r.pointOfView = eye
            stage.start(s, frame: StageFrame(s, from: you, looking: looking, room: stage.space.ahead(of: you, looking)))
            var pictures: [UIImage] = [], t: Float = 0, left = moments
            while let next = left.first {
                stage.tick(1 / 30, camera: f.transform, film: nil)
                t += 1 / 30
                if t >= next { pictures.append(r.snapshot(atTime: TimeInterval(t), with: tile, antialiasingMode: .multisampling4X)); left.removeFirst() }
            }
            let format = UIGraphicsImageRendererFormat(); format.scale = 1
            let sheet = UIGraphicsImageRenderer(size: CGSize(width: tile.width * CGFloat(moments.count), height: tile.height), format: format).image { _ in
                for (i, p) in pictures.enumerated() { p.draw(in: CGRect(x: CGFloat(i) * tile.width, y: 0, width: tile.width, height: tile.height)) }
            }
            try XCTUnwrap(sheet.jpegData(compressionQuality: 0.85)).write(to: out.appendingPathComponent(s.id + ".jpg"))
        }
    }

    @MainActor
    func testMakesTheClips() async throws {
        let out = try outFolder()
        let folder = try XCTUnwrap(Bundle.main.url(forResource: "Example", withExtension: nil))
        let d = try XCTUnwrap(ShotData.load(folder))
        let camera = try XCTUnwrap(ClipCamera(stage: StageScene()))
        let picture = try XCTUnwrap(ModelCache.shared.plain(try XCTUnwrap(Library.item("shiba"))))
        let balloon = try XCTUnwrap(Cutouts.shared.add(picture, name: "Mochi", height: 1.7)).with(.balloon)

        let clips = [
            Clip(name: "trex", thing: ("trex", 1.4, SIMD2<Float>(-3.3, 1.25), 1.1), acts: [1.2, 3.1]),
            Clip(name: "dance", scene: "dance", lead: 1.6),
            Clip(name: "sharks", scene: "sharks", lead: 0.6),
            Clip(name: "snow", scene: "snow", lead: 1.2),
            Clip(name: "puppies", scene: "puppies", lead: 0.2),
            Clip(name: "crabs", scene: "crabs", lead: 1.2),
            Clip(name: "spider", scene: "spider", lead: 0.6),
            Clip(name: "balloon", thing: (balloon.model, 1.7, SIMD2<Float>(-2.75, 1.65), 0.6), acts: [1.4, 3.0]),
        ]
        for c in clips {
            let stage = LiveStage()
            stage.sound.on = false
            // where the clip's camera ends up looking
            let end = try XCTUnwrap(d.frame(at: 3)).transform
            let you = SIMD2<Float>(end.columns.3.x, end.columns.3.z), looking = simd_normalize(SIMD2<Float>(-end.columns.2.x, -end.columns.2.z))
            stage.scene.floorY = d.floorY
            stage.space = StageSpace(walls: camera.walls, blocks: d.shelves, floorY: d.floorY, you: you)
            if let s = StageSetup.named(c.scene) {
                stage.start(s, frame: StageFrame(s, from: you, looking: looking, room: stage.space.ahead(of: you, looking)))
            }
            var id: UUID?
            if let t = c.thing { id = stage.add(t.model, at: t.at, yaw: t.yaw, size: t.size, entrance: .there) }
            let dt: Float = 1 / 30
            var t = -c.lead
            while t < 0 { stage.tick(dt, camera: end, film: nil); t += dt }
            t = 0
            var left = c.acts
            while Double(t) < d.duration {
                if let next = left.first, t >= next, let id = id { stage.perform(id); left.removeFirst() }
                stage.tick(dt, camera: try XCTUnwrap(d.frame(at: Double(t))).transform, film: Double(t))
                t += dt
            }
            let url = try await ShotExporter.export(d, take: stage.endFilm(), endCard: false) { _ in }
            let dest = out.appendingPathComponent(c.name + ".mp4")
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.copyItem(at: url, to: dest)
        }
        Cutouts.shared.delete(balloon)
    }
}
