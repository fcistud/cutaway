import SwiftUI

/// Maps plan metres to points on screen (or paper) so the whole room fits, plus any zoom and pan.
struct PlanFrame {
    var scale: CGFloat
    var origin: CGPoint

    init(room: Room, size: CGSize, padding: CGFloat = 44, zoom: CGFloat = 1, pan: CGSize = .zero, bottomReserve: CGFloat = 0) {
        var pts = room.floor + room.walls.flatMap { [$0.a, $0.b] }
        if pts.isEmpty { pts = room.allPoints }
        let (lo, hi) = Geometry.bounds(pts)
        let t = Geometry.wallThickness
        let w = max(0.5, hi.x - lo.x + 2 * t), h = max(0.5, hi.y - lo.y + 2 * t)
        let fit = min((size.width - 2 * padding) / CGFloat(w), (size.height - 2 * padding - bottomReserve) / CGFloat(h))
        scale = max(1, fit) * zoom
        let cx = CGFloat((lo.x + hi.x) / 2), cy = CGFloat((lo.y + hi.y) / 2)
        origin = CGPoint(x: size.width / 2 - cx * scale + pan.width, y: (size.height - bottomReserve) / 2 - cy * scale + pan.height)
    }

    func point(_ p: Pt) -> CGPoint { CGPoint(x: origin.x + CGFloat(p.x) * scale, y: origin.y + CGFloat(p.y) * scale) }
    func plan(_ q: CGPoint) -> Pt { Pt(x: Double((q.x - origin.x) / scale), y: Double((q.y - origin.y) / scale)) }
}

struct PlanStyle {
    var units: UnitSystem
    var labels = true
    var scaleBar = true
    /// Names of furniture, and the floor area in the roomiest spot. Both need `labels`.
    var names = true
    var area = true
    var selected: UUID? = nil
    /// The space around the selected thing, drawn as dimension lines.
    var clearances: [HowItFits.Clearance] = []
    /// Other sizes tried in the same spot, drawn dashed with their names.
    var ghosts: [(item: Item, label: String, verdict: HowItFits.Verdict)] = []
    var inkColor = Theme.ink
    var paperColor = Color.white
    var gridColor = Theme.grid
    var furnitureColor = Color(white: 0.945)

    /// Colours that follow dark mode, for drawings on screen. Pictures, PDFs and files keep the light defaults.
    func onScreen() -> PlanStyle {
        var s = self
        s.inkColor = Theme.pen
        s.paperColor = Theme.paper
        s.gridColor = Color(Theme.uiGrid)
        s.furnitureColor = Color(Theme.uiFurniture)
        return s
    }
}

/// Draws a floor plan the way an architect would: walls as thick lines, door swings, window symbols,
/// wall lengths outside each wall, furniture outlines, and the floor area in the roomiest spot.
enum PlanDrawing {
    static func draw(_ room: Room, in ctx: inout GraphicsContext, frame f: PlanFrame, size: CGSize, style: PlanStyle) {
        let ink = style.inkColor
        let T = Geometry.wallThickness
        // floor and a 1 m (or 1 ft) grid inside it
        if room.floor.count >= 3 {
            var floor = Path()
            floor.addLines(room.floor.map(f.point))
            floor.closeSubpath()
            ctx.fill(floor, with: .color(style.paperColor))
            var grid = Path()
            let step = style.units == .imperial ? 0.3048 : 1.0
            let (lo, hi) = Geometry.bounds(room.floor)
            var x = (lo.x / step).rounded(.up) * step
            while x < hi.x { grid.move(to: f.point(Pt(x: x, y: lo.y))); grid.addLine(to: f.point(Pt(x: x, y: hi.y))); x += step }
            var y = (lo.y / step).rounded(.up) * step
            while y < hi.y { grid.move(to: f.point(Pt(x: lo.x, y: y))); grid.addLine(to: f.point(Pt(x: hi.x, y: y))); y += step }
            ctx.drawLayer { layer in
                layer.clip(to: floor)
                layer.stroke(grid, with: .color(style.gridColor), lineWidth: 1)
            }
        }
        // furniture: scanned in grey, planned in tape yellow
        var names: [(Item, CGFloat)] = []
        func onTop(_ it: Item) -> Bool {               // a plan shows footprints: skip a TV standing on its stand
            it.bottom > 0.2 && room.items.contains { o in
                o.id != it.id && o.bottom < it.bottom && abs(o.x - it.x) < o.width / 2 && abs(o.y - it.y) < max(o.width, o.depth) / 2
            }
        }
        for it in room.items where !onTop(it) {
            var p = Path()
            p.addLines(it.corners.map(f.point))
            p.closeSubpath()
            ctx.fill(p, with: .color(it.planned ? Theme.tape : style.furnitureColor))
            let sel = it.id == style.selected
            ctx.stroke(p, with: .color(ink.opacity(it.planned || sel ? 1 : 0.5)), lineWidth: sel ? 2.5 : (it.planned ? 1.6 : 1))
            let fit = CGFloat(max(it.width, it.depth)) * f.scale
            if style.labels && style.names && fit > (it.planned ? 24 : 40) { names.append((it, fit)) }
        }
        // walls with their openings
        var wallLabels: [(text: String, spots: [CGPoint], degrees: Double, length: Double)] = []
        for (i, w) in room.walls.enumerated() {
            let (d, n, L) = Geometry.frame(of: w, in: room)
            func at(_ u: Double, _ t: Double = 0) -> CGPoint { f.point(w.a + d * u + n * t) }
            let mine = room.openings(onWall: i)
            let gaps = mine.map { (max(0, $0.offset - $0.width / 2), min(L, $0.offset + $0.width / 2)) }.sorted { $0.0 < $1.0 }
            var solid: [(Double, Double)] = []
            var u = 0.0
            for g in gaps { if g.0 > u { solid.append((u, g.0)) }; u = max(u, g.1) }
            if u < L { solid.append((u, L)) }
            var wall = Path()
            for s in solid { wall.move(to: at(s.0, T / 2)); wall.addLine(to: at(s.1, T / 2)) }
            ctx.stroke(wall, with: .color(ink), style: StrokeStyle(lineWidth: max(4, CGFloat(T) * f.scale), lineCap: .square))
            for o in mine {
                let u0 = max(0, o.offset - o.width / 2), u1 = min(L, o.offset + o.width / 2)
                if o.kind == .window {
                    var win = Path()
                    for t in [0, T / 2, T] { win.move(to: at(u0, t)); win.addLine(to: at(u1, t)) }
                    for uu in [u0, u1] { win.move(to: at(uu, 0)); win.addLine(to: at(uu, T)) }
                    ctx.stroke(win, with: .color(ink), lineWidth: 1.2)
                } else if o.kind == .door {
                    let hinge = w.a + d * u0, r = u1 - u0
                    let leaf = hinge - n * r
                    var lp = Path(); lp.move(to: f.point(hinge)); lp.addLine(to: f.point(leaf))
                    ctx.stroke(lp, with: .color(ink), lineWidth: 1.6)
                    let hp = f.point(hinge), a1 = atan2(f.point(leaf).y - hp.y, f.point(leaf).x - hp.x)
                    let a2 = atan2(at(u1).y - hp.y, at(u1).x - hp.x)
                    var delta = a2 - a1
                    while delta > .pi { delta -= 2 * .pi }
                    while delta <= -.pi { delta += 2 * .pi }
                    var arc = Path()
                    arc.addArc(center: hp, radius: CGFloat(r) * f.scale, startAngle: .radians(Double(a1)), endAngle: .radians(Double(a1 + delta)), clockwise: delta < 0)
                    ctx.stroke(arc, with: .color(ink.opacity(0.6)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                }
            }
            if style.labels {
                let off = T + Double(15 / f.scale)        // just outside the wall; it can slide along it if crowded
                wallLabels.append((Fmt.length(L, style.units), [at(L / 2, off), at(L * 0.68, off), at(L * 0.32, off)],
                                   upright(atan2(d.y, d.x)), L))
            }
        }
        // wall lengths, longest first. A label that would overlap another slides along its wall; if there is no room
        // anywhere (short walls in small drawings) it is left out.
        var taken: [CGRect] = []
        for label in wallLabels.sorted(by: { $0.length > $1.length }) {
            let text = ctx.resolve(Text(label.text).font(Theme.heading(14)).foregroundColor(ink))
            let size = text.measure(in: CGSize(width: 1000, height: 100))
            let r = CGFloat(label.degrees * .pi / 180)
            let bw = abs(cos(r)) * size.width + abs(sin(r)) * size.height
            let bh = abs(sin(r)) * size.width + abs(cos(r)) * size.height
            for spot in label.spots {
                let box = CGRect(x: spot.x - bw / 2, y: spot.y - bh / 2, width: bw, height: bh).insetBy(dx: -3, dy: -2)
                if taken.contains(where: { $0.intersects(box) }) { continue }
                taken.append(box)
                ctx.drawLayer { l in
                    l.translateBy(x: spot.x, y: spot.y)
                    l.rotate(by: .degrees(label.degrees))
                    l.draw(text, at: .zero, anchor: .center)
                }
                break
            }
        }
        // corner posts
        for post in Geometry.cornerPosts(room) {
            var p = Path()
            p.addLines([(0.0, 0.0), (T, 0.0), (T, T), (0.0, T)].map { f.point(post.c + post.n1 * $0.0 + post.n2 * $0.1) })
            p.closeSubpath()
            ctx.fill(p, with: .color(ink))
        }
        // other sizes being compared, dashed, each named at its front edge
        for (i, g) in style.ghosts.enumerated() {
            var p = Path()
            p.addLines(g.item.corners.map(f.point))
            p.closeSubpath()
            let colour: Color = g.verdict == .doesNotFit || g.verdict == .blocks ? .red : ink
            ctx.stroke(p, with: .color(colour.opacity(0.9)), style: StrokeStyle(lineWidth: 1.4, dash: [5, 4]))
            // a bigger size's name is just outside its own front edge, one line further out per size, so sizes whose
            // edges are close together (a king and a super king) don't print over each other; a smaller one's is just
            // inside its edge, on the size being tried
            let chosen = room.items.first { $0.id == style.selected }
            let within = chosen.map { g.item.width * g.item.depth < $0.width * $0.depth } ?? false
            let before = style.ghosts.prefix(i).filter { o in within == (chosen.map { o.item.width * o.item.depth < $0.width * $0.depth } ?? false) }.count
            let out = Double((within ? -9 : 9) + (within ? -13 : 13) * CGFloat(before)) / Double(f.scale)
            let edge = g.item.centre + g.item.front * (g.item.depth / 2 + out)
            let at = f.point(edge)
            let deg = upright(g.item.angle)
            ctx.drawLayer { l in
                l.translateBy(x: at.x, y: at.y)
                l.rotate(by: .degrees(deg))
                l.draw(Text(g.label).font(.system(size: 10, weight: .semibold)).foregroundColor(within ? Theme.ink : colour), at: .zero, anchor: .center)
            }
        }
        // the space on each side of the selected thing, as dimension lines
        for c in style.clearances {
            guard let dist = c.distance, dist > 0.04 else { continue }
            let a = f.point(c.from), b = f.point(c.to)
            let len = hypot(b.x - a.x, b.y - a.y)
            guard len > 14 else { continue }
            let tight = dist < 0.45
            let colour = tight ? Theme.tapeDeep : ink.opacity(0.75)
            var line = Path()
            line.move(to: a); line.addLine(to: b)
            let ux = (b.x - a.x) / len, uy = (b.y - a.y) / len
            for p in [a, b] { line.move(to: CGPoint(x: p.x - uy * 5, y: p.y + ux * 5)); line.addLine(to: CGPoint(x: p.x + uy * 5, y: p.y - ux * 5)) }
            ctx.stroke(line, with: .color(colour), lineWidth: tight ? 1.6 : 1)
            let mid = CGPoint(x: (a.x + b.x) / 2 - uy * 9, y: (a.y + b.y) / 2 + ux * 9)
            let text = ctx.resolve(Text(Fmt.length(dist, style.units)).font(.system(size: 11, weight: .bold)).foregroundColor(tight ? Theme.ink : ink))
            let sz = text.measure(in: CGSize(width: 200, height: 40))
            let box = CGRect(x: mid.x - sz.width / 2 - 3, y: mid.y - sz.height / 2 - 1, width: sz.width + 6, height: sz.height + 2)
            ctx.fill(Path(roundedRect: box, cornerRadius: 3), with: .color(tight ? Theme.tape : style.paperColor))
            ctx.draw(text, at: mid, anchor: .center)
        }
        // names of things, on top
        for (it, fit) in names {
            let deg = upright(it.width >= it.depth ? it.angle : it.angle + .pi / 2)
            let fontSize = min(13, max(9, fit / 6.5)), across = CGFloat(min(it.width, it.depth)) * f.scale
            func set(_ t: String) -> GraphicsContext.ResolvedText {
                ctx.resolve(Text(t).font(.system(size: fontSize, weight: .semibold)).foregroundColor(it.planned ? Theme.ink : ink.opacity(0.75)))
            }
            func width(_ t: GraphicsContext.ResolvedText) -> CGFloat { t.measure(in: CGSize(width: 1000, height: 100)).width }
            // "Chest of drawers" goes on two lines in a narrow box, and is left out if it still doesn't fit
            var lines = [set(it.label)]
            if width(lines[0]) > fit - 4, across > fontSize * 2.5, let two = halves(it.label) { lines = [set(two.0), set(two.1)] }
            if !it.planned, it.id != style.selected, lines.map(width).max() ?? 0 > fit { continue }
            let c = f.point(it.centre)
            ctx.drawLayer { l in
                l.translateBy(x: c.x, y: c.y)
                l.rotate(by: .degrees(deg))
                for (i, t) in lines.enumerated() { l.draw(t, at: CGPoint(x: 0, y: (CGFloat(i) - CGFloat(lines.count - 1) / 2) * fontSize * 1.15), anchor: .center) }
            }
        }
        // the floor area, in the spot furthest from walls and furniture
        if style.labels, style.area, style.selected == nil, room.floor.count >= 3, let spot = roomiestSpot(room) {
            ctx.draw(Text(Fmt.area(room.floorArea, style.units)).font(Theme.numbers(22)).foregroundColor(ink), at: f.point(spot), anchor: .center)
        }
        if style.scaleBar {
            let len = style.units == .imperial ? 0.9144 : 1.0
            let px = CGFloat(len) * f.scale
            let y0 = size.height - 22, x0: CGFloat = 20
            var bar = Path()
            bar.move(to: CGPoint(x: x0, y: y0)); bar.addLine(to: CGPoint(x: x0 + px, y: y0))
            bar.move(to: CGPoint(x: x0, y: y0 - 5)); bar.addLine(to: CGPoint(x: x0, y: y0 + 5))
            bar.move(to: CGPoint(x: x0 + px, y: y0 - 5)); bar.addLine(to: CGPoint(x: x0 + px, y: y0 + 5))
            ctx.stroke(bar, with: .color(ink), lineWidth: 1.4)
            ctx.draw(Text(style.units == .imperial ? "3 ft" : "1 m").font(Theme.heading(13)).foregroundColor(ink), at: CGPoint(x: x0 + px + 8, y: y0), anchor: .leading)
        }
    }

    /// A name split in two at the space nearest its middle.
    private static func halves(_ s: String) -> (String, String)? {
        let middle = s.count / 2
        guard let cut = s.indices.filter({ s[$0] == " " }).min(by: { abs(s.distance(from: s.startIndex, to: $0) - middle) < abs(s.distance(from: s.startIndex, to: $1) - middle) }) else { return nil }
        return (String(s[..<cut]), String(s[s.index(after: cut)...]))
    }

    /// Degrees for text running along `radians`, turned so it never reads upside down.
    static func upright(_ radians: Double) -> Double {
        var deg = (radians * 180 / .pi).truncatingRemainder(dividingBy: 360)
        if deg < 0 { deg += 360 }
        if deg > 180 { deg -= 360 }
        if deg > 90 { deg -= 180 }
        if deg <= -90 { deg += 180 }
        return deg
    }

    static func roomiestSpot(_ room: Room) -> Pt? {
        let (lo, hi) = Geometry.bounds(room.floor)
        var best: Pt? = nil
        var bestD = -1.0
        for i in 1..<24 {
            for j in 1..<24 {
                let p = Pt(x: lo.x + (hi.x - lo.x) * Double(i) / 24, y: lo.y + (hi.y - lo.y) * Double(j) / 24)
                guard Geometry.contains(room.floor, p) else { continue }
                var dmin = Double.infinity
                for it in room.items { dmin = min(dmin, Geometry.distance(p, toBox: it)) }
                for k in room.floor.indices {
                    dmin = min(dmin, Geometry.pointSegmentDistance(p, room.floor[k], room.floor[(k + 1) % room.floor.count]))
                }
                if dmin > bestD { bestD = dmin; best = p }
            }
        }
        return best
    }
}

/// A static floor plan, for thumbnails, share images and PDFs.
struct PlanImage: View {
    var room: Room
    var units: UnitSystem
    var labels = true
    var scaleBar = true
    var padding: CGFloat = 44
    var names = true
    var area = true
    /// Follow dark mode (on screen). Off for pictures and PDFs.
    var adaptive = false
    /// Lines only, in this colour, with nothing filled in: for laying over a picture of a plan.
    var overlayInk: Color? = nil

    var body: some View {
        Canvas { ctx, size in
            let f = PlanFrame(room: room, size: size, padding: padding, bottomReserve: scaleBar ? 24 : 0)
            var style = PlanStyle(units: units, labels: labels, scaleBar: scaleBar, names: names, area: area)
            if adaptive { style = style.onScreen() }
            if let ink = overlayInk {
                style.inkColor = ink
                style.paperColor = .clear
                style.gridColor = .clear
                style.furnitureColor = .clear
            }
            PlanDrawing.draw(room, in: &ctx, frame: f, size: size, style: style)
        }
        .accessibilityLabel("Floor plan of \(room.name), \(Fmt.area(room.floorArea, units))")
    }
}
