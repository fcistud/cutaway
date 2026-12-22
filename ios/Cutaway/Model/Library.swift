import Foundation

/// The free 3D library bundled with the app (Resources/Library/library.json, built by tools/library/build_library.py).
/// Every model is CC0, from Quaternius's packs.
struct LibraryItem: Codable, Hashable, Identifiable {
    enum Fit: String, Codable { case stretch, uniform }

    var id: String
    var name: String
    var category: String
    /// Width, depth and height in metres. For `uniform` models only the height counts, or the depth (length) for fish.
    var size: [Double]
    var kind: String
    var fit: Fit
    var pack: String
    var file: String
    /// Height above the floor it floats at (fish), in metres.
    var floats: Double?
    /// Hangs from the ceiling (a chandelier).
    var hangs: Bool?
    /// Degrees to turn the model about the vertical before sizing it, so its long side is its width.
    var yaw: Double?
    /// What its "act" animation is called on the button: Roar, Dance, Eat.
    var act: String?
    /// Walking and running speed in metres a second, at the default size.
    var speeds: [Double]?
    /// Animation names in the .glb for stand, walk, run, act, jump and wave.
    var anims: [String: String]?
    /// The model's own width, depth and height (any unit): its proportions, before it has loaded.
    var shape: [Double]?
    /// The real animal's height in metres (length for sea life): dinosaurs come room-sized, spiders come giant.
    var real: Double?
    /// The sound it makes (tools/sounds), and the sound of its feet.
    var voice: String?
    var feet: String?
    /// When its feet land in one walk or run, as parts of the whole cycle.
    var steps: [String: [Double]]?
    /// What it does when tapped if it has no animation for that: hop, spin, flip, grow.
    var trick: String?
    /// Its "act" is a dance it can keep up.
    var dances: Bool?
    /// Something true about the real one.
    var fact: String?
    /// Other words people might look for it by.
    var tags: [String]?

    var width: Double { size.count > 0 ? size[0] : 0 }
    var depth: Double { size.count > 1 ? size[1] : 0 }
    var height: Double { size.count > 2 ? size[2] : 0 }
    var animated: Bool { !(anims ?? [:]).isEmpty }
    /// How long it is for each metre of height (its length for fish): a T. rex is about twice as long as it is tall.
    var lengthPerHeight: Float {
        guard let s = shape, s.count == 3, s[2] > 0, s[1] > 0 else { return 1 }
        return height > 0 ? Float(s[1] / s[2]) : 1
    }
    var itemKind: ItemKind { ItemKind(rawValue: kind) ?? .box }
    var isCreature: Bool { animated }
    var url: URL? { Library.folder?.appendingPathComponent(file) }
}

struct LibraryCategory: Codable, Hashable, Identifiable {
    var id: String
    var name: String
}

struct LibraryPack: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    var by: String
    var url: String
}

enum Library {
    private struct File: Codable {
        var version: Int
        var packs: [LibraryPack]
        var categories: [LibraryCategory]
        var items: [LibraryItem]
    }

    static let folder: URL? = Bundle.main.url(forResource: "Library", withExtension: nil)

    private static let file: File = {
        guard let url = folder?.appendingPathComponent("library.json"),
              let data = try? Data(contentsOf: url),
              let f = try? JSONDecoder().decode(File.self, from: data) else {
            return File(version: 0, packs: [], categories: [], items: [])
        }
        return f
    }()

    static var items: [LibraryItem] { file.items }
    static var categories: [LibraryCategory] { file.categories }
    static var packs: [LibraryPack] { file.packs }
    private static let byID: [String: LibraryItem] = Dictionary(file.items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })

    static func item(_ id: String?) -> LibraryItem? { id.flatMap { byID[$0] } }
    static func items(in category: String) -> [LibraryItem] { file.items.filter { $0.category == category } }

    /// The categories for things to put in a video: creatures first.
    static let funFirst = ["dinosaurs", "animals", "bugs", "sea", "robots", "space", "characters", "holiday"]

    /// Everything that matches what someone typed: by name, by another word for it, or by category.
    static func search(_ text: String) -> [LibraryItem] {
        let q = text.trimmingCharacters(in: .whitespaces).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
        guard !q.isEmpty else { return [] }
        func has(_ s: String) -> Bool { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current).contains(q) }
        return items.filter { lib in
            has(lib.name) || (lib.tags ?? []).contains(where: has) || has(categories.first { $0.id == lib.category }?.name ?? "")
        }
    }

    /// A model that suits furniture of this kind and size, for scanned furniture and sizes from "Will it fit?".
    static func model(for kind: ItemKind, width w: Double, depth d: Double, height h: Double) -> String? {
        switch kind {
        case .bed: return h > 1.3 ? "bed-bunk" : (min(w, d) < 1.15 ? "bed-single" : "bed-double")
        case .sofa: return max(w, d) > 2.4 && min(w, d) > 1.3 ? "sofa-corner" : (max(w, d) < 1.8 ? "sofa-two" : "sofa-three")
        case .chair: return max(w, d) > 0.7 ? "armchair" : (h > 1.0 ? "chair-office" : "chair-dining")
        case .table:
            if h < 0.5 { return "table-side" }
            if abs(w - d) < 0.12 { return "table-round" }
            return h < 0.8 && min(w, d) < 0.75 ? "desk" : "table-dining"
        case .storage:
            if h > 1.6 { return min(w, d) < 0.4 ? "bookcase" : "wardrobe" }
            if h < 0.62 { return max(w, d) > 1.0 ? "tv-unit" : "bedside" }
            return max(w, d) > 1.2 ? "sideboard" : "drawers"
        case .fridge: return "fridge"
        case .stove, .oven: return max(w, d) > 0.8 ? "range" : "cooker"
        case .sink: return h > 0.7 && max(w, d) < 0.65 && min(w, d) < 0.5 ? "basin" : "sink-unit"
        case .washer: return "washer"
        case .toilet: return "toilet"
        case .bathtub: return "bath"
        case .dishwasher: return "kitchen-unit"
        case .fireplace: return "fireplace"
        case .rug: return abs(w - d) < 0.05 ? "rug-square" : "rug"
        case .tv, .stairs, .box: return nil
        }
    }
}

extension Item {
    /// The library model drawn for this item: the one chosen for it, or one that suits its kind and size.
    var libraryModel: LibraryItem? {
        if let m = model, let it = Library.item(m) { return it }
        if model?.hasPrefix("product:") == true { return nil }
        return Library.item(Library.model(for: kind, width: width, depth: depth, height: height))
    }

    /// A new thing from the library, at its default size, ready to be placed.
    static func from(_ lib: LibraryItem) -> Item {
        var w = lib.width, d = lib.depth, h = lib.height
        if lib.fit == .uniform {
            // the real width and depth come from the model's shape; until it's loaded, a sensible footprint
            let shape = ModelShapes.ratio(lib.id) ?? lib.shape.flatMap { $0.count == 3 && $0[2] > 0 ? SIMD3<Double>($0[0], $0[1], $0[2]) : nil } ?? SIMD3<Double>(0.6, 0.6, 1)
            if h > 0 { w = h * shape.x / shape.z; d = h * shape.y / shape.z }
            else if d > 0 { h = d * shape.z / shape.y; w = d * shape.x / shape.y }
        }
        var it = Item(kind: lib.itemKind, label: lib.name, x: 0, y: 0, bottom: lib.floats ?? 0,
                      width: w, depth: d, height: h, angle: 0, evidence: .estimated, planned: true)
        it.model = lib.id
        return it
    }
}

/// Width : depth : height of every library model as drawn, so a creature's footprint is right before its model
/// has loaded. Filled by ModelCache as models load, and kept between launches.
enum ModelShapes {
    private static let key = "modelShapes.v1"
    private static let lock = NSLock()
    private static var cache: [String: [Double]] = UserDefaults.standard.dictionary(forKey: key) as? [String: [Double]] ?? [:]

    static func ratio(_ id: String) -> SIMD3<Double>? {
        lock.lock(); defer { lock.unlock() }
        guard let r = cache[id], r.count == 3, r[2] > 0 else { return nil }
        return SIMD3<Double>(r[0], r[1], r[2])
    }

    static func remember(_ id: String, _ size: SIMD3<Double>) {
        lock.lock(); defer { lock.unlock() }
        guard cache[id] == nil, size.z > 0 else { return }
        cache[id] = [size.x, size.y, size.z]
        UserDefaults.standard.set(cache, forKey: key)
    }
}

extension LibraryItem {
    /// Something true about it, with the sizes in it the way you read them.
    func fact(in units: UnitSystem) -> String? { fact.map { FactSizes.write($0, units) } }
}

/// Facts keep their sizes in braces, "{8 to 9 m} long", so that they can be shown in feet as well.
enum FactSizes {
    static func write(_ s: String, _ units: UnitSystem) -> String {
        var out = "", rest = Substring(s)
        while let a = rest.firstIndex(of: "{"), let b = rest[a...].firstIndex(of: "}") {
            out += rest[..<a]
            out += size(String(rest[rest.index(after: a)..<b]), units)
            rest = rest[rest.index(after: b)...]
        }
        return out + rest
    }

    static func size(_ s: String, _ units: UnitSystem) -> String {
        var parts = s.split(separator: " ").map(String.init)
        guard units == .imperial, let unit = parts.popLast() else { return s }
        let to: (each: Double, name: String)
        switch unit {
        case "km": to = (0.6214, "miles")
        case "m": to = (3.2808, "ft")
        case "cm": to = (0.3937, "in")
        case "mm": to = (0.03937, "in")
        default: return s
        }
        let words = parts.map { p -> String in
            guard let v = Double(p) else { return p }
            let x = v * to.each
            // whole feet and miles, half inches, and tenths for the very small
            let r = to.name != "in" ? x.rounded() : (x < 1 ? (x * 10).rounded() / 10 : (x * 2).rounded() / 2)
            return r == r.rounded() ? String(Int(r)) : String(r)
        }
        return (words + [to.name]).joined(separator: " ")
    }
}
