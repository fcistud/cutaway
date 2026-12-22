import CoreVideo
import Foundation
import SceneKit
import simd

/// Where people are in each frame of a video, and how far away: what lets a friend walk in front of a dinosaur.
/// The phone works it out while filming (ARKit's person segmentation); it's kept beside the video as people.bin.
///
/// The file is "PPL1", the width and height (UInt16 each), then for every frame a length (UInt32) and that many bytes:
/// LZFSE of the mask (0 to 255 a pixel) followed by the depth (1 to 255 for 0 to 8 metres; 0 unknown).
/// Upright, like the video. A length of 0 is a frame with nobody in it.
enum People {
    static let file = "people.bin"
    static let reach: Float = 8

    struct Frame {
        let width: Int
        let height: Int
        let mask: [UInt8]
        let depth: [UInt8]
    }

    final class Writer {
        private let handle: FileHandle
        private(set) var frames = 0
        private(set) var seen = 0

        init?(url: URL, width: Int, height: Int) {
            FileManager.default.createFile(atPath: url.path, contents: nil)
            guard let h = try? FileHandle(forWritingTo: url) else { return nil }
            handle = h
            var head = Data("PPL1".utf8)
            for v in [UInt16(width), UInt16(height)] { withUnsafeBytes(of: v.littleEndian) { head.append(contentsOf: $0) } }
            try? handle.write(contentsOf: head)
        }

        func add(mask: [UInt8]?, depth: [UInt8]?) {
            var body = Data()
            if let m = mask, let d = depth, m.contains(where: { $0 > 100 }) {
                var both = Data(m)
                both.append(contentsOf: d)
                body = ((try? (both as NSData).compressed(using: .lzfse)) as Data?) ?? Data()
                seen += 1
            }
            var out = Data()
            withUnsafeBytes(of: UInt32(body.count).littleEndian) { out.append(contentsOf: $0) }
            out.append(body)
            try? handle.write(contentsOf: out)
            frames += 1
        }

        func close() { try? handle.close() }
    }

    final class Reader {
        let width: Int
        let height: Int
        private let data: Data
        private var spans: [Range<Int>] = []

        init?(url: URL) {
            guard let d = try? Data(contentsOf: url, options: .mappedIfSafe), d.count > 8, d.prefix(4) == Data("PPL1".utf8) else { return nil }
            data = d
            func u16(_ at: Int) -> Int { d.withUnsafeBytes { Int(UInt16(littleEndian: $0.loadUnaligned(fromByteOffset: at, as: UInt16.self))) } }
            width = u16(4); height = u16(6)
            guard width > 0, height > 0 else { return nil }
            var at = 8
            while at + 4 <= d.count {
                let n = d.withUnsafeBytes { Int(UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: at, as: UInt32.self))) }
                at += 4
                guard at + n <= d.count else { break }
                spans.append(at..<(at + n))
                at += n
            }
        }

        var count: Int { spans.count }

        func frame(_ i: Int) -> Frame? {
            guard i >= 0, i < spans.count, !spans[i].isEmpty,
                  let raw = try? (data.subdata(in: spans[i]) as NSData).decompressed(using: .lzfse) as Data, raw.count == width * height * 2 else { return nil }
            return Frame(width: width, height: height, mask: [UInt8](raw.prefix(width * height)), depth: [UInt8](raw.suffix(width * height)))
        }
    }

    // MARK: turning what ARKit gives upright

    /// The size of an upright mask, for a sensor-shaped one this wide and high.
    static func uprightSize(_ w: Int, _ h: Int, orientation: String) -> (Int, Int) { orientation.hasPrefix("portrait") ? (h, w) : (w, h) }

    /// Which sensor pixel an upright pixel comes from. Matches ShotData.upright.
    static func sensorPixel(_ u: Int, _ v: Int, w: Int, h: Int, orientation: String) -> (Int, Int) {
        switch orientation {
        case "portrait": return (v, h - 1 - u)
        case "portraitUpsideDown": return (w - 1 - v, u)
        case "landscapeLeft": return (w - 1 - u, h - 1 - v)
        default: return (u, v)
        }
    }

    /// ARKit's mask and depth, upright, as bytes.
    static func upright(mask: CVPixelBuffer, depth: CVPixelBuffer, orientation: String) -> ([UInt8], [UInt8])? {
        CVPixelBufferLockBaseAddress(mask, .readOnly); CVPixelBufferLockBaseAddress(depth, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(mask, .readOnly); CVPixelBufferUnlockBaseAddress(depth, .readOnly) }
        let w = CVPixelBufferGetWidth(mask), h = CVPixelBufferGetHeight(mask)
        let dw = CVPixelBufferGetWidth(depth), dh = CVPixelBufferGetHeight(depth)
        guard let mp = CVPixelBufferGetBaseAddress(mask), let dp = CVPixelBufferGetBaseAddress(depth), w > 0, h > 0, dw > 0, dh > 0 else { return nil }
        let ms = CVPixelBufferGetBytesPerRow(mask), ds = CVPixelBufferGetBytesPerRow(depth)
        let (uw, uh) = uprightSize(w, h, orientation: orientation)
        var m = [UInt8](repeating: 0, count: uw * uh), d = m
        for v in 0..<uh {
            for u in 0..<uw {
                let (x, y) = sensorPixel(u, v, w: w, h: h, orientation: orientation)
                let k = mp.load(fromByteOffset: y * ms + x, as: UInt8.self)
                guard k > 0 else { continue }
                m[v * uw + u] = k
                let metres = dp.load(fromByteOffset: (y * dh / h) * ds + (x * dw / w) * 4, as: Float32.self)
                if metres.isFinite, metres > 0.05 { d[v * uw + u] = UInt8(max(1, min(255, metres / reach * 254 + 1))) }
            }
        }
        return (m, d)
    }

    // MARK: drawing them

    /// People as a relief map: a grid of points at their measured distances, seen from this frame's camera.
    /// Drawn into depth only, it hides whatever is further away than they are.
    static func relief(_ p: Frame, camera f: ShotData.Frame, video: CGSize) -> SCNGeometry? {
        let step = 4, W = p.width, H = p.height
        let nx = W / step, ny = H / step
        guard nx > 1, ny > 1 else { return nil }
        // how far each grid point is: the middle of the people around it
        var far = [Float](repeating: 0, count: (nx + 1) * (ny + 1))
        for j in 0...ny {
            for i in 0...nx {
                var sum: Float = 0, n: Float = 0
                for y in max(0, j * step - step)..<min(H, j * step + step) {
                    for x in max(0, i * step - step)..<min(W, i * step + step) {
                        let k = y * W + x
                        if p.mask[k] > 100, p.depth[k] > 0 { sum += Float(p.depth[k] - 1) / 254 * reach; n += 1 }
                    }
                }
                if n > 0 { far[j * (nx + 1) + i] = sum / n }
            }
        }
        var points: [SIMD3<Float>] = [], uv: [SIMD2<Float>] = [], corners: [UInt32] = []
        for j in 0...ny {
            for i in 0...nx {
                let u = Float(min(W, i * step)) / Float(W), v = Float(min(H, j * step)) / Float(H)
                let d = max(0.05, far[j * (nx + 1) + i])
                let c = SIMD4<Float>((u * Float(video.width) - f.cx) / f.fx * d, -(v * Float(video.height) - f.cy) / f.fy * d, -d, 1)
                let q = f.transform * c
                points.append(SIMD3<Float>(q.x, q.y, q.z))
                uv.append(SIMD2<Float>(u, v))
            }
        }
        for j in 0..<ny {
            for i in 0..<nx {
                let a = j * (nx + 1) + i, b = a + 1, c = a + nx + 1, d = c + 1
                if far[a] > 0, far[b] > 0, far[c] > 0, far[d] > 0 {
                    corners += [UInt32(a), UInt32(c), UInt32(b), UInt32(b), UInt32(c), UInt32(d)]
                }
            }
        }
        guard !corners.isEmpty, let picture = picture(p) else { return nil }
        let g = SCNGeometry(sources: [
            SCNGeometrySource(data: points.withUnsafeBytes { Data($0) }, semantic: .vertex, vectorCount: points.count, usesFloatComponents: true,
                              componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 0, dataStride: MemoryLayout<SIMD3<Float>>.stride),
            SCNGeometrySource(data: uv.withUnsafeBytes { Data($0) }, semantic: .texcoord, vectorCount: uv.count, usesFloatComponents: true,
                              componentsPerVector: 2, bytesPerComponent: 4, dataOffset: 0, dataStride: MemoryLayout<SIMD2<Float>>.stride),
        ], elements: [SCNGeometryElement(data: corners.withUnsafeBytes { Data($0) }, primitiveType: .triangles, primitiveCount: corners.count / 3, bytesPerIndex: 4)])
        let m = StageScene.invisible()
        m.lightingModel = .constant
        m.diffuse.contents = picture
        // outside the person there's nothing to hide behind
        m.shaderModifiers = [.fragment: "if (_surface.diffuse.a < 0.5) { discard_fragment(); }"]
        g.materials = [m]
        return g
    }

    private static func picture(_ p: Frame) -> CGImage? {
        var bytes = [UInt8](repeating: 0, count: p.width * p.height * 4)
        for i in 0..<(p.width * p.height) where p.mask[i] > 0 {
            let v = p.mask[i]
            bytes[i * 4] = v; bytes[i * 4 + 1] = v; bytes[i * 4 + 2] = v; bytes[i * 4 + 3] = v
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: p.width, height: p.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: p.width * 4,
                       space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}
