import SceneKit
import UIKit

/// Four corners of tape on the floor around whatever is picked, as a stage marks where someone stands.
final class TapeCorners: SCNNode {
    private var strips: [(SCNNode, SIMD2<Float>, Bool)] = []

    override init() {
        super.init()
        let tape = SCNMaterial()
        tape.lightingModel = .constant
        tape.diffuse.contents = Theme.uiTape
        tape.isDoubleSided = true
        let unit = SCNPlane(width: 1, height: 1)
        unit.materials = [tape]
        for corner in [SIMD2<Float>(-1, -1), SIMD2<Float>(1, -1), SIMD2<Float>(1, 1), SIMD2<Float>(-1, 1)] {
            for along in [true, false] {
                let n = SCNNode(geometry: unit)
                n.castsShadow = false
                n.eulerAngles.x = -.pi / 2
                addChildNode(n)
                strips.append((n, corner, along))
            }
        }
        castsShadow = false
    }

    required init?(coder: NSCoder) { fatalError() }

    /// Lays them round something this wide and long.
    func lay(width: Float, length: Float) {
        let w = width * 1.12 + 0.08, l = length * 1.04 + 0.08
        let thick = max(0.014, min(0.05, 0.016 + 0.016 * max(w, l)))
        let arm = max(thick * 2.5, min(0.34, min(w, l) * 0.3))
        for (n, c, along) in strips {
            let x = c.x * w / 2, z = c.y * l / 2
            if along {
                n.simdPosition = SIMD3<Float>(x - c.x * arm / 2, 0, z)
                n.simdScale = SIMD3<Float>(arm + thick, thick, 1)
            } else {
                n.simdPosition = SIMD3<Float>(x, 0.0006, z - c.y * arm / 2)
                n.simdScale = SIMD3<Float>(thick, arm + thick, 1)
            }
        }
    }
}
