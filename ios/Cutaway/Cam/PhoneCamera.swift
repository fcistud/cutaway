import ARKit
import AVFoundation
import CoreImage
import SceneKit
import UIKit

/// The iPhone's camera with ARKit: finds the floor, tables and walls, hides things behind people and furniture, and
/// films. A recording is the plain camera picture plus everything needed to draw the stage again, sharper, afterwards:
/// shot.mp4 (turned upright), camera.json (the camera's path), people.bin, mesh.bin (LiDAR) and a script for Blender.
@MainActor
final class PhoneCamera: NSObject, LiveCamera {
    private let arView = ARSCNView(frame: .zero)
    private let film = ARFilm()
    private let finder = SurfaceFinder()
    private let coach = ARCoachingOverlayView()
    var onLost: ((Error?) -> Void)?

    var view: UIView { arView }
    var stageView: SCNView { arView }
    var maxSeconds: Double { ARFilm.maxSeconds }
    private(set) var hasMicrophone = false

    static var isSupported: Bool { ARWorldTrackingConfiguration.isSupported }

    init(stage: StageScene) {
        super.init()
        arView.scene = stage.scene
        arView.automaticallyUpdatesLighting = false
        arView.autoenablesDefaultLighting = false
        arView.antialiasingMode = .multisampling4X
        arView.rendersContinuously = true
        arView.delegate = finder
        arView.session.delegate = film
        arView.session.delegateQueue = film.queue
        film.session = arView.session
        film.lost = { [weak self] e in DispatchQueue.main.async { self?.onLost?(e) } }
        coach.session = arView.session
        coach.goal = .horizontalPlane
        coach.activatesAutomatically = true
        coach.translatesAutoresizingMaskIntoConstraints = false
        arView.addSubview(coach)
        NSLayoutConstraint.activate([coach.topAnchor.constraint(equalTo: arView.topAnchor), coach.bottomAnchor.constraint(equalTo: arView.bottomAnchor),
                                     coach.leadingAnchor.constraint(equalTo: arView.leadingAnchor), coach.trailingAnchor.constraint(equalTo: arView.trailingAnchor)])
    }

    func start(microphone: Bool) { run(microphone, afresh: started == nil) }

    func stop() { arView.session.pause() }

    /// Starts from nothing. The phone has moved since, and ARKit would put everything back where it was beside the
    /// phone, not where it was in the room.
    func resume(microphone: Bool) -> Bool {
        run(microphone, afresh: true)
        return false
    }

    /// When it last started from nothing, by the clock its pictures are timed with.
    private var started: TimeInterval?

    private func run(_ microphone: Bool, afresh: Bool) {
        hasMicrophone = microphone
        let c = ARWorldTrackingConfiguration()
        c.planeDetection = [.horizontal, .vertical]
        c.isLightEstimationEnabled = true
        c.providesAudioData = microphone
        // friends and pets' owners can walk in front of things
        if ARWorldTrackingConfiguration.supportsFrameSemantics(.personSegmentationWithDepth) { c.frameSemantics.insert(.personSegmentationWithDepth) }
        // with LiDAR, so can the furniture
        if ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh) { c.sceneReconstruction = .mesh }
        guard afresh else { arView.session.run(c); return }
        finder.forget()
        guess = nil
        started = CACurrentMediaTime()
        var options: ARSession.RunOptions = [.resetTracking, .removeExistingAnchors]
        if c.sceneReconstruction == .mesh { options.insert(.resetSceneReconstruction) }
        arView.session.run(c, options: options)
    }

    // MARK: the room

    private var guess: Float?
    /// How long to wait for the floor itself before the best guess at it will do.
    private static let patience: TimeInterval = 2.5

    var floorY: Float? {
        guard let f = arView.session.currentFrame else { return nil }
        let eye = f.camera.transform.columns.3.y
        if let y = finder.floor(below: eye) {
            // from now on Apple's coaching only comes back if the camera loses its place
            if !coach.activatesAutomatically { coach.activatesAutomatically = true }
            return y
        }
        // a plain or shiny floor can take a while to be sure of
        if guess == nil, case .normal = f.camera.trackingState, let s = started, f.timestamp - s > PhoneCamera.patience, arView.bounds.width > 0,
           let q = arView.raycastQuery(from: CGPoint(x: arView.bounds.midX, y: arView.bounds.height * 0.7), allowing: .estimatedPlane, alignment: .horizontal),
           let hit = arView.session.raycast(q).first, eye - hit.worldTransform.columns.3.y > 0.6 {
            guess = hit.worldTransform.columns.3.y
        }
        return guess
    }

    var coaching: Bool { coach.isActive }

    /// Something is about to drop in, so the coaching gets out of its way.
    func settled() {
        guard coach.isActive else { return }
        coach.activatesAutomatically = false
        coach.setActive(false, animated: true)
    }

    var shelves: [StageShelf] { finder.shelves(above: floorY) }
    var walls: [StageWall] { finder.walls }

    func now() -> LiveMoment? {
        guard let f = arView.session.currentFrame else { return nil }
        if case .notAvailable = f.camera.trackingState { return nil }
        return LiveMoment(camera: f.camera.viewMatrix(for: .portrait).inverse, lumens: Float(f.lightEstimate?.ambientIntensity ?? 1000),
                          kelvin: Float(f.lightEstimate?.ambientColorTemperature ?? 6500), film: film.elapsed(at: f.timestamp))
    }

    func ray(through p: CGPoint) -> StageRay? {
        guard let q = arView.raycastQuery(from: p, allowing: .estimatedPlane, alignment: .any) else { return nil }
        return StageRay(origin: q.origin, direction: q.direction)
    }

    // MARK: filming

    func startFilming(in folder: URL, name: String, units: UnitSystem) {
        film.start(in: folder, name: name, units: units, microphone: hasMicrophone)
    }

    func stopFilming(floorY: Float, done: @escaping (Result<URL, Error>) -> Void) {
        film.stop(floorY: floorY, shelves: shelves) { result in DispatchQueue.main.async { done(result) } }
    }

    func photo() -> UIImage? { arView.snapshot() }
}

/// Keeps track of the flat surfaces ARKit finds, and draws LiDAR's mesh into depth so real furniture hides things.
/// ARKit calls it on the drawing thread.
final class SurfaceFinder: NSObject, ARSCNViewDelegate {
    private struct Plane {
        var centre: SIMD3<Float>
        var width: Float
        var depth: Float
        var yaw: Float
        var raised: Bool
        var isFloor: Bool
    }

    private let lock = NSLock()
    private var flat: [UUID: Plane] = [:]
    private var upright: [UUID: StageWall] = [:]

    func forget() { lock.lock(); flat = [:]; upright = [:]; lock.unlock() }

    private func note(_ a: ARAnchor) {
        guard let p = a as? ARPlaneAnchor else { return }
        let c = p.transform * SIMD4<Float>(p.center.x, p.center.y, p.center.z, 1)
        let centre = SIMD3<Float>(c.x, c.y, c.z)
        lock.lock(); defer { lock.unlock() }
        if p.alignment == .vertical {
            let n = p.transform.columns.1
            let out = SIMD2<Float>(n.x, n.z)
            if simd_length(out) > 0.1 { upright[p.identifier] = StageWall(centre: centre, normal: simd_normalize(out), width: p.planeExtent.width) }
            return
        }
        var raised = false, isFloor = false
        if ARPlaneAnchor.isClassificationSupported {
            switch p.classification {
            case .table, .seat: raised = true
            case .floor: isFloor = true
            case .ceiling: return
            default: break
            }
        }
        // the plane's own x axis, turned by its extent's rotation, gives its direction on the floor
        let turn = p.planeExtent.rotationOnYAxis
        let x = p.transform * SIMD4<Float>(cos(turn), 0, -sin(turn), 0)
        flat[p.identifier] = Plane(centre: centre, width: p.planeExtent.width, depth: p.planeExtent.height, yaw: atan2(-x.z, x.x), raised: raised, isFloor: isFloor)
    }

    /// The floor: what ARKit calls the floor, or the lowest big flat thing well below the camera.
    func floor(below eye: Float?) -> Float? {
        lock.lock(); defer { lock.unlock() }
        let named = flat.values.filter(\.isFloor)
        if let best = named.max(by: { $0.width * $0.depth < $1.width * $1.depth }) { return best.centre.y }
        let low = flat.values.filter { !$0.raised && (eye == nil || $0.centre.y < eye! - 0.5) && $0.width * $0.depth > 0.06 }
        return low.map(\.centre.y).min()
    }

    func shelves(above floor: Float?) -> [StageShelf] {
        guard let y = floor else { return [] }
        lock.lock(); defer { lock.unlock() }
        return flat.values.filter { $0.centre.y > y + 0.25 && $0.centre.y < y + 1.3 && $0.width > 0.25 && $0.depth > 0.25 && !$0.isFloor }
            .sorted { $0.width * $0.depth > $1.width * $1.depth }.prefix(6)
            .map { StageShelf(centre: $0.centre, width: $0.width, depth: $0.depth, yaw: $0.yaw) }
    }

    var walls: [StageWall] { lock.lock(); defer { lock.unlock() }; return Array(upright.values) }

    func renderer(_ renderer: SCNSceneRenderer, didAdd node: SCNNode, for anchor: ARAnchor) {
        note(anchor)
        if let m = anchor as? ARMeshAnchor { node.addChildNode(SurfaceFinder.hider(m)) }
    }

    func renderer(_ renderer: SCNSceneRenderer, didUpdate node: SCNNode, for anchor: ARAnchor) {
        note(anchor)
        if let m = anchor as? ARMeshAnchor { node.childNodes.first?.geometry = SurfaceFinder.geometry(m) }
    }

    func renderer(_ renderer: SCNSceneRenderer, didRemove node: SCNNode, for anchor: ARAnchor) {
        lock.lock(); defer { lock.unlock() }
        flat[anchor.identifier] = nil
        upright[anchor.identifier] = nil
    }

    private static func hider(_ m: ARMeshAnchor) -> SCNNode {
        let n = SCNNode(geometry: geometry(m))
        n.renderingOrder = -10
        n.castsShadow = false
        // sunk a little, so an uneven scan of the floor doesn't cut feet off
        n.simdPosition = simd_make_float3(m.transform.inverse * SIMD4<Float>(0, -0.03, 0, 0))
        return n
    }

    private static func geometry(_ m: ARMeshAnchor) -> SCNGeometry {
        let g = m.geometry
        let v = SCNGeometrySource(buffer: g.vertices.buffer, vertexFormat: g.vertices.format, semantic: .vertex, vertexCount: g.vertices.count,
                                  dataOffset: g.vertices.offset, dataStride: g.vertices.stride)
        let bytes = g.faces.count * g.faces.indexCountPerPrimitive * g.faces.bytesPerIndex
        let e = SCNGeometryElement(data: Data(bytes: g.faces.buffer.contents(), count: bytes), primitiveType: .triangles, primitiveCount: g.faces.count,
                                   bytesPerIndex: g.faces.bytesPerIndex)
        let out = SCNGeometry(sources: [v], elements: [e])
        out.materials = [StageScene.invisible()]
        return out
    }
}

/// Writes a recording. Everything here runs on its own queue, fed by ARKit's frames.
final class ARFilm: NSObject, ARSessionDelegate {
    static let maxSeconds = 60.0
    static let fps = 30.0
    let queue = DispatchQueue(label: "cutaway.film", qos: .userInitiated)
    weak var session: ARSession?
    /// Told when the camera has been away, or has failed.
    var lost: ((Error?) -> Void)?

    private let ci = CIContext(options: [.cacheIntermediates: false])
    private let lock = NSLock()
    /// When the first frame was taken, for matching the stage to the picture.
    private var began: TimeInterval?

    // touched only on `queue`
    private struct Order { var folder: URL; var name: String; var units: UnitSystem; var microphone: Bool }
    private var order: Order?
    private var writer: AVAssetWriter?
    private var picture: AVAssetWriterInput?
    private var sound: AVAssetWriterInput?
    private var adaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var people: People.Writer?
    private var index = 0
    private var start: TimeInterval = 0
    private var frames: [[String: Any]] = []
    private var orientation = "portrait"
    private var turn: CGImagePropertyOrientation = .right
    private var sensor = CGSize.zero
    private var folder: URL?
    private var failure: Error?

    /// Seconds since the recording's first picture, or nil when not filming.
    func elapsed(at t: TimeInterval) -> Double? {
        lock.lock(); defer { lock.unlock() }
        return began.map { max(0, t - $0) }
    }

    private func setBegan(_ t: TimeInterval?) { lock.lock(); began = t; lock.unlock() }

    func start(in folder: URL, name: String, units: UnitSystem, microphone: Bool) {
        queue.async { self.failure = nil; self.order = Order(folder: folder, name: name, units: units, microphone: microphone) }
    }

    func stop(floorY: Float, shelves: [StageShelf], done: @escaping (Result<URL, Error>) -> Void) {
        queue.async { self.finish(floorY: floorY, shelves: shelves, done: done) }
    }

    // MARK: ARSessionDelegate

    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        guard let order = order else { return }
        if writer == nil {
            guard failure == nil else { return }
            do { try begin(order, frame) } catch { failure = error; return }
        }
        guard let input = picture, let adaptor = adaptor, Double(index) / ARFilm.fps < ARFilm.maxSeconds else { return }
        let elapsed = frame.timestamp - start
        if elapsed + 0.004 < Double(index) / ARFilm.fps { return }                 // ARKit runs at 60 fps; keep every other frame
        guard input.isReadyForMoreMediaData, let pool = adaptor.pixelBufferPool else { return }
        var out: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &out)
        guard let buffer = out else { return }
        var image = CIImage(cvPixelBuffer: frame.capturedImage).oriented(turn)
        image = image.transformed(by: CGAffineTransform(translationX: -image.extent.origin.x, y: -image.extent.origin.y))
        ci.render(image, to: buffer)
        guard adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(index), timescale: CMTimeScale(ARFilm.fps))) else { return }
        let t = frame.camera.transform, k = frame.camera.intrinsics
        let m: [Float] = [t.columns.0.x, t.columns.0.y, t.columns.0.z, t.columns.0.w, t.columns.1.x, t.columns.1.y, t.columns.1.z, t.columns.1.w,
                          t.columns.2.x, t.columns.2.y, t.columns.2.z, t.columns.2.w, t.columns.3.x, t.columns.3.y, t.columns.3.z, t.columns.3.w]
        frames.append(["t": elapsed, "m": m, "k": [k.columns.0.x, k.columns.1.y, k.columns.2.x, k.columns.2.y],
                       "li": Double(frame.lightEstimate?.ambientIntensity ?? 1000), "lt": Double(frame.lightEstimate?.ambientColorTemperature ?? 6500)])
        if let p = people {
            if let mask = frame.segmentationBuffer, let depth = frame.estimatedDepthData, let both = People.upright(mask: mask, depth: depth, orientation: orientation) {
                p.add(mask: both.0, depth: both.1)
            } else { p.add(mask: nil, depth: nil) }
        }
        index += 1
    }

    func sessionInterruptionEnded(_ session: ARSession) { lost?(nil) }
    func session(_ session: ARSession, didFailWithError error: Error) { lost?(error) }

    func session(_ session: ARSession, didOutputAudioSampleBuffer sample: CMSampleBuffer) {
        guard writer != nil, let input = sound, input.isReadyForMoreMediaData else { return }
        let at = CMSampleBufferGetPresentationTimeStamp(sample).seconds - start
        guard at >= 0, at.isFinite else { return }
        var timing = CMSampleTimingInfo(duration: CMSampleBufferGetDuration(sample), presentationTimeStamp: CMTime(seconds: at, preferredTimescale: 44_100), decodeTimeStamp: .invalid)
        if CMSampleBufferGetNumSamples(sample) > 1 {
            timing.duration = CMTimeMultiplyByRatio(timing.duration, multiplier: 1, divisor: Int32(CMSampleBufferGetNumSamples(sample)))
        }
        var moved: CMSampleBuffer?
        CMSampleBufferCreateCopyWithNewTiming(allocator: kCFAllocatorDefault, sampleBuffer: sample, sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleBufferOut: &moved)
        if let s = moved { input.append(s) }
    }

    /// Which way up the phone is, from how far the camera's own two axes point up. Pointed straight down, neither says
    /// much, so upright, as the screen is, wins unless another way is clearly right.
    static func held(upX: Float, upY: Float) -> (String, CGImagePropertyOrientation) {
        let ways: [(Float, String, CGImagePropertyOrientation)] = [
            (0.2 - upX, "portrait", .right), (upY, "landscapeRight", .up), (-upY, "landscapeLeft", .down), (upX - 0.1, "portraitUpsideDown", .left),
        ]
        let best = ways.max { $0.0 < $1.0 }!
        return (best.1, best.2)
    }

    private func begin(_ order: Order, _ frame: ARFrame) throws {
        let t = frame.camera.transform
        (orientation, turn) = ARFilm.held(upX: t.columns.0.y, upY: t.columns.1.y)
        sensor = frame.camera.imageResolution
        let tall = orientation.hasPrefix("portrait")
        let w = Int(tall ? sensor.height : sensor.width), h = Int(tall ? sensor.width : sensor.height)
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let f = order.folder.appendingPathComponent("shot-\(stamp)", isDirectory: true)
        try FileManager.default.createDirectory(at: f, withIntermediateDirectories: true)
        let writer = try AVAssetWriter(outputURL: f.appendingPathComponent("shot.mp4"), fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: w, AVVideoHeightKey: h,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 16_000_000, AVVideoExpectedSourceFrameRateKey: 30, AVVideoMaxKeyFrameIntervalKey: 30],
        ])
        input.expectsMediaDataInRealTime = true
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
        ])
        guard writer.canAdd(input) else { throw CocoaError(.fileWriteUnknown) }
        writer.add(input)
        if order.microphone {
            let a = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100,
                                                                           AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 96_000])
            a.expectsMediaDataInRealTime = true
            if writer.canAdd(a) { writer.add(a); sound = a }
        }
        guard writer.startWriting() else { throw writer.error ?? (CocoaError(.fileWriteUnknown) as Error) }
        writer.startSession(atSourceTime: .zero)
        if let mask = frame.segmentationBuffer {
            let (pw, ph) = People.uprightSize(CVPixelBufferGetWidth(mask), CVPixelBufferGetHeight(mask), orientation: orientation)
            people = People.Writer(url: f.appendingPathComponent(People.file), width: pw, height: ph)
        }
        folder = f
        self.writer = writer
        picture = input
        self.adaptor = adaptor
        index = 0
        frames = []
        start = frame.timestamp
        setBegan(frame.timestamp)
    }

    private func finish(floorY: Float, shelves: [StageShelf], done: @escaping (Result<URL, Error>) -> Void) {
        setBegan(nil)
        let order = self.order
        self.order = nil
        guard let writer = writer, let folder = folder, let order = order, index > 1 else {
            self.writer?.cancelWriting()
            reset()
            done(.failure(failure ?? CocoaError(.fileWriteUnknown)))
            return
        }
        picture?.markAsFinished()
        sound?.markAsFinished()
        people?.close()
        if people?.seen == 0 { try? FileManager.default.removeItem(at: folder.appendingPathComponent(People.file)) }
        let shot: [String: Any] = [
            "app": "Cutaway", "version": 2, "name": order.name, "fps": ARFilm.fps, "orientation": orientation,
            "sensor": [Int(sensor.width), Int(sensor.height)], "video": "shot.mp4", "units": order.units.rawValue,
            "frames": frames, "floor": ["y": floorY], "created": Date().timeIntervalSince1970,
            "shelves": shelves.map { ["x": $0.centre.x, "y": $0.centre.y, "z": $0.centre.z, "w": $0.width, "d": $0.depth, "yaw": $0.yaw] },
        ]
        let meshes = session?.currentFrame?.anchors.compactMap { $0 as? ARMeshAnchor } ?? []
        if !meshes.isEmpty { ARFilm.writeMesh(meshes, to: folder.appendingPathComponent("mesh.bin")) }
        reset()
        writer.finishWriting {
            do {
                let json = try JSONSerialization.data(withJSONObject: shot)
                try json.write(to: folder.appendingPathComponent("camera.json"), options: .atomic)
                try Exporters.blenderShotScript(json: json).write(to: folder.appendingPathComponent("cutaway_shot.py"), atomically: true, encoding: .utf8)
                if writer.status == .completed { done(.success(folder)) } else { done(.failure(writer.error ?? CocoaError(.fileWriteUnknown))) }
            } catch { done(.failure(error)) }
        }
    }

    private func reset() { writer = nil; picture = nil; sound = nil; adaptor = nil; people = nil; folder = nil; frames = []; index = 0 }

    /// The LiDAR mesh in world space, as ShotData.mesh reads it: vertex count, x y z floats, triangle count, uint32 corners.
    static func writeMesh(_ anchors: [ARMeshAnchor], to url: URL) {
        var verts: [Float] = [], tris: [UInt32] = []
        for a in anchors {
            let g = a.geometry
            let base = UInt32(verts.count / 3)
            let vb = g.vertices.buffer.contents()
            for i in 0..<g.vertices.count {
                let p = vb.advanced(by: g.vertices.offset + g.vertices.stride * i).assumingMemoryBound(to: (Float, Float, Float).self).pointee
                let w = a.transform * SIMD4<Float>(p.0, p.1, p.2, 1)
                verts += [w.x, w.y, w.z]
            }
            let fb = g.faces.buffer.contents()
            for i in 0..<(g.faces.count * g.faces.indexCountPerPrimitive) {
                let index: UInt32 = g.faces.bytesPerIndex == 2
                    ? UInt32(fb.advanced(by: i * 2).assumingMemoryBound(to: UInt16.self).pointee)
                    : fb.advanced(by: i * 4).assumingMemoryBound(to: UInt32.self).pointee
                tris.append(base + index)
            }
        }
        var data = Data()
        var nv = UInt32(verts.count / 3), nt = UInt32(tris.count / 3)
        withUnsafeBytes(of: &nv) { data.append(contentsOf: $0) }
        verts.withUnsafeBytes { data.append(contentsOf: $0) }
        withUnsafeBytes(of: &nt) { data.append(contentsOf: $0) }
        tris.withUnsafeBytes { data.append(contentsOf: $0) }
        try? data.write(to: url, options: .atomic)
    }
}
