import AVFoundation
import SceneKit
import XCTest
@testable import Cutaway

/// Makes the short videos used on the website and in the App Store preview, with the app's own stage and exporter:
/// the scenes played on the example clip, frame by frame, so they come out smooth however slow the computer is.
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
        var closer: Float = 0
    }

    @MainActor
    func testMakesTheClips() async throws {
        guard let out = ProcessInfo.processInfo.environment["CUTAWAY_CLIPS_OUT"], !out.isEmpty else { throw XCTSkip("only for making videos") }
        try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        let folder = try XCTUnwrap(Bundle.main.url(forResource: "Example", withExtension: nil))
        let d = try XCTUnwrap(ShotData.load(folder))
        let camera = try XCTUnwrap(ClipCamera(stage: StageScene()))
        let picture = try XCTUnwrap(ModelCache.shared.plain(try XCTUnwrap(Library.item("shiba"))))
        let balloon = try XCTUnwrap(Cutouts.shared.add(picture, name: "Mochi", height: 1.7)).with(.balloon)

        let clips = [
            Clip(name: "trex", thing: ("trex", 1.4, SIMD2<Float>(-3.15, 1.2), 0.9), acts: [1.5, 3.2]),
            Clip(name: "dance", scene: "dance", lead: 1.6),
            Clip(name: "sharks", scene: "sharks", lead: 2.2),
            Clip(name: "snow", scene: "snow", lead: 2.0),
            Clip(name: "puppies", scene: "puppies", lead: 0.4),
            Clip(name: "raptors", scene: "raptors"),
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
                stage.start(s, frame: StageFrame(middle: you + looking * (min(s.distance, 2.3) - c.closer), looking: looking))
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
            let dest = URL(fileURLWithPath: out).appendingPathComponent(c.name + ".mp4")
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.copyItem(at: url, to: dest)
        }
        Cutouts.shared.delete(balloon)
    }
}
