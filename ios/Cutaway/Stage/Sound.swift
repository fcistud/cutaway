import Accelerate
import AVFoundation
import QuartzCore

/// A sound at a moment of a video.
struct SoundCue: Codable, Hashable {
    var t: Float
    var name: String
    var gain: Float = 1
    /// -1 left, 1 right.
    var pan: Float = 0
    /// The start of the id of whoever made it, so it goes if they're taken out.
    var by: String? = nil
}

/// Cutaway's own sounds (Resources/Sounds, built by tools/sounds/build_sounds.py).
enum SoundBank {
    static let rate = 44_100.0

    struct Info: Codable {
        var file: String
        var gain: Float
        var loop: Bool?
    }

    private struct File: Codable {
        var sounds: [String: Info]
        var recordings: [String]
    }

    static let folder: URL? = Bundle.main.url(forResource: "Sounds", withExtension: nil)

    private static let file: File = {
        guard let url = folder?.appendingPathComponent("sounds.json"), let data = try? Data(contentsOf: url),
              let f = try? JSONDecoder().decode(File.self, from: data) else { return File(sounds: [:], recordings: []) }
        return f
    }()

    static var names: [String] { file.sounds.keys.sorted() }
    /// Who made the recordings, for the credits.
    static var recordings: [String] { file.recordings }
    static func info(_ name: String) -> Info? { file.sounds[name] }
    static func url(_ name: String) -> URL? { info(name).flatMap { folder?.appendingPathComponent($0.file) } }

    private static let lock = NSLock()
    private static var decoded: [String: [Float]] = [:]

    /// The sound as numbers at 44,100 a second, one channel, already at its own loudness.
    static func samples(_ name: String) -> [Float] {
        lock.lock()
        if let s = decoded[name] { lock.unlock(); return s }
        lock.unlock()
        guard let url = url(name), let gain = info(name)?.gain, let s = read(url) else { return [] }
        let out = s.map { $0 * gain }
        lock.lock(); decoded[name] = out; lock.unlock()
        return out
    }

    /// Any sound file as one channel at 44,100 a second.
    static func read(_ url: URL) -> [Float]? {
        guard let f = try? AVAudioFile(forReading: url), f.length > 0,
              let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length)) else { return nil }
        do { try f.read(into: b) } catch { return nil }
        guard let channels = b.floatChannelData else { return nil }
        let n = Int(b.frameLength), c = Int(f.processingFormat.channelCount)
        var mono = [Float](repeating: 0, count: n)
        for k in 0..<c { for i in 0..<n { mono[i] += channels[k][i] / Float(c) } }
        return resampled(mono, from: f.processingFormat.sampleRate)
    }

    static func resampled(_ x: [Float], from r: Double) -> [Float] {
        guard abs(r - rate) > 1, x.count > 1 else { return x }
        let n = Int(Double(x.count) * rate / r)
        return (0..<n).map { i in
            let p = Double(i) * r / rate, k = min(x.count - 2, Int(p))
            return x[k] + (x[k + 1] - x[k]) * Float(p - Double(k))
        }
    }
}

/// Plays sounds as things happen on the live stage.
final class StageSound {
    private var players: [String: [AVAudioPlayer]] = [:]
    private var loops: [String: AVAudioPlayer] = [:]
    private var lastPlayed: [String: TimeInterval] = [:]
    /// Off: nothing comes out of the speaker. Sounds are still added to videos.
    var on = true { didSet { loops.values.forEach { $0.volume = on ? SoundBank.info(name(of: $0))?.gain ?? 0.5 : 0 } } }

    private func name(of p: AVAudioPlayer) -> String { p.url?.deletingPathExtension().lastPathComponent ?? "" }

    func play(_ name: String, gain: Float = 1) {
        guard on, gain > 0.02, let info = SoundBank.info(name), let url = SoundBank.url(name) else { return }
        let now = CACurrentMediaTime()
        // a herd of footsteps is a herd, not a machine gun
        if now - (lastPlayed[name] ?? 0) < 0.05 { return }
        lastPlayed[name] = now
        var list = players[name] ?? []
        let free: AVAudioPlayer
        if let p = list.first(where: { !$0.isPlaying }) {
            free = p
        } else if list.count < 4, let p = try? AVAudioPlayer(contentsOf: url) {
            p.prepareToPlay()
            list.append(p)
            players[name] = list
            free = p
        } else { return }
        free.volume = min(1, info.gain * gain)
        free.currentTime = 0
        free.play()
    }

    /// Music and air for a scene: starts what's new, stops what's gone.
    func setLoops(_ names: [String]) {
        for (n, p) in loops where !names.contains(n) { p.stop(); loops[n] = nil }
        for n in names where loops[n] == nil {
            guard let url = SoundBank.url(n), let p = try? AVAudioPlayer(contentsOf: url) else { continue }
            p.numberOfLoops = -1
            p.volume = on ? SoundBank.info(n)?.gain ?? 0.5 : 0
            p.play()
            loops[n] = p
        }
    }

    func pause() { loops.values.forEach { $0.pause() } }
    func resume() { loops.values.forEach { $0.play() } }
    func stop() {
        loops.values.forEach { $0.stop() }
        loops = [:]
        players.values.joined().forEach { $0.stop() }
    }

    /// Plays alongside whatever music is on, and keeps to the silent switch; with the microphone on, through the speaker.
    static func session(microphone: Bool) {
        let s = AVAudioSession.sharedInstance()
        if microphone { try? s.setCategory(.playAndRecord, mode: .videoRecording, options: [.defaultToSpeaker, .mixWithOthers, .allowBluetoothA2DP]) }
        else { try? s.setCategory(.ambient, options: [.mixWithOthers]) }
        try? s.setActive(true)
    }
}

/// Mixes a video's sound: what the microphone heard, the creatures' voices and footsteps, and any music.
enum SoundMix {
    /// Left and right, 44,100 a second, never louder than the file can hold.
    static func render(cues: [SoundCue], loops: [String], voice: [Float]?, seconds: Double, effects: Float = 1) -> ([Float], [Float]) {
        let n = max(1, Int(seconds * SoundBank.rate))
        var l = [Float](repeating: 0, count: n), r = l
        // with a voice to hear, everything else steps back a little
        let level: Float = effects * (voice == nil ? 1 : 0.72)
        for c in cues {
            let s = SoundBank.samples(c.name), at = Int(Double(c.t) * SoundBank.rate)
            guard !s.isEmpty, at < n else { continue }
            let pan = max(-1, min(1, c.pan)) * 0.6
            let gl = c.gain * level * (1 - max(0, pan)), gr = c.gain * level * (1 + min(0, pan))
            SoundMix.add(s, from: max(0, -at), to: &l, at: max(0, at), gain: gl)
            SoundMix.add(s, from: max(0, -at), to: &r, at: max(0, at), gain: gr)
        }
        for name in loops {
            let s = SoundBank.samples(name)
            guard !s.isEmpty else { continue }
            let g = level * 0.8
            var at = 0
            while at < n { SoundMix.add(s, from: 0, to: &l, at: at, gain: g); SoundMix.add(s, from: 0, to: &r, at: at, gain: g); at += s.count }
        }
        if let v = voice { SoundMix.add(v, from: 0, to: &l, at: 0, gain: 1); SoundMix.add(v, from: 0, to: &r, at: 0, gain: 1) }
        // the last fraction of a second fades, and peaks are rounded off rather than clipped
        let tail = min(n, Int(0.25 * SoundBank.rate))
        for i in (n - tail)..<n { let f = Float(n - i) / Float(tail); l[i] *= f; r[i] *= f }
        round(&l); round(&r)
        return (l, r)
    }

    /// Adds a sound, louder or quieter, into a longer one.
    private static func add(_ s: [Float], from: Int, to out: inout [Float], at: Int, gain: Float) {
        let k = min(s.count - from, out.count - at)
        guard k > 0 else { return }
        var g = gain
        s.withUnsafeBufferPointer { a in
            out.withUnsafeMutableBufferPointer { b in
                vDSP_vsma(a.baseAddress! + from, 1, &g, b.baseAddress! + at, 1, b.baseAddress! + at, 1, vDSP_Length(k))
            }
        }
    }

    /// Rounds off anything too loud. Most sounds never get there, so they're left alone in one go.
    private static func round(_ x: inout [Float]) {
        var top: Float = 0
        vDSP_maxmgv(x, 1, &top, vDSP_Length(x.count))
        guard top >= 0.8 else { return }
        x.withUnsafeMutableBufferPointer { b in for i in b.indices where abs(b[i]) >= 0.8 { b[i] = soft(b[i]) } }
    }

    static func soft(_ x: Float) -> Float { abs(x) < 0.8 ? x : (x > 0 ? 1 : -1) * (0.8 + 0.2 * tanh((abs(x) - 0.8) / 0.2)) }

    /// Saves a mix as a small sound file.
    static func write(_ l: [Float], _ r: [Float], to url: URL) throws {
        try? FileManager.default.removeItem(at: url)
        guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: SoundBank.rate, channels: 2, interleaved: false),
              let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44_100) else { throw CocoaError(.fileWriteUnknown) }
        let file = try AVAudioFile(forWriting: url, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: SoundBank.rate,
                                                               AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 160_000],
                                   commonFormat: .pcmFormatFloat32, interleaved: false)
        var at = 0
        while at < l.count {
            let k = min(Int(b.frameCapacity), l.count - at)
            b.frameLength = AVAudioFrameCount(k)
            for i in 0..<k { b.floatChannelData![0][i] = l[at + i]; b.floatChannelData![1][i] = r[at + i] }
            try file.write(from: b)
            at += k
        }
    }

    /// The sound recorded with a video, if any, as numbers.
    static func voice(of asset: AVURLAsset) async -> [Float]? {
        guard let track = try? await asset.loadTracks(withMediaType: .audio).first, let reader = try? AVAssetReader(asset: asset) else { return nil }
        let out = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: SoundBank.rate, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
        ])
        guard reader.canAdd(out) else { return nil }
        reader.add(out)
        guard reader.startReading() else { return nil }
        var all: [Float] = []
        while let sample = out.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(sample) else { continue }
            let bytes = CMBlockBufferGetDataLength(block)
            var part = [Float](repeating: 0, count: bytes / 4)
            let status = part.withUnsafeMutableBytes { CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: bytes / 4 * 4, destination: $0.baseAddress!) }
            if status == kCMBlockBufferNoErr { all += part }
        }
        return all.isEmpty ? nil : all
    }

    /// Puts a picture and a sound together without touching the picture's quality.
    static func join(picture: URL, sound: URL, name: String) async throws -> URL {
        let pic = AVURLAsset(url: picture), aud = AVURLAsset(url: sound)
        guard let v = try await pic.loadTracks(withMediaType: .video).first else { return picture }
        let comp = AVMutableComposition()
        let duration = try await pic.load(.duration)
        guard let cv = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else { return picture }
        try cv.insertTimeRange(CMTimeRange(start: .zero, duration: duration), of: v, at: .zero)
        if let a = try await aud.loadTracks(withMediaType: .audio).first,
           let ca = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            let length = try await aud.load(.duration)
            try ca.insertTimeRange(CMTimeRange(start: .zero, duration: CMTimeMinimum(duration, length)), of: a, at: .zero)
        }
        let out = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try? FileManager.default.removeItem(at: out)
        guard let export = AVAssetExportSession(asset: comp, presetName: AVAssetExportPresetPassthrough) else { return picture }
        export.outputURL = out
        export.outputFileType = .mp4
        await export.export()
        return export.status == .completed ? out : picture
    }
}
