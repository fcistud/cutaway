import CoreImage
import ImageIO
import SceneKit
import SwiftUI
import UIKit
import Vision

/// Something you cut out of a photo: your cat, your friend, a lamp you like. Kept on this iPhone only.
struct Cutout: Codable, Hashable, Identifiable {
    enum Style: String, Codable, CaseIterable, Identifiable {
        case standee, balloon
        var id: String { rawValue }
        var title: String { self == .standee ? "Cardboard" : "Balloon" }
    }

    var id = UUID()
    var name: String
    /// Width divided by height, white edge included.
    var aspect: Float
    /// How tall it comes, in metres.
    var height: Float = 1.2
    var style: Style = .standee
    var created = Date()

    /// The id a stage knows it by.
    var model: String { "cutout:\(id.uuidString):\(style.rawValue)" }
    var shape: SIMD3<Float> { SIMD3<Float>(aspect, style == .balloon ? min(0.45, 0.45 * aspect) : 0.24, 1) }

    func with(_ s: Style) -> Cutout { var c = self; c.style = s; return c }
}

/// Everything you've cut out, newest first.
final class Cutouts: ObservableObject {
    static let shared = Cutouts()
    @Published private(set) var all: [Cutout] = []
    private let folder: URL
    private let images = NSCache<NSString, UIImage>()

    init(folder: URL? = nil) {
        let fm = FileManager.default
        self.folder = folder ?? fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Cutouts", isDirectory: true)
        try? fm.createDirectory(at: self.folder, withIntermediateDirectories: true)
        if let data = try? Data(contentsOf: self.folder.appendingPathComponent("cutouts.json")),
           let list = try? JSONDecoder().decode([Cutout].self, from: data) {
            all = list.filter { fm.fileExists(atPath: file($0.id).path) }
        }
    }

    private func file(_ id: UUID) -> URL { folder.appendingPathComponent(id.uuidString + ".png") }

    private func write() {
        if let data = try? JSONEncoder().encode(all) { try? data.write(to: folder.appendingPathComponent("cutouts.json"), options: .atomic) }
    }

    /// Finds the cutout a model id means, in the style it says.
    func cutout(_ model: String) -> Cutout? {
        let parts = model.split(separator: ":").map(String.init)
        guard parts.count >= 2, parts[0] == "cutout", let id = UUID(uuidString: parts[1]), let c = all.first(where: { $0.id == id }) else { return nil }
        return parts.count > 2 ? c.with(Cutout.Style(rawValue: parts[2]) ?? c.style) : c
    }

    /// Its picture, with the white edge, on a clear background.
    func image(_ c: Cutout) -> UIImage? {
        if let i = images.object(forKey: c.id.uuidString as NSString) { return i }
        guard let i = UIImage(contentsOfFile: file(c.id).path) else { return nil }
        images.setObject(i, forKey: c.id.uuidString as NSString)
        return i
    }

    /// Keeps a picture that has been lifted off its background, and gives it a white edge like a sticker's.
    @discardableResult
    func add(_ lifted: UIImage, name: String? = nil, style: Cutout.Style = .standee, height: Float = 1.2) -> Cutout? {
        guard let edged = Sticker.edged(lifted, longest: 1000, edge: 0.018), let png = edged.pngData() else { return nil }
        let c = Cutout(name: name ?? "Cutout \(all.count + 1)", aspect: Float(edged.size.width / max(1, edged.size.height)), height: height, style: style)
        do { try png.write(to: file(c.id), options: .atomic) } catch { return nil }
        images.setObject(edged, forKey: c.id.uuidString as NSString)
        all.insert(c, at: 0)
        write()
        return c
    }

    func update(_ c: Cutout) {
        guard let i = all.firstIndex(where: { $0.id == c.id }) else { return }
        all[i] = c
        write()
    }

    func delete(_ c: Cutout) {
        try? FileManager.default.removeItem(at: file(c.id))
        all.removeAll { $0.id == c.id }
        write()
    }

    func deleteEverything() { all.forEach(delete) }
}

/// Lifts whatever stands out in a photo off its background, on the phone itself.
enum CutoutMaker {
    struct Failure: LocalizedError { var errorDescription: String? }

    static func lift(_ image: UIImage) async throws -> UIImage {
        try await Task.detached(priority: .userInitiated) { try liftNow(image) }.value
    }

    private static func liftNow(_ image: UIImage) throws -> UIImage {
        guard let upright = Sticker.upright(image, longest: 1600), let cg = upright.cgImage else {
            throw Failure(errorDescription: "That picture couldn't be opened.")
        }
        // already cut out: a sticker saved from Photos, say
        if let box = Sticker.solidBounds(cg), Sticker.hasClearBackground(cg) { return Sticker.crop(upright, to: box) }
        let handler = VNImageRequestHandler(cgImage: cg, options: [:])
        let request = VNGenerateForegroundInstanceMaskRequest()
        do {
            try handler.perform([request])
        } catch {
            throw Failure(errorDescription: "This iPhone couldn't cut that out. Try another picture.")
        }
        guard let found = request.results?.first, !found.allInstances.isEmpty else {
            throw Failure(errorDescription: "Nothing stood out enough to cut out. Try a picture where they're clear of the background.")
        }
        let masked = try found.generateMaskedImage(ofInstances: found.allInstances, from: handler, croppedToInstancesExtent: true)
        let picture = CIImage(cvPixelBuffer: masked)
        guard let out = CIContext().createCGImage(picture, from: picture.extent) else {
            throw Failure(errorDescription: "This iPhone couldn't cut that out. Try another picture.")
        }
        return UIImage(cgImage: out)
    }
}

/// White-edged pictures, like stickers cut from a sheet: how Cutaway shows everything you can put in a room.
enum Sticker {
    /// Opens a photo no bigger than it's needed. Whole, a 48-megapixel one takes 200 MB, beside a camera that's running.
    static func open(_ data: Data, longest: CGFloat) -> UIImage? {
        let small: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                      kCGImageSourceThumbnailMaxPixelSize: longest, kCGImageSourceShouldCacheImmediately: true]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, small as CFDictionary) else { return UIImage(data: data) }
        return UIImage(cgImage: cg)
    }

    /// Redraws a picture the right way up, no bigger than `longest` pixels.
    static func upright(_ image: UIImage, longest: CGFloat) -> UIImage? {
        let w = image.size.width * image.scale, h = image.size.height * image.scale
        guard w > 0, h > 0 else { return nil }
        let k = min(1, longest / max(w, h))
        let size = CGSize(width: max(1, (w * k).rounded()), height: max(1, (h * k).rounded()))
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        return UIGraphicsImageRenderer(size: size, format: f).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
    }

    static func crop(_ image: UIImage, to box: CGRect) -> UIImage {
        guard let cg = image.cgImage?.cropping(to: box) else { return image }
        return UIImage(cgImage: cg)
    }

    /// How solid the picture is on a grid of points, from 0 to 1, row by row from the top.
    static func solidity(_ cg: CGImage, columns: Int, rows: Int) -> [Float] {
        var bytes = [UInt8](repeating: 0, count: columns * rows * 4)
        let ok = bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx = CGContext(data: raw.baseAddress, width: columns, height: rows, bitsPerComponent: 8, bytesPerRow: columns * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .high
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: columns, height: rows))
            return true
        }
        guard ok else { return [] }
        return (0..<columns * rows).map { Float(bytes[$0 * 4 + 3]) / 255 }
    }

    /// The box around everything solid, in pixels.
    static func solidBounds(_ cg: CGImage) -> CGRect? {
        let n = 160, a = solidity(cg, columns: n, rows: n)
        guard a.count == n * n else { return nil }
        var x0 = n, x1 = -1, y0 = n, y1 = -1
        for y in 0..<n { for x in 0..<n where a[y * n + x] > 0.1 { x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y) } }
        guard x1 >= x0 else { return nil }
        let kx = CGFloat(cg.width) / CGFloat(n), ky = CGFloat(cg.height) / CGFloat(n)
        return CGRect(x: CGFloat(max(0, x0 - 1)) * kx, y: CGFloat(max(0, y0 - 1)) * ky,
                      width: CGFloat(min(n, x1 + 2) - max(0, x0 - 1)) * kx, height: CGFloat(min(n, y1 + 2) - max(0, y0 - 1)) * ky)
            .intersection(CGRect(x: 0, y: 0, width: cg.width, height: cg.height)).integral
    }

    /// Whether a fair part of it is see-through, so it has been cut out already.
    static func hasClearBackground(_ cg: CGImage) -> Bool {
        switch cg.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: return false
        default: break
        }
        let a = solidity(cg, columns: 48, rows: 48)
        let clear = a.filter { $0 < 0.1 }.count
        return clear > a.count / 12 && clear < a.count
    }

    /// The picture with a white edge all round, its corners trimmed to what's solid.
    /// - Parameter edge: how wide, as a part of the longest side.
    static func edged(_ image: UIImage, longest: CGFloat, edge: CGFloat, shadow: Bool = false) -> UIImage? {
        guard let up = upright(image, longest: longest), let cg = up.cgImage, let box = solidBounds(cg) else { return nil }
        let cut = crop(up, to: box)
        let r = max(2, (max(cut.size.width, cut.size.height) * edge).rounded())
        let pad = shadow ? r * 1.8 : r + 1
        let size = CGSize(width: cut.size.width + pad * 2, height: cut.size.height + pad * 2)
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        let white = cut.withTintColor(.white, renderingMode: .alwaysOriginal)
        let made = UIGraphicsImageRenderer(size: size, format: f).image { _ in
            for i in 0..<28 {
                let a = CGFloat(i) / 28 * 2 * .pi
                white.draw(at: CGPoint(x: pad + cos(a) * r, y: pad + sin(a) * r))
            }
            for i in 0..<14 {
                let a = CGFloat(i) / 14 * 2 * .pi
                white.draw(at: CGPoint(x: pad + cos(a) * r * 0.5, y: pad + sin(a) * r * 0.5))
            }
            cut.draw(at: CGPoint(x: pad, y: pad))
        }
        guard shadow else { return made }
        return UIGraphicsImageRenderer(size: size, format: f).image { ctx in
            ctx.cgContext.setShadow(offset: CGSize(width: 0, height: r * 0.4), blur: r * 0.9, color: UIColor(white: 0, alpha: 0.35).cgColor)
            made.draw(at: .zero)
        }
    }
}

/// A cut-out photo as something solid, one metre high, standing on y = 0 and facing +z.
enum CutoutModels {
    private static let kraft = UIColor(red: 0.72, green: 0.58, blue: 0.42, alpha: 1)

    static func mesh(_ image: UIImage, rows: Int = 84) -> MaskMesh? {
        guard let cg = image.cgImage else { return nil }
        let aspect = CGFloat(cg.width) / CGFloat(cg.height)
        let columns = max(8, min(150, Int((CGFloat(rows) * aspect).rounded())))
        // a clear margin all round, so the outline never touches the edge of the grid
        let a = Sticker.solidity(cg, columns: columns + 1, rows: rows + 1)
        guard !a.isEmpty else { return nil }
        let m = MaskMesh(solid: a, columns: columns, rows: rows, aspect: Float(aspect))
        return m.triangles.isEmpty ? nil : m
    }

    static func node(_ c: Cutout) -> SCNNode? {
        guard let image = Cutouts.shared.image(c), let mesh = mesh(image) else { return nil }
        return c.style == .balloon ? balloon(mesh, image, aspect: c.aspect) : standee(mesh, image, aspect: c.aspect)
    }

    private static func source(_ v: [SIMD3<Float>], _ s: SCNGeometrySource.Semantic) -> SCNGeometrySource {
        SCNGeometrySource(data: v.withUnsafeBytes { Data($0) }, semantic: s, vectorCount: v.count, usesFloatComponents: true,
                          componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 0, dataStride: MemoryLayout<SIMD3<Float>>.stride)
    }

    private static func source(_ v: [SIMD2<Float>]) -> SCNGeometrySource {
        SCNGeometrySource(data: v.withUnsafeBytes { Data($0) }, semantic: .texcoord, vectorCount: v.count, usesFloatComponents: true,
                          componentsPerVector: 2, bytesPerComponent: 4, dataOffset: 0, dataStride: MemoryLayout<SIMD2<Float>>.stride)
    }

    private static func element(_ t: [UInt32]) -> SCNGeometryElement {
        SCNGeometryElement(data: t.withUnsafeBytes { Data($0) }, primitiveType: .triangles, primitiveCount: t.count / 3, bytesPerIndex: 4)
    }

    /// Two skins that meet along the outline, puffed out between: a foil balloon with your picture on both sides.
    static func balloon(_ m: MaskMesh, _ image: UIImage, aspect: Float) -> SCNNode {
        let puffiness: Float = 0.62
        var p: [SIMD3<Float>] = [], uv: [SIMD2<Float>] = []
        for (q, h) in zip(m.points, m.puff) {
            p.append(SIMD3<Float>((q.x - 0.5) * aspect, 1 - q.y, h * puffiness)); uv.append(q)
        }
        // the back has its own corners except on the outline, which the two sides share so the seam looks round
        var back = [UInt32](repeating: 0, count: m.points.count)
        for i in m.points.indices {
            if m.puff[i] == 0 { back[i] = UInt32(i); continue }
            back[i] = UInt32(p.count)
            p.append(SIMD3<Float>(p[i].x, p[i].y, -p[i].z)); uv.append(uv[i])
        }
        var t: [UInt32] = []
        for i in stride(from: 0, to: m.triangles.count, by: 3) {
            let (a, b, c) = (m.triangles[i], m.triangles[i + 1], m.triangles[i + 2])
            t += [a, c, b]
            t += [back[Int(a)], back[Int(b)], back[Int(c)]]
        }
        var n = [SIMD3<Float>](repeating: .zero, count: p.count)
        for i in stride(from: 0, to: t.count, by: 3) {
            let (a, b, c) = (Int(t[i]), Int(t[i + 1]), Int(t[i + 2]))
            let f = simd_cross(p[b] - p[a], p[c] - p[a])
            n[a] += f; n[b] += f; n[c] += f
        }
        n = n.map { simd_length($0) > 1e-12 ? simd_normalize($0) : SIMD3<Float>(0, 0, 1) }
        let g = SCNGeometry(sources: [source(p, .vertex), source(n, .normal), source(uv)], elements: [element(t)])
        let skin = SCNMaterial()
        skin.lightingModel = .blinn
        skin.diffuse.contents = image
        skin.specular.contents = UIColor(white: 0.55, alpha: 1)
        skin.shininess = 0.55
        skin.transparencyMode = .default
        g.materials = [opaque(skin, ownLight: 0.35)]
        let holder = SCNNode()
        let body = SCNNode(geometry: g)
        body.castsShadow = true
        holder.addChildNode(body)
        // a ribbon hanging from the lowest point
        if let low = p.min(by: { $0.y < $1.y }) {
            let ribbon = SCNCylinder(radius: 0.0035, height: 0.42)
            let red = SCNMaterial(); red.lightingModel = .lambert; red.diffuse.contents = UIColor(red: 0.85, green: 0.16, blue: 0.18, alpha: 1)
            ribbon.materials = [red]
            let r = SCNNode(geometry: ribbon)
            r.simdPosition = SIMD3<Float>(low.x, low.y - 0.21, 0)
            holder.addChildNode(r)
        }
        return holder
    }

    /// Thick card with your picture on the front, brown on the back, propped up from behind like a figure in a shop.
    static func standee(_ m: MaskMesh, _ image: UIImage, aspect: Float) -> SCNNode {
        let half: Float = 0.006
        let flat = m.points.map { SIMD3<Float>(($0.x - 0.5) * aspect, 1 - $0.y, 0) }
        var front: [UInt32] = [], back: [UInt32] = []
        for i in stride(from: 0, to: m.triangles.count, by: 3) {
            let (a, b, c) = (m.triangles[i], m.triangles[i + 1], m.triangles[i + 2])
            front += [a, c, b]
            back += [a, b, c]
        }
        func face(_ z: Float, _ normal: SIMD3<Float>, _ t: [UInt32], _ mat: SCNMaterial) -> SCNNode {
            let p = flat.map { $0 + SIMD3<Float>(0, 0, z) }
            let g = SCNGeometry(sources: [source(p, .vertex), source([SIMD3<Float>](repeating: normal, count: p.count), .normal), source(m.points)],
                                elements: [element(t)])
            g.materials = [mat]
            let n = SCNNode(geometry: g)
            n.castsShadow = true
            return n
        }
        func card(_ colour: UIColor) -> SCNMaterial {
            let c = SCNMaterial(); c.lightingModel = .lambert; c.diffuse.contents = colour; return c
        }
        let print = SCNMaterial()
        print.lightingModel = .lambert
        print.diffuse.contents = image
        let holder = SCNNode()
        holder.addChildNode(face(half, SIMD3<Float>(0, 0, 1), front, opaque(print, ownLight: 0.55)))
        holder.addChildNode(face(-half, SIMD3<Float>(0, 0, -1), back, card(kraft)))
        // the cut edge
        var p: [SIMD3<Float>] = [], n: [SIMD3<Float>] = [], t: [UInt32] = []
        for (a, b) in m.rim {
            let u = flat[Int(a)], v = flat[Int(b)], along = v - u
            let out = simd_length(along) > 1e-9 ? simd_normalize(SIMD3<Float>(-along.y, along.x, 0)) : SIMD3<Float>(0, 1, 0)
            let i = UInt32(p.count), d = SIMD3<Float>(0, 0, half)
            p += [u + d, v + d, v - d, u - d]
            n += [out, out, out, out]
            t += [i, i + 1, i + 2, i, i + 2, i + 3]
        }
        if !t.isEmpty {
            let g = SCNGeometry(sources: [source(p, .vertex), source(n, .normal)], elements: [element(t)])
            let edge = card(kraft.withAlphaComponent(1))
            edge.isDoubleSided = true
            g.materials = [edge]
            holder.addChildNode(SCNNode(geometry: g))
        }
        // the strut is glued where there's most card above it, so that it hides behind the picture
        let (x, top) = spine(m, aspect: aspect)
        let reach = top * 0.42, w: Float = 0.006
        let corners = [SIMD3<Float>(x, top, -half), SIMD3<Float>(x, 0, -half), SIMD3<Float>(x, 0, -half - reach)]
        var sp: [SIMD3<Float>] = [], sn: [SIMD3<Float>] = [], st: [UInt32] = []
        for side in [Float(-1), 1] {
            let i = UInt32(sp.count)
            sp += corners.map { $0 + SIMD3<Float>(w * side, 0, 0) }
            sn += [SIMD3<Float>](repeating: SIMD3<Float>(side, 0, 0), count: 3)
            st += side > 0 ? [i, i + 1, i + 2] : [i, i + 2, i + 1]
        }
        let i = UInt32(sp.count), slope = simd_normalize(SIMD3<Float>(0, reach, -top))
        sp += [corners[0] + SIMD3<Float>(-w, 0, 0), corners[0] + SIMD3<Float>(w, 0, 0), corners[2] + SIMD3<Float>(w, 0, 0), corners[2] + SIMD3<Float>(-w, 0, 0)]
        sn += [slope, slope, slope, slope]
        st += [i, i + 1, i + 2, i, i + 2, i + 3]
        let strut = SCNGeometry(sources: [source(sp, .vertex), source(sn, .normal)], elements: [element(st)])
        let brown = card(kraft)
        brown.isDoubleSided = true
        strut.materials = [brown]
        let s = SCNNode(geometry: strut)
        s.castsShadow = true
        holder.addChildNode(s)
        return holder
    }

    /// The upright line with the most card on it (near the middle if there's a choice), and how high up it the card
    /// still reaches: where a strut can be glued on without showing.
    static func spine(_ m: MaskMesh, aspect: Float) -> (x: Float, top: Float) {
        let bins = 24
        var area = [Float](repeating: 0, count: bins), high = [Float](repeating: 0, count: bins)
        for t in stride(from: 0, to: m.triangles.count, by: 3) {
            let a = m.points[Int(m.triangles[t])], b = m.points[Int(m.triangles[t + 1])], c = m.points[Int(m.triangles[t + 2])]
            let mid = (a + b + c) / 3, size = abs((b.x - a.x) * (c.y - a.y) - (c.x - a.x) * (b.y - a.y)) / 2
            let i = max(0, min(bins - 1, Int(mid.x * Float(bins))))
            area[i] += size
            high[i] = max(high[i], 1 - mid.y)
        }
        let best = area.indices.max { u, v in
            func worth(_ i: Int) -> Float { area[i] * (1 - 0.6 * abs((Float(i) + 0.5) / Float(bins) - 0.5)) }
            return worth(u) < worth(v)
        } ?? bins / 2
        return ((((Float(best) + 0.5) / Float(bins)) - 0.5) * aspect, max(0.2, min(0.72, high[best] * 0.8)))
    }

    /// The mesh already follows the outline; the thin see-through fringe left on it is drawn white, not blended.
    /// A photo has its own light in it, so only part of the room's is added: `ownLight` is how much it keeps.
    private static func opaque(_ m: SCNMaterial, ownLight: Float) -> SCNMaterial {
        m.shaderModifiers = [.surface: """
        #pragma body
        float3 skin = mix(float3(1.0), _surface.diffuse.rgb / max(_surface.diffuse.a, 0.001), step(0.5, _surface.diffuse.a));
        _surface.diffuse = float4(skin * \(1 - ownLight), 1.0);
        _surface.emission = float4(skin * \(ownLight * 0.85), 1.0);
        """]
        m.blendMode = .replace
        return m
    }
}
