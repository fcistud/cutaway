import SwiftUI
import SceneKit

/// The interactive 3D cutaway: drag to turn, pinch to zoom; walls in the way fade out. Tap a thing to select it;
/// drag something you're trying to move it across the floor.
struct Room3DView: UIViewRepresentable {
    var room: Room
    var interactive = true
    var autoSpin = false
    /// Above 1 brings the camera closer than the framing that keeps the whole room in view from every side.
    var zoom: Float = 1
    var selected: Binding<UUID?>? = nil
    var onChange: ((Room) -> Void)? = nil

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> SCNView {
        let view = StageView(frame: .zero)
        view.antialiasingMode = .multisampling4X
        view.backgroundColor = Theme.uiStage
        view.delegate = context.coordinator
        view.allowsCameraControl = interactive
        view.isUserInteractionEnabled = interactive
        view.accessibilityLabel = "3D model of \(room.name). Drag to turn it."
        let coordinator = context.coordinator
        coordinator.parent = self
        view.onResize = { [weak coordinator, weak view] size in
            guard let view = view else { return }
            coordinator?.resized(to: size, in: view)
        }
        coordinator.load(room, into: view, autoSpin: autoSpin, zoom: zoom, selected: selected?.wrappedValue)
        if interactive && selected != nil { coordinator.attachGestures(to: view) }
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) {
        context.coordinator.parent = self
        let sel = selected?.wrappedValue
        if context.coordinator.room != room || context.coordinator.selected != sel {
            context.coordinator.load(room, into: view, autoSpin: autoSpin, zoom: zoom, selected: sel)
        }
    }

    /// Tells the coordinator when SwiftUI gives the view its real size, so the room can be framed for that shape.
    final class StageView: SCNView {
        var onResize: ((CGSize) -> Void)?
        private var lastSize = CGSize.zero

        override func layoutSubviews() {
            super.layoutSubviews()
            guard bounds.width > 0, bounds.height > 0, bounds.size != lastSize else { return }
            lastSize = bounds.size
            onResize?(bounds.size)
        }
    }

    final class Coordinator: NSObject, SCNSceneRendererDelegate, UIGestureRecognizerDelegate {
        var parent: Room3DView?
        var room: Room?
        var selected: UUID?
        var built: RoomScene.Built?
        private var autoSpin = false
        private var zoom: Float = 1
        private var pivot: SCNNode?
        /// Where the camera was put, to tell whether someone has turned the room since.
        private var placed: simd_float4x4?
        private weak var view: SCNView?
        private var drag: (id: UUID, node: SCNNode, offset: SIMD3<Float>, floorY: Float)?

        func load(_ room: Room, into view: SCNView, autoSpin: Bool, zoom: Float, selected: UUID?) {
            self.view = view
            let keepCamera = self.room?.id == room.id ? view.pointOfView?.simdTransform : nil
            self.room = room
            self.selected = selected
            self.autoSpin = autoSpin
            self.zoom = zoom
            pivot = nil
            let b = RoomScene.build(room, selected: selected)
            built = b
            frame(b, size: view.bounds.size, in: view)
            if let t = keepCamera { b.camera.simdTransform = t; placed = nil }
            b.scene.background.contents = nil          // on screen, the view's own colour, which follows dark mode
            view.scene = b.scene
            view.pointOfView = b.camera
            let ctl = view.defaultCameraController
            ctl.interactionMode = .orbitTurntable
            ctl.target = SCNVector3(b.lookAt.x, b.lookAt.y, b.lookAt.z)
            ctl.inertiaEnabled = true
            ctl.maximumVerticalAngle = 80
            ctl.minimumVerticalAngle = 5
            if autoSpin {
                startSpin(b)
                view.rendersContinuously = true
            }
            RoomScene.updateFade(b, camera: b.camera.simdWorldPosition, instant: true)
        }

        /// The dollhouse view of the whole room, for a view of this shape: centred when it stays put, framed to
        /// hold from every side when it spins.
        private func frame(_ b: RoomScene.Built, size: CGSize, in view: SCNView) {
            RoomScene.place(b, aspect: size.width > 0 && size.height > 0 ? Float(size.width / size.height) : 0.8,
                            azimuth: -135, centred: !autoSpin)
            if zoom != 1 { b.camera.simdPosition = b.lookAt + (b.camera.simdPosition - b.lookAt) / zoom }
            view.defaultCameraController.target = SCNVector3(b.lookAt.x, b.lookAt.y, b.lookAt.z)
            placed = b.camera.simdTransform
        }

        /// The view got its size (or turned): frame the room again, unless someone has already moved the camera.
        func resized(to size: CGSize, in view: SCNView) {
            guard let b = built else { return }
            if autoSpin {
                stopSpin(b)
            } else if view.pointOfView !== b.camera || placed == nil || b.camera.simdTransform != placed! {
                return
            }
            frame(b, size: size, in: view)
            if autoSpin { startSpin(b) }
            RoomScene.updateFade(b, camera: b.camera.simdWorldPosition, instant: true)
        }

        private func startSpin(_ b: RoomScene.Built) {
            let p = SCNNode()
            p.simdPosition = b.target
            b.scene.rootNode.addChildNode(p)
            let world = b.camera.simdWorldTransform
            p.addChildNode(b.camera)
            b.camera.simdWorldTransform = world
            p.runAction(SCNAction.repeatForever(SCNAction.rotate(by: 2 * .pi, around: SCNVector3(0, 1, 0), duration: 40)))
            pivot = p
        }

        private func stopSpin(_ b: RoomScene.Built) {
            guard let p = pivot else { return }
            p.removeAllActions()
            b.scene.rootNode.addChildNode(b.camera)
            p.removeFromParentNode()
            pivot = nil
        }

        func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
            guard let b = built, let pov = renderer.pointOfView else { return }
            RoomScene.updateFade(b, camera: pov.simdWorldPosition)
        }

        // MARK: selecting and moving things

        func attachGestures(to view: SCNView) {
            let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
            view.addGestureRecognizer(tap)
            let pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))
            pan.maximumNumberOfTouches = 1
            pan.delegate = self
            for g in view.gestureRecognizers ?? [] where g !== pan && g !== tap {
                if g is UIPanGestureRecognizer { g.require(toFail: pan) }
                if let t = g as? UITapGestureRecognizer, t.numberOfTapsRequired == 2 { tap.require(toFail: t) }
            }
            view.addGestureRecognizer(pan)
        }

        /// The item under a point on screen, by the name its node carries.
        private func itemID(at point: CGPoint, in view: SCNView) -> UUID? {
            for hit in view.hitTest(point, options: [.searchMode: SCNHitTestSearchMode.all.rawValue, .ignoreHiddenNodes: true]) {
                var n: SCNNode? = hit.node
                while let node = n {
                    if let name = node.name, let id = UUID(uuidString: name) { return id }
                    n = node.parent
                }
            }
            return nil
        }

        @objc func tapped(_ g: UITapGestureRecognizer) {
            guard let view = view else { return }
            let id = itemID(at: g.location(in: view), in: view)
            parent?.selected?.wrappedValue = id
        }

        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard let view = view, let room = room, let id = itemID(at: g.location(in: view), in: view),
                  let it = room.items.first(where: { $0.id == id }), it.planned else { return false }
            return true
        }

        /// Where a point on screen meets the horizontal plane at height y.
        private func floorPoint(_ p: CGPoint, y: Float, in view: SCNView) -> SIMD3<Float>? {
            let near = view.unprojectPoint(SCNVector3(Float(p.x), Float(p.y), 0))
            let far = view.unprojectPoint(SCNVector3(Float(p.x), Float(p.y), 1))
            let a = SIMD3<Float>(near.x, near.y, near.z), b = SIMD3<Float>(far.x, far.y, far.z)
            let d = b - a
            guard abs(d.y) > 1e-6 else { return nil }
            let t = (y - a.y) / d.y
            guard t > 0 else { return nil }
            return a + d * t
        }

        @objc func panned(_ g: UIPanGestureRecognizer) {
            guard let view = view, let b = built, var room = room else { return }
            let p = g.location(in: view)
            switch g.state {
            case .began:
                guard let id = itemID(at: p, in: view), let it = room.items.first(where: { $0.id == id }),
                      let node = b.scene.rootNode.childNode(withName: id.uuidString, recursively: false),
                      let hit = floorPoint(p, y: Float(it.bottom), in: view) else { return }
                drag = (id, node, node.simdPosition - hit, Float(it.bottom))
                parent?.selected?.wrappedValue = id
                // the floor outline under it moves too
                b.scene.rootNode.childNodes.filter { $0.geometry is SCNBox && $0.renderingOrder == -1 }.forEach { $0.isHidden = true }
            case .changed:
                guard let d = drag, let hit = floorPoint(p, y: d.floorY, in: view) else { return }
                d.node.simdPosition = hit + d.offset
            case .ended, .cancelled:
                guard let d = drag else { return }
                drag = nil
                if let i = room.items.firstIndex(where: { $0.id == d.id }) {
                    room.items[i].x = Double(d.node.simdPosition.x)
                    room.items[i].y = Double(d.node.simdPosition.z)
                    parent?.onChange?(room)
                }
            default: break
            }
        }
    }
}
