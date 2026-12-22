import ARKit
import AVFoundation
import SceneKit
import XCTest
@testable import Cutaway

/// A camera that has lost its place whenever it starts again, as an iPhone's has.
@MainActor
private final class Wanderer: LiveCamera {
    let stageView = SCNView(frame: CGRect(x: 0, y: 0, width: 360, height: 640))
    var view: UIView { stageView }
    var floorY: Float? = -1.4
    var shelves: [StageShelf] = []
    var walls: [StageWall] = []
    let hasMicrophone = false
    let maxSeconds = 60.0
    var coaching = false
    var onLost: ((Error?) -> Void)?
    private(set) var starts = 0
    private(set) var resumes = 0
    private(set) var stops = 0
    private(set) var pose = matrix_identity_float4x4
    private(set) var you = SIMD2<Float>(0, 0)
    private(set) var looking = SIMD2<Float>(0, -1)

    init() { stand(at: SIMD3<Float>(0, 0, 0), heading: .pi) }

    /// Holds it somewhere, pointing along the floor that way and 20 degrees down.
    func stand(at p: SIMD3<Float>, heading h: Float) {
        let down = Float(20) * .pi / 180
        let f = SIMD3<Float>(sin(h) * cos(down), -sin(down), cos(h) * cos(down))
        let right = simd_normalize(simd_cross(f, SIMD3<Float>(0, 1, 0))), up = simd_cross(right, f)
        pose = simd_float4x4(SIMD4<Float>(right, 0), SIMD4<Float>(up, 0), SIMD4<Float>(-f, 0), SIMD4<Float>(p, 1))
        you = SIMD2<Float>(p.x, p.z)
        looking = SIMD2<Float>(sin(h), cos(h))
    }

    func start(microphone: Bool) { starts += 1 }
    func stop() { stops += 1 }
    func resume(microphone: Bool) -> Bool { resumes += 1; return false }
    func now() -> LiveMoment? { LiveMoment(camera: pose) }
    func ray(through p: CGPoint) -> StageRay? {
        let d = pose * SIMD4<Float>(Float(p.x - 180) / 560, Float(320 - p.y) / 560, -1, 0), o = pose.columns.3
        return StageRay(origin: SIMD3<Float>(o.x, o.y, o.z), direction: SIMD3<Float>(d.x, d.y, d.z))
    }
    func startFilming(in folder: URL, name: String, units: UnitSystem) {}
    func stopFilming(floorY: Float, done: @escaping (Result<URL, Error>) -> Void) { done(.failure(CocoaError(.fileWriteUnknown))) }
    func photo() -> UIImage? { nil }
}

/// What only happens on a real iPhone: the camera loses its place, a call comes in, or the app is left halfway.
final class ComingBackTests: XCTestCase {
    @MainActor
    private func wait(_ seconds: Double, until done: () -> Bool = { false }) async {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end && !done() { try? await Task.sleep(nanoseconds: 30_000_000) }
    }

    private var example: URL { Bundle.main.url(forResource: "Example", withExtension: nil)! }

    @MainActor
    func testItStandsInFrontOfYouAgainAfterABreak() async throws {
        let model = CameraModel(start: .thing("raptor")), camera = Wanderer()
        model.begin(camera)
        await wait(10) { model.phase == .ready && !model.stage.cast.isEmpty }
        let a = try XCTUnwrap(model.stage.focusActor)
        await wait(0.6)
        XCTAssertTrue(UIApplication.shared.isIdleTimerDisabled, "the screen stays on")
        let was = a.at - camera.you, far = simd_length(was), facing = a.yaw - atan2(was.x, was.y)

        // the video is watched while walking to another room, where the floor is found at another height
        model.pause()
        XCTAssertFalse(UIApplication.shared.isIdleTimerDisabled, "and can go off again")
        camera.stand(at: SIMD3<Float>(6, 0.2, -3), heading: 2.1)
        camera.floorY = nil
        model.resume()
        XCTAssertEqual(camera.resumes, 1)
        await wait(0.4)
        XCTAssertEqual(model.phase, .looking)
        XCTAssertTrue(model.stage.scene.away, "nothing hangs in the air meanwhile")

        camera.floorY = -1.1
        await wait(10) { model.phase == .ready }
        XCTAssertEqual(model.phase, .ready)
        XCTAssertFalse(model.stage.scene.away)
        XCTAssertEqual(model.stage.cast.map(\.model), ["raptor"])
        XCTAssertEqual(model.stage.scene.floorY, -1.1, accuracy: 0.001)
        let now = a.at - camera.you
        XCTAssertEqual(simd_length(now), max(1.4, far), accuracy: 0.05, "as far off as before")
        XCTAssertGreaterThan(simd_dot(simd_normalize(now), camera.looking), 0.995, "straight ahead")
        XCTAssertEqual(Heading.wrap(a.yaw - atan2(now.x, now.y) - facing), 0, accuracy: 0.05, "turned to you as it was")
        model.close()
        XCTAssertFalse(UIApplication.shared.isIdleTimerDisabled)
    }

    @MainActor
    func testASceneKeepsItsShape() {
        let stage = LiveStage()
        let you = SIMD2<Float>(1, 2), h: Float = 0.4, here = SIMD2<Float>(-3, 5), g: Float = -2.2
        func dir(_ a: Float) -> SIMD2<Float> { SIMD2<Float>(sin(a), cos(a)) }
        func seen(_ p: SIMD2<Float>, from o: SIMD2<Float>, _ a: Float) -> SIMD2<Float> {
            let v = p - o, d = dir(a)
            return SIMD2<Float>(simd_dot(v, SIMD2<Float>(-d.y, d.x)), simd_dot(v, d))
        }
        // three in a row across the picture, one of them going round the others
        let right = SIMD2<Float>(-dir(h).y, dir(h).x)
        for (m, x) in [("shiba", Float(-0.8)), ("crab", 0), ("raptor", 0.8)] { stage.add(m, at: you + dir(h) * 2.5 + right * x, yaw: h + .pi, entrance: .there) }
        let ids = stage.cast.map(\.id)
        let before = ids.map { seen(stage.actor($0)!.at, from: you, h) }
        let middle = stage.middle!
        stage.actor(ids[0])!.mind = .circle(middle, 1.1, 1)
        stage.scene.effects.centre = middle
        stage.regroup(from: you, looking: dir(h), to: here, looking: dir(g))
        for (id, was) in zip(ids, before) {
            let a = stage.actor(id)!, now = seen(a.at, from: here, g)
            XCTAssertEqual(now.x, was.x, accuracy: 0.03); XCTAssertEqual(now.y, was.y, accuracy: 0.03)
            XCTAssertEqual(Heading.wrap(a.yaw - g - .pi), 0, accuracy: 0.03, "still facing you")
        }
        guard case .circle(let c, let r, let way) = stage.actor(ids[0])!.mind else { return XCTFail("it forgot what it was doing") }
        XCTAssertEqual(simd_length(c - stage.middle!), 0, accuracy: 0.01)
        XCTAssertEqual(r, 1.1); XCTAssertEqual(way, 1)
        XCTAssertEqual(simd_length(stage.scene.effects.centre - stage.middle!), 0, accuracy: 0.01, "the snow falls where it stands")
    }

    @MainActor
    func testASizeIsTapedOutAgain() async throws {
        let model = CameraModel(start: .fit("beds")), camera = Wanderer()
        model.begin(camera)
        await wait(10) { model.phase == .ready && model.taped != nil }
        let size = try XCTUnwrap(model.tapedSize)
        model.pause()
        camera.stand(at: SIMD3<Float>(-2, 0, 4), heading: 0.7)
        camera.floorY = -1.5
        model.resume()
        await wait(10) { model.phase == .ready }
        XCTAssertEqual(model.tapedSize?.model, size.model)
        XCTAssertEqual(model.stage.cast.count, 1, "one bed, not two")
        let a = try XCTUnwrap(model.stage.actor(model.taped))
        XCTAssertGreaterThan(simd_dot(simd_normalize(a.at - camera.you), camera.looking), 0.8, "where you're looking now")
        model.close()
    }

    /// Chosen in a sheet while the floor was still being found: it comes in when there's somewhere to stand.
    @MainActor
    func testWhatYouChoseMeanwhileComesIn() async throws {
        let model = CameraModel(start: .thing("crab")), camera = Wanderer()
        model.begin(camera)
        await wait(10) { model.phase == .ready }
        model.pause()
        camera.floorY = nil
        model.resume()
        model.add("shiba")
        model.add("bunny")
        await wait(0.3)
        XCTAssertEqual(model.stage.cast.map(\.model), ["crab"])
        camera.floorY = -1.4
        await wait(10) { model.phase == .ready }
        XCTAssertEqual(model.stage.cast.map(\.model), ["crab", "shiba", "bunny"])
        model.close()
    }

    /// A big photo is opened small, the right way up.
    func testBigPhotosOpenSmall() throws {
        let f = UIGraphicsImageRendererFormat(); f.scale = 1
        let big = UIGraphicsImageRenderer(size: CGSize(width: 3000, height: 1500), format: f).image { c in
            UIColor.red.setFill(); c.fill(CGRect(x: 0, y: 0, width: 1500, height: 1500))
        }
        let data = try XCTUnwrap(UIImage(cgImage: big.cgImage!, scale: 1, orientation: .right).jpegData(compressionQuality: 0.8))
        let small = try XCTUnwrap(Sticker.open(data, longest: 1600))
        XCTAssertEqual(small.size.width, 800, accuracy: 1); XCTAssertEqual(small.size.height, 1600, accuracy: 1)
        XCTAssertNil(Sticker.open(Data("not a picture".utf8), longest: 1600))
    }

    @MainActor
    func testTheCameraStaysOffUnderAVideo() async throws {
        let model = CameraModel(start: .thing("crab")), camera = Wanderer()
        model.begin(camera)
        await wait(10) { model.phase == .ready }
        model.pause()
        model.review = try XCTUnwrap(ShotEditorModel(folder: example))
        model.resume()                                          // the app comes back while the video is open
        XCTAssertEqual(camera.resumes, 0)
        model.review?.close()
        model.review = nil
        model.resume()
        XCTAssertEqual(camera.resumes, 1)
        model.close()
    }

    @MainActor
    func testACallOrAFailingCamera() async throws {
        let model = CameraModel(start: .thing("crab")), camera = Wanderer()
        model.begin(camera)
        await wait(10) { model.phase == .ready }
        camera.onLost?(nil)
        XCTAssertEqual(camera.resumes, 1, "started again after a call")
        camera.onLost?(nil)
        XCTAssertEqual(camera.resumes, 1, "once is enough while it's finding the floor")
        await wait(10) { model.phase == .ready }
        XCTAssertEqual(model.stage.cast.map(\.model), ["crab"])

        let broken = NSError(domain: ARError.errorDomain, code: ARError.Code.sensorFailed.rawValue)
        camera.onLost?(broken)
        XCTAssertEqual(camera.resumes, 2)
        camera.onLost?(broken)
        XCTAssertEqual(camera.resumes, 2, "a camera that can't start isn't started for ever")
        camera.onLost?(NSError(domain: ARError.errorDomain, code: ARError.Code.cameraUnauthorized.rawValue))
        XCTAssertEqual(model.phase, .refused)
        model.close()
    }

    /// Leaving the app while filming: the film so far is kept, and waiting when you're back.
    @MainActor
    func testLeavingWhileFilmingKeepsTheFilm() async throws {
        let store = RoomStore(), before = store.shots.count
        let model = CameraModel(start: .thing("crab"))
        model.open(store)
        let view = try XCTUnwrap(model.camera?.view)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 360, height: 640))
        window.rootViewController = UIViewController()
        window.makeKeyAndVisible()
        view.frame = window.bounds
        window.rootViewController!.view.addSubview(view)
        view.layoutIfNeeded()
        await wait(20) { model.phase == .ready && !model.stage.cast.isEmpty }
        model.toggleFilm()
        await wait(20) { model.seconds > 0.6 }
        model.leave()
        await wait(20) { model.review != nil || model.problem != nil }
        let studio = try XCTUnwrap(model.review, model.problem ?? "no video")
        XCTAssertEqual(store.shots.count, before + 1)
        XCTAssertEqual(studio.take.things.map(\.model), ["crab"])
        studio.close()
        model.close()
        if let made = store.shots.first(where: { $0.folder.lastPathComponent == studio.folder.lastPathComponent }) { store.delete(made) }
        window.isHidden = true
    }

    /// iPhones don't let an app draw while it's out of sight, so a video that's being made starts again.
    @MainActor
    func testAVideoLeftHalfwayIsFinishedLater() async throws {
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("left-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.copyItem(at: example, to: copy)
        defer { try? FileManager.default.removeItem(at: copy) }
        // a second of it is enough
        let path = copy.appendingPathComponent("camera.json")
        var info = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: path)) as? [String: Any])
        info["frames"] = Array((info["frames"] as? [Any] ?? []).prefix(30))
        try JSONSerialization.data(withJSONObject: info).write(to: path)
        let model = try XCTUnwrap(ShotEditorModel(folder: copy))
        model.add("shiba")
        model.make(endCard: false)
        await wait(60) { model.progress > 0.03 }
        XCTAssertEqual(model.render, .working)
        model.leave()
        XCTAssertEqual(model.render, .none)
        await wait(0.5)
        XCTAssertEqual(model.render, .none, "nothing is made out of sight")
        model.back(endCard: false)
        XCTAssertEqual(model.render, .working)
        await wait(240) { model.render != .working }
        guard case .ready(let url) = model.render else { return XCTFail("\(model.render)") }
        let seconds = try await AVURLAsset(url: url).load(.duration).seconds
        XCTAssertEqual(seconds, model.data.duration, accuracy: 0.2)
        model.back(endCard: false)
        XCTAssertEqual(model.render, .ready(url), "and isn't made twice")
        model.close()
    }

    /// Phones are pointed straight down at the floor, where up says little about which way they're held.
    func testVideosComeOutUpright() {
        func held(_ x: Float, _ y: Float) -> String { ARFilm.held(upX: x, upY: y).0 }
        XCTAssertEqual(held(-1, 0), "portrait")
        XCTAssertEqual(held(-0.7, 0.7), "portrait")
        for (x, y) in [(0.05, 0.08), (-0.05, -0.12), (0.09, -0.05), (0, 0)] as [(Float, Float)] { XCTAssertEqual(held(x, y), "portrait", "straight down, \(x) \(y)") }
        XCTAssertEqual(held(0, 1), "landscapeRight")
        XCTAssertEqual(held(0, -1), "landscapeLeft")
        XCTAssertEqual(held(0.05, 0.35), "landscapeRight", "on its side, looking down")
        XCTAssertEqual(held(0.64, 0.77), "landscapeRight", "on its side, tilted")
        XCTAssertEqual(held(1, 0), "portraitUpsideDown")
    }
}
