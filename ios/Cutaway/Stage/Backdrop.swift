import AVFoundation
import CoreVideo
import Metal
import SceneKit

/// A film drawn as the back of the stage, so the picture and whatever is standing in it are always of the same moment.
/// (A player's own layer and a 3D view each keep their own time: when the camera turns, things slide about on the floor.)
/// The finished video is drawn the same way, so it looks as the preview did, shadows, water and all.
final class Backdrop {
    private let scene: SCNScene
    private let player: AVPlayer?
    private let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferMetalCompatibilityKey as String: true,
        kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
    ])
    private weak var item: AVPlayerItem?
    private let cache: CVMetalTextureCache
    /// The last few pictures: the GPU may still be drawing them.
    private var held: [CVMetalTexture] = []

    /// When the picture that's showing was filmed, once there is one.
    private(set) var time: Double?

    /// - Parameter player: whose pictures `advance` puts up; without one, `show` them yourself.
    init?(player: AVPlayer? = nil, scene: SCNScene) {
        var made: CVMetalTextureCache?
        guard let device = MTLCreateSystemDefaultDevice(), CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, device, nil, &made) == kCVReturnSuccess, let c = made else { return nil }
        cache = c
        self.player = player
        self.scene = scene
        scene.background.wrapS = .clamp
        scene.background.wrapT = .clamp
        scene.background.magnificationFilter = .linear
        scene.background.minificationFilter = .linear
        scene.background.mipFilter = .none
    }

    /// Puts up the player's newest picture. True if it changed.
    @discardableResult
    func advance() -> Bool {
        guard let now = player?.currentItem else { return false }
        if now !== item {
            if let old = item, old.outputs.contains(output) { old.remove(output) }
            now.add(output)
            item = now
        }
        let at = output.itemTime(forHostTime: CACurrentMediaTime())
        guard at.isNumeric, output.hasNewPixelBuffer(forItemTime: at) else { return false }
        var shown = CMTime.invalid
        guard let pixels = output.copyPixelBuffer(forItemTime: at, itemTimeForDisplay: &shown) else { return false }
        return show(pixels, at: shown.isNumeric ? shown.seconds : at.seconds)
    }

    @discardableResult
    func show(_ pixels: CVPixelBuffer, at t: Double) -> Bool {
        var made: CVMetalTexture?
        let w = CVPixelBufferGetWidth(pixels), h = CVPixelBufferGetHeight(pixels)
        guard CVMetalTextureCacheCreateTextureFromImage(kCFAllocatorDefault, cache, pixels, nil, .bgra8Unorm_srgb, w, h, 0, &made) == kCVReturnSuccess,
              let m = made, let texture = CVMetalTextureGetTexture(m) else { return false }
        held.append(m)
        if held.count > 4 { held.removeFirst() }
        scene.background.contents = texture
        time = max(0, t)
        return true
    }

    /// Puts up a still picture.
    @discardableResult
    func show(_ still: CGImage, at t: Double) -> Bool {
        var made: CVPixelBuffer?
        CVPixelBufferCreate(kCFAllocatorDefault, still.width, still.height, kCVPixelFormatType_32BGRA,
                            [kCVPixelBufferMetalCompatibilityKey: true, kCVPixelBufferIOSurfacePropertiesKey: [String: Any]()] as CFDictionary, &made)
        guard let b = made else { return false }
        CVPixelBufferLockBaseAddress(b, [])
        let c = CGContext(data: CVPixelBufferGetBaseAddress(b), width: still.width, height: still.height, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(b),
                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        c?.draw(still, in: CGRect(x: 0, y: 0, width: still.width, height: still.height))
        CVPixelBufferUnlockBaseAddress(b, [])
        return c != nil && show(b, at: t)
    }

    /// Shows only the part `crop` of a picture `size` pixels big, filling the view.
    func frame(_ crop: CGRect, of size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        scene.background.contentsTransform = Backdrop.transform(crop, of: size)
    }

    /// SceneKit applies a background's transform from the middle of the view, which is two units wide and two high with
    /// y going up, before it looks the picture up. (Found by trying it: see SpaceTests.)
    static func transform(_ crop: CGRect, of size: CGSize) -> SCNMatrix4 {
        let w = Float(crop.width / size.width), h = Float(crop.height / size.height)
        return SCNMatrix4(simd_float4x4(columns: (SIMD4<Float>(w, 0, 0, 0), SIMD4<Float>(0, h, 0, 0), SIMD4<Float>(0, 0, 1, 0),
                                                  SIMD4<Float>(2 * Float(crop.midX / size.width) - 1, 1 - 2 * Float(crop.midY / size.height), 0, 1))))
    }
}
