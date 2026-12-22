import SceneKit
import SwiftUI

/// One thing on a plain floor, turning slowly, for looking at closely. Drag to turn it yourself; tap it and it does
/// its trick. A person-sized outline beside it shows how big it is.
struct SpinView: UIViewRepresentable {
    var model: String
    /// Its height in metres (length for sea life).
    var size: Float
    var showsPerson = true

    func makeUIView(context: Context) -> SpinStage { SpinStage() }
    func updateUIView(_ v: SpinStage, context: Context) { v.show(model, size: size, person: showsPerson) }
    static func dismantleUIView(_ v: SpinStage, coordinator: ()) { v.stop() }
}

@MainActor
final class SpinStage: UIView {
    private let stage = StageScene()
    private let view = SCNView(frame: .zero)
    private let eye = SCNNode()
    private let person = SCNNode()
    private let grid = SCNNode()
    private let sound = StageSound()
    private var actor: StageActor?
    private var id = UUID()
    private var model = ""
    private var wantsPerson = true
    private var pulse: Pulse?
    private var last: CFTimeInterval = 0
    private var angle: Float = 0.5
    private var held = false
    private var world = StageWorld()

    init() {
        super.init(frame: .zero)
        view.scene = stage.scene
        view.backgroundColor = Theme.uiStage
        view.antialiasingMode = .multisampling4X
        view.autoenablesDefaultLighting = false
        view.rendersContinuously = true
        eye.camera = SCNCamera()
        eye.camera!.fieldOfView = 34
        eye.camera!.zNear = 0.005
        eye.camera!.zFar = 400
        stage.scene.rootNode.addChildNode(eye)
        view.pointOfView = eye
        addSubview(view)
        person.geometry = SpinStage.silhouette
        person.castsShadow = false
        stage.scene.rootNode.addChildNode(person)
        stage.light(lumens: 1050, kelvin: 6500)
        view.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(panned(_:))))
        view.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityHint = "Plays its trick"
        ScreenshotMode.ease(view)
        pulse = Pulse { [weak self] l in self?.tick(l) }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() { super.layoutSubviews(); view.frame = bounds; aim() }

    func stop() { pulse?.stop(); pulse = nil; sound.stop() }

    func show(_ m: String, size: Float, person p: Bool) {
        wantsPerson = p
        accessibilityLabel = StageModels.name(m)
        if m != model {
            stage.remove(id)
            model = m
            id = UUID()
            guard stage.add(id, model: m) != nil else { actor = nil; return }
            actor = StageActor(id: id, lib: Library.item(m), shape: StageModels.shape(m), at: .zero, lift: 0, size: size,
                               floats: StageModels.usualLift(m) > 0, entrance: .there)
        }
        if let a = actor, abs(a.size - size) > 0.0001 { a.set(size: size) }
        aim()
    }

    /// Frames it with room to spare, and the person beside it if there's one to compare with.
    private func aim() {
        guard let a = actor else { return }
        let w = a.shape.x * a.size, l = a.shape.y * a.size, h = a.shape.z * a.size
        let round = max(w, l) / 2
        let floats = StageModels.usualLift(model) > 0
        a.lift = floats ? h * 0.35 : 0
        // a person beside an ant or a whale tells you nothing
        let compare = wantsPerson && h < 12 && max(h, l) > 0.25
        person.isHidden = !compare
        person.simdPosition = SIMD3<Float>(-(round + 0.55), 0.85, -round * 0.3)
        // the controls sit over the top corners, so the middle of the view is what has to hold it
        let tall = max(h + a.lift, compare ? 1.75 : 0), wide = compare ? round * 2 + 1.25 : round * 2.15
        let across = max(tall * 1.2, wide * (bounds.width > 0 ? Float(bounds.height / bounds.width) : 1) * 1.08)
        let d = across / 2 / tan(17 * .pi / 180)
        let mid = SIMD3<Float>(compare ? -0.42 : 0, tall * 0.48, 0)
        eye.simdPosition = mid + SIMD3<Float>(0, 0.22 * d, d)
        eye.simdLook(at: mid, up: SIMD3<Float>(0, 1, 0), localFront: SIMD3<Float>(0, 0, -1))
    }

    private func tick(_ l: CADisplayLink) {
        guard let a = actor, window != nil else { return }
        let dt = Float(last > 0 ? min(0.1, l.timestamp - last) : 1.0 / 60)
        last = l.timestamp
        if !held && !ScreenshotMode.on && !UIAccessibility.isReduceMotionEnabled { angle += dt * 0.5 }
        a.set(yaw: angle)
        for e in a.step(dt, world) { if case .voice(let v) = e { sound.play(v) } }
        stage.show(id, a.pose)
    }

    @objc private func panned(_ g: UIPanGestureRecognizer) {
        held = g.state == .began || g.state == .changed
        angle += Float(g.translation(in: view).x) * 0.012
        g.setTranslation(.zero, in: view)
    }

    @objc private func tapped() { _ = actor.map { a in a.perform("act").forEach { if case .voice(let v) = $0 { sound.play(v) } } } }

    override func accessibilityActivate() -> Bool { tapped(); return true }

    /// A grown-up of 1.7 m, cut out of grey card.
    private static let silhouette: SCNPlane = {
        let size = CGSize(width: 160, height: 400)
        let f = UIGraphicsImageRendererFormat(); f.scale = 2
        let image = UIGraphicsImageRenderer(size: size, format: f).image { _ in
            UIColor(white: 0.5, alpha: 0.42).setFill()
            UIBezierPath(ovalIn: CGRect(x: 57, y: 2, width: 46, height: 54)).fill()
            let body = UIBezierPath()
            body.move(to: CGPoint(x: 52, y: 64))
            body.addCurve(to: CGPoint(x: 22, y: 96), controlPoint1: CGPoint(x: 32, y: 66), controlPoint2: CGPoint(x: 24, y: 76))
            body.addLine(to: CGPoint(x: 14, y: 208)); body.addLine(to: CGPoint(x: 32, y: 210)); body.addLine(to: CGPoint(x: 46, y: 118))
            body.addLine(to: CGPoint(x: 46, y: 212)); body.addLine(to: CGPoint(x: 50, y: 396)); body.addLine(to: CGPoint(x: 74, y: 396))
            body.addLine(to: CGPoint(x: 80, y: 226)); body.addLine(to: CGPoint(x: 86, y: 396)); body.addLine(to: CGPoint(x: 110, y: 396))
            body.addLine(to: CGPoint(x: 114, y: 212)); body.addLine(to: CGPoint(x: 114, y: 118)); body.addLine(to: CGPoint(x: 128, y: 210))
            body.addLine(to: CGPoint(x: 146, y: 208)); body.addLine(to: CGPoint(x: 138, y: 96))
            body.addCurve(to: CGPoint(x: 108, y: 64), controlPoint1: CGPoint(x: 136, y: 76), controlPoint2: CGPoint(x: 128, y: 66))
            body.close()
            body.fill()
        }
        let p = SCNPlane(width: 0.68, height: 1.7)
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = image
        m.isDoubleSided = true
        m.writesToDepthBuffer = false
        p.materials = [m]
        return p
    }()
}
