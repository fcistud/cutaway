import QuartzCore

/// Calls back with every new frame of the screen, for as long as it's kept.
final class Pulse {
    private let run: (CADisplayLink) -> Void
    private var link: CADisplayLink?

    private final class Relay: NSObject {
        weak var pulse: Pulse?
        @objc func fire(_ l: CADisplayLink) { if let p = pulse { p.run(l) } else { l.invalidate() } }
    }

    init(_ run: @escaping (CADisplayLink) -> Void) {
        self.run = run
        let relay = Relay()
        relay.pulse = self
        let l = CADisplayLink(target: relay, selector: #selector(Relay.fire(_:)))
        if let slow = ScreenshotMode.framesPerSecond { l.preferredFrameRateRange = CAFrameRateRange(minimum: 4, maximum: Float(slow), preferred: Float(slow)) }
        l.add(to: .main, forMode: .common)
        link = l
    }

    func stop() { link?.invalidate(); link = nil }
    deinit { link?.invalidate() }
}
