import AVFoundation
import SceneKit
import UIKit

/// One picture from the camera: where the phone was, the light it saw, and how far into a recording it is.
struct LiveMoment {
    /// Camera to world, upright: looking down -z with +y up in the picture.
    var camera: simd_float4x4
    var lumens: Float = 1000
    var kelvin: Float = 6500
    var film: Double?
}

/// A wall the camera has found: a flat piece of it, facing into the room.
struct StageWall: Hashable {
    var centre: SIMD3<Float>
    /// Points into the room, along the floor.
    var normal: SIMD2<Float>
    var width: Float
}

/// Wherever the live picture comes from: the iPhone's camera, or the example clip where there's no camera to use.
@MainActor
protocol LiveCamera: AnyObject {
    /// The picture with the stage drawn over it.
    var view: UIView { get }
    /// The part that draws the stage, for finding what's under a finger.
    var stageView: SCNView { get }
    /// Height of the floor in the camera's own space, once it has been found.
    var floorY: Float? { get }
    var shelves: [StageShelf] { get }
    var walls: [StageWall] { get }
    var hasMicrophone: Bool { get }
    var maxSeconds: Double { get }
    /// It's showing how to move the phone, so nothing else needs to.
    var coaching: Bool { get }
    /// Told when it has lost its place: a call took the camera, or something went wrong (then there's an error).
    var onLost: ((Error?) -> Void)? { get set }

    func start(microphone: Bool)
    func stop()
    /// Starts again after `stop`. False if the phone may have moved since, so that the floor has to be found again.
    func resume(microphone: Bool) -> Bool
    /// The floor has been found and things are standing on it.
    func settled()
    func now() -> LiveMoment?
    func ray(through p: CGPoint) -> StageRay?
    func startFilming(in folder: URL, name: String, units: UnitSystem)
    /// Finishes the recording. Gives the folder it was saved in.
    func stopFilming(floorY: Float, done: @escaping (Result<URL, Error>) -> Void)
    func photo() -> UIImage?
}

extension LiveCamera {
    var coaching: Bool { false }
    func settled() {}
}

/// The example clip standing in for a camera: in the Simulator, when the camera isn't allowed, and for trying things
/// out. Its camera path is known, so everything works on it as it does on a real room.
@MainActor
final class ClipCamera: NSObject, LiveCamera {
    let data: ShotData
    private let folder: URL
    let stageView: SCNView
    private let player: AVPlayer
    private let backdrop: Backdrop?
    private let eye = SCNNode()
    private var filming = false
    private var target: (folder: URL, name: String, units: UnitSystem)?
    private var ended: NSObjectProtocol?
    var onLost: ((Error?) -> Void)?

    var view: UIView { stageView }
    var floorY: Float? { data.floorY }
    var shelves: [StageShelf] { data.shelves }
    let walls: [StageWall]
    var hasMicrophone: Bool { false }
    var maxSeconds: Double { data.duration }

    init?(stage: StageScene) {
        guard let source = Bundle.main.url(forResource: "Example", withExtension: nil), let d = ShotData.load(source) else { return nil }
        let clip = AVPlayer(url: d.video)
        clip.isMuted = true
        clip.actionAtItemEnd = .none
        let scn = SCNView(frame: .zero)
        scn.backgroundColor = .black
        scn.scene = stage.scene
        scn.antialiasingMode = .multisampling4X
        scn.rendersContinuously = true
        scn.autoenablesDefaultLighting = false
        ScreenshotMode.ease(scn)
        folder = source
        data = d
        player = clip
        stageView = scn
        backdrop = Backdrop(player: clip, scene: stage.scene)
        walls = ClipCamera.walls(source, floorY: d.floorY)
        super.init()
        let cam = SCNCamera()
        cam.zNear = 0.02
        cam.zFar = 100
        eye.camera = cam
        stage.scene.rootNode.addChildNode(eye)
        scn.pointOfView = eye
        stage.setOccluder(d.occluder)
        stage.floorY = d.floorY
        if let f = d.frames.first { let back = f.transform.columns.2; stage.face(SIMD2<Float>(-back.x, -back.z)) }
        ended = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: clip.currentItem, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self = self, !self.filming else { return }
                self.player.seek(to: .zero)
            }
        }
    }

    deinit { if let e = ended { NotificationCenter.default.removeObserver(e) } }

    /// The example room's walls, for things to stand against and stay inside.
    private static func walls(_ folder: URL, floorY: Float) -> [StageWall] {
        guard let raw = try? Data(contentsOf: folder.appendingPathComponent("camera.json")),
              let info = try? JSONSerialization.jsonObject(with: raw) as? [String: Any],
              let room = info["room"] as? [String: Any], let corners = room["corners"] as? [[Double]], corners.count > 2 else { return [] }
        // Blender's x, y, z are our x, -z, y
        let p = corners.map { SIMD2<Float>(Float($0[0]), Float(-$0[1])) }
        let middle = p.reduce(SIMD2<Float>(0, 0), +) / Float(p.count)
        return p.indices.map { i in
            let a = p[i], b = p[(i + 1) % p.count], c = (a + b) / 2, along = simd_normalize(b - a)
            var n = SIMD2<Float>(-along.y, along.x)
            if simd_dot(n, middle - c) < 0 { n = -n }
            return StageWall(centre: SIMD3<Float>(c.x, floorY + 1.2, c.y), normal: n, width: simd_length(b - a))
        }
    }

    func start(microphone: Bool) {
        // App Store pictures are taken at the clip's best moment, not wherever it has got to
        if ScreenshotMode.on, ScreenshotMode.screen != "camera-film" {
            player.seek(to: CMTime(seconds: ExampleShot.still, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        } else { player.play() }
    }
    func stop() { player.pause() }
    /// A clip is always where it was.
    func resume(microphone: Bool) -> Bool { start(microphone: microphone); return true }

    /// When the picture that's showing was filmed.
    private var time: Double {
        let t = backdrop?.time ?? player.currentTime().seconds
        return t.isFinite ? max(0, min(t, data.duration)) : 0
    }

    /// Fills the view with the middle of the clip, as the camera's picture does.
    private var crop: CGRect {
        let b = view.bounds.size, v = data.size
        guard b.width > 0, b.height > 0 else { return CGRect(origin: .zero, size: v) }
        let k = max(b.width / v.width, b.height / v.height)
        return CGRect(x: (v.width - b.width / k) / 2, y: (v.height - b.height / k) / 2, width: b.width / k, height: b.height / k)
    }

    func now() -> LiveMoment? {
        backdrop?.advance()
        let t = time
        // App Store pictures wait for the moment they show
        if ScreenshotMode.on, ScreenshotMode.screen != "camera-film", abs(t - ExampleShot.still) > 0.1 { return nil }
        guard backdrop == nil || backdrop?.time != nil, let f = data.frame(at: t), view.bounds.width > 0 else { return nil }
        let size = view.bounds.size, c = crop
        backdrop?.frame(c, of: data.size)
        let sx = Float(size.width / c.width), sy = Float(size.height / c.height)
        eye.simdTransform = f.transform
        eye.camera?.projectionTransform = SCNMatrix4(ShotData.projection(fx: f.fx * sx, fy: f.fy * sy, cx: (f.cx - Float(c.minX)) * sx,
                                                                         cy: (f.cy - Float(c.minY)) * sy, w: Float(size.width), h: Float(size.height)))
        return LiveMoment(camera: f.transform, lumens: f.light, kelvin: f.kelvin, film: filming ? t : nil)
    }

    func ray(through p: CGPoint) -> StageRay? {
        guard let f = data.frame(at: time), view.bounds.width > 0 else { return nil }
        let c = crop
        let u = Float(c.minX + p.x * c.width / view.bounds.width), v = Float(c.minY + p.y * c.height / view.bounds.height)
        let world = f.transform * SIMD4<Float>((u - f.cx) / f.fx, -(v - f.cy) / f.fy, -1, 0)
        return StageRay(origin: SIMD3<Float>(f.transform.columns.3.x, f.transform.columns.3.y, f.transform.columns.3.z),
                        direction: SIMD3<Float>(world.x, world.y, world.z))
    }

    func startFilming(in folder: URL, name: String, units: UnitSystem) {
        target = (folder, name, units)
        filming = true
        player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero)
        player.play()
    }

    /// "Films" the clip by copying the part of it that played.
    func stopFilming(floorY: Float, done: @escaping (Result<URL, Error>) -> Void) {
        guard let t = target else { return }
        let frames = max(2, Int((time * data.fps).rounded()))
        filming = false
        target = nil
        let source = folder
        do {
            let out = t.folder.appendingPathComponent("shot-" + UUID().uuidString.prefix(8).description, isDirectory: true)
            try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: data.video, to: out.appendingPathComponent("shot.mp4"))
            let raw = try Data(contentsOf: source.appendingPathComponent("camera.json"))
            guard var info = try JSONSerialization.jsonObject(with: raw) as? [String: Any], let all = info["frames"] as? [Any] else { throw CocoaError(.fileReadCorruptFile) }
            info["frames"] = Array(all.prefix(frames))
            info["name"] = t.name
            info["created"] = Date().timeIntervalSince1970
            info["example"] = true
            try JSONSerialization.data(withJSONObject: info).write(to: out.appendingPathComponent("camera.json"), options: .atomic)
            player.play()
            done(.success(out))
        } catch { done(.failure(error)) }
    }

    func photo() -> UIImage? { stageView.snapshot() }
}
