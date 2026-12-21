import ARKit
import AVFoundation
import CoreImage
import SwiftUI

/// Records a video together with ARKit's camera path, at 30 fps, for camera matching in Blender.
/// Writes shot.mp4 (turned upright), camera.json and cutaway_shot.py (see Resources/blender_shot.py).
final class ShotRecorder: NSObject, ObservableObject, ARSessionDelegate {
    @Published var floorFound = false
    @Published var recording = false
    @Published var seconds: Double = 0
    @Published var notice: String? = nil
    @Published var finished: Shot? = nil
    @Published var failed: String? = nil

    let sceneView = ARSCNView(frame: .zero)
    let maxSeconds = 60.0
    let fps = 30.0
    var shotsDir: URL?
    var name = "Shot"
    var units = UnitSystem.metric

    private lazy var arSession: ARSession = sceneView.session
    private let queue = DispatchQueue(label: "cutaway.shot", qos: .userInitiated)
    private let ci = CIContext(options: [.cacheIntermediates: false])

    // touched only on `queue`
    private var armed = false
    private var stopAsked = false
    private var writer: AVAssetWriter?
    private var input: AVAssetWriterInput?
    private var adaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var startTime: TimeInterval?
    private var index = 0
    private var frames: [[String: Any]] = []
    private var orientation = "portrait"
    private var ciOrientation: CGImagePropertyOrientation = .right
    private var sensor = CGSize.zero
    private var folder: URL?
    private var planes: [UUID: [String: Float]] = [:]

    override init() {
        super.init()
        arSession.delegate = self
        arSession.delegateQueue = queue
        let coach = ARCoachingOverlayView()
        coach.session = arSession
        coach.goal = .horizontalPlane
        coach.activatesAutomatically = true
        coach.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        sceneView.addSubview(coach)
    }

    func start() {
        let config = ARWorldTrackingConfiguration()
        config.planeDetection = [.horizontal]
        config.isLightEstimationEnabled = true
        // on iPhones with LiDAR, the room's surfaces too, so added things can hide behind real furniture
        if ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh) { config.sceneReconstruction = .mesh }
        arSession.run(config, options: [.resetTracking, .removeExistingAnchors])
    }

    func pause() {
        stop()
        arSession.pause()
    }

    func record() {
        guard !recording else { return }
        recording = true
        seconds = 0
        finished = nil
        queue.async { self.armed = true; self.stopAsked = false }
    }

    func stop() {
        queue.async {
            guard self.armed else { return }
            if self.startTime == nil { self.armed = false; DispatchQueue.main.async { self.recording = false } }
            else { self.stopAsked = true }
        }
    }

    // MARK: ARSessionDelegate, on `queue`

    func session(_ session: ARSession, didAdd anchors: [ARAnchor]) { track(anchors) }
    func session(_ session: ARSession, didUpdate anchors: [ARAnchor]) { track(anchors) }

    private func track(_ anchors: [ARAnchor]) {
        for case let p as ARPlaneAnchor in anchors where p.alignment == .horizontal {
            if ARPlaneAnchor.isClassificationSupported {
                switch p.classification {
                case .table, .seat, .ceiling: continue
                default: break
                }
            }
            let c = p.transform * SIMD4<Float>(p.center.x, p.center.y, p.center.z, 1)
            planes[p.identifier] = ["y": c.y, "x": c.x, "z": c.z, "w": p.planeExtent.width, "d": p.planeExtent.height]
        }
        if !planes.isEmpty { DispatchQueue.main.async { if !self.floorFound { self.floorFound = true } } }
    }

    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        guard armed else { return }
        if startTime == nil {
            do { try begin(with: frame) } catch {
                armed = false
                DispatchQueue.main.async { self.recording = false; self.failed = "Couldn't start recording: \(error.localizedDescription)" }
                return
            }
        }
        guard let start = startTime, let input = input, let adaptor = adaptor else { return }
        let elapsed = frame.timestamp - start
        if stopAsked || Double(index) / fps >= maxSeconds { finish(); return }
        if elapsed + 0.004 < Double(index) / fps { return }                 // ARKit runs at 60 fps; keep every other frame
        guard input.isReadyForMoreMediaData, let pool = adaptor.pixelBufferPool else { return }
        var out: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &out)
        guard let buffer = out else { return }
        var image = CIImage(cvPixelBuffer: frame.capturedImage).oriented(ciOrientation)
        image = image.transformed(by: CGAffineTransform(translationX: -image.extent.origin.x, y: -image.extent.origin.y))
        ci.render(image, to: buffer)
        guard adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(index), timescale: CMTimeScale(fps))) else { return }
        let t = frame.camera.transform, k = frame.camera.intrinsics
        let m: [Float] = [t.columns.0.x, t.columns.0.y, t.columns.0.z, t.columns.0.w,
                          t.columns.1.x, t.columns.1.y, t.columns.1.z, t.columns.1.w,
                          t.columns.2.x, t.columns.2.y, t.columns.2.z, t.columns.2.w,
                          t.columns.3.x, t.columns.3.y, t.columns.3.z, t.columns.3.w]
        frames.append([
            "t": elapsed,
            "m": m,
            "k": [k.columns.0.x, k.columns.1.y, k.columns.2.x, k.columns.2.y],
            "li": Double(frame.lightEstimate?.ambientIntensity ?? 1000),
            "lt": Double(frame.lightEstimate?.ambientColorTemperature ?? 6500),
        ])
        index += 1
        if index % 6 == 0 { let s = Double(index) / fps; DispatchQueue.main.async { self.seconds = s } }
    }

    private func begin(with frame: ARFrame) throws {
        guard let dir = shotsDir else { throw CocoaError(.fileNoSuchFile) }
        // which way up is the phone? compare the camera's axes with gravity
        let t = frame.camera.transform
        let upX = t.columns.0.y, upY = t.columns.1.y
        if abs(upY) >= abs(upX) {
            orientation = upY >= 0 ? "landscapeRight" : "landscapeLeft"
            ciOrientation = upY >= 0 ? .up : .down
        } else {
            orientation = upX < 0 ? "portrait" : "portraitUpsideDown"
            ciOrientation = upX < 0 ? .right : .left
        }
        sensor = frame.camera.imageResolution
        let upright = orientation.hasPrefix("portrait")
        let w = Int(upright ? sensor.height : sensor.width), h = Int(upright ? sensor.width : sensor.height)

        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let f = dir.appendingPathComponent("shot-\(stamp)", isDirectory: true)
        try FileManager.default.createDirectory(at: f, withIntermediateDirectories: true)
        folder = f
        let writer = try AVAssetWriter(outputURL: f.appendingPathComponent("shot.mp4"), fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: w,
            AVVideoHeightKey: h,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 14_000_000, AVVideoExpectedSourceFrameRateKey: 30,
                                              AVVideoMaxKeyFrameIntervalKey: 30],
        ])
        input.expectsMediaDataInRealTime = true
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: w,
            kCVPixelBufferHeightKey as String: h,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
        ])
        guard writer.canAdd(input) else { throw CocoaError(.fileWriteUnknown) }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? (CocoaError(.fileWriteUnknown) as Error) }
        writer.startSession(atSourceTime: .zero)
        self.writer = writer
        self.input = input
        self.adaptor = adaptor
        startTime = frame.timestamp
        index = 0
        frames = []
    }

    private func finish() {
        guard let writer = writer, let input = input, let folder = folder else { return }
        armed = false
        input.markAsFinished()
        let lowest = planes.values.min { ($0["y"] ?? 0) < ($1["y"] ?? 0) }
        let floor: Any = lowest.map { $0 as Any } ?? NSNull()
        let shot: [String: Any] = [
            "app": "Cutaway", "version": 1, "name": name, "fps": fps, "orientation": orientation,
            "sensor": [Int(sensor.width), Int(sensor.height)], "video": "shot.mp4", "units": units.rawValue,
            "frames": frames, "floor": floor, "created": Date().timeIntervalSince1970,
        ]
        let count = frames.count, fps = self.fps, name = self.name
        let meshes = arSession.currentFrame?.anchors.compactMap { $0 as? ARMeshAnchor } ?? []
        if !meshes.isEmpty { ShotRecorder.writeMesh(meshes, to: folder.appendingPathComponent("mesh.bin")) }
        self.writer = nil; self.input = nil; self.adaptor = nil; startTime = nil; stopAsked = false; frames = []
        writer.finishWriting {
            var result: Shot? = nil
            var problem: String? = nil
            do {
                let json = try JSONSerialization.data(withJSONObject: shot)
                try json.write(to: folder.appendingPathComponent("camera.json"))
                try Exporters.blenderShotScript(json: json).write(to: folder.appendingPathComponent("cutaway_shot.py"), atomically: true, encoding: .utf8)
                if writer.status == .completed && count > 0 {
                    result = Shot(folder: folder, name: name, created: Date(), frames: count, fps: fps)
                } else {
                    problem = writer.error?.localizedDescription ?? "The video didn't save."
                }
            } catch {
                problem = error.localizedDescription
            }
            let shotMade = result, shotProblem = problem        // copies: the main queue reads them later
            DispatchQueue.main.async {
                self.recording = false
                self.finished = shotMade
                self.failed = shotProblem
            }
        }
    }
}

extension ShotRecorder {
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
            let n = g.faces.count * g.faces.indexCountPerPrimitive
            for i in 0..<n {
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

struct ShotARView: UIViewRepresentable {
    let recorder: ShotRecorder
    func makeUIView(context: Context) -> ARSCNView { recorder.sceneView }
    func updateUIView(_ uiView: ARSCNView, context: Context) {}
}
