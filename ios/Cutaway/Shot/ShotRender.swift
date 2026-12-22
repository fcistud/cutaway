import AVFoundation
import CoreImage
import SceneKit
import UIKit

/// The stage over a filmed video: a camera that follows the phone frame by frame, the light it measured, the room's
/// own surfaces, and the people who were in the way.
final class ShotScene: StageScene {
    let data: ShotData
    let camera = SCNNode()
    private let target = SCNNode()
    private let people = SCNNode()
    private let reader: People.Reader?
    private var shownPeople = -1
    private(set) var things: [ShotThing] = []

    init(data: ShotData) {
        self.data = data
        reader = data.people.flatMap(People.Reader.init(url:))
        super.init()
        let cam = SCNCamera()
        cam.zNear = 0.02
        cam.zFar = 100
        camera.camera = cam
        scene.rootNode.addChildNode(camera)
        floorY = data.floorY
        setOccluder(data.occluder, sunk: data.scanned ? 0.03 : 0)
        setShelves(data.shelves)
        var look = SIMD2<Float>(0, 0)
        for f in data.frames { let back = f.transform.columns.2; look += SIMD2<Float>(-back.x, -back.z) }
        face(look)

        people.renderingOrder = -9
        people.castsShadow = false
        scene.rootNode.addChildNode(people)

        // the spot a walking thing is going to: a cross of tape on the floor, as actors have
        let tape = SCNMaterial(); tape.lightingModel = .constant; tape.diffuse.contents = Theme.uiTape
        for turn in [Float.pi / 4, -Float.pi / 4] {
            let strip = SCNBox(width: 0.34, height: 0.004, length: 0.055, chamferRadius: 0)
            strip.materials = [tape]
            let n = SCNNode(geometry: strip)
            n.simdEulerAngles = SIMD3<Float>(0, turn, 0)
            n.castsShadow = false
            target.addChildNode(n)
        }
        target.isHidden = true
        scene.rootNode.addChildNode(target)
    }

    /// Makes the scene's things match the list, building only what's new.
    func set(_ list: [ShotThing]) {
        let ids = Set(list.map(\.id))
        for id in props.keys where !ids.contains(id) { remove(id) }
        for t in list { add(t.id, model: t.model) }
        things = list
        // weather falls around whatever is on the stage
        if !list.isEmpty {
            var mid = SIMD2<Float>(0, 0)
            for t in list { let p = t.pose(at: 0); mid += SIMD2<Float>(p.at.x, p.at.z) }
            effects.centre = mid / Float(list.count)
        }
    }

    /// Puts the camera, the light and every thing where they are at time t, for a picture of `size` points that shows
    /// the part `crop` of the upright video (in video pixels).
    func update(time t: Double, size: CGSize, crop: CGRect? = nil, showHelpers: Bool = true) {
        guard let f = data.frame(at: t) else { return }
        camera.simdTransform = f.transform
        let c = crop ?? CGRect(origin: .zero, size: data.size)
        let sx = Float(size.width / c.width), sy = Float(size.height / c.height)
        let p = ShotData.projection(fx: f.fx * sx, fy: f.fy * sy, cx: (f.cx - Float(c.minX)) * sx, cy: (f.cy - Float(c.minY)) * sy,
                                    w: Float(size.width), h: Float(size.height))
        camera.camera?.projectionTransform = SCNMatrix4(p)
        light(lumens: f.light, kelvin: f.kelvin)
        showPeople(at: t, f)
        for thing in things { show(thing.id, thing.pose(at: t)) }
        effects.update(time: Float(t), camera: f.transform)
        let chosen = showHelpers ? things.first { $0.id == selected } : nil
        if chosen == nil { hideCorners() }
        if let c = chosen, c.moves, let tx = c.toX, let tz = c.toZ {
            target.isHidden = false
            target.simdPosition = SIMD3<Float>(tx, floorY + 0.006, tz)
        } else { target.isHidden = true }
    }

    private func showPeople(at t: Double, _ f: ShotData.Frame) {
        guard let r = reader else { return }
        let i = min(r.count - 1, max(0, Int((t * data.fps).rounded())))
        guard i != shownPeople else { return }
        shownPeople = i
        people.geometry = r.frame(i).flatMap { People.relief($0, camera: f, video: data.size) }
    }

    /// The line of sight through a point of the picture, which shows the part `crop` of the video.
    func ray(_ p: CGPoint, in size: CGSize, time t: Double, crop: CGRect? = nil) -> StageRay? {
        guard let f = data.frame(at: t), size.width > 0, size.height > 0 else { return nil }
        let c = crop ?? CGRect(origin: .zero, size: data.size)
        let u = Float(c.minX + p.x * c.width / size.width), v = Float(c.minY + p.y * c.height / size.height)
        // the ray in camera space (looking down -z, y up), then in the world
        let world = f.transform * SIMD4<Float>((u - f.cx) / f.fx, -(v - f.cy) / f.fy, -1, 0)
        return StageRay(origin: SIMD3<Float>(f.transform.columns.3.x, f.transform.columns.3.y, f.transform.columns.3.z),
                        direction: SIMD3<Float>(world.x, world.y, world.z))
    }

    /// Where a ray from the camera through a point of the picture meets the floor (or the height `lift` above it).
    func floorPoint(_ p: CGPoint, in size: CGSize, time t: Double, lift: Float = 0) -> SIMD3<Float>? {
        ray(p, in: size, time: t)?.meets(y: data.floorY + lift)
    }
}

/// Renders the shot with its things in it, frame by frame, sharp and full size, with its sound, and "Made with
/// Cutaway" at the end (unless turned off).
enum ShotExporter {
    struct Failure: LocalizedError {
        var errorDescription: String?
    }

    static let outSize = CGSize(width: 1080, height: 1920)

    /// Upright videos fill a phone; ones filmed sideways fill a television.
    static func outSize(for video: CGSize) -> CGSize {
        video.width > video.height ? CGSize(width: outSize.height, height: outSize.width) : outSize
    }

    /// The part of the video that fills a picture of that shape.
    static func crop(for size: CGSize) -> CGRect {
        let out = outSize(for: size), target = out.width / out.height
        if size.width / size.height > target {
            let w = size.height * target
            return CGRect(x: (size.width - w) / 2, y: 0, width: w, height: size.height)
        }
        let h = size.width / target
        return CGRect(x: 0, y: (size.height - h) / 2, width: size.width, height: h)
    }

    /// Things only, without a take: as Cutaway 3 made them.
    static func export(_ data: ShotData, things: [ShotThing], endCard: Bool, progress: @escaping (Double) -> Void) async throws -> URL {
        try await export(data, take: Take(things: things), endCard: endCard, progress: progress)
    }

    static func export(_ data: ShotData, take: Take, endCard: Bool, progress: @escaping (Double) -> Void) async throws -> URL {
        guard let device = MTLCreateSystemDefaultDevice() else { throw Failure(errorDescription: "This iPhone can't draw 3D here.") }
        let out = outSize(for: data.size)
        let asset = AVURLAsset(url: data.video)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw Failure(errorDescription: "The video has no picture.") }
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferMetalCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
        ])
        output.alwaysCopiesSampleData = false
        reader.add(output)

        let tmp = FileManager.default.temporaryDirectory
        let silent = tmp.appendingPathComponent("cutaway-picture-\(UUID().uuidString).mp4")
        let writer = try AVAssetWriter(outputURL: silent, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: Int(out.width), AVVideoHeightKey: Int(out.height),
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 12_000_000, AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel],
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Int(out.width), kCVPixelBufferHeightKey as String: Int(out.height),
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
        ])
        writer.add(input)
        guard reader.startReading(), writer.startWriting() else { throw writer.error ?? reader.error ?? Failure(errorDescription: "Couldn't start the video.") }
        writer.startSession(atSourceTime: .zero)
        defer { try? FileManager.default.removeItem(at: silent) }

        // an off-screen scene of its own, so the editor's stays as it was
        let shot = ShotScene(data: data)
        shot.set(take.things)
        shot.effects.set(take.effects)
        guard let backdrop = Backdrop(scene: shot.scene) else { throw Failure(errorDescription: "This iPhone can't draw 3D here.") }
        let renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = shot.scene
        renderer.pointOfView = shot.camera
        renderer.autoenablesDefaultLighting = false
        let ci = CIContext(mtlDevice: device)
        let crop = crop(for: data.size)
        backdrop.frame(crop, of: data.size)
        let fps = data.fps
        let total = data.frames.count + (endCard ? Int(fps) : 0)
        var index = 0

        func append(_ image: CIImage) async throws {
            while !input.isReadyForMoreMediaData {
                try Task.checkCancellation()
                // a writer that has stopped is never ready again
                guard writer.status == .writing else { throw writer.error ?? Failure(errorDescription: "The video was interrupted.") }
                try? await Task.sleep(nanoseconds: 2_000_000)
            }
            try Task.checkCancellation()
            guard let pool = adaptor.pixelBufferPool else { throw Failure(errorDescription: "Out of memory for the video.") }
            var made: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &made)
            guard let buffer = made else { throw Failure(errorDescription: "Out of memory for the video.") }
            ci.render(image, to: buffer, bounds: CGRect(origin: .zero, size: out), colorSpace: CGColorSpaceCreateDeviceRGB())
            guard adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(index), timescale: CMTimeScale(fps))) else {
                throw writer.error ?? Failure(errorDescription: "The video was interrupted.")
            }
            index += 1
            progress(Double(index) / Double(total))
        }

        while let sample = output.copyNextSampleBuffer() {
            guard let pixels = CMSampleBufferGetImageBuffer(sample) else { continue }
            let t = Double(index) / fps
            let whole: UIImage = autoreleasepool {
                backdrop.show(pixels, at: t)
                shot.update(time: t, size: out, crop: crop, showHelpers: false)
                renderer.sceneTime = t
                return renderer.snapshot(atTime: t, with: out, antialiasingMode: .multisampling4X)
            }
            guard let cg = whole.cgImage else { throw Failure(errorDescription: "Out of memory for the video.") }
            try await append(CIImage(cgImage: cg).transformed(by: CGAffineTransform(scaleX: out.width / CGFloat(cg.width), y: out.height / CGFloat(cg.height))))
            if index >= data.frames.count { break }
        }
        if endCard, let card = EndCard.image(size: out) {
            let still = CIImage(image: card) ?? CIImage(color: .yellow).cropped(to: CGRect(origin: .zero, size: out))
            for _ in 0..<Int(fps) { try await append(still) }
        }
        input.markAsFinished()
        await writer.finishWriting()
        reader.cancelReading()
        guard writer.status == .completed else { throw writer.error ?? Failure(errorDescription: "The video didn't save.") }

        // its sound: the microphone, the creatures and the music, in one track
        let seconds = Double(index) / fps
        var voice: [Float]?
        if take.voiceOn { voice = await SoundMix.voice(of: asset) }
        let cues = take.soundtrack(seconds: data.duration), loops = take.soundOn ? take.loops : []
        let name = "Cutaway \(Exporters.stamp()).mp4"
        if voice == nil && cues.isEmpty && loops.isEmpty {
            let done = tmp.appendingPathComponent(name)
            try? FileManager.default.removeItem(at: done)
            try FileManager.default.copyItem(at: silent, to: done)
            return done
        }
        let (l, r) = SoundMix.render(cues: cues, loops: loops, voice: voice, seconds: seconds)
        let sound = tmp.appendingPathComponent("cutaway-sound-\(UUID().uuidString).m4a")
        defer { try? FileManager.default.removeItem(at: sound) }
        try SoundMix.write(l, r, to: sound)
        return try await SoundMix.join(picture: silent, sound: sound, name: name)
    }
}

/// The last second of a shared video: the app's name, on tape-measure yellow.
enum EndCard {
    static func image(size: CGSize) -> UIImage? {
        let r = UIGraphicsImageRenderer(size: size, format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; return f }())
        return r.image { ctx in
            Theme.uiTape.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            // ticks along the top and bottom, like the edge of a tape measure
            Theme.uiInk.setFill()
            for (i, x) in stride(from: CGFloat(0), to: size.width, by: size.width / 40).enumerated() {
                let h: CGFloat = i % 10 == 0 ? 56 : (i % 5 == 0 ? 38 : 22)
                ctx.fill(CGRect(x: x, y: 0, width: 4, height: h))
                ctx.fill(CGRect(x: x, y: size.height - h, width: 4, height: h))
            }
            let title = UIFont(name: "BarlowCondensed-Bold", size: size.width * 0.2) ?? .boldSystemFont(ofSize: size.width * 0.18)
            let small = UIFont(name: "BarlowCondensed-SemiBold", size: size.width * 0.065) ?? .systemFont(ofSize: size.width * 0.06, weight: .semibold)
            let para = NSMutableParagraphStyle(); para.alignment = .center
            let a: [NSAttributedString.Key: Any] = [.font: title, .foregroundColor: Theme.uiInk, .paragraphStyle: para]
            let b: [NSAttributedString.Key: Any] = [.font: small, .foregroundColor: Theme.uiInk, .paragraphStyle: para]
            // Made with / Cutaway / Free on the App Store, centred a little above the middle
            let top = size.height * 0.36
            ("Made with" as NSString).draw(in: CGRect(x: 0, y: top, width: size.width, height: small.lineHeight * 1.2), withAttributes: b)
            ("Cutaway" as NSString).draw(in: CGRect(x: 0, y: top + small.lineHeight * 1.05, width: size.width, height: title.lineHeight * 1.1), withAttributes: a)
            ("Free on the App Store" as NSString)
                .draw(in: CGRect(x: 0, y: top + small.lineHeight * 1.05 + title.lineHeight * 1.05, width: size.width, height: small.lineHeight * 1.2), withAttributes: b)
        }
    }
}
