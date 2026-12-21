import Foundation

enum UnitSystem: String, CaseIterable, Identifiable {
    case metric, imperial
    var id: String { rawValue }
    var title: String { self == .metric ? "Metres" : "Feet and inches" }

    static var localDefault: UnitSystem {
        Locale.current.measurementSystem == .us ? .imperial : .metric
    }
}

/// Every number Cutaway shows goes through here, so metres and feet stay consistent.
enum Fmt {
    static func length(_ m: Double, _ u: UnitSystem) -> String {
        switch u {
        case .imperial:
            let inches = Int((m / 0.0254).rounded())
            let ft = inches / 12, inch = inches % 12
            if ft == 0 { return "\(inch)″" }
            return inch == 0 ? "\(ft)′" : "\(ft)′ \(inch)″"
        case .metric:
            return m < 1 ? "\(Int((m * 100).rounded())) cm" : String(format: "%.2f m", m)
        }
    }

    static func area(_ m2: Double, _ u: UnitSystem) -> String {
        u == .imperial ? "\(Int((m2 * 10.7639).rounded())) sq ft" : String(format: "%.1f m²", m2)
    }

    /// A standard error, rounded up so it never sounds better than it is: "± 3 cm", "± 2″".
    static func error(_ m: Double, _ u: UnitSystem) -> String {
        switch u {
        case .metric: return "± \(max(1, Int((m * 100 - 1e-9).rounded(.up)))) cm"
        case .imperial: return "± \(max(1, Int((m / 0.0254 - 1e-9).rounded(.up))))″"
        }
    }

    static func areaError(_ m2: Double, _ u: UnitSystem) -> String {
        u == .imperial ? "± \(max(1, Int((m2 * 10.7639 - 1e-9).rounded(.up)))) sq ft"
                       : String(format: "± %.1f m²", max(0.1, ((m2 - 1e-9) * 10).rounded(.up) / 10))
    }

    static func volume(_ m3: Double, _ u: UnitSystem) -> String {
        u == .imperial ? "\(Int((m3 * 35.3147).rounded())) cu ft" : String(format: "%.1f m³", m3)
    }

    static func dims(_ w: Double, _ d: Double, _ h: Double, _ u: UnitSystem) -> String {
        let k = u == .imperial ? 1 / 0.0254 : 100
        let parts = [w, d, h].map { String(Int(($0 * k).rounded())) }
        return parts.joined(separator: " × ") + (u == .imperial ? " in" : " cm")
    }

    /// Short value for steppers and fields: centimetres or inches.
    static func small(_ m: Double, _ u: UnitSystem) -> String {
        u == .imperial ? "\(Int((m / 0.0254).rounded())) in" : "\(Int((m * 100).rounded())) cm"
    }

    static func date(_ d: Date) -> String {
        d.formatted(date: .abbreviated, time: .omitted)
    }
}
