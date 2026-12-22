import Foundation
import simd

/// Everything added to one video: the things in it, the weather, and the sound. Saved beside the video as take.json,
/// so nothing you do to it is final.
struct Take: Codable, Equatable {
    var things: [ShotThing] = []
    var effects: [StageEffect] = []
    /// Music and air that play throughout.
    var loops: [String] = []
    /// Voices and footsteps, as they happened while filming.
    var cues: [SoundCue] = []
    /// The creatures' sounds and the music are in the video.
    var soundOn = true
    /// What the microphone heard is in the video.
    var voiceOn = true

    static let file = "take.json"

    /// A video's take. Ones made by Cutaway 3 kept only a list of things.
    static func load(_ folder: URL) -> Take {
        if let data = try? Data(contentsOf: folder.appendingPathComponent(file)), let t = try? JSONDecoder().decode(Take.self, from: data) { return t }
        if let data = try? Data(contentsOf: folder.appendingPathComponent("things.json")), let list = try? JSONDecoder().decode([ShotThing].self, from: data) {
            return Take(things: list)
        }
        return Take()
    }

    func save(_ folder: URL) {
        if let data = try? JSONEncoder().encode(self) { try? data.write(to: folder.appendingPathComponent(Take.file), options: .atomic) }
    }

    /// The sounds to mix in: the ones that happened while filming, and ones for things told to do something since.
    func soundtrack(seconds: Double) -> [SoundCue] {
        guard soundOn else { return [] }
        let quiet = Set(things.filter { $0.filmed == nil }.map { $0.id.uuidString.prefix(8).description })
        var all = cues.filter { c in guard let by = c.by else { return true }; return !quiet.contains(by) && things.contains { $0.id.uuidString.hasPrefix(by) } }
        for t in things where t.filmed == nil { all += t.sounds(seconds: seconds) }
        return all.sorted { $0.t < $1.t }
    }
}

extension ShotThing {
    /// The sounds of a thing following its instructions: footsteps while it walks, its voice each time it acts.
    func sounds(seconds: Double) -> [SoundCue] {
        guard let lib = Library.item(model) else { return [] }
        var out: [SoundCue] = []
        let run = action == "run"
        let speed = lib.cruise(run: run, size: size)
        let reach = moves ? Double(simd_distance(SIMD2<Float>(x, z), SIMD2<Float>(toX ?? x, toZ ?? z)) / max(0.01, speed)) : 0
        let rig = RigFile.of(lib)
        let heavy = max(0.05, min(1, size * size / 3))
        if moves, let feet = lib.feet, let marks = lib.steps?[action], let T = rig?.duration(action), T > 0 {
            let round = Double(T / lib.stride(run: run, size: size))
            var k = 0.0
            while k * round < min(reach, seconds) {
                for m in marks where (k + m) * round < min(reach, seconds) {
                    out.append(SoundCue(t: Float((k + m) * round), name: feet, gain: 0.25 + 0.75 * heavy))
                }
                k += 1
            }
        }
        let doing = moves ? (then ?? "stand") : action
        if doing == "act" || doing == "wave", let voice = lib.voice {
            let own = Double(rig?.duration(doing) ?? 0)
            let every = max(own > 0 ? own : Double((Trick(rawValue: lib.trick ?? "hop") ?? .hop).seconds) + 0.7, 0.4)
            // a dance or a bark goes on; the voice joins in now and then
            let gap = every * max(1, (1.7 / every).rounded(.up))
            var t = moves ? reach : 0
            while t < seconds - 0.2 { out.append(SoundCue(t: Float(t), name: voice, gain: 0.9)); t += gap }
        }
        return out
    }
}
