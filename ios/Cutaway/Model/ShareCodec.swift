import Foundation

/// Share links carry the whole room inside the link, after the #, so nothing is ever uploaded:
///     https://<site>/r/#1.<base64url(raw DEFLATE(compact JSON))>
/// The format is defined in tools/cutaway_ref.py and read by docs/assets/cutaway.js.
enum ShareCodec {
    static let version = "1"

    static func link(for room: Room) -> URL? {
        guard let payload = encode(room) else { return nil }
        return URL(string: AppConfig.viewerURL.absoluteString + "#" + payload)
    }

    static func encode(_ room: Room) -> String? {
        let cm: (Double) -> Int = { Int(($0 * 100).rounded()) }
        var c: [String: Any] = [
            "h": cm(room.height),
            "f": room.floor.flatMap { [cm($0.x), cm($0.y)] },
            "w": room.walls.map { [cm($0.a.x), cm($0.a.y), cm($0.b.x), cm($0.b.y), cm($0.height), evIndex($0.evidence)] },
            "o": room.openings.map { [kindIndex($0.kind), $0.wall, cm($0.offset), cm($0.width), cm($0.bottom), cm($0.height), evIndex($0.evidence)] },
        ]
        if !room.name.isEmpty { c["n"] = room.name }
        c["i"] = room.items.map { it -> [Any] in
            var deg = Int((it.angle * 180 / .pi).rounded()) % 360
            if deg < 0 { deg += 360 }
            var row: [Any] = [ItemKind.linkOrder.firstIndex(of: it.kind) ?? 16, cm(it.x), cm(it.y), cm(it.bottom),
                              cm(it.width), cm(it.depth), cm(it.height), deg, evIndex(it.evidence), it.planned ? 1 : 0]
            let model = it.model.flatMap { Library.item($0) != nil ? $0 : nil }
            if it.planned || it.label != it.kind.title || model != nil { row.append(it.label) }
            if let m = model { row.append(m) }                 // appended in version 3: older readers ignore it
            return row
        }
        guard let json = try? JSONSerialization.data(withJSONObject: c, options: []),
              let packed = try? (json as NSData).compressed(using: .zlib) as Data else { return nil }
        let b64 = packed.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .trimmingCharacters(in: CharacterSet(charactersIn: "="))
        return version + "." + b64
    }

    /// Reads a room from a share link (https://…/r/#1.… or cutaway://r#1.…).
    static func room(from url: URL) -> Room? {
        guard let fragment = url.fragment, !fragment.isEmpty else { return nil }
        return decode(fragment)
    }

    static func decode(_ text: String) -> Room? {
        let s = text.hasPrefix("#") ? String(text.dropFirst()) : text
        guard s.hasPrefix(version + ".") else { return nil }
        var b64 = String(s.dropFirst(version.count + 1))
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while b64.count % 4 != 0 { b64 += "=" }
        guard let packed = Data(base64Encoded: b64),
              let json = try? (packed as NSData).decompressed(using: .zlib) as Data,
              let c = try? JSONSerialization.jsonObject(with: json) as? [String: Any] else { return nil }

        let num: (Any?) -> Double = { ($0 as? NSNumber)?.doubleValue ?? 0 }
        let m: (Any?) -> Double = { num($0) / 100 }
        let rows: (String) -> [[Any]] = { (c[$0] as? [Any])?.compactMap { $0 as? [Any] } ?? [] }
        let ev: (Any?) -> Evidence = { Evidence.allCases[min(2, max(0, Int(num($0))))] }

        let f = (c["f"] as? [Any]) ?? []
        var floor: [Pt] = []
        var i = 0
        while i + 1 < f.count { floor.append(Pt(x: m(f[i]), y: m(f[i + 1]))); i += 2 }
        let walls = rows("w").filter { $0.count >= 6 }.map {
            Wall(a: Pt(x: m($0[0]), y: m($0[1])), b: Pt(x: m($0[2]), y: m($0[3])), height: m($0[4]), evidence: ev($0[5]))
        }
        let openings = rows("o").filter { $0.count >= 7 }.map {
            Opening(kind: OpeningKind.allCases[min(2, max(0, Int(num($0[0]))))], wall: Int(num($0[1])), offset: m($0[2]),
                    width: m($0[3]), bottom: m($0[4]), height: m($0[5]), evidence: ev($0[6]))
        }.filter { $0.wall >= 0 && $0.wall < walls.count }
        let items: [Item] = rows("i").filter { $0.count >= 10 }.map { r in
            let k = Int(num(r[0]))
            let kind = k >= 0 && k < ItemKind.linkOrder.count ? ItemKind.linkOrder[k] : .box
            var it = Item(kind: kind, label: (r.count > 10 ? r[10] as? String : nil) ?? kind.title, x: m(r[1]), y: m(r[2]),
                          bottom: m(r[3]), width: m(r[4]), depth: m(r[5]), height: m(r[6]), angle: num(r[7]) * .pi / 180,
                          evidence: ev(r[8]), planned: num(r[9]) != 0)
            if r.count > 11, let model = r[11] as? String, Library.item(model) != nil { it.model = model }
            return it
        }
        guard !walls.isEmpty || floor.count >= 3 else { return nil }
        return Room(name: (c["n"] as? String) ?? "Shared room", source: .shared, height: c["h"] == nil ? 2.5 : m(c["h"]),
                    floor: floor, walls: walls, openings: openings, items: items)
    }

    private static func evIndex(_ e: Evidence) -> Int { Evidence.allCases.firstIndex(of: e) ?? 1 }
    private static func kindIndex(_ k: OpeningKind) -> Int { OpeningKind.allCases.firstIndex(of: k) ?? 2 }
}
