import AVFoundation
import SwiftUI
import UIKit

/// What to have ready when the camera opens.
enum CameraStart: Identifiable, Equatable {
    /// Whatever they like: a T. rex to begin with.
    case open
    case thing(String)
    case scene(String)
    case newCutout
    /// Tape a size out: a category ("beds"), or something from a shop.
    case fit(String?)
    case product(UUID)

    var id: String {
        switch self {
        case .open: return "open"
        case .thing(let m): return "thing:" + m
        case .scene(let s): return "scene:" + s
        case .newCutout: return "cutout"
        case .fit(let c): return "fit:" + (c ?? "")
        case .product(let p): return "product:" + p.uuidString
        }
    }
}

/// The camera screen's brain: opens the camera, runs the stage, and turns touches into things happening.
@MainActor
final class CameraModel: ObservableObject {
    enum Mode: String, CaseIterable, Identifiable {
        case things, scenes, cutouts, fit
        var id: String { rawValue }
        var title: String {
            switch self {
            case .things: return "Things"
            case .scenes: return "Scenes"
            case .cutouts: return "Cutouts"
            case .fit: return "Will it fit?"
            }
        }
    }

    enum Phase: Equatable { case opening, refused, looking, ready }

    /// One small thing to try next, shown until it's been done once.
    enum Hint: String, CaseIterable {
        case walk, tap, film, pinch
        var text: String {
            switch self {
            case .walk: return "Tap the floor and it walks there"
            case .tap: return "Tap it and see"
            case .film: return "Press the red button to film it"
            case .pinch: return "Pinch to make it bigger, twist to turn it"
            }
        }
    }

    @Published var mode: Mode = .things
    @Published private(set) var phase: Phase = .opening
    @Published private(set) var recording = false
    @Published private(set) var seconds = 0.0
    @Published private(set) var saving = false
    @Published var review: ShotEditorModel?
    @Published var picture: PhotoTaken?
    @Published var problem: String?
    @Published private(set) var hint: Hint?
    @Published var soundOn: Bool { didSet { stage.sound.on = soundOn; UserDefaults.standard.set(!soundOn, forKey: "camera.quiet") } }
    @Published private(set) var microphone = false
    @Published private(set) var usingExample = false
    @Published private(set) var flash = false

    // "Will it fit?"
    @Published var category = "beds"
    @Published var region = SizeRegion.local
    @Published private(set) var option: SizeOption?
    @Published var showsFurniture = true { didSet { retape() } }
    @Published var showsAllSizes = false { didSet { retape() } }
    @Published private(set) var gaps: [WallGap] = []
    private(set) var taped: UUID?

    struct PhotoTaken: Identifiable { let id = UUID(); let image: UIImage }

    let stage = LiveStage()
    private(set) var camera: LiveCamera?
    private let start: CameraStart
    private weak var store: RoomStore?
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0
    private var greeted = false
    private var touches: StageTouches?
    private var done: Set<Hint>
    private var opened = false
    private var slow = 0

    init(start: CameraStart = .open) {
        self.start = start
        soundOn = !UserDefaults.standard.bool(forKey: "camera.quiet")
        done = Set((UserDefaults.standard.stringArray(forKey: "camera.hints") ?? []).compactMap(Hint.init))
        switch start {
        case .open, .thing: mode = .things
        case .scene: mode = .scenes
        case .newCutout: mode = .cutouts
        case .fit(let c): mode = .fit; if let c = c { category = c }
        case .product: mode = .fit
        }
        stage.sound.on = soundOn
    }

    // MARK: opening and closing

    func open(_ store: RoomStore) {
        self.store = store
        guard !opened else { resume(); return }
        opened = true
        if ScreenshotMode.on || !PhoneCamera.isSupported { useExample(); return }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: useCamera()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { ok in
                Task { @MainActor in if ok { self.useCamera() } else { self.phase = .refused } }
            }
        default: phase = .refused
        }
    }

    private func useCamera() {
        let ok = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        microphone = ok && UserDefaults.standard.bool(forKey: "camera.voice")
        StageSound.session(microphone: microphone)
        let c = PhoneCamera(stage: stage.scene)
        begin(c)
    }

    /// The example room, when there's no camera to use or it isn't allowed.
    func useExample() {
        guard let c = ClipCamera(stage: stage.scene) else { phase = .refused; return }
        usingExample = true
        StageSound.session(microphone: false)
        begin(c)
    }

    private func begin(_ c: LiveCamera) {
        camera = c
        phase = .looking
        touches = StageTouches(view: c.view, model: self)
        c.start(microphone: microphone)
        startClock()
    }

    private func startClock() {
        link?.invalidate()
        let proxy = LinkProxy { [weak self] l in self?.tick(l) }
        let l = CADisplayLink(target: proxy, selector: #selector(LinkProxy.fire(_:)))
        l.add(to: .main, forMode: .common)
        link = l
        last = 0
    }

    func pause() {
        if recording { cancelFilm() }
        link?.invalidate(); link = nil
        camera?.stop()
        stage.sound.pause()
    }

    func resume() {
        guard camera != nil, link == nil else { return }
        camera?.start(microphone: microphone)
        stage.sound.resume()
        startClock()
    }

    func close() {
        pause()
        stage.sound.stop()
        stage.clear()
        camera = nil
    }

    // MARK: every frame

    private func tick(_ l: CADisplayLink) {
        guard let c = camera, let now = c.now() else { return }
        let dt = last > 0 ? l.timestamp - last : 1.0 / 60
        last = l.timestamp
        if let y = c.floorY {
            let was = stage.scene.floorY
            // a better idea of the floor eases in, so nothing jumps
            stage.scene.floorY = phase == .ready && abs(y - was) < 0.4 ? was + (y - was) * 0.12 : y
            if phase != .ready { floorFound() }
        }
        stage.scene.light(lumens: now.lumens, kelvin: now.kelvin)
        slow += 1
        if slow % 20 == 0 {
            stage.scene.setShelves(c.shelves)
            if mode == .fit { measureGaps() }
        }
        stage.tick(Float(dt), camera: now.camera, film: recording ? now.film : nil)
        if recording, let t = now.film {
            if abs(t - seconds) > 0.09 { seconds = t }
            if t >= c.maxSeconds - 0.05 { stopFilm() }
        }
        eye = now.camera
    }
    private var eye = matrix_identity_float4x4

    private var you: SIMD2<Float> { SIMD2<Float>(eye.columns.3.x, eye.columns.3.z) }
    private var looking: SIMD2<Float> {
        let d = SIMD2<Float>(-eye.columns.2.x, -eye.columns.2.z)
        return simd_length(d) > 0.05 ? simd_normalize(d) : SIMD2<Float>(0, -1)
    }

    private func floorFound() {
        guard let now = camera?.now() else { return }
        eye = now.camera
        phase = .ready
        stage.scene.face(looking)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        guard !greeted else { return }
        greeted = true
        switch start {
        case .open: add("trex")
        case .thing(let m): add(m)
        case .scene(let s): if let found = StageSetup.named(s) { play(found) }
        case .newCutout: break
        case .fit, .product: tapeOut()
        }
        nextHint()
        if ScreenshotMode.on { arrange() }
    }

    /// Only in the Simulator, for App Store pictures.
    private func arrange() {
        switch ScreenshotMode.screen {
        case "camera-picked": stage.selected = stage.focus
        case "camera-allsizes": showsAllSizes = true
        case "camera-film": DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.toggleFilm() }
        default: break
        }
    }

    // MARK: hints

    private func nextHint() {
        guard phase == .ready, mode != .fit, !ScreenshotMode.on || ScreenshotMode.showsHints else { hint = nil; return }
        hint = Hint.allCases.first { !done.contains($0) }
    }

    private func did(_ h: Hint) {
        guard !done.contains(h) else { return }
        done.insert(h)
        UserDefaults.standard.set(done.map(\.rawValue), forKey: "camera.hints")
        nextHint()
    }

    // MARK: putting things in

    /// The spot in the middle of the picture where something new should stand: on the floor or a table, not on your
    /// toes and not in the next street.
    private func spot(for model: String, size: Float? = nil) -> (SIMD2<Float>, Float) {
        let shape = StageModels.shape(model), s = size ?? StageModels.usualSize(model)
        let near = shape.y * s / 2 + (s > 1.2 ? 1.1 : 0.7)
        if let c = camera, c.view.bounds.width > 0,
           let ray = c.ray(through: CGPoint(x: c.view.bounds.midX, y: c.view.bounds.height * 0.6)),
           let (p, up) = ray.lands(floorY: stage.scene.floorY, shelves: s < 0.7 ? c.shelves : []) {
            let to = SIMD2<Float>(p.x, p.z) - you, d = simd_length(to)
            if d > 0.05, d < 6 {
                return d >= near ? (SIMD2<Float>(p.x, p.z), up) : (you + to / d * near, 0)
            }
            if d >= 6 { return (you + to / d * 3.2, 0) }
        }
        return (you + looking * max(near, 1.7), 0)
    }

    func add(_ model: String) {
        guard phase == .ready else { return }
        let (p, up) = spot(for: model)
        let away = p - you
        stage.add(model, at: p, lift: up > 0 ? up + StageModels.usualLift(model) : nil, yaw: atan2(-away.x, -away.y))
        nextHint()
    }

    func play(_ s: StageSetup) {
        guard phase == .ready else { return }
        stage.start(s, frame: StageFrame(middle: you + looking * s.distance, looking: looking))
        nextHint()
    }

    func toggle(_ e: StageEffect) {
        stage.scene.effects.centre = stage.isEmpty ? you + looking * 2 : stage.middle ?? you + looking * 2
        if let i = stage.effects.firstIndex(of: e) { stage.effects.remove(at: i) } else { stage.effects.append(e) }
    }

    func clear() {
        stage.clear()
        taped = nil
        gaps = []
    }

    // MARK: touches

    func tapped(_ p: CGPoint) {
        guard phase == .ready, let c = camera else { return }
        if let id = stage.scene.thing(at: p, in: c.stageView) {
            stage.selected = id
            if id != taped { stage.perform(id); did(.tap) }
            return
        }
        guard let (q, up) = c.ray(through: p)?.lands(floorY: stage.scene.floorY, shelves: c.shelves), let a = stage.focusActor else {
            stage.selected = nil
            return
        }
        let to = SIMD2<Float>(q.x, q.z)
        guard simd_length(to - you) < 9 else { return }
        if a.id == taped {
            place(a, at: to)
            a.hold()
        } else if up > 0, a.size < 0.8, abs(up - a.lift) > 0.05 {
            a.place(at: to, lift: up)                               // onto the table
            a.hold()
            stage.perform(a.id, "hop")
        } else {
            if a.lift > 0, !a.floats, up == 0 { a.lift = 0 }        // and down again
            stage.go(a.id, to: to)
            stage.scene.mark(SIMD3<Float>(to.x, stage.scene.floorY, to.y))
            did(.walk)
        }
    }

    private var held: (id: UUID, offset: SIMD2<Float>)?

    func dragBegan(_ p: CGPoint) {
        guard phase == .ready, let c = camera, let id = stage.scene.thing(at: p, in: c.stageView, reach: 44) ?? (mode == .fit ? taped : nil),
              let a = stage.actor(id), let q = c.ray(through: p)?.meets(y: stage.scene.floorY + a.pose.base) else { held = nil; return }
        held = (id, a.at - SIMD2<Float>(q.x, q.z))
        stage.selected = id
        a.hold()
    }

    func dragMoved(_ p: CGPoint) {
        guard let h = held, let a = stage.actor(h.id), let q = camera?.ray(through: p)?.meets(y: stage.scene.floorY + a.pose.base) else { return }
        let to = SIMD2<Float>(q.x, q.z) + h.offset
        guard simd_length(to - you) < 9 else { return }
        if h.id == taped { place(a, at: to) } else { a.place(at: to) }
    }

    func dragEnded() { held = nil }

    func pinched(_ k: CGFloat) {
        guard let a = stage.focusActor, a.id != taped else { return }
        a.set(size: a.size * Float(k))
        stage.objectWillChange.send()
        did(.pinch)
    }

    func twisted(_ r: CGFloat) {
        guard let a = stage.focusActor else { return }
        a.set(yaw: a.yaw - Float(r))
        snapped = false
    }

    // MARK: filming

    func toggleFilm() { recording ? stopFilm() : startFilm() }

    private func startFilm() {
        guard phase == .ready, !saving, let c = camera, let store = store else { return }
        did(.film)
        stage.showsRing = false
        seconds = 0
        recording = true
        // with the microphone on, the speaker stays quiet: the sounds go straight into the video instead
        if microphone { stage.sound.on = false }
        UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
        c.startFilming(in: store.shotsDir, name: "Video \(store.shots.count + 1)", units: UnitSystem(rawValue: UserDefaults.standard.string(forKey: "units") ?? "") ?? .localDefault)
    }

    func stopFilm() {
        guard recording, let c = camera else { return }
        recording = false
        saving = true
        stage.showsRing = true
        stage.sound.on = soundOn
        UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
        let take = stage.endFilm()
        c.stopFilming(floorY: stage.scene.floorY) { [weak self] result in
            guard let self = self else { return }
            self.saving = false
            switch result {
            case .success(let folder):
                take.save(folder)
                self.store?.reloadShots()
                self.pause()
                self.review = ShotEditorModel(folder: folder)
                if self.review == nil { self.problem = "The video didn't save. Try again."; self.resume() }
            case .failure:
                self.problem = "The video didn't save. Check there's room on your iPhone, then try again."
            }
        }
    }

    private func cancelFilm() {
        recording = false
        stage.showsRing = true
        stage.sound.on = soundOn
        stage.cancelFilm()
        camera?.stopFilming(floorY: stage.scene.floorY) { result in
            if case .success(let folder) = result { try? FileManager.default.removeItem(at: folder) }
        }
    }

    func takePhoto() {
        guard phase == .ready, let c = camera else { return }
        stage.showsRing = false
        stage.scene.hideRing()
        stage.sound.play("shutter")
        flash = true
        // one frame later, so the ring has gone
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            let image = c.photo()
            self.stage.showsRing = true
            withAnimation(.easeOut(duration: 0.25)) { self.flash = false }
            if let i = image { self.picture = PhotoTaken(image: i) }
        }
    }

    /// Your voice in the video: asks for the microphone the first time.
    func toggleMicrophone() {
        guard !recording, !usingExample else { return }
        let turnOn = !microphone
        func set(_ on: Bool) {
            microphone = on
            UserDefaults.standard.set(on, forKey: "camera.voice")
            StageSound.session(microphone: on)
            camera?.start(microphone: on)
        }
        guard turnOn else { set(false); return }
        AVCaptureDevice.requestAccess(for: .audio) { ok in
            Task { @MainActor in
                if ok { set(true) } else { self.problem = "To record your voice, allow the microphone for Cutaway in Settings." }
            }
        }
    }

    // MARK: will it fit?

    var sizeCategory: SizeCategory? { Sizes.category(category) }
    var options: [SizeOption] {
        guard let c = sizeCategory else { return [] }
        let here = c.options(for: region)
        return here.isEmpty ? c.options : here
    }

    /// Tapes the current size out in front of you.
    func tapeOut() {
        guard phase == .ready else { return }
        if case .product(let id) = start, taped == nil, let p = Products.shared.all.first(where: { $0.id == id }) {
            set(TapedSize(p, shown: showsFurniture))
            return
        }
        let list = options
        guard !list.isEmpty else { return }
        choose(option.flatMap { o in list.first { $0.id == o.id } } ?? list[min(list.count / 2, list.count - 1)])
    }

    func choose(_ o: SizeOption) {
        option = o
        guard let c = sizeCategory else { return }
        set(TapedSize(o, in: c, shown: showsFurniture, comparing: showsAllSizes ? options : []))
        UISelectionFeedbackGenerator().selectionChanged()
    }

    func choose(_ p: Product) {
        option = nil
        set(TapedSize(p, shown: showsFurniture))
    }

    /// A size of your own, in the category you're looking at.
    func choose(own size: SIMD3<Double>) {
        option = nil
        set(TapedSize(label: "Your size", category: category, width: size.x, depth: size.y, height: size.z, shown: showsFurniture))
    }

    /// The size on the floor now.
    var tapedSize: TapedSize? { taped.flatMap { id in stage.cast.first { $0.id == id } }.flatMap { TapedSize(model: $0.model) } }

    func choose(category id: String) {
        category = id
        option = nil
        tapeOut()
    }

    private func retape() {
        guard phase == .ready, let id = taped, let m = stage.cast.first(where: { $0.id == id })?.model, var t = TapedSize(model: m) else { return }
        t.shown = showsFurniture
        if let o = option, let c = sizeCategory { t = TapedSize(o, in: c, shown: showsFurniture, comparing: showsAllSizes ? options : []) }
        stage.swap(id, model: t.model)
    }

    private func set(_ t: TapedSize) {
        guard phase == .ready else { return }
        if let id = taped, stage.actor(id) != nil { stage.swap(id, model: t.model); measureGaps(); return }
        let (p, _) = spot(for: t.model)
        let away = p - you
        taped = stage.add(t.model, at: p, lift: 0, yaw: atan2(-away.x, -away.y), entrance: .there)
        if let id = taped, let a = stage.actor(id) { place(a, at: p) }
    }

    private var snapped = false

    /// Puts a taped size down, against a wall if its back comes near one.
    private func place(_ a: StageActor, at p: SIMD2<Float>) {
        a.place(at: p)
        let depth = a.length
        if let w = WallGap.nearestBehind(p, yaw: a.yaw, depth: depth, walls: camera?.walls ?? []) {
            a.set(yaw: w.yaw)
            a.place(at: w.at)
            if !snapped { UIImpactFeedbackGenerator(style: .medium).impactOccurred(); snapped = true }
        } else { snapped = false }
        measureGaps()
    }

    private func measureGaps() {
        guard let id = taped, let a = stage.actor(id) else { if !gaps.isEmpty { gaps = [] }; return }
        let new = WallGap.around(a.at, yaw: a.yaw, width: a.shape.x * a.size, depth: a.length, walls: camera?.walls ?? [])
        if new != gaps { gaps = new }
    }

    private final class LinkProxy: NSObject {
        let run: (CADisplayLink) -> Void
        init(_ r: @escaping (CADisplayLink) -> Void) { run = r }
        @objc func fire(_ l: CADisplayLink) { run(l) }
    }
}

/// How much floor is left between a taped size and a wall.
struct WallGap: Equatable, Identifiable {
    enum Side: String { case left = "Left", right = "Right", front = "Front", back = "Back" }
    var side: Side
    var metres: Float
    var id: String { side.rawValue }

    /// Distances from each side to the walls found so far, up to 4 m. Left and right are as you face it.
    static func around(_ at: SIMD2<Float>, yaw: Float, width: Float, depth: Float, walls: [StageWall]) -> [WallGap] {
        let front = SIMD2<Float>(sin(yaw), cos(yaw)), right = SIMD2<Float>(cos(yaw), -sin(yaw))
        var out: [WallGap] = []
        for (side, dir, half) in [(Side.left, -right, width / 2), (.right, right, width / 2), (.front, front, depth / 2), (.back, -front, depth / 2)] {
            var best: Float?
            for w in walls {
                let c = SIMD2<Float>(w.centre.x, w.centre.z)
                let facing = simd_dot(dir, w.normal)
                guard abs(facing) > 0.5 else { continue }
                let d = simd_dot(c - at, w.normal) / facing
                guard d > half * 0.5 else { continue }
                // is that point on the piece of wall that was found?
                let hit = at + dir * d
                if simd_length(hit - c) < w.width / 2 + 0.6 { best = min(best ?? .greatestFiniteMagnitude, max(0, d - half)) }
            }
            if let b = best, b < 4 { out.append(WallGap(side: side, metres: (b * 100).rounded() / 100)) }
        }
        return out
    }

    /// Where to put something so its back is flat against a wall, if it's nearly there already.
    static func nearestBehind(_ at: SIMD2<Float>, yaw: Float, depth: Float, walls: [StageWall]) -> (at: SIMD2<Float>, yaw: Float)? {
        var best: (Float, SIMD2<Float>, Float)?
        for w in walls {
            let c = SIMD2<Float>(w.centre.x, w.centre.z)
            var n = w.normal
            if simd_dot(at - c, n) < 0 { n = -n }
            let off = abs(simd_dot(at - c, n) - depth / 2)
            let along = abs(simd_dot(at - c, SIMD2<Float>(-n.y, n.x)))
            guard off < 0.22, along < w.width / 2 + 0.4 else { continue }
            let turned = atan2(n.x, n.y)
            guard abs(Heading.wrap(turned - yaw)) < 0.75 else { continue }
            if off < (best?.0 ?? .greatestFiniteMagnitude) { best = (off, at + n * (depth / 2 - simd_dot(at - c, n)), turned) }
        }
        return best.map { ($0.1, $0.2) }
    }
}

/// Fingers on the camera picture.
@MainActor
final class StageTouches: NSObject, UIGestureRecognizerDelegate {
    private weak var model: CameraModel?
    private let view: UIView

    init(view: UIView, model: CameraModel) {
        self.view = view
        self.model = model
        super.init()
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
        let pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))
        pan.maximumNumberOfTouches = 1
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinched(_:)))
        let twist = UIRotationGestureRecognizer(target: self, action: #selector(twisted(_:)))
        for g in [tap, pan, pinch, twist] as [UIGestureRecognizer] { g.delegate = self; view.addGestureRecognizer(g) }
        view.isUserInteractionEnabled = true
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        (g is UIPinchGestureRecognizer && other is UIRotationGestureRecognizer) || (g is UIRotationGestureRecognizer && other is UIPinchGestureRecognizer)
    }

    @objc private func tapped(_ g: UITapGestureRecognizer) { model?.tapped(g.location(in: view)) }
    @objc private func panned(_ g: UIPanGestureRecognizer) {
        switch g.state {
        case .began: model?.dragBegan(g.location(in: view))
        case .changed: model?.dragMoved(g.location(in: view))
        default: model?.dragEnded()
        }
    }
    @objc private func pinched(_ g: UIPinchGestureRecognizer) { if g.state == .changed { model?.pinched(g.scale); g.scale = 1 } }
    @objc private func twisted(_ g: UIRotationGestureRecognizer) { if g.state == .changed { model?.twisted(g.rotation); g.rotation = 0 } }
}
