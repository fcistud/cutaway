import SceneKit
import UIKit

/// A real size taped out on the floor, the way people mark out a sofa with masking tape before they buy it.
struct TapedSize: Hashable {
    /// What it's called: "King (UK)", or the product's name.
    var label: String
    /// The size category it came from ("beds"), or a kind of furniture, for the model.
    var category: String
    var width: Double
    var depth: Double
    var height: Double
    /// The furniture itself inside the tape, or just the tape.
    var shown = true
    /// Smaller and bigger sizes marked round it, for comparing: name and width × depth.
    var others: [Other] = []

    struct Other: Hashable {
        var label: String
        var width: Double
        var depth: Double
    }

    /// "tape:1.6x2.1x1:beds:1:King (UK)|Double (UK)~1.45~2"
    var model: String {
        let n = { (v: Double) in String(format: "%.3f", v) }
        let rest = others.map { "|" + TapedSize.clean($0.label) + "~" + n($0.width) + "~" + n($0.depth) }.joined()
        return "tape:\(n(width))x\(n(depth))x\(n(height)):\(category):\(shown ? 1 : 0):\(TapedSize.clean(label))\(rest)"
    }

    private static func clean(_ s: String) -> String { s.filter { !"|~".contains($0) } }

    init(label: String, category: String, width: Double, depth: Double, height: Double, shown: Bool = true, others: [Other] = []) {
        self.label = label; self.category = category
        self.width = width; self.depth = depth; self.height = max(0.01, height)
        self.shown = shown; self.others = others
    }

    init?(model: String) {
        let parts = model.split(separator: ":", maxSplits: 4, omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 5, parts[0] == "tape" else { return nil }
        let size = parts[1].split(separator: "x").compactMap { Double($0) }
        guard size.count == 3, size[0] > 0, size[1] > 0, size[2] > 0 else { return nil }
        let names = parts[4].split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        var others: [Other] = []
        for o in names.dropFirst() {
            let f = o.split(separator: "~").map(String.init)
            if f.count == 3, let w = Double(f[1]), let d = Double(f[2]) { others.append(Other(label: f[0], width: w, depth: d)) }
        }
        self.init(label: names.first ?? "", category: parts[2], width: size[0], depth: size[1], height: size[2], shown: parts[3] == "1", others: others)
    }

    init(_ o: SizeOption, in c: SizeCategory, shown: Bool = true, comparing all: [SizeOption] = []) {
        self.init(label: o.label, category: c.id, width: o.w, depth: o.d, height: o.h, shown: shown,
                  others: all.filter { $0.id != o.id }.map { Other(label: $0.name, width: $0.w, depth: $0.d) })
    }

    init(_ p: Product, shown: Bool = true) {
        self.init(label: p.name, category: "product-" + p.id.uuidString, width: p.width, depth: p.depth, height: p.height, shown: shown)
    }

    /// The furniture drawn inside: built at its real size.
    func furniture() -> SCNNode? {
        if category.hasPrefix("product-"), let p = Products.shared.all.first(where: { "product-" + $0.id.uuidString == category }) {
            return ProductModels.node(p, width: width, depth: depth, height: height)
        }
        if category == "tvs" { return ShapeModels.tv(width: width, depth: depth, height: height) }
        let c = Sizes.category(category)
        var id: String?
        if let c = c {
            if let o = c.options.first(where: { $0.label == label }) { id = Sizes.model(for: o, in: c) }
            else { id = c.model ?? Library.model(for: c.kind, width: width, depth: depth, height: height) }
        } else if let kind = ItemKind(rawValue: category) {
            id = Library.model(for: kind, width: width, depth: depth, height: height)
        }
        guard let lib = Library.item(id) else { return nil }
        return ModelCache.shared.build(lib, width: width, depth: depth, height: height)?.holder
    }
}

/// Yellow tape on the floor, its lengths written along it, and a light frame up to its height.
enum TapeModels {
    static func node(_ t: TapedSize) -> SCNNode {
        let units = UnitSystem(rawValue: UserDefaults.standard.string(forKey: "units") ?? "") ?? .localDefault
        let holder = SCNNode()
        let w = Float(t.width), d = Float(t.depth), h = Float(t.height)
        // sizes to compare share its back edge, as beds share the wall their heads go against
        for (i, o) in t.others.enumerated() {
            let ow = Float(o.width), od = Float(o.depth)
            let ring = outline(ow, od, tape: 0.018, colour: UIColor(white: 1, alpha: 0.9), ticks: false)
            ring.simdPosition = SIMD3<Float>(0, 0.002 + 0.0006 * Float(i), (od - d) / 2)
            holder.addChildNode(ring)
            if let tag = plate(o.label, height: 0.055, fill: .white) {
                tag.simdPosition = SIMD3<Float>((i % 2 == 0 ? -1 : 1) * (ow / 2 - 0.16), 0.006 + 0.0006 * Float(i), (od - d) / 2 + od / 2 - 0.045)
                holder.addChildNode(tag)
            }
        }
        holder.addChildNode(outline(w, d, tape: 0.045, colour: Theme.uiTape, ticks: true))
        if let front = plate(Fmt.length(t.width, units), height: 0.11) {
            front.simdPosition = SIMD3<Float>(0, 0.008, d / 2 + 0.12)
            holder.addChildNode(front)
        }
        if let side = plate(Fmt.length(t.depth, units), height: 0.11) {
            side.simdPosition = SIMD3<Float>(w / 2 + 0.12, 0.008, 0)
            side.simdOrientation = simd_quatf(angle: .pi / 2, axis: SIMD3<Float>(0, 1, 0)) * side.simdOrientation
            holder.addChildNode(side)
        }
        if t.shown, let f = t.furniture() {
            holder.addChildNode(f)
        } else if h > 0.05 {
            // no furniture drawn: a thin frame shows how high it comes
            let line = SCNMaterial(); line.lightingModel = .constant; line.diffuse.contents = Theme.uiTape
            func bar(_ x: CGFloat, _ y: CGFloat, _ z: CGFloat, _ at: SIMD3<Float>) {
                let b = SCNBox(width: x, height: y, length: z, chamferRadius: 0); b.materials = [line]
                let n = SCNNode(geometry: b); n.simdPosition = at; n.castsShadow = false; holder.addChildNode(n)
            }
            let k: CGFloat = 0.008
            for sx in [-w / 2, w / 2] {
                for sz in [-d / 2, d / 2] { bar(k, CGFloat(h), k, SIMD3<Float>(sx, h / 2, sz)) }
                bar(k, k, CGFloat(d), SIMD3<Float>(sx, h, 0))
            }
            for sz in [-d / 2, d / 2] { bar(CGFloat(w), k, k, SIMD3<Float>(0, h, sz)) }
        }
        return holder
    }

    /// A rectangle of tape lying on the floor, its outside edge exactly w × d.
    static func outline(_ w: Float, _ d: Float, tape: Float, colour: UIColor, ticks: Bool) -> SCNNode {
        let n = SCNNode()
        func strip(_ length: Float, _ at: SIMD3<Float>, _ turn: Float) {
            let p = SCNPlane(width: CGFloat(length), height: CGFloat(tape))
            let m = SCNMaterial()
            m.lightingModel = .constant
            m.diffuse.contents = ticks ? tapeImage : colour
            if ticks {
                m.diffuse.wrapS = .repeat
                m.diffuse.contentsTransform = SCNMatrix4MakeScale(length / 0.1, 1, 1)
            }
            m.isDoubleSided = true
            p.materials = [m]
            let s = SCNNode(geometry: p)
            s.castsShadow = false
            s.simdPosition = at
            s.simdOrientation = StageScene.flat(yaw: turn)
            n.addChildNode(s)
        }
        let y: Float = 0.004, e = tape / 2
        strip(w, SIMD3<Float>(0, y, d / 2 - e), 0)
        strip(w, SIMD3<Float>(0, y, -d / 2 + e), .pi)
        strip(d, SIMD3<Float>(w / 2 - e, y + 0.0005, 0), .pi / 2)
        strip(d, SIMD3<Float>(-w / 2 + e, y + 0.0005, 0), -.pi / 2)
        return n
    }

    /// Ten centimetres of measuring tape.
    private static let tapeImage: UIImage = {
        let size = CGSize(width: 200, height: 90)
        let f = UIGraphicsImageRendererFormat(); f.scale = 1
        return UIGraphicsImageRenderer(size: size, format: f).image { ctx in
            Theme.uiTape.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            Theme.uiInk.setFill()
            for i in 0..<10 {
                let h: CGFloat = i == 0 ? 52 : (i == 5 ? 38 : 24)
                ctx.fill(CGRect(x: CGFloat(i) * 20, y: 0, width: 4, height: h))
            }
        }
    }()

    /// A label lying flat, readable from in front.
    static func plate(_ text: String, height: Float, fill: UIColor = Theme.uiTape) -> SCNNode? {
        guard !text.isEmpty else { return nil }
        let font = UIFont(name: "BarlowCondensed-Bold", size: 84) ?? .boldSystemFont(ofSize: 76)
        let words = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: Theme.uiInk])
        let size = words.size()
        let box = CGSize(width: ceil(size.width) + 44, height: 112)
        let f = UIGraphicsImageRendererFormat(); f.scale = 1
        let image = UIGraphicsImageRenderer(size: box, format: f).image { ctx in
            fill.setFill()
            ctx.fill(CGRect(origin: .zero, size: box))
            Theme.uiInk.setStroke()
            ctx.cgContext.setLineWidth(5)
            ctx.cgContext.stroke(CGRect(origin: .zero, size: box).insetBy(dx: 2.5, dy: 2.5))
            words.draw(at: CGPoint(x: 22, y: (box.height - size.height) / 2))
        }
        let p = SCNPlane(width: CGFloat(height) * box.width / box.height, height: CGFloat(height))
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = image
        m.isDoubleSided = true
        p.materials = [m]
        let n = SCNNode(geometry: p)
        n.castsShadow = false
        n.simdOrientation = StageScene.flat(yaw: 0)
        return n
    }
}
