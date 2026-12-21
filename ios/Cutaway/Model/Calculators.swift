import Foundation

/// DIY maths from a measured room. Everything works in metres and litres inside; the views convert.
enum Calculators {
    struct Paint { var litres: Double; var area: Double }
    struct Flooring { var area: Double; var packs: Int }
    struct Skirting { var length: Double; var boards: Int }
    struct Wallpaper { var rolls: Int; var area: Double }

    /// coverage: square metres one litre covers in one coat (most emulsions say 10 to 13).
    static func paint(_ room: Room, coats: Int, coverage: Double, ceiling: Bool) -> Paint {
        let area = room.paintableWallArea + (ceiling ? room.floorArea : 0)
        let litres = coverage > 0 ? area * Double(coats) / coverage : 0
        return Paint(litres: (litres * 2).rounded(.up) / 2, area: area)
    }

    static func flooring(_ room: Room, wastePercent: Double, packArea: Double) -> Flooring {
        let area = room.floorArea * (1 + wastePercent / 100)
        return Flooring(area: area, packs: packArea > 0 ? Int((area / packArea).rounded(.up)) : 0)
    }

    static func skirting(_ room: Room, boardLength: Double) -> Skirting {
        let length = max(0, room.perimeter - room.doorWidthTotal)
        let boards = boardLength > 0 ? Int((length * 1.1 / boardLength).rounded(.up)) : 0
        return Skirting(length: length, boards: boards)
    }

    static func wallpaper(_ room: Room, rollWidth: Double, rollLength: Double) -> Wallpaper {
        let area = room.paintableWallArea
        let perRoll = rollWidth * rollLength
        return Wallpaper(rolls: perRoll > 0 ? Int((area * 1.15 / perRoll).rounded(.up)) : 0, area: area)
    }
}

/// Will it fit? Checks a planned item against the walls and everything else in the room.
enum FitCheck {
    struct Result {
        var fits: Bool
        var message: String
        var clearance: Double?
        /// It fits, but by less than the measurements can promise: check it with a tape.
        var tight = false
    }

    static func evaluate(_ item: Item, in room: Room, units: UnitSystem) -> Result {
        let box = item.corners
        if room.floor.count >= 3 {
            if box.contains(where: { !Geometry.contains(room.floor, $0) }) {
                return Result(fits: false, message: "It goes through a wall.", clearance: nil)
            }
            for i in room.floor.indices {
                let a = room.floor[i], b = room.floor[(i + 1) % room.floor.count]
                for k in box.indices where Geometry.segmentsIntersect(box[k], box[(k + 1) % 4], a, b) {
                    return Result(fits: false, message: "It goes through a wall.", clearance: nil)
                }
            }
        }
        if item.height > room.height + 0.005 {
            return Result(fits: false, message: "It's taller than the ceiling.", clearance: nil)
        }
        for other in room.items where other.id != item.id && !other.kind.liesFlat && !item.kind.liesFlat {
            let verticalOverlap = item.bottom < other.bottom + other.height && other.bottom < item.bottom + item.height
            if verticalOverlap && Geometry.overlap(box, other.corners) {
                return Result(fits: false, message: "It overlaps the \(other.label.lowercased()).", clearance: nil)
            }
        }
        var gap = Double.infinity
        var edges: [(Pt, Pt)] = []
        if room.floor.count >= 3 {
            edges += room.floor.indices.map { (room.floor[$0], room.floor[($0 + 1) % room.floor.count]) }
        } else {
            edges += room.walls.map { ($0.a, $0.b) }
        }
        for other in room.items where other.id != item.id && !other.kind.liesFlat && !item.kind.liesFlat {
            let c = other.corners
            edges += c.indices.map { (c[$0], c[($0 + 1) % 4]) }
        }
        for k in box.indices {
            for (a, b) in edges { gap = min(gap, Geometry.segmentDistance(box[k], box[(k + 1) % 4], a, b)) }
        }
        let spare = gap.isFinite ? gap : nil
        // A gap smaller than twice the walls' corner error might not really be there (blender-anything: a size with
        // its error is a different fact from a size alone).
        let cornerError = Accuracy.typicalWallError(room) / 2.0.squareRoot()
        if let s = spare, s < 2 * cornerError {
            return Result(fits: true,
                          message: "It fits, with \(Fmt.length(s, units)) to spare, but the room is only measured to \(Fmt.error(cornerError, units)) here. Measure that gap with a tape before you buy.",
                          clearance: s, tight: true)
        }
        let msg = spare.map { "It fits, with \(Fmt.length($0, units)) to spare at the tightest point." } ?? "It fits."
        return Result(fits: true, message: msg, clearance: spare)
    }

    /// Where a new item fits with the most room around it, either way round; the roomiest spot if it fits
    /// nowhere. Mirrors placeItem in docs/assets/cutaway.js.
    static func bestSpot(for item: Item, in room: Room) -> (centre: Pt, angle: Double) {
        guard room.floor.count >= 3 else { return (room.centre, item.angle) }
        let (lo, hi) = Geometry.bounds(room.floor)
        var best: (centre: Pt, angle: Double, clearance: Double)? = nil
        for i in 1..<24 {
            for j in 1..<24 {
                let p = Pt(x: lo.x + (hi.x - lo.x) * Double(i) / 24, y: lo.y + (hi.y - lo.y) * Double(j) / 24)
                guard Geometry.contains(room.floor, p) else { continue }
                for angle in [0.0, Double.pi / 2] {
                    var trial = item
                    trial.centre = p
                    trial.angle = angle
                    let r = evaluate(trial, in: room, units: .metric)
                    let c = r.clearance ?? 0
                    if r.fits && (best == nil || c > best!.clearance) { best = (p, angle, c) }
                }
            }
        }
        if let b = best { return (b.centre, b.angle) }
        return (PlanDrawing.roomiestSpot(room) ?? room.centre, item.angle)
    }
}

/// Sizes people check most often, for "Will it fit?". Width × depth × height in metres.
struct FitPreset: Identifiable, Hashable {
    var id: String { name }
    var name: String
    var kind: ItemKind
    var w: Double
    var d: Double
    var h: Double

    static let all: [FitPreset] = [
        FitPreset(name: "Three-seat sofa", kind: .sofa, w: 2.10, d: 0.92, h: 0.85),
        FitPreset(name: "Two-seat sofa", kind: .sofa, w: 1.60, d: 0.90, h: 0.85),
        FitPreset(name: "Corner sofa", kind: .sofa, w: 2.60, d: 1.70, h: 0.85),
        FitPreset(name: "Armchair", kind: .chair, w: 0.85, d: 0.85, h: 0.90),
        FitPreset(name: "Single bed", kind: .bed, w: 0.95, d: 2.05, h: 0.50),
        FitPreset(name: "Double bed", kind: .bed, w: 1.45, d: 2.05, h: 0.50),
        FitPreset(name: "Queen bed", kind: .bed, w: 1.60, d: 2.10, h: 0.50),
        FitPreset(name: "King bed", kind: .bed, w: 1.85, d: 2.10, h: 0.50),
        FitPreset(name: "Dining table for 4", kind: .table, w: 1.20, d: 0.80, h: 0.75),
        FitPreset(name: "Dining table for 6", kind: .table, w: 1.80, d: 0.90, h: 0.75),
        FitPreset(name: "Desk", kind: .table, w: 1.20, d: 0.60, h: 0.75),
        FitPreset(name: "Wardrobe", kind: .storage, w: 1.00, d: 0.60, h: 2.00),
        FitPreset(name: "Bookcase", kind: .storage, w: 0.80, d: 0.30, h: 1.80),
        FitPreset(name: "Chest of drawers", kind: .storage, w: 0.80, d: 0.48, h: 0.90),
        FitPreset(name: "TV stand", kind: .storage, w: 1.60, d: 0.40, h: 0.50),
        FitPreset(name: "Fridge freezer", kind: .fridge, w: 0.60, d: 0.65, h: 1.80),
        FitPreset(name: "Washing machine", kind: .washer, w: 0.60, d: 0.60, h: 0.85),
        FitPreset(name: "Upright piano", kind: .box, w: 1.50, d: 0.60, h: 1.25),
    ]
}
