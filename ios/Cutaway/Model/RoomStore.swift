import Foundation
import SwiftUI

/// A filmed video, saved as a folder: shot.mp4, camera.json, take.json (what's been put in it) and a Blender script.
struct Shot: Identifiable, Hashable {
    var id: String { folder.lastPathComponent }
    var folder: URL
    var name: String
    var created: Date
    var frames: Int
    var fps: Double
    var duration: Double { fps > 0 ? Double(frames) / fps : 0 }
    var video: URL { folder.appendingPathComponent("shot.mp4") }
}

/// Keeps rooms (one JSON file each) and shots on this iPhone. Nothing is sent anywhere.
final class RoomStore: ObservableObject {
    @Published private(set) var rooms: [Room] = []
    @Published private(set) var shots: [Shot] = []
    @Published var pendingImport: Room?

    private let roomsDir: URL
    let shotsDir: URL

    init() {
        let fm = FileManager.default
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        roomsDir = support.appendingPathComponent("Rooms", isDirectory: true)
        shotsDir = fm.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Shots", isDirectory: true)
        try? fm.createDirectory(at: roomsDir, withIntermediateDirectories: true)
        try? fm.createDirectory(at: shotsDir, withIntermediateDirectories: true)
        reload()
        if ScreenshotMode.on { ScreenshotMode.fill(self) }
    }

    func reload() {
        let fm = FileManager.default
        let decoder = JSONDecoder()
        let files = (try? fm.contentsOfDirectory(at: roomsDir, includingPropertiesForKeys: nil)) ?? []
        rooms = files.filter { $0.pathExtension == "json" }
            .compactMap { try? decoder.decode(Room.self, from: Data(contentsOf: $0)) }
            .sorted { $0.created > $1.created }
        reloadShots()
    }

    func reloadShots() {
        let fm = FileManager.default
        let folders = (try? fm.contentsOfDirectory(at: shotsDir, includingPropertiesForKeys: nil)) ?? []
        shots = folders.compactMap { folder -> Shot? in
            guard let data = try? Data(contentsOf: folder.appendingPathComponent("camera.json")),
                  let info = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  fm.fileExists(atPath: folder.appendingPathComponent("shot.mp4").path) else { return nil }
            let created = (info["created"] as? Double).map { Date(timeIntervalSince1970: $0) } ?? Date.distantPast
            return Shot(folder: folder, name: info["name"] as? String ?? "Shot", created: created,
                        frames: (info["frames"] as? [Any])?.count ?? 0, fps: info["fps"] as? Double ?? 30)
        }.sorted { $0.created > $1.created }
    }

    func room(_ id: UUID) -> Room? { rooms.first { $0.id == id } }

    func save(_ room: Room) {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        if let data = try? enc.encode(room) {
            try? data.write(to: roomsDir.appendingPathComponent("\(room.id.uuidString).json"), options: .atomic)
        }
        if let i = rooms.firstIndex(where: { $0.id == room.id }) { rooms[i] = room }
        else { rooms.insert(room, at: 0) }
    }

    func delete(_ room: Room) {
        try? FileManager.default.removeItem(at: roomsDir.appendingPathComponent("\(room.id.uuidString).json"))
        rooms.removeAll { $0.id == room.id }
    }

    func delete(_ shot: Shot) {
        try? FileManager.default.removeItem(at: shot.folder)
        shots.removeAll { $0.id == shot.id }
    }

    /// A video's name lives in its camera.json.
    func rename(_ shot: Shot, to name: String) {
        let t = name.trimmingCharacters(in: .whitespacesAndNewlines), file = shot.folder.appendingPathComponent("camera.json")
        guard !t.isEmpty, let data = try? Data(contentsOf: file), var info = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        info["name"] = t
        if let out = try? JSONSerialization.data(withJSONObject: info) { try? out.write(to: file, options: .atomic) }
        reloadShots()
    }

    func deleteEverything() {
        rooms.forEach(delete)
        shots.forEach(delete)
    }

    /// Adds the sample room (again) so people can try everything without scanning.
    @discardableResult
    func addSample() -> Room {
        var r = Room.sample
        r.id = UUID()
        r.created = Date()
        save(r)
        return r
    }

    func nextRoomName() -> String {
        let taken = Set(rooms.map(\.name))
        var n = rooms.count + 1
        while taken.contains("Room \(n)") { n += 1 }
        return "Room \(n)"
    }

    var scansMade: Int { rooms.filter { $0.source == .lidar || $0.source == .traced }.count }
}
