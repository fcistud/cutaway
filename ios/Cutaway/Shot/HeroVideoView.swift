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
/// Drawn live, the way the editor draws it, so it is what you'll get.
struct HeroVideoView: UIViewRepresentable {
    var model: String = "trex"
    var action: String = "walk"

    func makeUIView(context: Context) -> HeroStage { HeroStage(model: model, action: action) }
    func updateUIView(_ uiView: HeroStage, context: Context) {}
    static func dismantleUIView(_ uiView: HeroStage, coordinator: ()) { uiView.stop() }

    final class HeroStage: UIView {
        private var data: ShotData?
        private var shot: ShotScene?
        private let player = AVQueuePlayer()
        private var looper: AVPlayerLooper?
        private let playerLayer = AVPlayerLayer()
        private let scn = SCNView(frame: .zero)
        private var link: CADisplayLink?

        init(model: String, action: String) {
            super.init(frame: .zero)
            backgroundColor = .black
            clipsToBounds = true
            guard let folder = Bundle.main.url(forResource: "Example", withExtension: nil), let d = ShotData.load(folder) else { return }
            data = d
            let s = ShotScene(data: d)
            shot = s
            if let lib = Library.item(model) {
                // walks across the far half of the room as the camera turns to find it
                var t = ShotThing(model: lib.id, x: -3.2, z: 2.5, size: 1.6)
                t.action = action
                t.toX = -1.2; t.toZ = 2.5
                t.then = "act"
                s.set([t])
            }
            playerLayer.player = player
            playerLayer.videoGravity = .resizeAspectFill
            layer.addSublayer(playerLayer)
            looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: d.video))
            player.isMuted = true
            scn.backgroundColor = .clear
            scn.isOpaque = false
            scn.scene = s.scene
            scn.pointOfView = s.camera
            scn.antialiasingMode = .multisampling4X
            scn.rendersContinuously = true
            scn.isPlaying = false
            scn.isUserInteractionEnabled = false
            addSubview(scn)
            isAccessibilityElement = true
            accessibilityLabel = "A video of a room with a dinosaur walking through it, added by Cutaway"
            if ScreenshotMode.on {
                player.seek(to: CMTime(seconds: 3.4, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
            } else {
                player.play()
            }
            let l = CADisplayLink(target: self, selector: #selector(tick))
            l.add(to: .main, forMode: .common)
            link = l
        }

        required init?(coder: NSCoder) { fatalError() }

        func stop() { link?.invalidate(); link = nil; player.pause() }

        /// The clip fills the view (cropped to fit); the 3D gets the same crop.
        override func layoutSubviews() {
            super.layoutSubviews()
            playerLayer.frame = bounds
            scn.frame = bounds
            tick()
        }

        @objc private func tick() {
            guard let d = data, let s = shot, bounds.width > 0 else { return }
            var t = player.currentTime().seconds
            if !t.isFinite { t = 0 }
            if ScreenshotMode.on { t = 3.4 }
            // aspect fill: the part of the video that shows
            let v = d.size, b = bounds.size
            let k = max(b.width / v.width, b.height / v.height)
            let crop = CGRect(x: (v.width - b.width / k) / 2, y: (v.height - b.height / k) / 2, width: b.width / k, height: b.height / k)
            s.update(time: t, size: b, crop: crop, showHelpers: false)
            scn.sceneTime = t
        }
    }
}
