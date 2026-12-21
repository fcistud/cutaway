import SwiftUI
import SceneKit

/// The interactive 3D cutaway: drag to turn, pinch to zoom; walls in the way fade out.
struct Room3DView: UIViewRepresentable {
    var room: Room
    var interactive = true
    var autoSpin = false
    /// Above 1 brings the camera closer than the framing that keeps the whole room in view from every side.
    var zoom: Float = 1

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
        view.onResize = { [weak coordinator, weak view] size in
            guard let view = view else { return }
            coordinator?.resized(to: size, in: view)
        }
        coordinator.load(room, into: view, autoSpin: autoSpin, zoom: zoom)
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) {
        if context.coordinator.room != room { context.coordinator.load(room, into: view, autoSpin: autoSpin, zoom: zoom) }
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

    final class Coordinator: NSObject, SCNSceneRendererDelegate {
        var room: Room?
        var built: RoomScene.Built?
        private var autoSpin = false
        private var zoom: Float = 1
        private var pivot: SCNNode?
        /// Where the camera was put, to tell whether someone has turned the room since.
        private var placed: simd_float4x4?

        func load(_ room: Room, into view: SCNView, autoSpin: Bool, zoom: Float) {
            let keepCamera = self.room?.id == room.id ? view.pointOfView?.simdTransform : nil
            self.room = room
            self.autoSpin = autoSpin
            self.zoom = zoom
            pivot = nil
            let b = RoomScene.build(room)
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
    }
}
