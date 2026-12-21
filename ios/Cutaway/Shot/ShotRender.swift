import AVFoundation
import CoreImage
import SceneKit
import UIKit

/// The 3D side of a shot: the things you put in, a camera that follows the phone frame by frame, light from what the
/// phone measured, real surfaces that hide what's behind them, and a floor that catches shadows.
final class ShotScene {
    let data: ShotData
    let scene = SCNScene()
    let camera = SCNNode()
    private let sun = SCNNode()
    private let ambient = SCNNode()
    private let marker = SCNNode()
    private let target = SCNNode()
    private(set) var nodes: [UUID: (holder: SCNNode, content: SCNNode, thing: ShotThing, lib: LibraryItem?)] = [:]
    /// The animation each thing is playing now.
    private var playing: [UUID: String] = [:]
    var selected: UUID?

    init(data: ShotData) {
        self.data = data
        scene.background.contents = nil
        let cam = SCNCamera()
        cam.zNear = 0.02
        cam.zFar = 100
        camera.camera = cam
        scene.rootNode.addChildNode(camera)

        // what's really there hides what's behind it: drawn first, into depth only
        if let g = data.occluder {
            let m = SCNMaterial()
            m.colorBufferWriteMask = []
            m.writesToDepthBuffer = true
            m.isDoubleSided = true
            g.materials = [m]
            let n = SCNNode(geometry: g)
            n.renderingOrder = -10
            n.castsShadow = false
            scene.rootNode.addChildNode(n)
        }
        // the floor shows shadows and nothing else
        let plane = SCNPlane(width: 30, height: 30)
        let shadow = SCNMaterial()
        shadow.lightingModel = .shadowOnly
        shadow.writesToDepthBuffer = false
        plane.materials = [shadow]
        let floor = SCNNode(geometry: plane)
        floor.eulerAngles.x = -.pi / 2
        floor.position.y = data.floorY + 0.002
        floor.castsShadow = false
        scene.rootNode.addChildNode(floor)

        let light = SCNLight()
        light.type = .directional
        light.castsShadow = true
        light.shadowMode = .deferred
        light.shadowColor = UIColor(white: 0, alpha: 0.45)
        light.shadowRadius = 8
        light.shadowSampleCount = 12
        light.shadowMapSize = CGSize(width: 2048, height: 2048)
        light.automaticallyAdjustsShadowProjection = true
        sun.light = light
        sun.eulerAngles = SCNVector3(-1.2, 0.4, 0)
        // the phone measures how bright the room is, not where its light comes from: light things from over the
        // shoulder of where the camera mostly looks, so the side you see is lit and shadows fall away from you
        var look = SIMD2<Float>(0, 0)
        for f in data.frames { let back = f.transform.columns.2; look += SIMD2<Float>(-back.x, -back.z) }
        if simd_length(look) > 1e-3 {
            let fwd = simd_normalize(look)
            let turn = Float.pi / 6, down = Float(55) * .pi / 180
            let side = SIMD2<Float>(fwd.x * cos(turn) - fwd.y * sin(turn), fwd.x * sin(turn) + fwd.y * cos(turn))
            let dir = simd_normalize(SIMD3<Float>(side.x * cos(down), -sin(down), side.y * cos(down)))
            sun.simdOrientation = simd_quatf(from: SIMD3<Float>(0, 0, -1), to: dir)
        }
        scene.rootNode.addChildNode(sun)
        ambient.light = SCNLight()
        ambient.light!.type = .ambient
        scene.rootNode.addChildNode(ambient)

        // a ring under what's selected, and the spot it walks to
        let ring = SCNTube(innerRadius: 0.36, outerRadius: 0.42, height: 0.004)
        let tape = SCNMaterial(); tape.lightingModel = .constant; tape.diffuse.contents = Theme.uiTape
        ring.materials = [tape]
        marker.geometry = ring
        marker.isHidden = true
        marker.castsShadow = false
        scene.rootNode.addChildNode(marker)
        let flag = SCNCone(topRadius: 0, bottomRadius: 0.09, height: 0.22)
        flag.materials = [tape]
        target.geometry = flag
        target.isHidden = true
        target.castsShadow = false
        scene.rootNode.addChildNode(target)
    }

    /// Makes the scene's things match the list, building only what's new or changed model or size.
    func set(_ things: [ShotThing]) {
        let ids = Set(things.map(\.id))
        for (id, n) in nodes where !ids.contains(id) { n.holder.removeFromParentNode(); nodes[id] = nil; playing[id] = nil }
        for t in things {
            if let n = nodes[t.id], n.thing.model == t.model, n.thing.size == t.size {
                nodes[t.id] = (n.holder, n.content, t, n.lib)
                continue
            }
            nodes[t.id]?.holder.removeFromParentNode()
            let lib = Library.item(t.model)
            var holder: SCNNode?, content: SCNNode?
            if let lib = lib {
                let fish = lib.height == 0
                if let b = ModelCache.shared.build(lib, width: 0, depth: fish ? Double(t.size) : 0, height: fish ? 0 : Double(t.size), sceneTime: true) {
                    holder = b.holder; content = b.content
                    playing[t.id] = nil
                }
            } else if let p = Products.shared.all.first(where: { $0.itemModelID == t.model }) {
                let k = Double(t.size) / max(0.01, p.height)
                holder = ProductModels.node(p, width: p.width * k, depth: p.depth * k, height: p.height * k)
                content = holder
            }
            guard let h = holder, let c = content else { continue }
            let wrapper = SCNNode()
            wrapper.addChildNode(h)
            scene.rootNode.addChildNode(wrapper)
            nodes[t.id] = (wrapper, c, t, lib)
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
        let lumens = max(200, min(2500, f.light))
        sun.light?.intensity = CGFloat(lumens * 0.9)
        ambient.light?.intensity = CGFloat(lumens * 0.6)
        sun.light?.temperature = CGFloat(f.kelvin)
        ambient.light?.temperature = CGFloat(f.kelvin)
        for (id, n) in nodes {
            let speed = n.lib?.speed(for: n.thing.action, size: n.thing.size) ?? 1
            let (pos, yaw) = n.thing.pose(at: t, duration: data.duration, speed: speed)
            n.holder.simdPosition = SIMD3<Float>(pos.x, data.floorY + pos.y, pos.z)
            n.holder.eulerAngles.y = yaw
            // walkers stop when they get there, and do what they were told to next
            let now = n.thing.animation(at: t, speed: speed)
            if playing[id] != now, n.lib?.animated == true {
                ModelCache.play(n.content, now, blend: 0)
                playing[id] = now
            }
        }
        if showHelpers, let id = selected, let n = nodes[id] {
            marker.isHidden = false
            let r = max(0.25, n.thing.size * 0.35)
            marker.scale = SCNVector3(r / 0.42, 1, r / 0.42)
            marker.simdPosition = SIMD3<Float>(n.thing.x, data.floorY + 0.004, n.thing.z)
            if n.thing.moves, let tx = n.thing.toX, let tz = n.thing.toZ {
                target.isHidden = false
                target.simdPosition = SIMD3<Float>(tx, data.floorY + 0.11, tz)
            } else { target.isHidden = true }
        } else {
            marker.isHidden = true
            target.isHidden = true
        }
    }

    /// Where a ray from the camera through a point of the picture meets the floor (or the height `lift` above it).
    func floorPoint(_ p: CGPoint, in size: CGSize, time t: Double, lift: Float = 0) -> SIMD3<Float>? {
        guard let f = data.frame(at: t) else { return nil }
        let k = Float(data.size.width / size.width)
        let u = Float(p.x) * k, v = Float(p.y) * Float(data.size.height / size.height)
        // the ray in camera space (looking down -z, y up), then in the world
        let dir = SIMD3<Float>((u - f.cx) / f.fx, -(v - f.cy) / f.fy, -1)
        let world = f.transform * SIMD4<Float>(dir, 0)
        let o = SIMD3<Float>(f.transform.columns.3.x, f.transform.columns.3.y, f.transform.columns.3.z)
        let d = SIMD3<Float>(world.x, world.y, world.z)
        let y = data.floorY + lift
        guard abs(d.y) > 1e-5 else { return nil }
        let s = (y - o.y) / d.y
        guard s > 0 else { return nil }
        return o + d * s
    }

    /// Which thing is under a point of the picture, if any.
    func thing(at p: CGPoint, in view: SCNView) -> UUID? {
        for hit in view.hitTest(p, options: [.searchMode: SCNHitTestSearchMode.all.rawValue]) {
            var n: SCNNode? = hit.node
            while let node = n {
                if let found = nodes.first(where: { $0.value.holder === node }) { return found.key }
                n = node.parent
            }
        }
        return nil
    }
}

/// Renders the shot with its things in it, frame by frame, at 1080 × 1920, with "Made with Cutaway" at the end
/// (unless turned off), and the original sound.
enum ShotExporter {
    struct Failure: LocalizedError {
        var errorDescription: String?
    }

    static let outSize = CGSize(width: 1080, height: 1920)

    /// The part of the upright video that fills a 9:16 picture.
    static func crop(for size: CGSize) -> CGRect {
        let target = outSize.width / outSize.height
        if size.width / size.height > target {
            let w = size.height * target
            return CGRect(x: (size.width - w) / 2, y: 0, width: w, height: size.height)
        }
        let h = size.width / target
        return CGRect(x: 0, y: (size.height - h) / 2, width: size.width, height: h)
    }

    static func export(_ data: ShotData, things: [ShotThing], endCard: Bool, progress: @escaping (Double) -> Void) async throws -> URL {
        guard let device = MTLCreateSystemDefaultDevice() else { throw Failure(errorDescription: "This iPhone can't draw 3D here.") }
        let asset = AVURLAsset(url: data.video)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw Failure(errorDescription: "The video has no picture.") }
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        output.alwaysCopiesSampleData = false
        reader.add(output)

        let tmp = FileManager.default.temporaryDirectory
        let silent = tmp.appendingPathComponent("cutaway-picture-\(UUID().uuidString).mp4")
        let writer = try AVAssetWriter(outputURL: silent, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: Int(outSize.width), AVVideoHeightKey: Int(outSize.height),
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 12_000_000, AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel],
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Int(outSize.width), kCVPixelBufferHeightKey as String: Int(outSize.height),
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
        ])
        writer.add(input)
        guard reader.startReading(), writer.startWriting() else { throw writer.error ?? reader.error ?? Failure(errorDescription: "Couldn't start the video.") }
        writer.startSession(atSourceTime: .zero)

        // an off-screen scene of its own, so the editor's stays as it was
        let shot = ShotScene(data: data)
        shot.set(things)
        shot.scene.background.contents = UIColor.clear
        let renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = shot.scene
        renderer.pointOfView = shot.camera
        renderer.autoenablesDefaultLighting = false
        let ci = CIContext(mtlDevice: device)
        let crop = crop(for: data.size)
        let scale = outSize.width / crop.width
        let fps = data.fps
        let total = data.frames.count + (endCard ? Int(fps) : 0)
        var index = 0

        func waitForInput() async { while !input.isReadyForMoreMediaData { try? await Task.sleep(nanoseconds: 2_000_000) } }
        func append(_ image: CIImage) async throws {
            await waitForInput()
            guard let pool = adaptor.pixelBufferPool else { throw Failure(errorDescription: "Out of memory for the video.") }
            var out: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &out)
            guard let buffer = out else { throw Failure(errorDescription: "Out of memory for the video.") }
            ci.render(image, to: buffer, bounds: CGRect(origin: .zero, size: outSize), colorSpace: CGColorSpaceCreateDeviceRGB())
            adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(index), timescale: CMTimeScale(fps)))
            index += 1
            progress(Double(index) / Double(total))
        }

        while let sample = output.copyNextSampleBuffer(), let pixels = CMSampleBufferGetImageBuffer(sample) {
            let t = Double(index) / fps
            // the video, cropped to 9:16 and scaled to the output size; CIImage's y runs up, so crop from the bottom
            var frame = CIImage(cvPixelBuffer: pixels)
            let h = frame.extent.height
            frame = frame.cropped(to: CGRect(x: crop.minX, y: h - crop.maxY, width: crop.width, height: crop.height))
                .transformed(by: CGAffineTransform(translationX: -crop.minX, y: -(h - crop.maxY)))
                .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            shot.update(time: t, size: outSize, crop: crop, showHelpers: false)
            renderer.sceneTime = t
            let overlay = renderer.snapshot(atTime: t, with: outSize, antialiasingMode: .multisampling4X)
            if let cg = overlay.cgImage {
                let layer = CIImage(cgImage: cg).transformed(by: CGAffineTransform(scaleX: outSize.width / CGFloat(cg.width), y: outSize.height / CGFloat(cg.height)))
                frame = layer.composited(over: frame)
            }
            try await append(frame)
            if index >= data.frames.count { break }
        }
        if endCard, let card = EndCard.image(size: outSize) {
            let still = CIImage(image: card) ?? CIImage(color: .yellow).cropped(to: CGRect(origin: .zero, size: outSize))
            for _ in 0..<Int(fps) { try await append(still) }
        }
        input.markAsFinished()
        await writer.finishWriting()
        reader.cancelReading()
        guard writer.status == .completed else { throw writer.error ?? Failure(errorDescription: "The video didn't save.") }
        return try await withSound(picture: silent, from: asset)
    }

    /// Adds the original clip's sound, if it had any, without re-encoding the picture.
    static func withSound(picture: URL, from source: AVURLAsset) async throws -> URL {
        guard let audio = try? await source.loadTracks(withMediaType: .audio).first else { return picture }
        let pic = AVURLAsset(url: picture)
        guard let v = try await pic.loadTracks(withMediaType: .video).first else { return picture }
        let comp = AVMutableComposition()
        let duration = try await pic.load(.duration)
        let sourceDuration = try await source.load(.duration)
        guard let cv = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
              let ca = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { return picture }
        try cv.insertTimeRange(CMTimeRange(start: .zero, duration: duration), of: v, at: .zero)
        try ca.insertTimeRange(CMTimeRange(start: .zero, duration: CMTimeMinimum(duration, sourceDuration)), of: audio, at: .zero)
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("Cutaway video \(Int(Date().timeIntervalSince1970)).mp4")
        guard let export = AVAssetExportSession(asset: comp, presetName: AVAssetExportPresetPassthrough) else { return picture }
        export.outputURL = out
        export.outputFileType = .mp4
        await export.export()
        return export.status == .completed ? out : picture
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
