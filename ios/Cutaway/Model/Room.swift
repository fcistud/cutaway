import Foundation

/// A point on the floor plan, in metres. x runs right, y runs down the plan (ARKit's z axis).
struct Pt: Codable, Hashable {
    var x: Double
    var y: Double

    static func + (a: Pt, b: Pt) -> Pt { Pt(x: a.x + b.x, y: a.y + b.y) }
    static func - (a: Pt, b: Pt) -> Pt { Pt(x: a.x - b.x, y: a.y - b.y) }
    static func * (a: Pt, k: Double) -> Pt { Pt(x: a.x * k, y: a.y * k) }
    func dot(_ o: Pt) -> Double { x * o.x + y * o.y }
    func cross(_ o: Pt) -> Double { x * o.y - y * o.x }
    var length: Double { (x * x + y * y).squareRoot() }
    var normalized: Pt { let l = length; return l > 1e-9 ? Pt(x: x / l, y: y / l) : Pt(x: 1, y: 0) }
    func distance(to o: Pt) -> Double { (self - o).length }
    func rotated(by a: Double) -> Pt { Pt(x: x * cos(a) - y * sin(a), y: x * sin(a) + y * cos(a)) }
}

/// How we know a size, after blender-anything: measured by the scan, estimated from part of it, or a guess.
enum Evidence: String, Codable, CaseIterable {
    case measured, estimated, guessed

    var word: String {
        switch self {
        case .measured: return "measured"
        case .estimated: return "estimated"
        case .guessed: return "guess"
        }
    }
    var explanation: String {
        switch self {
        case .measured: return "The scan measured it directly."
        case .estimated: return "Worked out from part of it, or set by you."
        case .guessed: return "Barely seen. Check it before you rely on it."
        }
    }
}

enum RoomSource: String, Codable {
    case lidar, traced, shared, sample

    var title: String {
        switch self {
        case .lidar: return "LiDAR scan"
        case .traced: return "Traced corners"
        case .shared: return "Shared with you"
        case .sample: return "Example"
        }
    }
    var symbol: String {
        switch self {
        case .lidar: return "camera.metering.matrix"
        case .traced: return "hand.tap"
        case .shared: return "link"
        case .sample: return "house"
        }
    }
    /// How the sizes were found, in a word or two.
    var method: String {
        switch self {
        case .lidar: return "LiDAR"
        case .traced: return "Tapping"
        case .shared: return "Shared"
        case .sample: return "Example"
        }
    }
}

struct Wall: Codable, Hashable {
    var a: Pt
    var b: Pt
    var height: Double
    var evidence: Evidence
    /// Standard error of the length in metres, where the scan or the tracing worked one out (see Accuracy).
    var error: Double? = nil

    var length: Double { a.distance(to: b) }
    var direction: Pt { (b - a).normalized }
}

enum OpeningKind: String, Codable, CaseIterable {
    case door, window, opening
    var title: String { rawValue.capitalized }
}

/// A door, window or open gap in a wall. offset is from wall.a to the opening's centre, along the wall.
struct Opening: Codable, Hashable {
    var kind: OpeningKind
    var wall: Int
    var offset: Double
    var width: Double
    var bottom: Double
    var height: Double
    var evidence: Evidence
    /// Standard error of the width and height in metres, where known.
    var error: Double? = nil
}

/// Kinds of furniture. The order of `linkOrder` is part of the share-link format: only ever append.
enum ItemKind: String, Codable, CaseIterable {
    case storage, fridge, stove, bed, sink, washer, toilet, bathtub, oven, dishwasher, table, sofa, chair, fireplace, tv, stairs, box, rug

    static let linkOrder: [ItemKind] = [.storage, .fridge, .stove, .bed, .sink, .washer, .toilet, .bathtub, .oven,
                                        .dishwasher, .table, .sofa, .chair, .fireplace, .tv, .stairs, .box, .rug]
    var title: String {
        switch self {
        case .storage: return "Storage"
        case .fridge: return "Fridge"
        case .stove: return "Stove"
        case .bed: return "Bed"
        case .sink: return "Sink"
        case .washer: return "Washer"
        case .toilet: return "Toilet"
        case .bathtub: return "Bath"
        case .oven: return "Oven"
        case .dishwasher: return "Dishwasher"
        case .table: return "Table"
        case .sofa: return "Sofa"
        case .chair: return "Chair"
        case .fireplace: return "Fireplace"
        case .tv: return "TV"
        case .stairs: return "Stairs"
        case .box: return "Box"
        case .rug: return "Rug"
        }
    }
    /// Rugs lie under furniture, so they never get in anything's way.
    var liesFlat: Bool { self == .rug }
}

/// A piece of furniture as a box. (x, y) is its centre on the plan; angle turns its width axis from +x towards +y.
struct Item: Codable, Hashable, Identifiable {
    var id: UUID = UUID()
    var kind: ItemKind
    var label: String
    var x: Double
    var y: Double
    var bottom: Double
    var width: Double
    var depth: Double
    var height: Double
    var angle: Double
    var evidence: Evidence
    /// True for things you added to see if they fit. Planned items can be moved; scanned ones stay where they were measured.
    var planned: Bool
    /// Standard error of the sizes in metres, where the scan worked one out. Planned items have the size you gave.
    var error: Double? = nil
    /// What it looks like: a library model's id ("sofa-three"), or "product:<id>" for something from a shop.
    /// Without one, a model that suits its kind and size is drawn.
    var model: String? = nil
    /// The standard size it was picked as ("King, UK"), so sizes can be swapped and compared.
    var sizeName: String? = nil

    var centre: Pt {
        get { Pt(x: x, y: y) }
        set { x = newValue.x; y = newValue.y }
    }
    /// The way its front faces on the plan: its depth axis, pointing away from its back.
    var front: Pt { Pt(x: -sin(angle), y: cos(angle)) }
    var corners: [Pt] {
        let hw = width / 2, hd = depth / 2
        return [Pt(x: -hw, y: -hd), Pt(x: hw, y: -hd), Pt(x: hw, y: hd), Pt(x: -hw, y: hd)].map { $0.rotated(by: angle) + centre }
    }
}

/// One size checked with a tape measure. As blender-anything puts it, a tape measure beats a scan: it sets the scale.
struct TapeCheck: Codable, Hashable {
    /// "Wall 2" or "Ceiling".
    var what: String
    /// What Cutaway had, and what the tape said, in metres.
    var app: Double
    var tape: Double
    /// Whether the room was corrected to match.
    var applied: Bool
    var date: Date = Date()

    var difference: Double { app - tape }
    var percent: Double { tape > 0 ? (app - tape) / tape * 100 : 0 }
}

struct Room: Codable, Hashable, Identifiable {
    var id: UUID = UUID()
    var name: String
    var created: Date = Date()
    var source: RoomSource
    var height: Double
    var floor: [Pt]
    var walls: [Wall]
    var openings: [Opening]
    var items: [Item]
    /// Standard error of each floor corner in metres, in the same order as `floor`, where tracing worked it out.
    var floorErrors: [Double]? = nil
    /// Standard error of the ceiling height in metres, where known.
    var heightError: Double? = nil
    /// How far tracking had drifted when the walk came back to the first corner, before it was shared out.
    var closure: Double? = nil
    /// The last size checked with a tape measure.
    var tapeCheck: TapeCheck? = nil

    var floorArea: Double { Geometry.area(floor) }
    var perimeter: Double { floor.count >= 3 ? Geometry.perimeter(floor) : walls.reduce(0) { $0 + $1.length } }
    var volume: Double { floorArea * height }

    /// Wall area with doors and windows taken off: what you would paint.
    var paintableWallArea: Double {
        var total = walls.reduce(0) { $0 + $1.length * $1.height }
        for o in openings { total -= o.width * o.height }
        return max(0, total)
    }
    var doorWidthTotal: Double { openings.filter { $0.kind != .window }.reduce(0) { $0 + $1.width } }
    var scannedItems: [Item] { items.filter { !$0.planned } }
    var plannedItems: [Item] { items.filter { $0.planned } }

    func openings(onWall i: Int) -> [Opening] { openings.filter { $0.wall == i } }

    var evidenceCounts: [Evidence: Int] {
        var c: [Evidence: Int] = [:]
        for w in walls { c[w.evidence, default: 0] += 1 }
        for i in scannedItems { c[i.evidence, default: 0] += 1 }
        return c
    }

    /// Everything that has a size, for bounds and framing.
    var allPoints: [Pt] {
        var p = floor
        for w in walls { p.append(w.a); p.append(w.b) }
        for i in items { p.append(contentsOf: i.corners) }
        return p
    }
    var centre: Pt {
        let pts = floor.isEmpty ? walls.flatMap { [$0.a, $0.b] } : floor
        guard !pts.isEmpty else { return Pt(x: 0, y: 0) }
        return Pt(x: pts.map(\.x).reduce(0, +) / Double(pts.count), y: pts.map(\.y).reduce(0, +) / Double(pts.count))
    }

    static var sample: Room {
        guard let url = Bundle.main.url(forResource: "sample_room", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let room = try? JSONDecoder().decode(Room.self, from: data) else {
            return Room(name: "Example flat", source: .sample, height: 2.5, floor: [], walls: [], openings: [], items: [])
        }
        return room
    }
}
