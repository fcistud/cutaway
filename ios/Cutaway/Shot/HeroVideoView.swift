import AVFoundation
import SceneKit
import SwiftUI

/// Which version of the app this is: the one that leads with putting things in your videos, or the one that leads with
/// checking what fits. Set per build (CUTAWAY_LEAD in project.yml), changeable in Settings, and by `-lead room` at launch.
enum Lead: String, CaseIterable, Identifiable {
    case video, room
    var id: String { rawValue }
    var title: String { self == .video ? "Put things in videos" : "Check what fits" }

    static var built: Lead {
        (Bundle.main.object(forInfoDictionaryKey: "CutawayLead") as? String).flatMap(Lead.init) ?? .video
    }

    static var launchArgument: Lead? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-lead"), i + 1 < args.count else { return nil }
        return Lead(rawValue: args[i + 1])
    }

    /// The setting, if someone changed it; otherwise how the app was built.
    static func current(_ stored: String) -> Lead { launchArgument ?? Lead(rawValue: stored) ?? built }
}

/// The example clip playing in a loop with a T. rex walking through it: the first thing the video version shows.
/// Drawn live, the way the camera and the editor draw it, so it is what you'll get.
struct HeroVideoView: UIViewRepresentable {
    func makeUIView(context: Context) -> HeroStage { HeroStage() }
    func updateUIView(_ uiView: HeroStage, context: Context) {}
    static func dismantleUIView(_ uiView: HeroStage, coordinator: ()) { uiView.stop() }

    final class HeroStage: UIView {
        private var shot: ShotScene?
        private var player: AVPlayer?
        private var backdrop: Backdrop?
        private let scn = SCNView(frame: .zero)
        private var pulse: Pulse?
        private var ended: NSObjectProtocol?

        init() {
            super.init(frame: .zero)
            backgroundColor = .black
            clipsToBounds = true
            isAccessibilityElement = true
            accessibilityLabel = "A video of a room with a dinosaur walking through it, added by Cutaway"
            guard let folder = Bundle.main.url(forResource: "Example", withExtension: nil), let d = ShotData.load(folder) else { return }
            let s = ShotScene(data: d), p = AVPlayer(url: d.video)
            s.set([ExampleShot.rex])
            p.isMuted = true
            p.actionAtItemEnd = .none
            // whatever is playing on the phone carries on
            p.preventsDisplaySleepDuringVideoPlayback = false
            shot = s
            player = p
            backdrop = Backdrop(player: p, scene: s.scene)
            scn.backgroundColor = .black
            scn.scene = s.scene
            scn.pointOfView = s.camera
            scn.antialiasingMode = .multisampling4X
            scn.rendersContinuously = true
            scn.isPlaying = false
            scn.isUserInteractionEnabled = false
            ScreenshotMode.ease(scn)
            addSubview(scn)
            ended = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: p.currentItem, queue: .main) { [weak p] _ in p?.seek(to: .zero) }
            if ScreenshotMode.on { p.seek(to: CMTime(seconds: ExampleShot.still, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) }
        }

        required init?(coder: NSCoder) { fatalError() }

        deinit { if let e = ended { NotificationCenter.default.removeObserver(e) } }

        func stop() { pulse?.stop(); pulse = nil; player?.pause() }

        /// The clip fills the view (cropped to fit); the 3D gets the same crop.
        override func layoutSubviews() {
            super.layoutSubviews()
            scn.frame = bounds
            tick()
        }

        /// A film nobody can see doesn't need to play: scrolled away, or under another screen.
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil {
                pulse?.stop(); pulse = nil
                player?.pause()
            } else if pulse == nil, player != nil {
                pulse = Pulse { [weak self] _ in self?.tick() }
                if !ScreenshotMode.on { player?.play() }
            }
        }

        private func tick() {
            guard let s = shot, bounds.width > 0 else { return }
            backdrop?.advance()
            let t = backdrop?.time ?? player?.currentTime().seconds ?? 0
            // aspect fill: the part of the video that shows
            let v = s.data.size, b = bounds.size
            let k = max(b.width / v.width, b.height / v.height)
            let crop = CGRect(x: (v.width - b.width / k) / 2, y: (v.height - b.height / k) / 2, width: b.width / k, height: b.height / k)
            backdrop?.frame(crop, of: v)
            s.update(time: t.isFinite ? t : 0, size: b, crop: crop, showHelpers: false)
        }
    }
}
