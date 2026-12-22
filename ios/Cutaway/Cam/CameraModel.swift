import ARKit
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
        case walk, tap, film, pinch, place
        var text: String {
            switch self {
            case .place: return "Drag it where you want it, twist to turn it"
            case .walk: return "Tap the floor and it walks there"
            case .tap: return "Tap it and see"
            case .film: return "Press the red button to film it"
            case .pinch: return "Pinch to make it bigger, twist to turn it"
            }
        }
    }

    @Published var mode: Mode = .things { didSet { if mode != oldValue { nextHint() } } }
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
    /// Finding the floor is taking a while, and Apple's own coaching isn't on screen to say so.
    @Published private(set) var nudging = false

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
    private var pulse: Pulse?
    private var last: CFTimeInterval = 0
    private var greeted = false
    private var touches: StageTouches?
    private var done: Set<Hint>
    private var opened = false
    private var ticks = 0
    /// When it started looking for the floor.
    private var since: CFTimeInterval = 0
    /// Where you were, and which way you were looking, when the camera last stopped.
    private var left: (you: SIMD2<Float>, looking: SIMD2<Float>)?
    private var failed: CFTimeInterval = 0
    /// What was asked for while the floor was being found.
    private var later: [(CameraModel) -> Void] = []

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

    func begin(_ c: LiveCamera) {
        camera = c
        phase = .looking
        since = CACurrentMediaTime()
        touches = StageTouches(view: c.view, model: self)
        c.onLost = { [weak self] e in self?.lost(e) }
        c.start(microphone: microphone)
        startClock()
        StayAwake.set(true, for: "camera")
    }

    private func startClock() {
        last = 0
        pulse = Pulse { [weak self] l in self?.tick(l) }
    }

    func pause() {
        if recording { cancelFilm() }
        if phase == .ready { left = (you, looking) }
        pulse?.stop(); pulse = nil
        camera?.stop()
        stage.sound.pause()
        StayAwake.set(false, for: "camera")
    }

    /// Back at the camera: everything's still here, and stands in front of you again as soon as there's a floor.
    func resume() {
        // not underneath a video that's open
        guard let c = camera, pulse == nil, review == nil else { return }
        StageSound.session(microphone: microphone)
        if !c.resume(microphone: microphone) {
            phase = .looking
            since = CACurrentMediaTime()
            hint = nil
            stage.scene.away = true
        }
        stage.sound.resume()
        startClock()
        StayAwake.set(true, for: "camera")
    }

    /// The app has gone out of sight. A film being made stops here and is kept, as the iPhone's own camera does.
    func leave() {
        guard recording else { pause(); return }
        var task = UIBackgroundTaskIdentifier.invalid
        let end = {
            guard task != .invalid else { return }
            UIApplication.shared.endBackgroundTask(task)
            task = .invalid
        }
        task = UIApplication.shared.beginBackgroundTask(expirationHandler: end)
        stopFilm(then: end)
    }

    /// A call or another app had the camera, or it failed: start it again, and put everything back.
    private func lost(_ error: Error?) {
        guard pulse != nil else { return }
        if let e = error {
            if (e as? ARError)?.code == .cameraUnauthorized { pause(); phase = .refused; return }
            // once in a while; a camera that can't start at all would only fail again
            guard CACurrentMediaTime() - failed > 4 else { return }
            failed = CACurrentMediaTime()
        } else if phase != .ready { return }        // already starting again
        if recording { stopFilm() } else { pause(); resume() }
    }

    func close() {
        pause()
        stage.sound.stop()
        stage.clear()
        later = []
        camera = nil
        if microphone { StageSound.session(microphone: false) }
    }

    // MARK: every frame

    private func tick(_ l: CADisplayLink) {
        guard let c = camera else { return }
        let slow = phase == .looking && !c.coaching && CACurrentMediaTime() - since > 1.2
        if slow != nudging { nudging = slow }
        guard let now = c.now() else { return }
        let dt = last > 0 ? l.timestamp - last : 1.0 / 60
        last = l.timestamp
        if let y = c.floorY {
            let was = stage.scene.floorY
            // a better idea of the floor eases in, so nothing jumps
            stage.scene.floorY = phase == .ready && abs(y - was) < 0.4 ? was + (y - was) * 0.12 : y
            if phase != .ready { floorFound() }
        }
        stage.scene.light(lumens: now.lumens, kelvin: now.kelvin)
        guard phase == .ready else { return }
        ticks += 1
        if ticks % 20 == 1 {
            know(c)
            if mode == .fit { measureGaps() }
        }
        if let until = ScreenshotMode.moment, phase == .ready {
            while played < until { stage.tick(1 / 30, camera: now.camera, film: nil); played += 1 / 30 }
            stage.tick(0, camera: now.camera, film: nil)
        } else {
            stage.tick(Float(dt), camera: now.camera, film: recording ? now.film : nil)
        }
        if recording, let t = now.film {
            if abs(t - seconds) > 0.09 { seconds = t }
            if t >= c.maxSeconds - 0.05 { stopFilm() }
        }
        eye = now.camera
    }
    private var eye = matrix_identity_float4x4
    /// Seconds of the scene that have gone by, when it stops for its picture.
    private var played: Float = 0

    /// The walls and furniture found so far.
    private func know(_ c: LiveCamera) {
        let shelves = c.shelves
        stage.scene.setShelves(shelves)
        stage.space = StageSpace(walls: c.walls, blocks: shelves, floorY: stage.scene.floorY, you: you)
    }

    private var you: SIMD2<Float> { SIMD2<Float>(eye.columns.3.x, eye.columns.3.z) }
    private var looking: SIMD2<Float> {
        let d = SIMD2<Float>(-eye.columns.2.x, -eye.columns.2.z)
        return simd_length(d) > 0.05 ? simd_normalize(d) : SIMD2<Float>(0, -1)
    }

    private func floorFound() {
        guard let c = camera, let now = c.now() else { return }
        eye = now.camera
        phase = .ready
        nudging = false
        c.settled()
        stage.scene.away = false
        stage.scene.face(looking)
        know(c)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        defer {
            let asked = later
            later = []
            asked.forEach { $0(self) }
        }
        guard !greeted else { regroup(); nextHint(); return }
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

    /// Everything back in front of you, now that the floor has been found again.
    private func regroup() {
        guard let was = left else { return }
        left = nil
        // a size is taped out afresh, against the walls as they're found this time
        let size = tapedSize
        if let id = taped { stage.remove(id); taped = nil }
        stage.regroup(from: was.you, looking: was.looking, to: you, looking: looking)
        if let t = size { set(t) }
    }

    /// Only in the Simulator, for App Store pictures.
    private func arrange() {
        switch ScreenshotMode.screen {
        case "camera-picked": stage.selected = stage.focus
        case "camera-allsizes": showsAllSizes = true
        case "camera-film":
            // where the example's own T. rex stands, so that it's in the picture as the clip's camera moves
            if let a = stage.focusActor, let x = ExampleShot.rex.toX, let z = ExampleShot.rex.toZ {
                a.set(yaw: atan2(x - ExampleShot.rex.x, z - ExampleShot.rex.z))
                a.place(at: SIMD2<Float>(x, z))
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.toggleFilm() }
        default: break
        }
    }

    // MARK: hints

    private func nextHint() {
        guard phase == .ready, !ScreenshotMode.on || ScreenshotMode.showsHints else { hint = nil; return }
        hint = mode == .fit ? (done.contains(.place) ? nil : .place) : Hint.allCases.first { $0 != .place && !done.contains($0) }
    }

    private func did(_ h: Hint) {
        guard !done.contains(h) else { return }
        done.insert(h)
        UserDefaults.standard.set(done.map(\.rawValue), forKey: "camera.hints")
        nextHint()
    }

    // MARK: putting things in

    /// Where something new should stand: near the middle of the picture, on the floor or a table, clear of the walls
    /// and the furniture, and turned so that you see what it is.
    private func spot(for model: String) -> (at: SIMD2<Float>, up: Float, yaw: Float) {
        let shape = StageModels.shape(model), s = StageModels.usualSize(model)
        var ideal = you + looking * 2
        if let c = camera, c.view.bounds.width > 0,
           let ray = c.ray(through: CGPoint(x: c.view.bounds.midX, y: c.view.bounds.height * 0.62)),
           let (p, up) = ray.lands(floorY: stage.scene.floorY, shelves: s < 0.7 ? c.shelves : []) {
            let to = SIMD2<Float>(p.x, p.z) - you, d = simd_length(to)
            // small enough for the table you're pointing at
            if up > 0, d < 4 { return (SIMD2<Float>(p.x, p.z), up, atan2(-to.x, -to.y)) }
            if d > 0.05 { ideal = you + to / d * min(d, 3.4) }
        }
        let body = StageSpace.Body(halfWidth: shape.x * s / 2, halfLength: shape.y * s / 2, height: shape.z * s, lift: StageModels.usualLift(model))
        // animals look best from the side a little; people, robots and cardboard face you
        let long = shape.y > shape.x * 1.4 && Library.item(model) != nil
        let way: Float = stage.cast.count % 2 == 0 ? 1 : -1
        let turns: [Float] = long ? [0.7 * way, -0.7 * way, way, -way, 0.35 * way, 0] : [0, 0.3 * way, -0.3 * way]
        let closest = max(body.halfLength * 0.8, body.halfWidth) + (s > 1.2 ? 1.2 : 0.75)
        let found = stage.space.spot(for: body, near: ideal, looking: looking, closest: closest, turns: turns, half: halfWidth)
        return (found.at, 0, found.yaw)
    }

    /// Half the width of the picture, a metre away.
    private var halfWidth: Float {
        guard let c = camera, c.view.bounds.width > 0, let r = c.ray(through: CGPoint(x: c.view.bounds.width, y: c.view.bounds.midY)) else { return 0.38 }
        let local = eye.inverse * SIMD4<Float>(r.direction.x, r.direction.y, r.direction.z, 0)
        return local.z < -0.01 ? max(0.2, min(1.2, abs(local.x / local.z))) : 0.38
    }

    func add(_ model: String) {
        guard phase == .ready else { later.append { $0.add(model) }; return }
        let s = spot(for: model)
        stage.add(model, at: s.at, lift: s.up > 0 ? s.up + StageModels.usualLift(model) : nil, yaw: s.yaw)
        nextHint()
    }

    func play(_ s: StageSetup) {
        guard phase == .ready else { return }
        stage.start(s, frame: StageFrame(s, from: you, looking: looking, room: stage.space.ahead(of: you, looking)))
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
        if h.id == taped { place(a, at: to); did(.place) } else { a.place(at: to) }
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
        stage.showsCorners = false
        seconds = 0
        recording = true
        // with the microphone on, the speaker stays quiet: the sounds go straight into the video instead
        if microphone { stage.sound.on = false }
        UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
        c.startFilming(in: store.shotsDir, name: "Video \(store.shots.count + 1)", units: UnitSystem(rawValue: UserDefaults.standard.string(forKey: "units") ?? "") ?? .localDefault)
    }

    func stopFilm(then: (() -> Void)? = nil) {
        guard recording, let c = camera else { then?(); return }
        recording = false
        saving = true
        stage.showsCorners = true
        stage.sound.on = soundOn
        UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
        let take = stage.endFilm()
        c.stopFilming(floorY: stage.scene.floorY) { [weak self] result in
            defer { then?() }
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
                if UIApplication.shared.applicationState == .background { self.pause() }
            }
        }
    }

    private func cancelFilm() {
        recording = false
        stage.showsCorners = true
        stage.sound.on = soundOn
        stage.cancelFilm()
        camera?.stopFilming(floorY: stage.scene.floorY) { result in
            if case .success(let folder) = result { try? FileManager.default.removeItem(at: folder) }
        }
    }

    func takePhoto() {
        guard phase == .ready, let c = camera else { return }
        stage.showsCorners = false
        stage.scene.hideCorners()
        stage.sound.play("shutter")
        flash = true
        // one frame later, so the tape round it has gone
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            let image = c.photo()
            self.stage.showsCorners = true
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
        choose(option.flatMap { o in list.first { $0.id == o.id } } ?? CameraModel.usual(list))
    }

    /// The size most people are thinking of, to start from.
    static func usual(_ list: [SizeOption]) -> SizeOption {
        let common = ["Queen", "160 × 200", "Double", ScreenshotMode.on ? "Armchair" : "Three-seat sofa", "55-inch", "55 inch"]
        for c in common { if let o = list.first(where: { $0.name.hasPrefix(c) }) { return o } }
        return list[list.count / 2]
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
        guard phase == .ready else { later.append { $0.set(t) }; return }
        if let id = taped, stage.actor(id) != nil { stage.swap(id, model: t.model); measureGaps(); return }
        let s = taping(t)
        taped = stage.add(t.model, at: s.at, lift: 0, yaw: s.yaw, entrance: .there)
        if let id = taped, let a = stage.actor(id) { place(a, at: s.at) }
    }

    /// Where a size goes first: its back to a wall with room for it, if there's one in view; otherwise in the open.
    private func taping(_ t: TapedSize) -> (at: SIMD2<Float>, yaw: Float) {
        let space = stage.space, w = Float(t.width), d = Float(t.depth)
        let body = StageSpace.Body(halfWidth: w / 2, halfLength: d / 2, height: Float(t.height))
        let open = space.spot(for: body, near: you + looking * max(1.9, d / 2 + 1.2), looking: looking, closest: max(d, w) / 2 + 0.9, turns: [0, 0.25, -0.25], half: halfWidth)
        var best = (score: space.overlap(body, at: open.at, yaw: open.yaw, tail: 1) * 4 + 0.5, at: open.at, yaw: open.yaw)
        let right = SIMD2<Float>(-looking.y, looking.x)
        for wall in space.walls {
            let c = SIMD2<Float>(wall.centre.x, wall.centre.z)
            let n = simd_dot(you - c, wall.normal) < 0 ? -wall.normal : wall.normal
            // a wall you're looking at, not the one beside you
            guard simd_dot(n, looking) < -0.35, wall.width > w * 0.7 else { continue }
            let along = SIMD2<Float>(-n.y, n.x), reach = max(0, (wall.width - w) / 2)
            for s in stride(from: -reach, through: reach + 0.001, by: 0.1) {
                let p = c + along * s + n * (d / 2 + 0.01), to = p - you
                let ahead = simd_dot(to, looking), across = abs(simd_dot(to, right))
                guard ahead > d / 2 + 0.6, ahead < 5 else { continue }
                let over = max(0, across + w / 2 * abs(simd_dot(along, right)) - ahead * halfWidth), yaw = atan2(n.x, n.y)
                var score = space.overlap(body, at: p, yaw: yaw, tail: 1) * 4 + over * 1.2 + across * 0.15
                guard score < best.score else { continue }
                // with room to get to the front of it, and not jammed against what's beside it
                for g in WallGap.around(p, yaw: yaw, width: w, depth: d, space: space) {
                    switch g.side {
                    case .front: score += max(0, 0.7 - g.metres) * 0.6
                    case .left, .right: score += max(0, 0.1 - g.metres) * 2
                    case .back: break
                    }
                }
                if score < best.score { best = (score, p, yaw) }
            }
        }
        return (best.at, best.yaw)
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
        let new = WallGap.around(a.at, yaw: a.yaw, width: a.shape.x * a.size, depth: a.length, space: stage.space)
        if new != gaps { gaps = new }
    }
}

/// How much floor is left between a taped size and the nearest wall or piece of furniture.
struct WallGap: Equatable, Identifiable {
    enum Side: String { case left = "Left", right = "Right", front = "Front", back = "Back" }
    var side: Side
    var metres: Float
    /// It's furniture that's in the way, not a wall.
    var furniture = false
    var id: String { side.rawValue }

    /// Distances from each side to what has been found so far, up to 4 m. Left and right are as you face it.
    static func around(_ at: SIMD2<Float>, yaw: Float, width: Float, depth: Float, space: StageSpace) -> [WallGap] {
        let front = SIMD2<Float>(sin(yaw), cos(yaw)), right = SIMD2<Float>(cos(yaw), -sin(yaw))
        var out: [WallGap] = []
        for (side, dir, half, across, wide) in [(Side.left, -right, width / 2, front, depth), (.right, right, width / 2, front, depth),
                                                (.front, front, depth / 2, right, width), (.back, -front, depth / 2, right, width)] {
            var wall = Float.greatestFiniteMagnitude, thing = Float.greatestFiniteMagnitude
            // from a few places along that side, starting inside it so that touching counts as no gap
            for u in [Float(-0.45), -0.2, 0, 0.2, 0.45] {
                let from = at + across * (u * wide)
                let d = space.ahead(of: from, dir, limit: half + 4.01)
                if d < half + 4 { wall = min(wall, max(0, d - half)) }
                if let f = space.furniture(from: from + dir * (half * 0.7), dir, limit: half * 0.3 + 4) { thing = min(thing, max(0, f - half * 0.3)) }
            }
            let best = min(wall, thing)
            if best < 4 { out.append(WallGap(side: side, metres: (best * 100).rounded() / 100, furniture: thing < wall)) }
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
