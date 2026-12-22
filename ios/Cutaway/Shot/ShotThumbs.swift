import AVFoundation
import Photos
import SceneKit
import UIKit

/// A still of each video with its things in it, for the lists. Kept beside the video as thumb.jpg.
final class ShotThumbs {
    static let shared = ShotThumbs()
    private let cache = NSCache<NSString, UIImage>()
    private let queue = DispatchQueue(label: "cutaway.thumbs", qos: .utility)

    func image(for shot: Shot, done: @escaping (UIImage?) -> Void) {
        let key = shot.folder.lastPathComponent as NSString
        if let i = cache.object(forKey: key) { done(i); return }
        queue.async {
            let file = shot.folder.appendingPathComponent("thumb.jpg")
            var i = UIImage(contentsOfFile: file.path)
            if i == nil {
                i = ShotThumbs.draw(shot.folder)
                if let jpg = i?.jpegData(compressionQuality: 0.85) { try? jpg.write(to: file) }
            }
            if let i = i { self.cache.setObject(i, forKey: key) }
            DispatchQueue.main.async { done(i) }
        }
    }

    /// It has been changed: draw it afresh next time.
    func forget(_ folder: URL) {
        cache.removeObject(forKey: folder.lastPathComponent as NSString)
        try? FileManager.default.removeItem(at: folder.appendingPathComponent("thumb.jpg"))
    }

    /// The moment to show: a little way in, when things have usually got going.
    static func moment(_ seconds: Double) -> Double { min(seconds * 0.6, max(0, seconds - 0.1)) }

    static func draw(_ folder: URL, height: CGFloat = 640) -> UIImage? {
        guard let d = ShotData.load(folder), let device = MTLCreateSystemDefaultDevice() else { return nil }
        let t = moment(d.duration), crop = ShotExporter.crop(for: d.size)
        let size = CGSize(width: (height * crop.width / crop.height).rounded(), height: height)
        let gen = AVAssetImageGenerator(asset: AVURLAsset(url: d.video))
        gen.appliesPreferredTrackTransform = true
        gen.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 10)
        gen.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 10)
        guard let still = try? gen.copyCGImage(at: CMTime(seconds: t, preferredTimescale: 600), actualTime: nil) else { return nil }
        let take = Take.load(folder)
        let shot = ShotScene(data: d)
        shot.set(take.things)
        shot.effects.set(take.effects)
        shot.scene.background.contents = UIColor.clear
        let r = SCNRenderer(device: device, options: nil)
        r.scene = shot.scene
        r.pointOfView = shot.camera
        r.autoenablesDefaultLighting = false
        shot.update(time: t, size: size, crop: crop, showHelpers: false)
        let overlay = r.snapshot(atTime: t, with: size, antialiasingMode: .multisampling4X)
        let f = UIGraphicsImageRendererFormat(); f.scale = 1
        let k = size.width / crop.width
        return UIGraphicsImageRenderer(size: size, format: f).image { _ in
            UIImage(cgImage: still).draw(in: CGRect(x: -crop.minX * k, y: -crop.minY * k, width: d.size.width * k, height: d.size.height * k))
            overlay.draw(in: CGRect(origin: .zero, size: size))
        }
    }
}

enum PhotoSaver {
    static func save(_ image: UIImage, done: @escaping (Bool) -> Void) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else { DispatchQueue.main.async { done(false) }; return }
            PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest.creationRequestForAsset(from: image) } completionHandler: { ok, _ in
                DispatchQueue.main.async { done(ok) }
            }
        }
    }
}
