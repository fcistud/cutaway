import AVFoundation
import SceneKit
import SwiftUI

/// The editor's state: the shot, the things in it, the time, and the player.
final class ShotEditorModel: NSObject, ObservableObject {
    let folder: URL
    let data: ShotData
    let shot: ShotScene
    let player: AVPlayer
    @Published var things: [ShotThing] = [] {
        didSet { shot.set(things); save(); refresh() }
    }
    @Published var selected: UUID? {
        didSet { shot.selected = selected; refresh() }
    }
    @Published var time: Double = 0
    @Published var playing = false
    weak var scnView: SCNView?
    var viewSize: CGSize = .zero
    private var link: CADisplayLink?

    init?(folder: URL) {
        guard let d = ShotData.load(folder) else { return nil }
        self.folder = folder
        data = d
        shot = ShotScene(data: d)
        player = AVPlayer(url: d.video)
        super.init()
        player.actionAtItemEnd = .pause
        if let saved = try? Data(contentsOf: folder.appendingPathComponent("things.json")),
           let list = try? JSONDecoder().decode([ShotThing].self, from: saved) {
            things = list
        }
    }

    var selectedThing: ShotThing? { things.first { $0.id == selected } }
    var selectedLibrary: LibraryItem? { selectedThing.flatMap { Library.item($0.model) } }

    private func save() {
        if let data = try? JSONEncoder().encode(things) { try? data.write(to: folder.appendingPathComponent("things.json"), options: .atomic) }
    }

    func refresh() {
        guard viewSize.width > 0 else { return }
        shot.update(time: time, size: viewSize)
        scnView?.sceneTime = time
    }

    func change(_ id: UUID?, _ edit: (inout ShotThing) -> Void) {
        guard let id = id, let i = things.firstIndex(where: { $0.id == id }) else { return }
        edit(&things[i])
    }

    // MARK: time

    func seek(_ t: Double) {
        time = max(0, min(data.duration, t))
        player.seek(to: CMTime(seconds: time, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        refresh()
    }

    func togglePlay() { playing ? pause() : play() }

    func play() {
        if time >= data.duration - 0.05 { seek(0) }
        playing = true
        player.play()
        let l = CADisplayLink(target: self, selector: #selector(tick))
        l.add(to: .main, forMode: .common)
        link = l
    }

    func pause() {
        playing = false
        player.pause()
        link?.invalidate()
        link = nil
    }

    @objc private func tick() {
        let t = player.currentTime().seconds
        if t.isFinite { time = min(t, data.duration) }
        refresh()
        if player.timeControlStatus == .paused && time >= data.duration - 0.05 { pause() }
    }

    // MARK: things

    /// Puts something on the floor in the middle of the picture, facing the camera.
    func add(_ lib: LibraryItem) {
        guard viewSize.width > 0 else { return }
        let size = Float(lib.height > 0 ? lib.height : lib.depth)
        let lift = Float(lib.floats ?? 0)
        var spot = shot.floorPoint(CGPoint(x: viewSize.width / 2, y: viewSize.height * 0.66), in: viewSize, time: time, lift: lift)
            ?? SIMD3<Float>(0, 0, -2)
        var yaw: Float = 0
        if let f = data.frame(at: time) {
            let cam = SIMD2<Float>(f.transform.columns.3.x, f.transform.columns.3.z)
            var away = SIMD2<Float>(spot.x, spot.z) - cam
            let dist = simd_length(away)
            if dist > 0.01 {
                away /= dist
                // a long animal facing you needs its head a metre or so from the camera: step it back if not
                let length = size * lib.lengthPerHeight
                let needed = length / 2 + 1.0
                if dist < needed { spot = SIMD3<Float>(cam.x + away.x * needed, spot.y, cam.y + away.y * needed) }
            }
            yaw = atan2(cam.x - spot.x, cam.y - spot.z)            // face the camera
        }
        var t = ShotThing(model: lib.id, x: spot.x, z: spot.z, lift: lift, size: size)
        t.yaw = yaw
        things.append(t)
        selected = t.id
    }

    func add(_ product: Product) {
        let spot = shot.floorPoint(CGPoint(x: viewSize.width / 2, y: viewSize.height * 0.7), in: viewSize, time: time) ?? SIMD3<Float>(0, 0, -2)
        let t = ShotThing(model: product.itemModelID, x: spot.x, z: spot.z, size: Float(product.height))
        things.append(t)
        selected = t.id
    }

    func setAction(_ a: String) {
        change(selected) { t in
            t.action = a
            if (a == "walk" || a == "run") && t.toX == nil {
                // a first goal: two of its own lengths ahead
                let step = max(1.2, t.size * 2)
                t.toX = t.x + sin(t.yaw) * step
                t.toZ = t.z + cos(t.yaw) * step
            }
        }
        seek(0)
    }

    // MARK: gestures, in the picture's own points

    private enum Drag { case thing(UUID, SIMD3<Float>), goal(UUID) }
    private var drag: Drag?

    func tap(_ p: CGPoint, in view: SCNView) {
        if let id = shot.thing(at: p, in: view) { selected = id; return }
        guard let t = selectedThing, let spot = shot.floorPoint(p, in: viewSize, time: time, lift: t.lift) else { selected = nil; return }
        change(t.id) { $0.x = spot.x; $0.z = spot.z }
    }

    func dragBegan(_ p: CGPoint, in view: SCNView) {
        if let t = selectedThing, t.moves, let tx = t.toX, let tz = t.toZ {
            let goal = view.projectPoint(SCNVector3(tx, data.floorY + 0.1, tz))
            if hypot(CGFloat(goal.x) - p.x, CGFloat(goal.y) - p.y) < 44 { drag = .goal(t.id); return }
        }
        if let id = shot.thing(at: p, in: view), let t = things.first(where: { $0.id == id }),
           let spot = shot.floorPoint(p, in: viewSize, time: time, lift: t.lift) {
            selected = id
            drag = .thing(id, SIMD3<Float>(t.x, 0, t.z) - SIMD3<Float>(spot.x, 0, spot.z))
        } else {
            drag = nil
        }
    }

    func dragMoved(_ p: CGPoint) {
        guard let d = drag else { return }
        switch d {
        case .thing(let id, let offset):
            let lift = things.first { $0.id == id }?.lift ?? 0
            guard let spot = shot.floorPoint(p, in: viewSize, time: time, lift: lift) else { return }
            change(id) { $0.x = spot.x + offset.x; $0.z = spot.z + offset.z }
        case .goal(let id):
            guard let spot = shot.floorPoint(p, in: viewSize, time: time) else { return }
            change(id) { $0.toX = spot.x; $0.toZ = spot.z }
        }
    }

    func dragEnded() { drag = nil }

    func pinch(_ factor: CGFloat) {
        change(selected) { $0.size = max(0.05, min(30, $0.size * Float(factor))) }
    }

    func rotate(_ radians: CGFloat) {
        change(selected) { $0.yaw -= Float(radians) }
    }
}

/// The video with the 3D things drawn over it, matched frame by frame. Gestures go to the model.
struct ShotStageView: UIViewRepresentable {
    @ObservedObject var model: ShotEditorModel

    func makeUIView(context: Context) -> Stage {
        let stage = Stage(model: model)
        return stage
    }

    func updateUIView(_ uiView: Stage, context: Context) {}

    final class Stage: UIView, UIGestureRecognizerDelegate {
        let model: ShotEditorModel
        let playerLayer = AVPlayerLayer()
        let scn = SCNView(frame: .zero, options: [SCNView.Option.preferredRenderingAPI.rawValue: SCNRenderingAPI.metal.rawValue])

        init(model: ShotEditorModel) {
            self.model = model
            super.init(frame: .zero)
            backgroundColor = .black
            playerLayer.player = model.player
            playerLayer.videoGravity = .resize
            layer.addSublayer(playerLayer)
            scn.backgroundColor = .clear
            scn.isOpaque = false
            scn.scene = model.shot.scene
            scn.pointOfView = model.shot.camera
            scn.antialiasingMode = .multisampling4X
            scn.rendersContinuously = true
            scn.isPlaying = false
            scn.autoenablesDefaultLighting = false
            addSubview(scn)
            model.scnView = scn
            let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
            let pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))
            pan.maximumNumberOfTouches = 1
            let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinched(_:)))
            let rotate = UIRotationGestureRecognizer(target: self, action: #selector(rotated(_:)))
            for g in [tap, pan, pinch, rotate] as [UIGestureRecognizer] { g.delegate = self; scn.addGestureRecognizer(g) }
        }

        required init?(coder: NSCoder) { fatalError() }

        /// The video fills as much of the view as it can without cropping; the 3D sits exactly on top of it.
        override func layoutSubviews() {
            super.layoutSubviews()
            let v = model.data.size
            guard v.width > 0, bounds.width > 0 else { return }
            let k = min(bounds.width / v.width, bounds.height / v.height)
            let r = CGRect(x: (bounds.width - v.width * k) / 2, y: (bounds.height - v.height * k) / 2, width: v.width * k, height: v.height * k)
            CATransaction.begin(); CATransaction.setDisableActions(true)
            playerLayer.frame = r
            CATransaction.commit()
            scn.frame = r
            model.viewSize = r.size
            model.refresh()
        }

        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            (g is UIPinchGestureRecognizer && other is UIRotationGestureRecognizer) || (g is UIRotationGestureRecognizer && other is UIPinchGestureRecognizer)
        }

        @objc func tapped(_ g: UITapGestureRecognizer) { model.tap(g.location(in: scn), in: scn) }

        @objc func panned(_ g: UIPanGestureRecognizer) {
            let p = g.location(in: scn)
            switch g.state {
            case .began: model.dragBegan(p, in: scn)
            case .changed: model.dragMoved(p)
            default: model.dragEnded()
            }
        }

        @objc func pinched(_ g: UIPinchGestureRecognizer) {
            if g.state == .changed { model.pinch(g.scale); g.scale = 1 }
        }

        @objc func rotated(_ g: UIRotationGestureRecognizer) {
            if g.state == .changed { model.rotate(g.rotation); g.rotation = 0 }
        }
    }
}

/// Put things in a video: add a dinosaur, drag it where it should stand, make it walk, and get the clip back with it in.
struct ShotEditorView: View {
    @StateObject var model: ShotEditorModel
    var title: String
    var onClose: () -> Void
    @AppStorage("watermark") var watermark = true
    @State var adding = false
    @State var exporting = false
    @State var progress = 0.0
    @State var share: SharePayload?
    @State var problem: String?

    init(model: ShotEditorModel, title: String, onClose: @escaping () -> Void) {
        _model = StateObject(wrappedValue: model)
        self.title = title
        self.onClose = onClose
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("Close") { model.pause(); onClose() }.foregroundStyle(.white)
                Spacer()
                Text(title).font(Theme.heading(20)).foregroundStyle(.white).lineLimit(1)
                Spacer()
                Button { makeVideo() } label: { Label("Make video", systemImage: "square.and.arrow.up").labelStyle(.titleOnly) }
                    .font(.headline).foregroundStyle(Theme.tape)
                    .disabled(model.things.isEmpty || exporting)
                    .accessibilityIdentifier("shot.make")
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            ZStack {
                ShotStageView(model: model)
                if model.things.isEmpty {
                    Button { adding = true } label: {
                        Label("Add something to this video", systemImage: "plus")
                            .font(.headline).padding(.horizontal, 18).padding(.vertical, 12)
                            .background(Theme.tape).foregroundStyle(Theme.ink)
                    }
                    .accessibilityIdentifier("shot.addFirst")
                }
                if exporting {
                    VStack(spacing: 10) {
                        ProgressView(value: progress).tint(Theme.tape)
                        Text("Making your video").font(.subheadline.weight(.semibold))
                    }
                    .padding(18).frame(maxWidth: 260).background(Theme.paper).sheetBorder()
                }
            }
            .frame(maxHeight: .infinity)
            controls
        }
        .background(Color.black.ignoresSafeArea())
        .sheet(isPresented: $adding) {
            LibrarySheet(funFirst: true) { lib in model.add(lib) }.tint(Theme.accent)
        }
        .sheet(item: $share) { ActivityView(items: $0.items).ignoresSafeArea() }
        .alert("The video didn't finish", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(problem ?? "") }
        .onAppear {
            // only in the Simulator, for App Store pictures: the example's T. rex, roaring, picked to show its controls
            if ScreenshotMode.screen == "shot", model.things.isEmpty {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                    let rex = ExampleShot.rex
                    model.things = [rex]
                    model.selected = rex.id
                    model.seek(2.6)
                }
            }
        }
        .onDisappear { model.pause() }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Button { model.togglePlay() } label: {
                    Image(systemName: model.playing ? "pause.fill" : "play.fill").font(.title3).frame(width: 36, height: 36)
                }
                .accessibilityLabel(model.playing ? "Pause" : "Play")
                Slider(value: Binding(get: { model.time }, set: { model.seek($0) }), in: 0...max(0.1, model.data.duration))
                    .tint(Theme.tapeDeep)
                Text(String(format: "%.1f s", model.time)).font(Theme.numbers(16)).monospacedDigit().frame(width: 52, alignment: .trailing)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(model.things) { t in
                        let on = t.id == model.selected
                        Button { model.selected = on ? nil : t.id } label: {
                            Text(Library.item(t.model)?.name ?? Products.shared.all.first { $0.itemModelID == t.model }?.name ?? "Thing")
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 12).padding(.vertical, 7)
                                .background(on ? Theme.tape : Theme.paper)
                                .foregroundStyle(on ? Theme.ink : Theme.pen)
                                .overlay(Rectangle().strokeBorder(Theme.pen.opacity(on ? 1 : 0.4), lineWidth: 1.2))
                        }
                        .buttonStyle(.plain)
                    }
                    Button { adding = true } label: {
                        Label("Add", systemImage: "plus").font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .overlay(Rectangle().strokeBorder(Theme.pen, style: StrokeStyle(lineWidth: 1.2, dash: [4, 3])))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("shot.add")
                }
            }
            if let t = model.selectedThing {
                if let lib = model.selectedLibrary, lib.animated {
                    let acts = actions(lib)
                    Picker("Doing", selection: Binding(get: { t.action }, set: { model.setAction($0) })) {
                        ForEach(acts, id: \.0) { Text($0.1).tag($0.0) }
                    }
                    .pickerStyle(.segmented)
                    let after = acts.filter { $0.0 != "walk" && $0.0 != "run" }
                    if t.moves, after.count > 1 {
                        HStack(spacing: 10) {
                            Text("Then").font(.subheadline.weight(.semibold))
                            Picker("Then", selection: Binding(get: { t.then ?? "stand" }, set: { v in model.change(t.id) { $0.then = v == "stand" ? nil : v } })) {
                                ForEach(after, id: \.0) { Text($0.1).tag($0.0) }
                            }
                            .pickerStyle(.segmented)
                        }
                    }
                }
                HStack {
                    Button { model.change(t.id) { $0.yaw += .pi / 4 } } label: { Label("Turn", systemImage: "rotate.right") }
                    if let lib = model.selectedLibrary, let real = lib.real {
                        // dinosaurs come room-sized; the real animal is usually much bigger (a velociraptor, smaller)
                        let isReal = abs(t.size - Float(real)) < 0.01
                        Button { model.change(t.id) { $0.size = isReal ? Float(lib.height) : Float(real) } } label: {
                            Label(isReal ? "Room size" : "Real size", systemImage: "arrow.up.left.and.arrow.down.right")
                        }
                    }
                    Spacer()
                    Button(role: .destructive) {
                        model.things.removeAll { $0.id == t.id }
                        model.selected = nil
                    } label: { Label("Remove", systemImage: "trash") }.labelStyle(.iconOnly)
                }
                .buttonStyle(.bordered).tint(Theme.pen)
                Text(t.moves ? "Drag it to where it starts, and the yellow cone to where it goes. Pinch to resize."
                     : "Tap the floor or drag it to move it. Pinch to resize, twist to turn.")
                    .font(.footnote).foregroundStyle(.secondary)
            } else {
                Text(model.things.isEmpty
                     ? (model.data.occluder != nil
                        ? "Add a dinosaur, a sofa, a shark…: it stands on your floor, hides behind your furniture and moves with the camera."
                        : "Add a dinosaur, a sofa, a shark…: it stands on your floor and moves with the camera.")
                     : "Tap something to change it.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .foregroundStyle(Theme.pen)
        .background(Theme.desk)
    }

    private func actions(_ lib: LibraryItem) -> [(String, String)] {
        let names = ["stand": "Stand", "walk": "Walk", "run": "Run", "act": lib.act ?? "Act", "jump": "Jump", "wave": "Wave"]
        return ["stand", "walk", "run", "act", "jump", "wave"].filter { lib.anims?[$0] != nil }.map { ($0, names[$0]!) }
    }

    private func makeVideo() {
        model.pause()
        model.selected = nil
        exporting = true
        progress = 0
        let data = model.data, things = model.things, card = watermark
        Task.detached(priority: .userInitiated) {
            do {
                let url = try await ShotExporter.export(data, things: things, endCard: card) { p in
                    Task { @MainActor in progress = p }
                }
                await MainActor.run { exporting = false; share = SharePayload(items: [url]) }
            } catch {
                await MainActor.run { exporting = false; problem = error.localizedDescription }
            }
        }
    }
}

/// The example clip from blender-anything (a made-up room filmed in Blender, so its camera is known exactly), copied
/// into your shots the first time, so you can try putting things in a video without filming one.
enum ExampleShot {
    static let folderName = "example-night-room"

    /// The T. rex the example is shown with: it steps towards the camera from in front of the desk, then roars.
    /// In the clip's own metres (y up); the camera starts at (-1.25, 3.45), looking for it.
    static var rex: ShotThing {
        var t = ShotThing(model: "trex", x: -3.30, z: 1.15, size: 1.5)
        t.action = "walk"
        t.toX = -3.067; t.toZ = 1.411
        t.then = "act"
        return t
    }

    static func prepare(_ store: RoomStore) -> URL? {
        let dest = store.shotsDir.appendingPathComponent(folderName, isDirectory: true)
        if FileManager.default.fileExists(atPath: dest.appendingPathComponent("camera.json").path) { return dest }
        guard let src = Bundle.main.url(forResource: "Example", withExtension: nil) else { return nil }
        try? FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
        for f in ["camera.json", "shot.mp4"] {
            try? FileManager.default.copyItem(at: src.appendingPathComponent(f), to: dest.appendingPathComponent(f))
        }
        store.reloadShots()
        return dest
    }
}

extension ShotEditorModel: Identifiable {}
