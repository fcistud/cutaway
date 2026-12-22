import Foundation

/// The example clip from blender-anything (a made-up room filmed in Blender, so its camera is known exactly), copied
/// into your videos when you ask for it, so you can try putting things in a video without filming one.
enum ExampleShot {
    static let folderName = "example-night-room"

    /// The T. rex the example is shown with: it steps out in front of the desk, half turned to the camera so that you
    /// see its face, then roars. In the clip's own metres (y up); the camera starts at (-1.25, 3.45), looking for it.
    static var rex: ShotThing {
        var t = ShotThing(model: "trex", x: -3.68, z: 1.20, size: 1.3)
        t.action = "walk"
        t.toX = -3.35; t.toZ = 1.35
        t.then = "act"
        return t
    }

    /// The moment pictures show: its mouth open and its head level, the camera on it.
    static let still = 2.81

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
