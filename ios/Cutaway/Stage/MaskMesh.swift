import Foundation
import simd

/// Turns the outline of a cut-out photo into a mesh: flat like cardboard, or blown up like a balloon.
/// Works on a grid of how solid the picture is at each point (0 clear, 1 solid). No drawing here, so it can be tested.
struct MaskMesh {
    /// Corners in picture units: x from 0 (left) to 1 (right), y from 0 (top) to 1 (bottom).
    private(set) var points: [SIMD2<Float>] = []
    /// Three corners a time, clockwise as you look at the picture.
    private(set) var triangles: [UInt32] = []
    /// The outline, as pairs of corners.
    private(set) var rim: [(UInt32, UInt32)] = []
    /// How far the picture puffs out at each corner, in units of its height. 0 on the outline.
    private(set) var puff: [Float] = []

    /// - Parameters:
    ///   - solid: (columns + 1) × (rows + 1) values, row by row from the top left.
    ///   - aspect: the picture's width divided by its height.
    init(solid: [Float], columns: Int, rows: Int, aspect: Float, level: Float = 0.5) {
        let W = columns + 1, H = rows + 1
        guard solid.count == W * H, columns > 1, rows > 1 else { return }
        // nothing solid on the very edge, so every outline closes
        var a = solid
        for x in 0..<W { a[x] = 0; a[(H - 1) * W + x] = 0 }
        for y in 0..<H { a[y * W] = 0; a[y * W + W - 1] = 0 }

        let height = MaskMesh.inflate(a, W, H, dx: aspect / Float(columns), dy: 1 / Float(rows), level: level)
        var cornerIndex = [Int32](repeating: -1, count: W * H)
        var acrossIndex = [Int32](repeating: -1, count: W * H)      // crossing between (x, y) and (x + 1, y)
        var downIndex = [Int32](repeating: -1, count: W * H)        // crossing between (x, y) and (x, y + 1)

        func corner(_ x: Int, _ y: Int) -> UInt32 {
            let i = y * W + x
            if cornerIndex[i] < 0 {
                cornerIndex[i] = Int32(points.count)
                points.append(SIMD2<Float>(Float(x) / Float(columns), Float(y) / Float(rows)))
                puff.append(max(0, height[i]).squareRoot())
            }
            return UInt32(cornerIndex[i])
        }
        func crossing(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int) -> UInt32 {
            let level0 = a[y0 * W + x0], level1 = a[y1 * W + x1]
            let across = y0 == y1
            let i = min(y0, y1) * W + min(x0, x1)
            let known = across ? acrossIndex[i] : downIndex[i]
            if known >= 0 { return UInt32(known) }
            let k = abs(level1 - level0) > 1e-6 ? max(0.02, min(0.98, (level - level0) / (level1 - level0))) : 0.5
            let p = SIMD2<Float>((Float(x0) + (Float(x1) - Float(x0)) * k) / Float(columns), (Float(y0) + (Float(y1) - Float(y0)) * k) / Float(rows))
            let n = Int32(points.count)
            points.append(p)
            puff.append(0)
            if across { acrossIndex[i] = n } else { downIndex[i] = n }
            return UInt32(n)
        }

        var shape: [(UInt32, Int)] = []                             // a corner, and 0 inside, 1 leaving, 2 coming back
        for y in 0..<rows {
            for x in 0..<columns {
                let c = [(x, y), (x + 1, y), (x + 1, y + 1), (x, y + 1)]
                let inside = c.map { a[$0.1 * W + $0.0] >= level }
                if !inside.contains(true) { continue }
                shape.removeAll(keepingCapacity: true)
                for i in 0..<4 {
                    let j = (i + 1) % 4
                    if inside[i] { shape.append((corner(c[i].0, c[i].1), 0)) }
                    if inside[i] != inside[j] { shape.append((crossing(c[i].0, c[i].1, c[j].0, c[j].1), inside[i] ? 1 : 2)) }
                }
                for k in 1..<max(2, shape.count - 1) where shape.count >= 3 {
                    triangles += [shape[0].0, shape[k].0, shape[k + 1].0]
                }
                for k in shape.indices {
                    let n = shape[(k + 1) % shape.count]
                    if shape[k].1 == 1 && n.1 == 2 { rim.append((shape[k].0, n.0)) }
                }
            }
        }
    }

    /// How a sheet held along the outline bulges when air is let in: the solution of ∇²h = -4, whose square root is a
    /// ball for a round outline.
    private static func inflate(_ a: [Float], _ W: Int, _ H: Int, dx: Float, dy: Float, level: Float) -> [Float] {
        var h = [Float](repeating: 0, count: W * H)
        let ix = 1 / (dx * dx), iy = 1 / (dy * dy), all = 2 * (ix + iy)
        let over: Float = 1.88
        for _ in 0..<(3 * max(W, H)) {
            for y in 1..<(H - 1) {
                for x in 1..<(W - 1) {
                    let i = y * W + x
                    guard a[i] >= level else { continue }
                    let around = ix * (h[i - 1] + h[i + 1]) + iy * (h[i - W] + h[i + W]) + 4
                    h[i] += over * (around / all - h[i])
                }
            }
        }
        return h
    }

    /// The area it covers, as a part of the whole picture.
    var area: Float {
        var sum: Float = 0
        for i in stride(from: 0, to: triangles.count, by: 3) {
            let p = points[Int(triangles[i])], q = points[Int(triangles[i + 1])], r = points[Int(triangles[i + 2])]
            sum += abs((q.x - p.x) * (r.y - p.y) - (r.x - p.x) * (q.y - p.y)) / 2
        }
        return sum
    }
}
