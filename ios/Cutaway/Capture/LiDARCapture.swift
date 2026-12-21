import SwiftUI
import RoomPlan
import simd

/// Apple's LiDAR room scanner (RoomPlan), for iPhone Pro models.
/// RoomCaptureViewDelegate requires NSCoding, which UIViewController already provides.
final class LiDARCaptureController: UIViewController, RoomCaptureViewDelegate {
    var onFinished: ((CapturedRoom) -> Void)?
    var onFailed: ((String) -> Void)?
    private var captureView: RoomCaptureView?
    private var running = false

    init() { super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        let v = RoomCaptureView(frame: view.bounds)
        v.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        v.delegate = self
        view.addSubview(v)
        captureView = v
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !running, let v = captureView else { return }
        v.captureSession.run(configuration: RoomCaptureSession.Configuration())
        running = true
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        stop()
    }

    func stop() {
        guard running, let v = captureView else { return }
        v.captureSession.stop()
        running = false
    }

    func captureView(shouldPresent roomDataForProcessing: CapturedRoomData, error: Error?) -> Bool { true }

    func captureView(didPresent processedResult: CapturedRoom, error: Error?) {
        if let error = error { onFailed?(error.localizedDescription); return }
        onFinished?(processedResult)
    }
}

struct LiDARCaptureView: UIViewControllerRepresentable {
    var stopRequested: Bool
    var onFinished: (CapturedRoom) -> Void
    var onFailed: (String) -> Void

    func makeUIViewController(context: Context) -> LiDARCaptureController {
        let vc = LiDARCaptureController()
        vc.onFinished = onFinished
        vc.onFailed = onFailed
        return vc
    }

    func updateUIViewController(_ vc: LiDARCaptureController, context: Context) {
        if stopRequested { vc.stop() }
    }
}

/// Turns RoomPlan's result into a Cutaway room: plan coordinates in metres, evidence from RoomPlan's confidence.
enum RoomPlanConverter {
    private static let kinds: [String: ItemKind] = [
        "storage": .storage, "refrigerator": .fridge, "stove": .stove, "bed": .bed, "sink": .sink,
        "washerDryer": .washer, "toilet": .toilet, "bathtub": .bathtub, "oven": .oven, "dishwasher": .dishwasher,
        "table": .table, "sofa": .sofa, "chair": .chair, "fireplace": .fireplace, "television": .tv, "stairs": .stairs,
    ]

    private static func position(_ t: simd_float4x4) -> SIMD3<Float> { SIMD3<Float>(t.columns.3.x, t.columns.3.y, t.columns.3.z) }
    private static func xAxis(_ t: simd_float4x4) -> SIMD3<Float> { simd_normalize(SIMD3<Float>(t.columns.0.x, t.columns.0.y, t.columns.0.z)) }
    private static func evidence(_ c: CapturedRoom.Confidence) -> Evidence {
        switch String(describing: c) {
        case "high": return .measured
        case "low": return .guessed
        default: return .estimated
        }
    }
    private static func caseName(_ value: Any) -> String {
        let s = String(describing: value)
        return s.split(separator: "(").first.map(String.init) ?? s
    }

    static func room(from cr: CapturedRoom, name: String) -> Room {
        let floorY: Float = cr.floors.first.map { position($0.transform).y }
            ?? cr.walls.map { position($0.transform).y - $0.dimensions.y / 2 }.min() ?? 0

        var walls: [Wall] = []
        for w in cr.walls {
            let c = position(w.transform), x = xAxis(w.transform), half = w.dimensions.x / 2
            let a = c - x * half, b = c + x * half
            let ev = evidence(w.confidence)
            walls.append(Wall(a: Pt(x: Double(a.x), y: Double(a.z)), b: Pt(x: Double(b.x), y: Double(b.z)),
                              height: Double(w.dimensions.y), evidence: ev, error: Accuracy.lidarError(ev)))
        }

        // floor outline: RoomPlan's floor polygon if it lines up with the walls, else the walls joined up
        let ends = walls.flatMap { [$0.a, $0.b] }
        let (wlo, whi) = Geometry.bounds(ends)
        let wallCentre = (wlo + whi) * 0.5
        var floor: [Pt] = []
        if let f = cr.floors.first, f.polygonCorners.count >= 3 {
            let viaTransform = f.polygonCorners.map { p -> Pt in
                let w = f.transform * SIMD4<Float>(p.x, p.y, p.z, 1)
                return Pt(x: Double(w.x), y: Double(w.z))
            }
            let asIs = f.polygonCorners.map { Pt(x: Double($0.x), y: Double($0.z)) }
            let fits = [viaTransform, asIs].filter { Geometry.area($0) > 0.5 }
            if let best = fits.min(by: { centre($0).distance(to: wallCentre) < centre($1).distance(to: wallCentre) }),
               ends.isEmpty || centre(best).distance(to: wallCentre) < 1.0 {
                floor = best
            }
        }
        if floor.isEmpty { floor = Geometry.chain(walls) ?? Geometry.convexHull(ends) }

        var openings: [Opening] = []
        func add(_ list: [CapturedRoom.Surface], _ kind: OpeningKind) {
            for s in list {
                let c = position(s.transform)
                let p = Pt(x: Double(c.x), y: Double(c.z))
                var index: Int? = nil
                if let parent = s.parentIdentifier { index = cr.walls.firstIndex { $0.identifier == parent } }
                if index == nil {
                    index = walls.indices.min { Geometry.pointSegmentDistance(p, walls[$0].a, walls[$0].b) < Geometry.pointSegmentDistance(p, walls[$1].a, walls[$1].b) }
                }
                guard let i = index, i < walls.count else { continue }
                let w = walls[i]
                let bottom = max(0, Double(c.y - s.dimensions.y / 2 - floorY))
                let ev = evidence(s.confidence)
                openings.append(Opening(kind: kind, wall: i, offset: (p - w.a).dot(w.direction), width: Double(s.dimensions.x),
                                        bottom: kind == .door ? 0 : bottom, height: Double(s.dimensions.y), evidence: ev,
                                        error: Accuracy.lidarError(ev)))
            }
        }
        add(cr.doors, .door)
        add(cr.windows, .window)
        add(cr.openings, .opening)

        var items: [Item] = []
        for o in cr.objects {
            let c = position(o.transform), x = xAxis(o.transform)
            let kind = kinds[caseName(o.category)] ?? .box
            let ev = evidence(o.confidence)
            items.append(Item(kind: kind, label: kind.title, x: Double(c.x), y: Double(c.z),
                              bottom: max(0, Double(c.y - o.dimensions.y / 2 - floorY)),
                              width: Double(o.dimensions.x), depth: Double(o.dimensions.z), height: Double(o.dimensions.y),
                              angle: Double(atan2(x.z, x.x)), evidence: ev, planned: false, error: Accuracy.lidarError(ev)))
        }

        let heights = walls.map(\.height).sorted()
        let height = heights.isEmpty ? 2.5 : heights[heights.count / 2]
        var room = Room(name: name, source: .lidar, height: height, floor: floor, walls: walls, openings: openings, items: items)
        room.heightError = Accuracy.typicalWallError(room)
        return Geometry.normalized(room)
    }

    private static func centre(_ p: [Pt]) -> Pt {
        let (lo, hi) = Geometry.bounds(p)
        return (lo + hi) * 0.5
    }
}
