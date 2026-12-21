import SwiftUI
import SceneKit

/// The interactive 3D cutaway: drag to turn, pinch to zoom; walls in the way fade out.
struct Room3DView: UIViewRepresentable {
    var room: Room
    var interactive = true
    var autoSpin = false

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView(frame: .zero)
        view.antialiasingMode = .multisampling4X
        view.backgroundColor = Theme.uiStage
        view.delegate = context.coordinator
        view.allowsCameraControl = interactive
        view.isUserInteractionEnabled = interactive
        view.accessibilityLabel = "3D model of \(room.name). Drag to turn it."
        context.coordinator.load(room, into: view, autoSpin: autoSpin)
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) {
        if context.coordinator.room != room { context.coordinator.load(room, into: view, autoSpin: autoSpin) }
    }

    final class Coordinator: NSObject, SCNSceneRendererDelegate {
        var room: Room?
        var built: RoomScene.Built?

        func load(_ room: Room, into view: SCNView, autoSpin: Bool) {
            let keepCamera = self.room?.id == room.id ? view.pointOfView?.simdTransform : nil
            self.room = room
            let b = RoomScene.build(room)
            built = b
            let size = view.bounds.size
            RoomScene.place(b, aspect: size.height > 0 ? Float(size.width / size.height) : 0.8, azimuth: -135)
            if let t = keepCamera { b.camera.simdTransform = t }
            b.scene.background.contents = nil          // on screen, the view's own colour, which follows dark mode
            view.scene = b.scene
            view.pointOfView = b.camera
            let ctl = view.defaultCameraController
            ctl.interactionMode = .orbitTurntable
            ctl.target = SCNVector3(b.target.x, b.target.y, b.target.z)
            ctl.inertiaEnabled = true
            ctl.maximumVerticalAngle = 80
            ctl.minimumVerticalAngle = 5
            if autoSpin {
                let spin = SCNAction.repeatForever(SCNAction.rotate(by: 2 * .pi, around: SCNVector3(0, 1, 0), duration: 40))
                let pivot = SCNNode()
                pivot.simdPosition = b.target
                b.scene.rootNode.addChildNode(pivot)
                let world = b.camera.simdWorldTransform
                pivot.addChildNode(b.camera)
                b.camera.simdWorldTransform = world
                pivot.runAction(spin)
                view.rendersContinuously = true
            }
            RoomScene.updateFade(b, camera: b.camera.simdWorldPosition, instant: true)
        }

        func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
            guard let b = built, let pov = renderer.pointOfView else { return }
            RoomScene.updateFade(b, camera: pov.simdWorldPosition)
        }
    }
}
