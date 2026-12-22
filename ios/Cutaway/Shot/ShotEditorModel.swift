import AVFoundation
import Photos
import SceneKit
import SwiftUI

/// A video being looked at or changed: the clip, what's in it, its sound, and the finished file when it's ready.
@MainActor
final class ShotEditorModel: NSObject, ObservableObject, Identifiable {
    enum Render: Equatable {
        case none, working, ready(URL), failed(String)
    }

    /// The time, on its own so that only the scrubber redraws sixty times a second.
    final class Clock: ObservableObject { @Published var time = 0.0 }

    let folder: URL
    let data: ShotData
    let shot: ShotScene
    let player = AVPlayer()
    let clock = Clock()
    @Published var take: Take {
        didSet {
            guard take != oldValue else { return }
            apply()
            stale = true
            render = .none
            job?.cancel(); job = nil
            if take.cues != oldValue.cues || take.loops != oldValue.loops || take.soundOn != oldValue.soundOn || take.voiceOn != oldValue.voiceOn
                || take.things.map(\.action) != oldValue.things.map(\.action) || take.things.map(\.id) != oldValue.things.map(\.id) || take.things.map(\.then) != oldValue.things.map(\.then) {
                mixSoon()
            }
        }
    }
    @Published var selected: UUID? { didSet { shot.selected = selected; refresh() } }
    @Published private(set) var playing = false
    @Published private(set) var render: Render = .none
    @Published private(set) var progress = 0.0
    @Published private(set) var saved = false
    /// The part of the video that shows: the finished clip's shape.
    let crop: CGRect
    weak var scnView: SCNView?
    var viewSize: CGSize = .zero
    private var backdrop: Backdrop?
    private var pulse: Pulse?
    private var job: Task<Void, Never>?
    private var mixing: Task<Void, Never>?
    private var voice: [Float]?
    private var heard = false
    private var stale = false

    var time: Double { clock.time }
    var hasVoice: Bool { voice != nil }

    init?(folder: URL) {
        guard let d = ShotData.load(folder) else { return nil }
        self.folder = folder
        data = d
        shot = ShotScene(data: d)
        crop = ShotExporter.crop(for: d.size)
        take = Take.load(folder)
        super.init()
        player.replaceCurrentItem(with: AVPlayerItem(url: d.video))
        player.actionAtItemEnd = .pause
        player.isMuted = true
        backdrop = Backdrop(player: player, scene: shot.scene)
        backdrop?.frame(crop, of: d.size)
        apply()
    }

    /// There's a view to draw in: start watching for pictures.
    func wake() {
        if pulse == nil { pulse = Pulse { [weak self] _ in self?.tick() } }
        refresh()
    }

    private func apply() {
        shot.set(take.things)
        shot.effects.set(take.effects)
        refresh()
    }

    func save() {
        guard stale else { return }
        stale = false
        take.save(folder)
        ShotThumbs.shared.forget(folder)
    }

    /// The stage as it was when the picture that's showing was filmed.
    func refresh() {
        guard viewSize.width > 0 else { return }
        shot.update(time: min(data.duration, backdrop?.time ?? time), size: viewSize, crop: crop)
    }

    // MARK: things

    var selectedThing: ShotThing? { take.things.first { $0.id == selected } }

    func change(_ id: UUID?, _ edit: (inout ShotThing) -> Void) {
        guard let id = id, let i = take.things.firstIndex(where: { $0.id == id }) else { return }
        edit(&take.things[i])
    }

    func remove(_ id: UUID) {
        if selected == id { selected = nil }
        take.things.removeAll { $0.id == id }
    }

    /// Puts something on the floor in the middle of the picture, facing the camera.
    func add(_ model: String) {
        let size = viewSize.width > 0 ? viewSize : CGSize(width: 360, height: 640)
        let big = StageModels.usualSize(model), lift = StageModels.usualLift(model), shape = StageModels.shape(model)
        guard let f = data.frame(at: time) else { return }
        let you = SIMD2<Float>(f.transform.columns.3.x, f.transform.columns.3.z)
        let p = shot.ray(CGPoint(x: size.width / 2, y: size.height * 0.66), in: size, time: time, crop: crop)?.meets(y: data.floorY)
        var to = p.map { SIMD2<Float>($0.x, $0.z) - you } ?? SIMD2<Float>(-f.transform.columns.2.x, -f.transform.columns.2.z) * 2
        // a long animal facing you needs its head a metre or so from the camera: step it back if not
        let near = shape.y * big / 2 + 1, far = simd_length(to)
        if far > 0.01, far < near { to *= near / far }
        var t = ShotThing(model: model, x: you.x + to.x, z: you.y + to.y, lift: lift, size: big)
        t.yaw = atan2(-to.x, -to.y)
        take.things.append(t)
        selected = t.id
    }

    /// Gives the chosen thing something to do from the start of the clip.
    func setAction(_ a: String) {
        change(selected) { t in
            if a == "filmed" { t.restore(); return }
            t.give(a, from: 0)
            if (a == "walk" || a == "run") && t.toX == nil {
                // a first goal: two of its own lengths ahead
                let step = max(1.2, t.size * 2)
                t.toX = t.x + sin(t.yaw) * step
                t.toZ = t.z + cos(t.yaw) * step
            }
        }
        seek(0)
        play()
    }

    // MARK: time

    func seek(_ t: Double) {
        clock.time = max(0, min(data.duration, t))
        player.seek(to: CMTime(seconds: time, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        refresh()
    }

    func togglePlay() { playing ? pause() : play() }

    func play() {
        guard !playing else { return }
        if time >= data.duration - 0.05 { seek(0) }
        playing = true
        player.play()
    }

    func pause() {
        playing = false
        player.pause()
    }

    private func tick() {
        let fresh = backdrop?.advance() ?? true
        if playing {
            let t = player.currentTime().seconds
            if t.isFinite { clock.time = min(backdrop?.time ?? t, data.duration) }
            // goes round and round
            if t >= data.duration - 0.03 || player.timeControlStatus == .paused { player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero); player.play() }
        }
        if fresh { refresh() }
    }

    // MARK: sound

    /// Puts the sound together as the finished video will have it, and plays the clip with it.
    func mixSoon() {
        mixing?.cancel()
        let take = take, data = data, known = voice, asked = heard
        mixing = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 120_000_000)
            guard !Task.isCancelled else { return }
            let made = await Task.detached(priority: .userInitiated) { () -> (URL?, [Float]?) in
                let asset = AVURLAsset(url: data.video)
                var voice = known
                if !asked { voice = await SoundMix.voice(of: asset) }
                let cues = take.soundtrack(seconds: data.duration), loops = take.soundOn ? take.loops : []
                let speech = take.voiceOn ? voice : nil
                guard speech != nil || !cues.isEmpty || !loops.isEmpty else { return (nil, voice) }
                let (l, r) = SoundMix.render(cues: cues, loops: loops, voice: speech, seconds: data.duration)
                let url = FileManager.default.temporaryDirectory.appendingPathComponent("cutaway-preview-\(UUID().uuidString).m4a")
                do { try SoundMix.write(l, r, to: url) } catch { return (nil, voice) }
                return (url, voice)
            }.value
            guard let self = self, !Task.isCancelled else { return }
            self.voice = made.1
            self.heard = true
            await self.load(sound: made.0)
        }
    }

    private func load(sound: URL?) async {
        let picture = AVURLAsset(url: data.video)
        let comp = AVMutableComposition()
        let length = CMTime(seconds: data.duration, preferredTimescale: 600)
        guard let v = try? await picture.loadTracks(withMediaType: .video).first,
              let cv = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else { return }
        let full = (try? await v.load(.timeRange).duration) ?? length
        try? cv.insertTimeRange(CMTimeRange(start: .zero, duration: CMTimeMinimum(full, length)), of: v, at: .zero)
        if let s = sound, let a = try? await AVURLAsset(url: s).loadTracks(withMediaType: .audio).first,
           let ca = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            let l = (try? await a.load(.timeRange).duration) ?? length
            try? ca.insertTimeRange(CMTimeRange(start: .zero, duration: CMTimeMinimum(l, length)), of: a, at: .zero)
        }
        let was = time, on = playing
        player.replaceCurrentItem(with: AVPlayerItem(asset: comp))
        player.isMuted = false
        await player.seek(to: CMTime(seconds: was, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        if on { player.play() }
    }

    // MARK: the finished video

    /// Starts making the finished video, unless it's already made or on its way.
    func make(endCard: Bool) {
        switch render { case .working, .ready: return; default: break }
        render = .working
        progress = 0
        let data = data, take = take
        job = Task { [weak self] in
            let work = Task.detached(priority: .userInitiated) {
                try await ShotExporter.export(data, take: take, endCard: endCard) { p in Task { @MainActor in self?.progress = p } }
            }
            do {
                let url = try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
                guard let self = self, !Task.isCancelled else { return }
                self.render = .ready(url)
            } catch {
                guard let self = self, !Task.isCancelled else { return }
                self.render = .failed(error.localizedDescription)
            }
        }
    }

    /// The end card was turned on or off: what's been made no longer matches.
    func unmake() { job?.cancel(); job = nil; render = .none; saved = false; unfinished = false }

    /// The app has gone out of sight. iPhones don't let apps draw then, so a video that's being made stops here…
    func leave() {
        pause()
        guard case .working = render else { return }
        job?.cancel()
        job = nil
        render = .none
        unfinished = true
    }

    /// …and is made from the start when you're back.
    func back(endCard: Bool) {
        guard unfinished else { return }
        unfinished = false
        make(endCard: endCard)
    }
    private var unfinished = false

    func saveToPhotos(_ url: URL) async -> Bool {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { return false }
        do {
            try await PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url) }
            saved = true
            return true
        } catch { return false }
    }

    func close() {
        pause()
        pulse?.stop()
        pulse = nil
        mixing?.cancel()
        job?.cancel()
        save()
    }

    // MARK: gestures, in the picture's own points

    private enum Drag { case thing(UUID, SIMD2<Float>), goal(UUID) }
    private var drag: Drag?

    private func floor(_ p: CGPoint, lift: Float = 0) -> SIMD2<Float>? {
        shot.ray(p, in: viewSize, time: time, crop: crop)?.meets(y: data.floorY + lift).map { SIMD2<Float>($0.x, $0.z) }
    }

    func tap(_ p: CGPoint, in view: SCNView, editing: Bool) {
        guard editing else { togglePlay(); return }
        if let id = shot.thing(at: p, in: view) { selected = id; return }
        guard let t = selectedThing, let to = floor(p, lift: t.lift) else { selected = nil; return }
        change(t.id) { $0.move(toX: to.x, z: to.y, at: time) }
    }

    func dragBegan(_ p: CGPoint, in view: SCNView) {
        if let t = selectedThing, t.moves, let tx = t.toX, let tz = t.toZ {
            let goal = view.projectPoint(SCNVector3(tx, data.floorY + 0.1, tz))
            if hypot(CGFloat(goal.x) - p.x, CGFloat(goal.y) - p.y) < 44 { drag = .goal(t.id); return }
        }
        if let id = shot.thing(at: p, in: view, reach: 44), let t = take.things.first(where: { $0.id == id }) {
            let at = t.pose(at: time).at
            guard let q = floor(p, lift: t.lift) else { return }
            selected = id
            drag = .thing(id, SIMD2<Float>(at.x, at.z) - q)
        } else { drag = nil }
    }

    func dragMoved(_ p: CGPoint) {
        guard let d = drag else { return }
        switch d {
        case .thing(let id, let offset):
            guard let q = floor(p, lift: take.things.first { $0.id == id }?.lift ?? 0) else { return }
            change(id) { $0.move(toX: q.x + offset.x, z: q.y + offset.y, at: time) }
        case .goal(let id):
            guard let q = floor(p) else { return }
            change(id) { $0.toX = q.x; $0.toZ = q.y }
        }
    }

    func dragEnded() { drag = nil }
    func pinch(_ k: CGFloat) { change(selected) { $0.resize(to: $0.size * Float(k)) } }
    func rotate(_ r: CGFloat) { change(selected) { $0.turn(by: -Float(r), at: time) } }
}
