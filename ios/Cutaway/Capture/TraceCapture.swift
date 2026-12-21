import SwiftUI
import ARKit
import SceneKit
import UIKit

/// Room tracing for any iPhone, in three steps:
/// 1. corners: aim the ring at each corner where wall meets floor and tap. ARKit finds the floor; each corner is
///    where the camera's centre line meets it. Closing the room squares up corners that are nearly right angles.
/// 2. height: aim at the line where a wall meets the ceiling. The walls stand on the traced outline, so the
///    centre line meets one of them at a known height.
/// 3. openings: aim at one corner of a door or window, then the opposite corner, on the same wall.
final class TraceSession: NSObject, ObservableObject, ARSCNViewDelegate {
    enum Step { case corners, height, openings }

    @Published var step: Step = .corners
    @Published var floorFound = false
    @Published var aiming = false
    @Published var liveLength: Double? = nil
    /// Height above the floor where the centre line meets a wall, in the height and openings steps.
    @Published var liveHeight: Double? = nil
    @Published var nearStart = false
    @Published var cornerCount = 0
    @Published var openingCount = 0
    @Published var openingStarted = false
    @Published var notice: String? = nil
    @Published var height: Double = 2.4
    @Published var heightMeasured = false
    @Published var floorArea: Double = 0
    @Published var squared = false
    @Published var summary = ""

    let sceneView = ARSCNView(frame: .zero)
    private lazy var arSession: ARSession = sceneView.session      // read from the render thread
    private let lock = NSLock()
    private var floorY: Float = 0
    private var floorPlanes: [UUID: Float] = [:]
    private var floorHit: SIMD3<Float>? = nil
    private var aimWall: Geometry.WallHit? = nil
    private var corners: [Pt] = []
    private var tappedCorners: [Pt] = []            // as tapped, before squaring up
    private var openings: [Opening] = []
    private var openingStart: Geometry.WallHit? = nil
    private var lastPublish: TimeInterval = 0

    private let marks = SCNNode()
    private let reticle = SCNNode()
    private let wallReticle = SCNNode()
    private let live = SCNNode()
    private let heightBar = SCNNode()
    private let liveOpening = SCNNode()
    private var outlineNodes: [SCNNode] = []
    private var openingNodes: [SCNNode] = []
    private var startNode: SCNNode? = nil
    private let haptic = UIImpactFeedbackGenerator(style: .medium)

    override init() {
        super.init()
        _ = arSession
        sceneView.delegate = self
        sceneView.automaticallyUpdatesLighting = true
        sceneView.scene.rootNode.addChildNode(marks)
        let tape = Self.flat(Theme.uiTape)

        let ring = SCNTorus(ringRadius: 0.06, pipeRadius: 0.005)
        ring.materials = [tape]
        let dot = SCNCylinder(radius: 0.009, height: 0.001)
        dot.materials = [tape]
        reticle.addChildNode(SCNNode(geometry: ring))
        reticle.addChildNode(SCNNode(geometry: dot))
        reticle.isHidden = true
        marks.addChildNode(reticle)

        // The same ring stood up against a wall: its axis along the wall's normal.
        let upright = SCNNode()
        upright.eulerAngles.x = .pi / 2
        upright.addChildNode(SCNNode(geometry: ring))
        upright.addChildNode(SCNNode(geometry: dot))
        wallReticle.addChildNode(upright)
        wallReticle.isHidden = true
        marks.addChildNode(wallReticle)

        let bar = SCNBox(width: 1, height: 0.004, length: 0.012, chamferRadius: 0)
        bar.materials = [tape]
        live.geometry = bar
        live.isHidden = true
        marks.addChildNode(live)

        let post = SCNBox(width: 0.012, height: 1, length: 0.004, chamferRadius: 0)
        post.materials = [tape]
        heightBar.geometry = post
        heightBar.isHidden = true
        marks.addChildNode(heightBar)

        let pane = SCNPlane(width: 1, height: 1)
        pane.materials = [Self.flat(UIColor.systemOrange.withAlphaComponent(0.35), doubleSided: true)]
        liveOpening.geometry = pane
        liveOpening.isHidden = true
        marks.addChildNode(liveOpening)

        let coach = ARCoachingOverlayView()
        coach.session = sceneView.session
        coach.goal = .horizontalPlane
        coach.activatesAutomatically = true
        coach.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        sceneView.addSubview(coach)
    }

    private static func flat(_ color: UIColor, doubleSided: Bool = false) -> SCNMaterial {
        let m = SCNMaterial()
        m.diffuse.contents = color
        m.lightingModel = .constant
        m.isDoubleSided = doubleSided
        return m
    }

    func start() {
        let config = ARWorldTrackingConfiguration()
        config.planeDetection = [.horizontal]
        sceneView.session.run(config, options: [.resetTracking, .removeExistingAnchors])
        haptic.prepare()
    }

    func pause() { sceneView.session.pause() }

    // MARK: actions (main thread)

    func addCorner() {
        lock.lock(); let h = floorHit; lock.unlock()
        guard let p = h else { return }
        let pt = Pt(x: Double(p.x), y: Double(p.z))
        if corners.count >= 3, pt.distance(to: corners[0]) < 0.15 { closeRoom(); return }
        lock.lock(); corners.append(pt); lock.unlock()
        redrawOutline(closed: false)
        cornerCount = corners.count
        haptic.impactOccurred()
    }

    func closeRoom() {
        guard corners.count >= 3 else { return }
        let square = UserDefaults.standard.object(forKey: "squareCorners") as? Bool ?? true
        lock.lock()
        tappedCorners = corners
        if square { corners = Geometry.squaredUp(corners) }
        step = .height
        lock.unlock()
        squared = corners != tappedCorners
        redrawOutline(closed: true)
        floorArea = Geometry.area(corners)
        live.isHidden = true
        reticle.isHidden = true
        notice = nil
        haptic.impactOccurred()
    }

    /// Put the corners back exactly where they were tapped.
    func keepCornersAsTapped() {
        lock.lock(); corners = tappedCorners; lock.unlock()
        squared = false
        redrawOutline(closed: true)
        floorArea = Geometry.area(corners)
    }

    func setHeightFromAim() {
        lock.lock(); let h = aimWall; lock.unlock()
        guard let h, h.z > 1.5, h.z < 6 else {
            notice = "Aim at the line where a wall meets the ceiling."
            return
        }
        height = (h.z * 100).rounded() / 100
        heightMeasured = true
        goToOpenings()
        haptic.impactOccurred()
    }

    func useTypedHeight() {
        heightMeasured = false
        goToOpenings()
    }

    private func goToOpenings() {
        lock.lock(); step = .openings; lock.unlock()
        heightBar.isHidden = true
        notice = nil
    }

    func markOpeningCorner() {
        lock.lock(); let aimed = aimWall; lock.unlock()
        guard let h = aimed else { return }
        if let first = openingStart {
            switch Geometry.opening(from: first, h, roomHeight: height) {
            case .success(let o):
                openings.append(o)
                addOpeningNode(o)
                clearOpeningStart()
                openingCount = openings.count
                summary = Self.describe(openings)
                notice = nil
            case .failure(let problem):
                notice = problem.message
                if problem == .differentWalls { startOpening(at: h) }
            }
        } else {
            startOpening(at: h)
            notice = "Now aim at the opposite corner."
        }
        haptic.impactOccurred()
    }

    private func startOpening(at h: Geometry.WallHit) {
        openingStart = h
        openingStarted = true
        startNode?.removeFromParentNode()
        let n = SCNNode(geometry: SCNSphere(radius: 0.02))
        n.geometry?.materials = [Self.flat(.systemOrange)]
        n.simdPosition = point(on: h)
        marks.addChildNode(n)
        startNode = n
    }

    private func clearOpeningStart() {
        openingStart = nil
        openingStarted = false
        startNode?.removeFromParentNode()
        startNode = nil
        liveOpening.isHidden = true
    }

    func undo() {
        switch step {
        case .corners:
            guard !corners.isEmpty else { return }
            lock.lock(); corners.removeLast(); lock.unlock()
            redrawOutline(closed: false)
            cornerCount = corners.count
        case .height:                                         // reopen the room
            lock.lock(); corners = tappedCorners; step = .corners; lock.unlock()
            squared = false
            heightBar.isHidden = true
            wallReticle.isHidden = true
            redrawOutline(closed: false)
            cornerCount = corners.count
        case .openings:
            if openingStart != nil {
                clearOpeningStart()
                notice = nil
            } else if !openings.isEmpty {
                openings.removeLast()
                openingNodes.popLast()?.removeFromParentNode()
                openingCount = openings.count
                summary = Self.describe(openings)
            } else {
                lock.lock(); step = .height; lock.unlock()
            }
        }
    }

    func makeRoom(name: String) -> Room {
        let n = corners.count
        let evidence: Evidence = heightMeasured ? .measured : .estimated
        let walls = (0..<n).map { Wall(a: corners[$0], b: corners[($0 + 1) % n], height: height, evidence: evidence) }
        let fitted = openings.map { o -> Opening in
            var o = o
            o.height = max(0.1, min(o.height, height - o.bottom))
            return o
        }
        let room = Room(name: name, source: .traced, height: height, floor: corners, walls: walls, openings: fitted, items: [])
        return Geometry.normalized(room)
    }

    static func describe(_ openings: [Opening]) -> String {
        let doors = openings.filter { $0.kind == .door }.count
        let windows = openings.filter { $0.kind == .window }.count
        let gaps = openings.filter { $0.kind == .opening }.count
        var parts: [String] = []
        if doors > 0 { parts.append(doors == 1 ? "1 door" : "\(doors) doors") }
        if windows > 0 { parts.append(windows == 1 ? "1 window" : "\(windows) windows") }
        if gaps > 0 { parts.append(gaps == 1 ? "1 opening" : "\(gaps) openings") }
        return parts.joined(separator: ", ")
    }

    // MARK: drawing helpers

    private var currentFloorY: Float { lock.lock(); defer { lock.unlock() }; return floorY }

    private func floorPoint(_ p: Pt, lift: Float = 0.002) -> SIMD3<Float> {
        SIMD3<Float>(Float(p.x), currentFloorY + lift, Float(p.y))
    }

    private func wallFrame(_ i: Int) -> (a: Pt, d: Pt) {
        let a = corners[i], b = corners[(i + 1) % corners.count]
        return (a, (b - a).normalized)
    }

    private func point(on h: Geometry.WallHit) -> SIMD3<Float> {
        let f = wallFrame(h.wall)
        let p = f.a + f.d * h.u
        return SIMD3<Float>(Float(p.x), currentFloorY + Float(h.z), Float(p.y))
    }

    /// Turn a node about the vertical so its x axis runs along a plan direction.
    private func face(_ node: SCNNode, along d: Pt) {
        node.eulerAngles.y = Float(atan2(-d.y, d.x))
    }

    private func redrawOutline(closed: Bool) {
        outlineNodes.forEach { $0.removeFromParentNode() }
        outlineNodes.removeAll()
        for p in corners {
            let n = SCNNode(geometry: SCNSphere(radius: 0.015))
            n.geometry?.materials = [Self.flat(Theme.uiTape)]
            n.simdPosition = floorPoint(p, lift: 0.015)
            marks.addChildNode(n)
            outlineNodes.append(n)
        }
        let count = corners.count
        let segments = closed ? count : max(0, count - 1)
        for i in 0..<segments { addSegment(corners[i], corners[(i + 1) % count]) }
    }

    private func addSegment(_ a: Pt, _ b: Pt) {
        let node = SCNNode()
        let bar = SCNNode(geometry: SCNBox(width: CGFloat(a.distance(to: b)), height: 0.004, length: 0.012, chamferRadius: 0))
        bar.geometry?.materials = [Self.flat(Theme.uiTape)]
        bar.simdPosition = floorPoint((a + b) * 0.5)
        face(bar, along: b - a)
        node.addChildNode(bar)
        let units = UnitSystem(rawValue: UserDefaults.standard.string(forKey: "units") ?? "") ?? .localDefault
        let text = SCNText(string: Fmt.length(a.distance(to: b), units), extrusionDepth: 0)
        text.font = UIFont.systemFont(ofSize: 10, weight: .bold)
        text.flatness = 0.2
        text.materials = [Self.flat(.white)]
        let label = SCNNode(geometry: text)
        let (lo, hi) = label.boundingBox
        label.pivot = SCNMatrix4MakeTranslation((lo.x + hi.x) / 2, (lo.y + hi.y) / 2, 0)
        label.scale = SCNVector3(0.0045, 0.0045, 0.0045)
        label.simdPosition = floorPoint((a + b) * 0.5, lift: 0.06)
        label.constraints = [SCNBillboardConstraint()]
        node.addChildNode(label)
        marks.addChildNode(node)
        outlineNodes.append(node)
    }

    private func addOpeningNode(_ o: Opening) {
        let f = wallFrame(o.wall)
        let mid = f.a + f.d * o.offset
        let pane = SCNPlane(width: CGFloat(o.width), height: CGFloat(o.height))
        let color: UIColor = o.kind == .window ? .systemTeal : .systemOrange
        pane.materials = [Self.flat(color.withAlphaComponent(0.4), doubleSided: true)]
        let n = SCNNode(geometry: pane)
        n.simdPosition = SIMD3<Float>(Float(mid.x), currentFloorY + Float(o.bottom + o.height / 2), Float(mid.y))
        face(n, along: f.d)
        marks.addChildNode(n)
        openingNodes.append(n)
    }

    // MARK: ARKit callbacks (render thread)

    func renderer(_ renderer: SCNSceneRenderer, didAdd node: SCNNode, for anchor: ARAnchor) { consider(anchor) }
    func renderer(_ renderer: SCNSceneRenderer, didUpdate node: SCNNode, for anchor: ARAnchor) { consider(anchor) }

    private func consider(_ anchor: ARAnchor) {
        guard let plane = anchor as? ARPlaneAnchor, plane.alignment == .horizontal else { return }
        if ARPlaneAnchor.isClassificationSupported {
            switch plane.classification {
            case .table, .seat, .ceiling: return
            default: break
            }
        }
        guard plane.planeExtent.width * plane.planeExtent.height > 0.25 else { return }
        let y = (plane.transform * SIMD4<Float>(plane.center.x, plane.center.y, plane.center.z, 1)).y
        lock.lock()
        floorPlanes[plane.identifier] = y
        floorY = floorPlanes.values.min() ?? y
        lock.unlock()
        if !floorFound { Task { @MainActor in self.floorFound = true } }
    }

    func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
        guard let frame = arSession.currentFrame else { return }
        lock.lock()
        let haveFloor = !floorPlanes.isEmpty, fy = floorY, step = self.step, pts = corners, start = openingStart
        lock.unlock()
        let t = frame.camera.transform
        let origin = SIMD3<Float>(t.columns.3.x, t.columns.3.y, t.columns.3.z)
        let forward = -SIMD3<Float>(t.columns.2.x, t.columns.2.y, t.columns.2.z)

        var floorAim: SIMD3<Float>? = nil
        var wall: Geometry.WallHit? = nil
        var near = false
        var length: Double? = nil
        var lift: Double? = nil

        switch step {
        case .corners:
            if haveFloor, forward.y < -0.08 {
                let k = (fy - origin.y) / forward.y
                if k > 0.1, k < 12 { floorAim = origin + forward * k }
            }
            if var q = floorAim {
                let pt = Pt(x: Double(q.x), y: Double(q.z))
                if pts.count >= 3, pt.distance(to: pts[0]) < 0.15 {
                    near = true
                    q = SIMD3<Float>(Float(pts[0].x), fy, Float(pts[0].y))
                    floorAim = q
                }
                if let last = pts.last {
                    let end = Pt(x: Double(q.x), y: Double(q.z))
                    length = last.distance(to: end)
                }
            }
        case .height, .openings:
            if pts.count >= 3 {
                wall = Geometry.wallHit(origin: SIMD3<Double>(Double(origin.x), Double(origin.y), Double(origin.z)),
                                        direction: SIMD3<Double>(Double(forward.x), Double(forward.y), Double(forward.z)),
                                        floorY: Double(fy), outline: pts)
            }
            lift = wall.map { $0.z }
        }
        lock.lock(); floorHit = floorAim; aimWall = wall; lock.unlock()

        // Floor ring and the live tape between the last corner and the ring.
        reticle.isHidden = floorAim == nil
        if let q = floorAim { reticle.simdPosition = SIMD3<Float>(q.x, fy + 0.002, q.z) }
        if let q = floorAim, let last = pts.last, step == .corners, let len = length {
            let end = Pt(x: Double(q.x), y: Double(q.z))
            live.isHidden = false
            live.scale = SCNVector3(Float(max(0.001, len)), 1, 1)
            live.simdPosition = SIMD3<Float>(Float((last.x + end.x) / 2), fy + 0.002, Float((last.y + end.y) / 2))
            face(live, along: end - last)
        } else {
            live.isHidden = true
        }

        // Wall ring, the tape up the wall for the height, and the live door or window outline.
        if let h = wall, h.wall < pts.count {
            let a = pts[h.wall], d = (pts[(h.wall + 1) % pts.count] - a).normalized
            let p = a + d * h.u
            let z = Float(max(0, h.z))
            wallReticle.isHidden = false
            wallReticle.simdPosition = SIMD3<Float>(Float(p.x), fy + z, Float(p.y))
            face(wallReticle, along: d)
            if step == .height, h.z > 0.05 {
                heightBar.isHidden = false
                heightBar.scale = SCNVector3(1, Float(h.z), 1)
                heightBar.simdPosition = SIMD3<Float>(Float(p.x), fy + Float(h.z) / 2, Float(p.y))
                face(heightBar, along: d)
            } else {
                heightBar.isHidden = true
            }
            if step == .openings, let s = start, s.wall == h.wall {
                let u0 = min(s.u, h.u), u1 = max(s.u, h.u)
                let z0 = max(0, min(s.z, h.z)), z1 = max(s.z, h.z)
                let mid = a + d * ((u0 + u1) / 2)
                liveOpening.isHidden = u1 - u0 < 0.02 || z1 - z0 < 0.02
                liveOpening.scale = SCNVector3(Float(max(0.01, u1 - u0)), Float(max(0.01, z1 - z0)), 1)
                liveOpening.simdPosition = SIMD3<Float>(Float(mid.x), fy + Float((z0 + z1) / 2), Float(mid.y))
                face(liveOpening, along: d)
            } else {
                liveOpening.isHidden = true
            }
        } else {
            wallReticle.isHidden = true
            heightBar.isHidden = true
            liveOpening.isHidden = true
        }

        if time - lastPublish > 0.08 {
            lastPublish = time
            let aimingNow = floorAim != nil || wall != nil
            let lengthNow = length, liftNow = lift, nearNow = near      // copies: the main actor reads them later
            Task { @MainActor in
                if self.aiming != aimingNow { self.aiming = aimingNow }
                self.liveLength = lengthNow
                self.liveHeight = liftNow
                if self.nearStart != nearNow { self.nearStart = nearNow }
            }
        }
    }

    func session(_ session: ARSession, cameraDidChangeTrackingState camera: ARCamera) {
        let message: String?
        switch camera.trackingState {
        case .normal: message = nil
        case .notAvailable: message = "Tracking isn't available right now."
        case .limited(let reason):
            switch reason {
            case .excessiveMotion: message = "Slow down a little."
            case .insufficientFeatures: message = "Point at something with more detail, and turn on a light."
            case .initializing, .relocalizing: message = "Hold on, finding your place."
            @unknown default: message = "Move slowly."
            }
        }
        Task { @MainActor in self.notice = message }
    }
}

struct TraceARView: UIViewRepresentable {
    let session: TraceSession
    func makeUIView(context: Context) -> ARSCNView { session.sceneView }
    func updateUIView(_ uiView: ARSCNView, context: Context) {}
}

/// The tracing screen: a tape-measure readout up top, one big button below.
struct TraceScanView: View {
    @StateObject var session = TraceSession()
    @AppStorage("units") var unitsRaw = UnitSystem.localDefault.rawValue
    @State var typing = false
    var onDone: (Room) -> Void
    var onCancel: () -> Void
    private var units: UnitSystem { UnitSystem(rawValue: unitsRaw) ?? .metric }

    /// Explicit, so the AR session is made once by @StateObject rather than on every redraw.
    init(onDone: @escaping (Room) -> Void, onCancel: @escaping () -> Void) {
        self.onDone = onDone
        self.onCancel = onCancel
    }

    var body: some View {
        ZStack {
            TraceARView(session: session).ignoresSafeArea()
            if session.floorFound {
                Image(systemName: "plus").font(.system(size: 18, weight: .light)).foregroundStyle(.white.opacity(0.8))
                    .accessibilityHidden(true)
            }
            VStack(spacing: 12) {
                HStack {
                    Button("Cancel", action: onCancel).buttonStyle(.bordered).tint(.white)
                    Spacer()
                    if session.cornerCount > 0 || session.step != .corners {
                        Button { session.undo() } label: { Label("Undo", systemImage: "arrow.uturn.backward") }
                            .buttonStyle(.bordered).tint(.white)
                    }
                }
                if let reading = readout {
                    Text(reading.text)
                        .font(Theme.numbers(44, relativeTo: .largeTitle)).monospacedDigit()
                        .padding(.horizontal, 18).padding(.vertical, 4)
                        .background(Theme.tape).foregroundStyle(Theme.ink)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.ink, lineWidth: 2))
                        .accessibilityLabel(reading.spoken)
                }
                Spacer()
                panel
            }
            .padding()
        }
        .onAppear { session.start() }
        .onDisappear { session.pause() }
    }

    private var readout: (text: String, spoken: String)? {
        switch session.step {
        case .corners:
            guard let len = session.liveLength else { return nil }
            return (Fmt.length(len, units), "Wall so far: \(Fmt.length(len, units))")
        case .height:
            guard let z = session.liveHeight, z > 0.3, z < 6 else { return nil }
            return (Fmt.length(z, units), "Height here: \(Fmt.length(z, units))")
        case .openings:
            guard session.openingStarted, let z = session.liveHeight else { return nil }
            return (Fmt.length(max(0, z), units), "Height of this corner: \(Fmt.length(max(0, z), units))")
        }
    }

    @ViewBuilder private var panel: some View {
        VStack(alignment: .leading, spacing: 12) {
            steps
            Text(instruction).font(.headline)
            if let notice = session.notice { Text(notice).font(.subheadline).foregroundStyle(.secondary) }
            switch session.step {
            case .corners:
                Button(session.nearStart ? "Close the room" : (session.cornerCount == 0 ? "Add first corner" : "Add corner")) {
                    session.addCorner()
                }
                .buttonStyle(TapeButtonStyle()).disabled(!session.aiming)
                if session.cornerCount >= 3 && !session.nearStart {
                    Button("Close the room") { session.closeRoom() }.frame(maxWidth: .infinity)
                }
            case .height:
                Text("Floor \(Fmt.area(session.floorArea, units))" + (session.squared ? ", corners squared up" : ""))
                    .font(.subheadline).foregroundStyle(.secondary)
                if typing {
                    HStack {
                        Text("Ceiling height")
                        Spacer()
                        Text(Fmt.length(session.height, units)).font(Theme.numbers(28)).monospacedDigit()
                    }
                    Slider(value: $session.height, in: 1.9...4.5, step: units == .imperial ? 0.0254 : 0.01)
                        .accessibilityLabel("Ceiling height")
                        .accessibilityValue(Fmt.length(session.height, units))
                    Button("Next: doors and windows") { session.useTypedHeight() }.buttonStyle(TapeButtonStyle())
                } else {
                    Button("Set ceiling height") { session.setHeightFromAim() }
                        .buttonStyle(TapeButtonStyle())
                        .disabled(!(session.liveHeight.map { $0 > 1.5 && $0 < 6 } ?? false))
                    HStack {
                        Button("Can't see the top? Set it by hand") { typing = true }
                        if session.squared {
                            Spacer()
                            Button("Keep corners as tapped") { session.keepCornersAsTapped() }
                        }
                    }
                    .font(.footnote)
                }
            case .openings:
                if !session.summary.isEmpty {
                    Text(session.summary).font(.subheadline).foregroundStyle(.secondary)
                }
                Button(session.openingStarted ? "Mark the opposite corner" : "Mark a corner") { session.markOpeningCorner() }
                    .buttonStyle(TapeButtonStyle()).disabled(!session.aiming)
                Button(session.openingCount == 0 ? "No doors or windows, save" : "Save room") {
                    onDone(session.makeRoom(name: ""))
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(16)
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    /// The three stages, in order, with the current one marked like a strip of tape.
    private var steps: some View {
        let all: [(TraceSession.Step, String)] = [(.corners, "Corners"), (.height, "Ceiling"), (.openings, "Doors, windows")]
        let current = all.firstIndex { $0.0 == session.step } ?? 0
        return HStack(spacing: 0) {
            ForEach(all.indices, id: \.self) { i in
                Text("\(i + 1)  \(all[i].1)")
                    .font(Theme.heading(16, relativeTo: .subheadline))
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .foregroundStyle(i == current ? Theme.ink : (i < current ? Color.primary : Color.secondary))
                    .frame(maxWidth: .infinity, minHeight: 28)
                    .background(i == current ? Theme.tape : Color.clear)
                    .overlay(alignment: .leading) { if i > 0 { Rectangle().fill(Color.primary.opacity(0.35)).frame(width: 1) } }
            }
        }
        .overlay(Rectangle().strokeBorder(Color.primary.opacity(0.6), lineWidth: 1))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(current + 1) of 3: \(all[current].1)")
    }

    private var instruction: String {
        if !session.floorFound { return "Move your phone slowly so Cutaway can find the floor." }
        switch session.step {
        case .corners:
            if !session.aiming { return "Tilt your phone down towards the floor." }
            if session.cornerCount == 0 { return "Aim the ring at a corner where the wall meets the floor." }
            if session.nearStart { return "You're back at the first corner." }
            return "Walk to the next corner and aim at it. \(session.cornerCount) so far."
        case .height:
            return typing ? "How high is the ceiling? Most rooms are about 2.4 m (8 ft)."
                          : "Aim at the line where a wall meets the ceiling."
        case .openings:
            return session.openingStarted ? "Aim at the opposite corner of the same door or window."
                                          : "Doors and windows: aim at one corner, then the opposite corner."
        }
    }
}
