import SwiftUI
import UIKit

/// A tape measure you pull along under a pointer to set a length. Each 10 cm (or inch) ticks under your thumb, and
/// named marks (a real T. rex, a king-size bed) catch it as it goes past.
struct TapeDial: UIViewRepresentable {
    struct Mark: Equatable {
        var value: Double
        var label: String
    }

    @Binding var value: Double
    var range: ClosedRange<Double>
    var marks: [Mark] = []
    var units: UnitSystem = .metric
    var pointsPerMetre: CGFloat = 340
    /// What VoiceOver calls it.
    var name = "Size"

    func makeUIView(context: Context) -> TapeDialView {
        let v = TapeDialView()
        v.changed = { new in context.coordinator.dial.value = new }
        return v
    }

    func updateUIView(_ v: TapeDialView, context: Context) {
        context.coordinator.dial = self
        v.accessibilityLabel = name
        v.set(value: value, range: range, marks: marks, units: units, scale: pointsPerMetre)
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator {
        var dial: TapeDial
        init(_ d: TapeDial) { dial = d }
    }
}

final class TapeDialView: UIView, UIScrollViewDelegate {
    var changed: (Double) -> Void = { _ in }
    private let scroll = UIScrollView()
    private let strip = Strip()
    private var range = 0.1...3.0
    private var marks: [TapeDial.Mark] = []
    private var units = UnitSystem.metric
    private var scale: CGFloat = 340
    private(set) var value = 1.0
    private var settling = false
    private let tick = UISelectionFeedbackGenerator()
    private let catchMark = UIImpactFeedbackGenerator(style: .medium)
    private var lastTick = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        strip.isUserInteractionEnabled = false
        strip.backgroundColor = Theme.uiTape
        strip.contentMode = .redraw
        addSubview(strip)
        scroll.showsHorizontalScrollIndicator = false
        scroll.decelerationRate = .normal
        scroll.delegate = self
        scroll.scrollsToTop = false
        addSubview(scroll)
        isAccessibilityElement = true
        accessibilityTraits = .adjustable
    }

    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: CGSize { CGSize(width: UIView.noIntrinsicMetric, height: 64) }

    override func layoutSubviews() {
        super.layoutSubviews()
        strip.frame = bounds
        scroll.frame = bounds
        measure()
        place()
    }

    func set(value v: Double, range r: ClosedRange<Double>, marks m: [TapeDial.Mark], units u: UnitSystem, scale s: CGFloat) {
        let same = r == range && m == marks && u == units && s == scale
        range = r; marks = m; units = u; scale = s
        if !same { measure() }
        if !same || abs(v - value) > 0.0005 {
            value = min(r.upperBound, max(r.lowerBound, v))
            if !scroll.isDragging && !scroll.isDecelerating { place() }
        }
        accessibilityValue = Fmt.length(value, units)
    }

    private func measure() {
        scroll.contentSize = CGSize(width: CGFloat(range.upperBound - range.lowerBound) * scale + bounds.width, height: bounds.height)
        redraw()
    }

    private func place() {
        settling = true
        scroll.contentOffset.x = CGFloat(value - range.lowerBound) * scale
        settling = false
        lastTick = tickNumber(value)
        redraw()
    }

    private func redraw() {
        strip.show(offset: scroll.contentOffset.x, range: range, marks: marks, units: units, scale: scale)
    }

    private func tickNumber(_ v: Double) -> Int { Int((v / (units == .imperial ? 0.0254 : 0.05)).rounded(.down)) }

    // MARK: UIScrollViewDelegate

    func scrollViewWillBeginDragging(_ s: UIScrollView) { tick.prepare(); catchMark.prepare() }

    func scrollViewDidScroll(_ s: UIScrollView) {
        redraw()
        guard !settling, s.isDragging || s.isDecelerating || s.isTracking else { return }
        let was = value
        value = min(range.upperBound, max(range.lowerBound, range.lowerBound + Double(s.contentOffset.x / scale)))
        if marks.contains(where: { ($0.value - was) * ($0.value - value) <= 0 && was != value }) {
            catchMark.impactOccurred()
        } else if tickNumber(value) != lastTick {
            tick.selectionChanged()
        }
        lastTick = tickNumber(value)
        accessibilityValue = Fmt.length(value, units)
        changed(value)
    }

    /// Comes to rest on a mark if it's going to stop near one.
    func scrollViewWillEndDragging(_ s: UIScrollView, withVelocity velocity: CGPoint, targetContentOffset target: UnsafeMutablePointer<CGPoint>) {
        let end = range.lowerBound + Double(target.pointee.x / scale)
        if let m = marks.min(by: { abs($0.value - end) < abs($1.value - end) }), abs(m.value - end) * Double(scale) < 16 {
            target.pointee.x = CGFloat(m.value - range.lowerBound) * scale
        }
    }

    // MARK: VoiceOver: swipe up or down for a bit bigger or smaller, stopping at marks

    override func accessibilityIncrement() { nudge(1) }
    override func accessibilityDecrement() { nudge(-1) }

    private func nudge(_ way: Double) {
        let step = units == .imperial ? 0.0508 : 0.05
        var to = value + way * step
        if let m = marks.map(\.value).filter({ way > 0 ? $0 > value + 0.001 && $0 < to : $0 < value - 0.001 && $0 > to }).first { to = m }
        value = min(range.upperBound, max(range.lowerBound, to))
        place()
        accessibilityValue = Fmt.length(value, units)
        changed(value)
    }

    /// The part of the tape that shows, drawn fresh as it moves.
    private final class Strip: UIView {
        private var offset: CGFloat = 0
        private var range = 0.1...3.0
        private var marks: [TapeDial.Mark] = []
        private var units = UnitSystem.metric
        private var scale: CGFloat = 340

        func show(offset o: CGFloat, range r: ClosedRange<Double>, marks m: [TapeDial.Mark], units u: UnitSystem, scale s: CGFloat) {
            offset = o; range = r; marks = m; units = u; scale = s
            setNeedsDisplay()
        }

        override func draw(_ rect: CGRect) {
            guard let c = UIGraphicsGetCurrentContext(), scale > 0 else { return }
            let ink = Theme.uiInk, mid = bounds.width / 2
            func x(_ v: Double) -> CGFloat { mid + CGFloat(v - range.lowerBound) * scale - offset }
            // beyond the ends of the range the tape is paler
            c.setFillColor(UIColor(white: 1, alpha: 0.45).cgColor)
            if x(range.lowerBound) > 0 { c.fill(CGRect(x: 0, y: 0, width: x(range.lowerBound), height: bounds.height)) }
            if x(range.upperBound) < bounds.width { c.fill(CGRect(x: x(range.upperBound), y: 0, width: bounds.width - x(range.upperBound), height: bounds.height)) }

            let step = units == .imperial ? 0.0254 : 0.01, big = units == .imperial ? 12 : 10, half = units == .imperial ? 6 : 5
            let fine = step * Double(scale) > 2.6
            let first = Int(((range.lowerBound + Double((offset - mid) / scale)) / step).rounded(.down)), last = Int(((range.lowerBound + Double((offset + mid) / scale)) / step).rounded(.up))
            let number = UIFont(name: "BarlowCondensed-Bold", size: 21) ?? .boldSystemFont(ofSize: 18)
            // on a short scale only every second or fifth is numbered
            let apart = CGFloat(Double(big) * step) * scale, every = [1, 2, 5, 10].first { CGFloat($0) * apart >= 36 } ?? 20
            c.setFillColor(ink.cgColor)
            for i in max(0, first)...max(0, last) {
                let v = Double(i) * step
                guard v >= range.lowerBound - 0.0001, v <= range.upperBound + 0.0001 else { continue }
                let isBig = i % big == 0, isHalf = i % half == 0
                if !isBig && !isHalf && !fine { continue }
                let h: CGFloat = isBig ? 20 : (isHalf ? 14 : 8)
                c.fill(CGRect(x: x(v) - (isBig ? 1 : 0.5), y: 0, width: isBig ? 2 : 1, height: h))
                if isBig, i > 0, (i / big) % every == 0 {
                    let text = units == .imperial ? "\(i / 12)′" : (i % 100 == 0 ? "\(i / 100) m" : "\(i)")
                    let s = NSAttributedString(string: text, attributes: [.font: number, .foregroundColor: ink])
                    let w = s.size().width
                    s.draw(at: CGPoint(x: x(v) - w / 2, y: 19))
                }
            }
            // named marks hang from the bottom edge
            let small = UIFont(name: "BarlowCondensed-SemiBold", size: 14) ?? .systemFont(ofSize: 12, weight: .semibold)
            var hung: [CGRect] = []
            for m in marks.sorted(by: { abs(x($0.value) - mid) < abs(x($1.value) - mid) }) {
                let at = x(m.value)
                guard at > -120, at < bounds.width + 120 else { continue }
                let s = NSAttributedString(string: m.label, attributes: [.font: small, .foregroundColor: Theme.uiTape])
                let size = s.size(), box = CGRect(x: at - size.width / 2 - 6, y: bounds.height - size.height - 3, width: size.width + 12, height: size.height + 3)
                if hung.contains(where: { $0.insetBy(dx: -4, dy: 0).intersects(box) }) { continue }
                hung.append(box)
                ink.setFill()
                c.fill(box)
                c.fill(CGRect(x: at - 1, y: box.minY - 5, width: 2, height: 6))
                s.draw(at: CGPoint(x: box.minX + 6, y: box.minY + 1))
            }
            // the pointer stays put while the tape moves
            UIColor(red: 0.84, green: 0.14, blue: 0.14, alpha: 1).setFill()
            c.fill(CGRect(x: mid - 1.5, y: 0, width: 3, height: 21))
            c.beginPath()
            c.move(to: CGPoint(x: mid - 8, y: 0)); c.addLine(to: CGPoint(x: mid + 8, y: 0)); c.addLine(to: CGPoint(x: mid, y: 10)); c.closePath()
            c.fillPath()
        }
    }
}
