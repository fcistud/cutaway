import Foundation
import SceneKit
import UIKit

/// Something you're thinking of buying, read from a shop's web page or a screenshot: its photo and its size.
struct Product: Codable, Hashable, Identifiable {
    var id: UUID = UUID()
    var name: String
    /// The shop's site, "ikea.com".
    var shop: String?
    /// The product page.
    var link: String?
    var price: String?
    var width: Double
    var depth: Double
    var height: Double
    var kind: ItemKind
    /// The photo's file name in the Products folder: the product lifted off its background where that worked.
    var photo: String?
    /// Its main colour, red, green and blue from 0 to 1, for the 3D stand-in.
    var colour: [Double]?
    /// A 3D model the shop offers for its AR view (.usdz), downloaded, where there was one.
    var shopModel: String?
    var added: Date = Date()

    var itemModelID: String { "product:" + id.uuidString }
}

/// Your things from shops, kept on this iPhone (Application Support/Products), shared by every room.
final class Products: ObservableObject {
    static let shared = Products()
    @Published private(set) var all: [Product] = []
    let folder: URL

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        folder = support.appendingPathComponent("Products", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let data = try? Data(contentsOf: folder.appendingPathComponent("products.json")),
           let list = try? JSONDecoder().decode([Product].self, from: data) {
            all = list.sorted { $0.added > $1.added }
        }
    }

    private func write() {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        if let data = try? enc.encode(all) { try? data.write(to: folder.appendingPathComponent("products.json"), options: .atomic) }
    }

    func save(_ p: Product) {
        if let i = all.firstIndex(where: { $0.id == p.id }) { all[i] = p } else { all.insert(p, at: 0) }
        write()
    }

    func delete(_ p: Product) {
        for f in [p.photo, p.shopModel].compactMap({ $0 }) { try? FileManager.default.removeItem(at: folder.appendingPathComponent(f)) }
        all.removeAll { $0.id == p.id }
        write()
    }

    func deleteEverything() { all.forEach(delete) }

    /// Saves a picture for a product and returns its file name.
    func store(photo: UIImage, for id: UUID) -> String? {
        let name = "\(id.uuidString).png"
        guard let png = photo.pngData() else { return nil }
        do { try png.write(to: folder.appendingPathComponent(name), options: .atomic); return name } catch { return nil }
    }

    func photo(_ p: Product) -> UIImage? {
        p.photo.flatMap { UIImage(contentsOfFile: folder.appendingPathComponent($0).path) }
    }

    static func product(for item: Item) -> Product? {
        guard let m = item.model, m.hasPrefix("product:"), let id = UUID(uuidString: String(m.dropFirst(8))) else { return nil }
        return shared.all.first { $0.id == id }
    }

    /// A planned item for a product, ready to be placed.
    static func item(for p: Product) -> Item {
        var it = Item(kind: p.kind, label: p.name, x: 0, y: 0, bottom: 0, width: p.width, depth: p.depth, height: p.height,
                      angle: 0, evidence: .estimated, planned: true)
        it.model = p.itemModelID
        return it
    }

    /// What kind of furniture a product's name says it is.
    static func guessKind(_ name: String) -> ItemKind {
        let n = name.lowercased()
        let rules: [(ItemKind, [String])] = [
            (.bed, ["bed", "mattress", "cot", "crib", "divan", "bunk"]),
            (.sofa, ["sofa", "couch", "settee", "loveseat", "futon", "chaise"]),
            (.chair, ["armchair", "chair", "stool", "recliner", "pouffe", "ottoman"]),
            (.table, ["table", "desk", "dining"]),
            (.storage, ["wardrobe", "closet", "armoire", "drawer", "dresser", "chest", "bookcase", "shelf", "shelving",
                        "cabinet", "cupboard", "sideboard", "dresser", "tv unit", "tv stand", "bench"]),
            (.tv, ["tv", "television", "oled", "qled"]),
            (.rug, ["rug", "carpet", "runner"]),
            (.fridge, ["fridge", "refrigerator", "freezer"]),
            (.washer, ["washing machine", "washer", "dryer"]),
            (.stove, ["cooker", "range", "oven", "stove"]),
            (.bathtub, ["bath", "bathtub", "tub"]),
        ]
        for (kind, words) in rules where words.contains(where: { word in
            n.range(of: "\\b\(NSRegularExpression.escapedPattern(for: word))s?\\b", options: .regularExpression) != nil
        }) { return kind }
        return .box
    }
}

/// The 3D stand-in for a product: the shop's own AR model when it offered one, otherwise the library's model for its
/// kind at exactly its size, coloured like its photo; otherwise a box with its photo on the front.
enum ProductModels {
    static func node(_ p: Product, width: Double, depth: Double, height: Double) -> SCNNode? {
        if let file = p.shopModel {
            let url = Products.shared.folder.appendingPathComponent(file)
            if let scene = try? SCNScene(url: url, options: nil) {
                let content = SCNNode()
                for c in scene.rootNode.childNodes { content.addChildNode(c) }
                let pivot = SCNNode(); pivot.addChildNode(content)
                let (lo, hi) = ModelCache.bounds(of: pivot)
                let n = hi - lo
                if n.x > 1e-4, n.y > 1e-4, n.z > 1e-4 {
                    let s = SIMD3<Float>(Float(width) / n.x, Float(height) / n.y, Float(depth) / n.z)
                    pivot.simdScale = s
                    pivot.simdPosition = -SIMD3<Float>((lo.x + hi.x) / 2, lo.y, (lo.z + hi.z) / 2) * s
                    let holder = SCNNode(); holder.addChildNode(pivot)
                    return holder
                }
            }
        }
        if let id = Library.model(for: p.kind, width: width, depth: depth, height: height), let lib = Library.item(id),
           let built = ModelCache.shared.build(lib, width: width, depth: depth, height: height) {
            if let c = p.colour, c.count == 3 { tint(built.holder, UIColor(red: c[0], green: c[1], blue: c[2], alpha: 1)) }
            return built.holder
        }
        // a box the size of the product, with its photo on the front
        let box = SCNBox(width: CGFloat(width), height: CGFloat(height), length: CGFloat(depth), chamferRadius: 0.01)
        let side = SCNMaterial(); side.lightingModel = .lambert
        side.diffuse.contents = p.colour.map { UIColor(red: $0[0], green: $0[1], blue: $0[2], alpha: 1) } ?? UIColor(white: 0.85, alpha: 1)
        let front = SCNMaterial(); front.lightingModel = .lambert
        front.diffuse.contents = Products.shared.photo(p) ?? side.diffuse.contents
        box.materials = [front, side, side, side, side, side]
        let n = SCNNode(geometry: box)
        n.position.y = Float(height / 2)
        let holder = SCNNode(); holder.addChildNode(n)
        return holder
    }

    /// Paints the model's main material (the one covering the most of it: a sofa's fabric, a bed's cover) in a colour,
    /// on copies, so the library's own model is left as it was.
    static func tint(_ node: SCNNode, _ colour: UIColor) {
        var counts: [String: Int] = [:]
        node.enumerateHierarchy { n, _ in
            guard let g = n.geometry else { return }
            for (i, e) in g.elements.enumerated() where !g.materials.isEmpty {
                let m = g.materials[min(i, g.materials.count - 1)]
                counts[m.name ?? "\(ObjectIdentifier(m))", default: 0] += e.primitiveCount
            }
        }
        guard let main = counts.max(by: { $0.value < $1.value })?.key else { return }
        node.enumerateHierarchy { n, _ in
            guard let g = n.geometry?.copy() as? SCNGeometry else { return }
            g.materials = g.materials.map { m in
                let copy = m.copy() as! SCNMaterial
                if (m.name ?? "\(ObjectIdentifier(m))") == main { copy.diffuse.contents = colour }
                return copy
            }
            n.geometry = g
        }
    }
}

/// Reads a size from the words on a product page or a screenshot: "W 200 x D 90 x H 85 cm",
/// "Overall: 33'' H x 89'' W x 38'' D", "Width: 160 cm", "160 x 200", "80 x 35 x 34 inches (L x W x H)".
/// Mirrors tools/dimension_ref.py, whose cases the tests check.
enum DimensionParser {
    struct Size: Equatable {
        var width: Double?
        var depth: Double?
        var height: Double?
        var complete: Bool { width != nil && depth != nil && height != nil }
        var footprint: Bool { width != nil && depth != nil }
        var count: Int { [width, depth, height].compactMap { $0 }.count }
    }

    /// Metres in one of a unit word.
    static func unit(_ u: String?) -> Double? {
        guard let u = u?.lowercased().trimmingCharacters(in: .whitespaces), !u.isEmpty else { return nil }
        switch u {
        case "mm", "millimetres", "millimeters": return 0.001
        case "cm", "cms", "centimetres", "centimeters": return 0.01
        case "m", "metres", "meters", "metre", "meter": return 1
        case "\"", "''", "”", "″", "in", "in.", "inch", "inches": return 0.0254
        case "'", "ft", "feet", "foot": return 0.3048
        default: return nil
        }
    }

    private static let num = #"(\d+(?:[.,]\d+)?)"#
    private static let unitPattern = #"(mm|cm|cms|m(?![a-z])|metres|meters|millimetres|millimeters|centimetres|centimeters|in\.?(?![a-z])|inch(?:es)?|"|''|”|″|ft|feet)"#
    private static let label = #"(width|depth|height|length|w|d|h|l)(?![a-wyz])"#

    static func number(_ s: String) -> Double? { Double(s.replacingOccurrences(of: ",", with: ".")) }

    private static func matches(_ pattern: String, _ t: String) -> [(NSTextCheckingResult, NSString)] {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = t as NSString
        return re.matches(in: t, range: NSRange(location: 0, length: ns.length)).map { ($0, ns) }
    }

    private static func group(_ m: NSTextCheckingResult, _ ns: NSString, _ i: Int) -> String? {
        m.range(at: i).location == NSNotFound ? nil : ns.substring(with: m.range(at: i))
    }

    static func firstUnit(_ t: String) -> Double? {
        if let (m, ns) = matches(#"(?i)\d\s*"# + unitPattern, t).first { return unit(group(m, ns, 1)) }
        if let (m, ns) = matches(#"(?i)\((mm|cm|m|in|inches)\)|\bin (mm|cm|inches)\b"#, t).first {
            return unit(group(m, ns, 1) ?? group(m, ns, 2))
        }
        return nil
    }

    /// The whole text's best guess. Labelled sizes win; then a run of three numbers; then two (a bed or a rug).
    static func parse(_ text: String) -> Size {
        let t = text.replacingOccurrences(of: "\u{00a0}", with: " ").replacingOccurrences(of: "×", with: "x")
        var s = labelled(t)
        if s.complete { return s }
        if let tr = triple(t) {
            if s.count <= 1 { return tr }                  // one labelled number is weaker than a whole run of three
            s.width = s.width ?? tr.width; s.depth = s.depth ?? tr.depth; s.height = s.height ?? tr.height
            return s
        }
        if !s.footprint, let p = pair(t) {
            s.width = s.width ?? p.width; s.depth = s.depth ?? p.depth
        }
        return s
    }

    /// "Width: 200 cm", "W200", "200 W", "33'' H", "Overall Width - Side to Side: 84''", "Length 210cm".
    static func labelled(_ t: String) -> Size {
        var s = Size()
        let run = firstUnit(t)
        func take(_ k: Character, _ v: Double) {
            switch k {
            case "w": if s.width == nil { s.width = v }
            case "d": if s.depth == nil { s.depth = v }
            case "h": if s.height == nil { s.height = v }
            case "l": if s.width == nil { s.width = v } else if s.depth == nil { s.depth = v }
            default: break
            }
        }
        let before = #"(?i)\b"# + label + #"(?:(?!\bx\b)[^0-9\n]){0,24}?"# + num + #"\s*"# + unitPattern + "?"
        let after = #"(?i)"# + num + #"\s*"# + unitPattern + #"?\s*"# + label
        for (pattern, labelFirst) in [(before, true), (after, false)] {
            for (m, ns) in matches(pattern, t) {
                let name = (labelFirst ? group(m, ns, 1) : group(m, ns, 3))?.lowercased() ?? ""
                guard let first = name.first, let v = (labelFirst ? group(m, ns, 2) : group(m, ns, 1)).flatMap(number),
                      let k = unit(labelFirst ? group(m, ns, 3) : group(m, ns, 2)) ?? run else { continue }
                let metres = v * k
                guard metres > 0.02 && metres < 8 else { continue }
                take(first, metres)
            }
            if s.complete { break }
        }
        return s
    }

    private static func order(near text: String) -> [Character]? {
        let t = text.uppercased().replacingOccurrences(of: " ", with: "")
        guard let r = t.range(of: #"[LWDH]X[LWDH]X[LWDH]"#, options: .regularExpression) else { return nil }
        return t[r].filter { $0 != "X" }
    }

    /// "200 x 90 x 85 cm" or "80 x 35 x 34 inches (L x W x H)": width, depth, height unless the text says the order.
    static func triple(_ t: String) -> Size? {
        let pattern = #"(?i)"# + num + #"\s*"# + unitPattern + #"?\s*x\s*"# + num + #"\s*"# + unitPattern + #"?\s*x\s*"# + num + #"\s*"# + unitPattern + "?"
        for (m, ns) in matches(pattern, t) {
            guard let a = group(m, ns, 1).flatMap(number), let b = group(m, ns, 3).flatMap(number),
                  let c = group(m, ns, 5).flatMap(number) else { continue }
            let end = m.range.location + m.range.length
            let tail = ns.substring(with: NSRange(location: end, length: min(40, ns.length - end)))
            let headStart = max(0, m.range.location - 40)
            let head = ns.substring(with: NSRange(location: headStart, length: m.range.location - headStart))
            guard let k = unit(group(m, ns, 6)) ?? unit(group(m, ns, 4)) ?? unit(group(m, ns, 2)) ?? firstUnit(tail) ?? firstUnit(t) else { continue }
            let v = [a * k, b * k, c * k]
            guard v.allSatisfy({ $0 > 0.02 && $0 < 8 }) else { continue }
            if let o = order(near: tail) ?? order(near: head) {
                var s = Size()
                for (i, key) in o.enumerated() {
                    switch key {
                    case "W": if o.contains("L") { s.depth = v[i] } else { s.width = v[i] }
                    case "L": s.width = v[i]
                    case "D": s.depth = v[i]
                    case "H": s.height = v[i]
                    default: break
                    }
                }
                if s.complete { return s }
            }
            return Size(width: v[0], depth: v[1], height: v[2])
        }
        return nil
    }

    /// "160 x 200 cm" or "5 x 8 ft": a footprint, for a bed or a rug.
    static func pair(_ t: String) -> Size? {
        let pattern = #"(?i)"# + num + #"\s*"# + unitPattern + #"?\s*x\s*"# + num + #"\s*"# + unitPattern + "?"
        for (m, ns) in matches(pattern, t) {
            guard let a = group(m, ns, 1).flatMap(number), let b = group(m, ns, 3).flatMap(number) else { continue }
            let end = m.range.location + m.range.length
            let tail = ns.substring(with: NSRange(location: end, length: min(20, ns.length - end)))
            guard let k = unit(group(m, ns, 4)) ?? unit(group(m, ns, 2)) ?? firstUnit(tail) ?? (a >= 50 && b >= 50 ? 0.01 : nil) else { continue }
            let x = a * k, y = b * k
            guard x > 0.2 && y > 0.2 && x < 8 && y < 8 else { continue }
            return Size(width: x, depth: y, height: nil)
        }
        return nil
    }
}
