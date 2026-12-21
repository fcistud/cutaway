import Foundation

/// Where a standard size is sold. Shown first: the one that matches the phone's region.
enum SizeRegion: String, Codable, CaseIterable, Identifiable {
    case uk, eu, us, au
    var id: String { rawValue }
    var title: String {
        switch self {
        case .uk: return "UK"
        case .eu: return "Europe"
        case .us: return "US"
        case .au: return "Australia"
        }
    }

    static var local: SizeRegion {
        switch Locale.current.region?.identifier ?? "GB" {
        case "GB", "IE", "IM", "JE", "GG": return .uk
        case "US", "CA", "PR", "MX": return .us
        case "AU", "NZ": return .au
        default: return .eu
        }
    }
}

/// One standard size: "King, 150 × 200 cm". Width × depth × height in metres, as the item is drawn.
struct SizeOption: Identifiable, Hashable {
    var id: String { category + ":" + name + ":" + regions.map(\.rawValue).joined() }
    var category: String
    var name: String
    var regions: Set<SizeRegion>
    var w: Double
    var d: Double
    var h: Double
    /// The size as the shop writes it, when that isn't the drawn size (a mattress inside its bed frame, a TV's diagonal).
    var nominal: String? = nil
    /// A kind of its own, where it differs from its category's (a washing machine among the fridges).
    var kind: ItemKind? = nil

    /// The name to keep on the item: "King (UK)".
    var label: String { regions.count == 1 ? "\(name) (\(regions.first!.title))" : name }
}

/// A kind of thing with many standard sizes, for "Will it fit?".
struct SizeCategory: Identifiable, Hashable {
    var id: String
    var name: String
    var symbol: String
    var kind: ItemKind
    /// The library model drawn for it.
    var model: String?
    /// What to say about the sizes: what they include.
    var note: String
    var options: [SizeOption]

    func options(for region: SizeRegion) -> [SizeOption] { options.filter { $0.regions.contains(region) } }
    var hasRegions: Bool { Set(options.flatMap(\.regions)).count > 1 && options.contains { $0.regions.count < SizeRegion.allCases.count } }
}

enum Sizes {
    private static let all = Set(SizeRegion.allCases)
    private static let cm = 0.01, inch = 0.0254, ft = 0.3048

    /// A bed frame is drawn this much wider and longer than its mattress.
    static let bedFrame = 0.10

    static func bed(_ name: String, _ regions: Set<SizeRegion>, _ mw: Double, _ ml: Double, unit: Double = 0.01) -> SizeOption {
        let w = mw * unit, l = ml * unit
        let shown = unit == inch ? "\(Int(mw)) × \(Int(ml)) in mattress" : "\(Int(mw)) × \(Int(ml)) cm mattress"
        return SizeOption(category: "beds", name: name, regions: regions, w: w + bedFrame, d: l + bedFrame, h: 1.0, nominal: shown)
    }

    static func tv(_ inches: Int) -> SizeOption {
        let diag = Double(inches) * inch
        let w = diag * 0.8716 + 0.02, screen = diag * 0.4903 + 0.02
        return SizeOption(category: "tvs", name: "\(inches)-inch TV", regions: all, w: w, d: 0.25, h: screen + 0.08,
                          nominal: "\(inches)\" screen, on its stand")
    }

    static func o(_ c: String, _ name: String, _ w: Double, _ d: Double, _ h: Double, _ regions: Set<SizeRegion>? = nil,
                  nominal: String? = nil, kind: ItemKind? = nil) -> SizeOption {
        SizeOption(category: c, name: name, regions: regions ?? all, w: w, d: d, h: h, nominal: nominal, kind: kind)
    }

    static func tree(_ feet: Int) -> SizeOption {
        let h = Double(feet) * ft
        return SizeOption(category: "trees", name: "\(feet) ft tree", regions: all, w: h * 0.58, d: h * 0.58, h: h,
                          nominal: String(format: "%.1f m tall", h))
    }

    static let categories: [SizeCategory] = [
        SizeCategory(id: "beds", name: "Beds", symbol: "bed.double", kind: .bed, model: nil,
                     note: "Mattress sizes. The drawing adds \(Int(bedFrame * 100)) cm each way for the frame.",
                     options: [
                        bed("Small single", [.uk], 75, 190), bed("Single", [.uk], 90, 190), bed("Small double", [.uk], 120, 190),
                        bed("Double", [.uk], 135, 190), bed("King", [.uk], 150, 200), bed("Super king", [.uk], 180, 200),
                        bed("Emperor", [.uk], 200, 215),
                        bed("Single", [.eu], 90, 200), bed("Wide single", [.eu], 120, 200), bed("Double", [.eu], 140, 200),
                        bed("Queen", [.eu], 160, 200), bed("King", [.eu], 180, 200), bed("Super king", [.eu], 200, 200),
                        bed("Twin", [.us], 38, 75, unit: inch), bed("Twin XL", [.us], 38, 80, unit: inch),
                        bed("Full", [.us], 54, 75, unit: inch), bed("Queen", [.us], 60, 80, unit: inch),
                        bed("King", [.us], 76, 80, unit: inch), bed("California king", [.us], 72, 84, unit: inch),
                        bed("Single", [.au], 92, 187), bed("King single", [.au], 107, 203), bed("Double", [.au], 138, 187),
                        bed("Queen", [.au], 153, 203), bed("King", [.au], 183, 203), bed("Super king", [.au], 203, 203),
                     ]),
        SizeCategory(id: "kids", name: "Cots and kids' beds", symbol: "figure.and.child.holdinghands", kind: .bed, model: nil,
                     note: "Outside sizes of the cot or bed.",
                     options: [
                        o("kids", "Cot", 0.66, 1.26, 0.95, [.uk, .eu, .au], nominal: "60 × 120 cm mattress"),
                        o("kids", "Crib", 0.76, 1.37, 0.95, [.us], nominal: "28 × 52 in mattress"),
                        o("kids", "Cot bed", 0.77, 1.46, 0.95, [.uk, .eu, .au], nominal: "70 × 140 cm mattress"),
                        o("kids", "Toddler bed", 0.77, 1.46, 0.6, nominal: "70 × 140 cm mattress"),
                        o("kids", "Bunk bed", 1.0, 2.0, 1.6, nominal: "90 × 190 cm mattresses"),
                        o("kids", "Cabin bed", 1.0, 2.0, 1.2),
                        o("kids", "Changing table", 0.8, 0.5, 0.95, kind: .storage),
                     ]),
        SizeCategory(id: "sofas", name: "Sofas and chairs", symbol: "sofa", kind: .sofa, model: nil, note: "Typical outside sizes.",
                     options: [
                        o("sofas", "Armchair", 0.85, 0.85, 0.9), o("sofas", "Accent chair", 0.7, 0.75, 0.85),
                        o("sofas", "Recliner, open", 0.9, 1.6, 1.0), o("sofas", "Two-seat sofa", 1.6, 0.9, 0.85),
                        o("sofas", "Two-and-a-half-seat", 1.85, 0.92, 0.85), o("sofas", "Three-seat sofa", 2.1, 0.95, 0.85),
                        o("sofas", "Four-seat sofa", 2.45, 0.98, 0.85), o("sofas", "Sofa bed, closed", 2.0, 0.95, 0.85),
                        o("sofas", "Sofa bed, open", 2.0, 2.15, 0.85), o("sofas", "Chaise sofa", 2.3, 1.6, 0.85),
                        o("sofas", "Corner sofa", 2.5, 1.8, 0.85), o("sofas", "Large corner sofa", 2.85, 2.1, 0.85),
                     ]),
        SizeCategory(id: "wardrobes", name: "Wardrobes", symbol: "cabinet", kind: .storage, model: "wardrobe",
                     note: "Hinged doors need their own width free in front to open.",
                     options: [
                        o("wardrobes", "One-door wardrobe", 0.5, 0.58, 2.0), o("wardrobes", "Two-door wardrobe", 1.0, 0.58, 2.0),
                        o("wardrobes", "Three-door wardrobe", 1.5, 0.58, 2.0), o("wardrobes", "Four-door wardrobe", 2.0, 0.58, 2.0),
                        o("wardrobes", "Tall wardrobe", 1.0, 0.58, 2.36), o("wardrobes", "Sliding-door wardrobe", 1.5, 0.66, 2.3),
                        o("wardrobes", "Clothes rail", 1.2, 0.5, 1.6),
                     ]),
        SizeCategory(id: "drawers", name: "Drawers and cupboards", symbol: "archivebox", kind: .storage, model: nil,
                     note: "Drawers need about 50 cm free in front to open.",
                     options: [
                        o("drawers", "Bedside table", 0.45, 0.4, 0.55), o("drawers", "Three drawers", 0.8, 0.48, 0.8),
                        o("drawers", "Tall drawers", 0.8, 0.48, 1.2), o("drawers", "Wide drawers", 1.6, 0.48, 0.78),
                        o("drawers", "Sideboard", 1.6, 0.45, 0.8), o("drawers", "TV unit", 1.6, 0.4, 0.5),
                        o("drawers", "Shoe cabinet", 0.8, 0.3, 1.0),
                     ]),
        SizeCategory(id: "shelves", name: "Bookcases and shelves", symbol: "books.vertical", kind: .storage, model: "bookcase",
                     note: "Typical sizes of popular flat-pack ranges.",
                     options: [
                        o("shelves", "Narrow bookcase", 0.4, 0.28, 2.02), o("shelves", "Bookcase", 0.8, 0.28, 2.02),
                        o("shelves", "Low bookcase", 0.8, 0.28, 1.06), o("shelves", "Two bookcases side by side", 1.6, 0.28, 2.02),
                        o("shelves", "Cube shelf, 4 by 4", 1.47, 0.39, 1.47), o("shelves", "Cube shelf, 2 by 4", 0.77, 0.39, 1.47),
                        o("shelves", "Cube shelf, 2 by 2", 0.77, 0.39, 0.77),
                     ]),
        SizeCategory(id: "desks", name: "Desks", symbol: "desktopcomputer", kind: .table, model: "desk",
                     note: "Leave about 90 cm behind a desk for its chair.",
                     options: [
                        o("desks", "Small desk", 1.0, 0.5, 0.75), o("desks", "Desk", 1.2, 0.6, 0.75),
                        o("desks", "Large desk", 1.4, 0.7, 0.75), o("desks", "Big desk", 1.6, 0.8, 0.75),
                        o("desks", "Standing desk", 1.4, 0.7, 1.25, nominal: "raised all the way"), o("desks", "Gaming desk", 1.4, 0.65, 0.75),
                     ]),
        SizeCategory(id: "dining", name: "Dining tables", symbol: "fork.knife", kind: .table, model: "table-dining",
                     note: "Chairs need about 75 cm behind the table to pull out.",
                     options: [
                        o("dining", "Table for 2", 0.7, 0.7, 0.75), o("dining", "Table for 4", 1.2, 0.8, 0.75),
                        o("dining", "Table for 6", 1.6, 0.9, 0.75), o("dining", "Table for 8", 2.2, 1.0, 0.75),
                        o("dining", "Table for 10", 2.8, 1.0, 0.75), o("dining", "Round, for 4", 1.0, 1.0, 0.75),
                        o("dining", "Round, for 6", 1.2, 1.2, 0.75), o("dining", "Round, for 8", 1.5, 1.5, 0.75),
                     ]),
        SizeCategory(id: "coffee", name: "Coffee tables", symbol: "cup.and.saucer", kind: .table, model: "table-round",
                     note: "Leave 40 to 50 cm between the sofa and the table.",
                     options: [
                        o("coffee", "Small coffee table", 0.9, 0.5, 0.42), o("coffee", "Coffee table", 1.1, 0.6, 0.42),
                        o("coffee", "Large coffee table", 1.3, 0.7, 0.42), o("coffee", "Round coffee table", 0.8, 0.8, 0.42),
                        o("coffee", "Side table", 0.5, 0.5, 0.55),
                     ]),
        SizeCategory(id: "tvs", name: "TVs", symbol: "tv", kind: .tv, model: nil,
                     note: "16:9 screens on their stands. A good distance to sit is about 1.2 to 1.6 times the diagonal.",
                     options: [32, 40, 43, 50, 55, 65, 75, 77, 83, 85, 98].map(tv)),
        SizeCategory(id: "rugs", name: "Rugs", symbol: "square.dashed", kind: .rug, model: nil,
                     note: "Rugs go under furniture, so they only need the floor.",
                     options: [
                        o("rugs", "60 × 90 cm", 0.6, 0.9, 0.01, [.uk, .eu, .au]), o("rugs", "80 × 150 cm", 0.8, 1.5, 0.01, [.uk, .eu, .au]),
                        o("rugs", "120 × 170 cm", 1.2, 1.7, 0.01, [.uk, .eu, .au]), o("rugs", "160 × 230 cm", 1.6, 2.3, 0.01, [.uk, .eu, .au]),
                        o("rugs", "200 × 290 cm", 2.0, 2.9, 0.01, [.uk, .eu, .au]), o("rugs", "240 × 340 cm", 2.4, 3.4, 0.01, [.uk, .eu, .au]),
                        o("rugs", "Runner, 70 × 240 cm", 0.7, 2.4, 0.01, [.uk, .eu, .au]),
                        o("rugs", "Round, 160 cm", 1.6, 1.6, 0.01, [.uk, .eu, .au]), o("rugs", "Round, 200 cm", 2.0, 2.0, 0.01, [.uk, .eu, .au]),
                        o("rugs", "3 × 5 ft", 3 * ft, 5 * ft, 0.01, [.us]), o("rugs", "4 × 6 ft", 4 * ft, 6 * ft, 0.01, [.us]),
                        o("rugs", "5 × 8 ft", 5 * ft, 8 * ft, 0.01, [.us]), o("rugs", "6 × 9 ft", 6 * ft, 9 * ft, 0.01, [.us]),
                        o("rugs", "8 × 10 ft", 8 * ft, 10 * ft, 0.01, [.us]), o("rugs", "9 × 12 ft", 9 * ft, 12 * ft, 0.01, [.us]),
                        o("rugs", "Round, 6 ft", 6 * ft, 6 * ft, 0.01, [.us]), o("rugs", "Runner, 2.5 × 8 ft", 2.5 * ft, 8 * ft, 0.01, [.us]),
                     ]),
        SizeCategory(id: "kitchen", name: "Kitchen and laundry", symbol: "refrigerator", kind: .fridge, model: nil,
                     note: "Doors need about their own width free in front to open.",
                     options: [
                        o("kitchen", "Fridge freezer", 0.6, 0.65, 1.8), o("kitchen", "Tall fridge freezer", 0.7, 0.7, 2.0),
                        o("kitchen", "American fridge freezer", 0.91, 0.74, 1.78), o("kitchen", "Under-counter fridge", 0.6, 0.6, 0.85),
                        o("kitchen", "Washing machine", 0.6, 0.6, 0.85, kind: .washer),
                        o("kitchen", "Washer dryer stack", 0.6, 0.65, 1.75, kind: .washer),
                        o("kitchen", "Dishwasher", 0.6, 0.6, 0.85, kind: .dishwasher),
                        o("kitchen", "Range cooker", 1.0, 0.6, 0.9, kind: .stove),
                        o("kitchen", "Kitchen island", 1.8, 0.9, 0.9, kind: .storage),
                     ]),
        SizeCategory(id: "music", name: "Pianos and music", symbol: "pianokeys", kind: .box, model: nil,
                     note: "Leave about 1 m in front of a piano for its stool.",
                     options: [
                        o("music", "Digital piano", 1.36, 0.35, 0.8), o("music", "Upright piano", 1.5, 0.6, 1.25),
                        o("music", "Baby grand piano", 1.5, 1.55, 1.0), o("music", "Grand piano", 1.55, 2.1, 1.0),
                        o("music", "Drum kit", 1.6, 1.5, 1.2),
                     ]),
        SizeCategory(id: "fitness", name: "Exercise and games", symbol: "figure.run", kind: .box, model: nil,
                     note: "Footprints only: games need space around them to play.",
                     options: [
                        o("fitness", "Treadmill", 1.8, 0.8, 1.4), o("fitness", "Exercise bike", 1.2, 0.6, 1.2),
                        o("fitness", "Rowing machine", 2.4, 0.6, 0.9), o("fitness", "Yoga mat", 0.61, 1.83, 0.01),
                        o("fitness", "Table tennis table", 2.74, 1.525, 0.76), o("fitness", "Pool table, 7 ft", 2.0, 1.12, 0.8),
                        o("fitness", "Foosball table", 1.4, 0.75, 0.9),
                     ]),
        SizeCategory(id: "trees", name: "Christmas trees", symbol: "tree", kind: .box, model: "christmas-tree",
                     note: "Real trees are about 60% as wide as they are tall.",
                     options: [4, 5, 6, 7, 8].map(tree)),
    ]

    static func category(_ id: String) -> SizeCategory? { categories.first { $0.id == id } }

    /// The size an item was picked as, from its name.
    static func option(named label: String?, in categoryID: String?) -> SizeOption? {
        guard let label = label, let c = categoryID.flatMap(category) else { return nil }
        return c.options.first { $0.label == label }
    }

    /// The category an item's size came from.
    static func category(of item: Item) -> SizeCategory? {
        guard let label = item.sizeName else { return nil }
        return categories.first { c in c.options.contains { $0.label == label } }
    }

    /// The model drawn for a size: the category's own, or one that suits the size.
    static func model(for option: SizeOption, in c: SizeCategory) -> String? {
        if option.kind != nil { return Library.model(for: option.kind!, width: option.w, depth: option.d, height: option.h) }
        return c.model ?? Library.model(for: c.kind, width: option.w, depth: option.d, height: option.h)
    }

    /// A planned item at this size.
    static func item(_ option: SizeOption, in c: SizeCategory) -> Item {
        var it = Item(kind: option.kind ?? c.kind, label: option.name, x: 0, y: 0, bottom: 0, width: option.w, depth: option.d,
                      height: option.h, angle: 0, evidence: .estimated, planned: true)
        it.model = model(for: option, in: c)
        it.sizeName = option.label
        return it
    }
}
