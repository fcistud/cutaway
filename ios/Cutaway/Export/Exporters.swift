import Foundation
import SceneKit
import SwiftUI
import UIKit
import simd

/// Every file Cutaway hands over. Files go to a temporary folder and leave only through the share sheet.
enum Exporters {
    enum Format: String, CaseIterable, Identifiable {
        case report, pdf, png, usdz, obj, blender, svg, csv, json
        var id: String { rawValue }
        var title: String {
            switch self {
            case .report: return "Room report (.pdf)"
            case .blender: return "Blender (.zip)"
            case .usdz: return "3D for iPhone and Mac (.usdz)"
            case .obj: return "3D for other apps (.obj)"
            case .pdf: return "Floor plan (.pdf)"
            case .svg: return "Floor plan to edit (.svg)"
            case .png: return "Floor plan image (.png)"
            case .csv: return "Measurements (.csv)"
            case .json: return "Room data (.json)"
            }
        }
        var detail: String {
            switch self {
            case .report: return "Two pages: the 3D view, the plan, every measurement, and paint and flooring amounts."
            case .blender: return "Rebuilds the room in Blender at real size, with what was measured and what was guessed."
            case .usdz: return "Opens in AR Quick Look, Reality Composer and most Apple apps."
            case .obj: return "For SketchUp, Unity, Unreal, Fusion and most 3D apps."
            case .pdf: return "A4, ready to print or email."
            case .svg: return "Open in Figma, Illustrator or Inkscape."
            case .png: return "A clean plan with every wall length."
            case .csv: return "Every wall, door, window and piece of furniture, for a spreadsheet."
            case .json: return "Cutaway's own format, for developers."
            }
        }
        var symbol: String {
            switch self {
            case .report: return "doc.text.image"
            case .blender: return "cube.transparent"
            case .usdz: return "arkit"
            case .obj: return "cube"
            case .pdf: return "doc.richtext"
            case .svg: return "pencil.and.outline"
            case .png: return "photo"
            case .csv: return "tablecells"
            case .json: return "curlybraces"
            }
        }
    }

    static var folder: URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("Exports", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    /// File names keep only letters, digits, spaces and . _ - so they survive every app they pass through.
    static func safeName(_ s: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " ._-"))
        let cleaned = String(String.UnicodeScalarView(s.unicodeScalars.filter { allowed.contains($0) }))
            .trimmingCharacters(in: .whitespaces)
        return cleaned.isEmpty ? "Room" : cleaned
    }

    static func file(_ name: String, _ ext: String) -> URL {
        let url = folder.appendingPathComponent("\(safeName(name)).\(ext)")
        try? FileManager.default.removeItem(at: url)
        return url
    }

    @MainActor
    static func export(_ format: Format, room: Room, units: UnitSystem) throws -> [URL] {
        switch format {
        case .report: return [try Report.pdf(room, units: units)]
        case .blender: return [try blenderRoomKit(room, units: units)]
        case .usdz: return [try usdz(room)]
        case .obj: return try obj(room)
        case .pdf: return [try pdf(room, units: units)]
        case .svg: return [try svg(room, units: units)]
        case .png: return [try planPNG(room, units: units)]
        case .csv: return [try csv(room, units: units)]
        case .json: return [try json(room)]
        }
    }

    // MARK: Blender

    struct BlenderPayload: Encodable {
        var app = "Cutaway"
        var version = 1
        var units: String
        var room: Room
    }

    static func template(_ name: String) throws -> String {
        guard let url = Bundle.main.url(forResource: name, withExtension: "py") else { throw CocoaError(.fileNoSuchFile) }
        return try String(contentsOf: url, encoding: .utf8)
    }

    /// The JSON goes inside a Python r'''...''' string, so apostrophes are escaped (JSON reads \u0027 back as ').
    static func pythonSafe(_ json: Data) -> String {
        (String(data: json, encoding: .utf8) ?? "{}").replacingOccurrences(of: "'", with: "\\u0027")
    }

    static func blenderRoomScript(_ room: Room, units: UnitSystem) throws -> URL {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        let json = try enc.encode(BlenderPayload(units: units.rawValue, room: Accuracy.filledIn(room)))
        let script = try template("blender_room").replacingOccurrences(of: "__CUTAWAY_ROOM_JSON__", with: pythonSafe(json))
        let url = file(room.name, "py")
        try script.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    /// What the kit-based script needs: the room, which library model each piece of furniture is drawn with, and how
    /// each of those models is sized.
    struct BlenderKitPayload: Encodable {
        struct Model: Encodable { var fit: String; var size: [Double]; var yaw: Double }
        var app = "Cutaway"
        var version = 2
        var units: String
        var room: Room
        var models: [String: String]
        var library: [String: Model]
    }

    /// A folder (zipped) that rebuilds the room in Blender with blender-anything's own kit.py: the script, kit.py and
    /// its licence, and the library models the room uses.
    static func blenderRoomKit(_ room: Room, units: UnitSystem) throws -> URL {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent("\(safeName(room.name)) for Blender", isDirectory: true)
        try? fm.removeItem(at: folder)
        try fm.createDirectory(at: folder.appendingPathComponent("models", isDirectory: true), withIntermediateDirectories: true)
        var models: [String: String] = [:], library: [String: BlenderKitPayload.Model] = [:]
        for it in room.items where !(it.kind == .tv && it.model == nil) {
            guard let lib = it.libraryModel, let src = lib.url else { continue }
            models[it.id.uuidString] = lib.id
            library[lib.id] = .init(fit: lib.fit.rawValue, size: lib.size, yaw: lib.yaw ?? 0)
            let dest = folder.appendingPathComponent("models/\(lib.id).glb")
            if !fm.fileExists(atPath: dest.path) { try fm.copyItem(at: src, to: dest) }
        }
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        let json = try enc.encode(BlenderKitPayload(units: units.rawValue, room: Accuracy.filledIn(room), models: models, library: library))
        let script = try template("blender_room_kit").replacingOccurrences(of: "__CUTAWAY_ROOM_JSON__", with: pythonSafe(json))
        try script.write(to: folder.appendingPathComponent("Rebuild \(safeName(room.name)).py"), atomically: true, encoding: .utf8)
        for (res, ext, name) in [("kit", "py", "kit.py"), ("blender-anything-LICENSE", "txt", "blender-anything LICENSE.txt")] {
            if let u = Bundle.main.url(forResource: res, withExtension: ext) { try fm.copyItem(at: u, to: folder.appendingPathComponent(name)) }
        }
        let readme = """
        \(room.name), measured with Cutaway.

        Open "Rebuild \(safeName(room.name)).py" in Blender (4.2 or newer: Scripting tab, Open, Run Script), or run
        blender -P "Rebuild \(safeName(room.name)).py". It builds the room at real size with blender-anything's kit
        (kit.py, MIT, github.com/TiElixir/blender-anything), saves a .blend here, and writes evidence.md: what was
        measured, what was estimated and what was guessed, with errors in centimetres.

        The furniture models are from Cutaway's free library: CC0 (public domain), by Quaternius.
        """
        try readme.write(to: folder.appendingPathComponent("README.txt"), atomically: true, encoding: .utf8)
        return try zip(folder: folder, name: "\(room.name) for Blender")
    }

    static func safeName(_ s: String) -> String {
        let cleaned = s.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) || $0 == " " || $0 == "-" || $0 == "_" ? Character($0) : " " }
        let t = String(cleaned).trimmingCharacters(in: .whitespaces)
        return t.isEmpty ? "Room" : t
    }

    static func blenderShotScript(json: Data) throws -> String {
        try template("blender_shot").replacingOccurrences(of: "__CUTAWAY_SHOT_JSON__", with: pythonSafe(json))
    }

    // MARK: 3D files

    static func usdz(_ room: Room) throws -> URL {
        let built = RoomScene.build(room)
        for w in built.walls { w.node.opacity = 1 }
        built.camera.removeFromParentNode()
        let url = file(room.name, "usdz")
        guard built.scene.write(to: url, options: nil, delegate: nil, progressHandler: nil) else { throw CocoaError(.fileWriteUnknown) }
        return url
    }

    /// Plain OBJ + MTL, y up, metres. Each wall, door, window and object is its own named object.
    static func obj(_ room: Room) throws -> [URL] {
        let base = safeName(room.name)
        var obj = "# Cutaway room: \(room.name)\n# Units: metres. Y is up.\nmtllib \(base).mtl\n"
        var mtl = "# Cutaway materials\n"
        var count = 0
        var used = Set<String>()
        func useMaterial(_ key: String) {
            if used.insert(key).inserted {
                var r: CGFloat = 0.7, g: CGFloat = 0.7, b: CGFloat = 0.7, a: CGFloat = 1
                (RoomScene.colours[key] ?? .gray).getRed(&r, green: &g, blue: &b, alpha: &a)
                mtl += String(format: "newmtl %@\nKd %.3f %.3f %.3f\nd %.2f\n\n", key, r, g, b, key == "glass" ? 0.45 : 1.0)
            }
            obj += "usemtl \(key)\n"
        }
        func box(_ name: String, _ mat: String, _ c: [SIMD3<Double>]) {
            obj += "o \(name.replacingOccurrences(of: " ", with: "_"))\n"
            useMaterial(mat)
            for p in c { obj += String(format: "v %.4f %.4f %.4f\n", p.x, p.y, p.z) }
            let centre = c.reduce(SIMD3<Double>(repeating: 0), +) / 8
            for f in [[0, 3, 2, 1], [4, 5, 6, 7], [0, 1, 5, 4], [1, 2, 6, 5], [2, 3, 7, 6], [3, 0, 4, 7]] {
                var q = f
                let n = simd_cross(c[q[1]] - c[q[0]], c[q[2]] - c[q[0]])
                if simd_dot(n, (c[q[0]] + c[q[1]] + c[q[2]] + c[q[3]]) / 4 - centre) < 0 { q = [q[0], q[3], q[2], q[1]] }
                obj += "f " + q.map { String(count + $0 + 1) }.joined(separator: " ") + "\n"
            }
            count += 8
        }
        let P = { (p: Pt, z: Double) -> SIMD3<Double> in SIMD3<Double>(p.x, z, p.y) }
        if room.floor.count >= 3 {
            obj += "o Floor\n"
            useMaterial("floor")
            for p in room.floor { obj += String(format: "v %.4f 0 %.4f\n", p.x, p.y) }
            for (i, j, k) in Geometry.triangulate(room.floor) {
                let a = P(room.floor[i], 0), b = P(room.floor[j], 0), c = P(room.floor[k], 0)
                let up = simd_cross(b - a, c - a).y > 0
                let tri = up ? [i, j, k] : [i, k, j]
                obj += "f " + tri.map { String(count + $0 + 1) }.joined(separator: " ") + "\n"
            }
            count += room.floor.count
        }
        let T = Geometry.wallThickness
        let posts = Geometry.cornerPosts(room)
        var doorN = 0, windowN = 0
        for (i, w) in room.walls.enumerated() {
            let (d, n, _) = Geometry.frame(of: w, in: room)
            func slab(_ u0: Double, _ u1: Double, _ z0: Double, _ z1: Double, _ t0: Double, _ t1: Double) -> [SIMD3<Double>] {
                [z0, z1].flatMap { z in [(u0, t0), (u1, t0), (u1, t1), (u0, t1)].map { P(w.a + d * $0.0 + n * $0.1, z) } }
            }
            let mine = room.openings(onWall: i)
            for (k, piece) in Geometry.wallPieces(w, mine).enumerated() {
                box("Wall \(i + 1)\(k == 0 ? "" : " part \(k + 1)")", "wall", slab(piece.u0, piece.u1, piece.z0, piece.z1, 0, T))
            }
            for post in posts where post.wall == i {
                let c = [0, post.h].flatMap { z in [(0.0, 0.0), (T, 0.0), (T, T), (0.0, T)].map { P(post.c + post.n1 * $0.0 + post.n2 * $0.1, z) } }
                box("Wall \(i + 1) corner", "wall", c)
            }
            for o in mine {
                let u0 = o.offset - o.width / 2, u1 = o.offset + o.width / 2, mid = T / 2
                if o.kind == .door {
                    doorN += 1
                    box("Door \(doorN)", "door", slab(u0 + 0.01, u1 - 0.01, o.bottom, o.bottom + o.height - 0.01, mid - 0.02, mid + 0.02))
                } else if o.kind == .window {
                    windowN += 1
                    box("Window \(windowN)", "glass", slab(u0, u1, o.bottom, o.bottom + o.height, mid - 0.006, mid + 0.006))
                }
            }
        }
        for it in room.items {
            let c = [it.bottom, it.bottom + it.height].flatMap { z in it.corners.map { P($0, z) } }
            box(it.label, it.planned ? "planned" : it.kind.rawValue, c)
        }
        let objURL = file(base, "obj"), mtlURL = file(base, "mtl")
        try obj.write(to: objURL, atomically: true, encoding: .utf8)
        try mtl.write(to: mtlURL, atomically: true, encoding: .utf8)
        return [objURL, mtlURL]
    }

    // MARK: floor plans

    static func svg(_ room: Room, units: UnitSystem) throws -> URL {
        let W = 1200.0, H = 900.0, pad = 70.0
        var pts = room.floor + room.walls.flatMap { [$0.a, $0.b] }
        if pts.isEmpty { pts = [Pt(x: -1, y: -1), Pt(x: 1, y: 1)] }
        let (lo, hi) = Geometry.bounds(pts)
        let T = Geometry.wallThickness
        let s = min((W - 2 * pad) / (hi.x - lo.x + 2 * T), (H - 2 * pad - 30) / (hi.y - lo.y + 2 * T))
        let ox = W / 2 - (lo.x + hi.x) / 2 * s, oy = (H - 30) / 2 - (lo.y + hi.y) / 2 * s
        func X(_ p: Pt) -> String { String(format: "%.2f", ox + p.x * s) }
        func Y(_ p: Pt) -> String { String(format: "%.2f", oy + p.y * s) }
        func xy(_ p: Pt) -> String { "\(X(p)),\(Y(p))" }
        func esc(_ t: String) -> String {
            t.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
        }
        let ink = "#23262B"
        var out = "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 \(Int(W)) \(Int(H))\" font-family=\"Helvetica, Arial, sans-serif\">\n"
        out += "<title>\(esc(room.name)) floor plan</title>\n<rect width=\"100%\" height=\"100%\" fill=\"#FAFBFA\"/>\n"
        if room.floor.count >= 3 { out += "<polygon points=\"\(room.floor.map(xy).joined(separator: " "))\" fill=\"#FFFFFF\"/>\n" }
        let onTop = { (it: Item) -> Bool in
            it.bottom > 0.2 && room.items.contains { o in
                o.id != it.id && o.bottom < it.bottom && abs(o.x - it.x) < o.width / 2 && abs(o.y - it.y) < max(o.width, o.depth) / 2
            }
        }
        for it in room.items where !onTop(it) {
            out += "<polygon points=\"\(it.corners.map(xy).joined(separator: " "))\" fill=\"\(it.planned ? "#FFC72C" : "#F1F3F2")\" stroke=\"\(ink)\" stroke-width=\"1\"/>\n"
            let deg = PlanDrawing.upright(it.width >= it.depth ? it.angle : it.angle + .pi / 2)
            out += "<text x=\"\(X(it.centre))\" y=\"\(Y(it.centre))\" transform=\"rotate(\(String(format: "%.1f", deg)) \(X(it.centre)) \(Y(it.centre)))\" font-size=\"11\" fill=\"\(ink)\" text-anchor=\"middle\" dominant-baseline=\"central\">\(esc(it.label))</text>\n"
        }
        for (i, w) in room.walls.enumerated() {
            let (d, n, L) = Geometry.frame(of: w, in: room)
            func at(_ u: Double, _ t: Double = 0) -> Pt { w.a + d * u + n * t }
            let mine = room.openings(onWall: i)
            var u = 0.0
            var solid: [(Double, Double)] = []
            for g in mine.map({ (max(0, $0.offset - $0.width / 2), min(L, $0.offset + $0.width / 2)) }).sorted(by: { $0.0 < $1.0 }) {
                if g.0 > u { solid.append((u, g.0)) }
                u = max(u, g.1)
            }
            if u < L { solid.append((u, L)) }
            for (u0, u1) in solid {
                out += "<line x1=\"\(X(at(u0, T / 2)))\" y1=\"\(Y(at(u0, T / 2)))\" x2=\"\(X(at(u1, T / 2)))\" y2=\"\(Y(at(u1, T / 2)))\" stroke=\"\(ink)\" stroke-width=\(String(format: "\"%.1f\"", max(4, T * s))) stroke-linecap=\"square\"/>\n"
            }
            for o in mine where o.kind == .window {
                let u0 = max(0, o.offset - o.width / 2), u1 = min(L, o.offset + o.width / 2)
                for t in [0, T / 2, T] {
                    out += "<line x1=\"\(X(at(u0, t)))\" y1=\"\(Y(at(u0, t)))\" x2=\"\(X(at(u1, t)))\" y2=\"\(Y(at(u1, t)))\" stroke=\"\(ink)\" stroke-width=\"1.2\"/>\n"
                }
            }
            for o in mine where o.kind == .door {
                let u0 = max(0, o.offset - o.width / 2), r = min(L, o.offset + o.width / 2) - u0
                let hinge = at(u0), leaf = hinge - n * r
                out += "<line x1=\"\(X(hinge))\" y1=\"\(Y(hinge))\" x2=\"\(X(leaf))\" y2=\"\(Y(leaf))\" stroke=\"\(ink)\" stroke-width=\"1.6\"/>\n"
            }
            let lp = at(L / 2, T + 16 / s)
            let deg = PlanDrawing.upright(atan2(d.y, d.x))
            out += "<text x=\"\(X(lp))\" y=\"\(Y(lp))\" transform=\"rotate(\(String(format: "%.1f", deg)) \(X(lp)) \(Y(lp)))\" font-size=\"15\" font-weight=\"bold\" fill=\"\(ink)\" text-anchor=\"middle\" dominant-baseline=\"central\">\(Fmt.length(L, units))</text>\n"
        }
        for post in Geometry.cornerPosts(room) {
            let q = [(0.0, 0.0), (T, 0.0), (T, T), (0.0, T)].map { post.c + post.n1 * $0.0 + post.n2 * $0.1 }
            out += "<polygon points=\"\(q.map(xy).joined(separator: " "))\" fill=\"\(ink)\"/>\n"
        }
        if let spot = PlanDrawing.roomiestSpot(room), room.floor.count >= 3 {
            out += "<text x=\"\(X(spot))\" y=\"\(Y(spot))\" font-size=\"26\" font-weight=\"bold\" fill=\"\(ink)\" text-anchor=\"middle\" dominant-baseline=\"central\">\(Fmt.area(room.floorArea, units))</text>\n"
        }
        out += "<text x=\"\(Int(pad))\" y=\"\(Int(H - 22))\" font-size=\"15\" fill=\"\(ink)\">\(esc(room.name)), drawn by Cutaway</text>\n</svg>\n"
        let url = file(room.name, "svg")
        try out.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    @MainActor
    static func planPNG(_ room: Room, units: UnitSystem) throws -> URL {
        let view = PlanSheet(room: room, units: units).frame(width: 1000, height: 760)
        let r = ImageRenderer(content: view)
        r.scale = 2
        guard let image = r.uiImage, let data = image.pngData() else { throw CocoaError(.fileWriteUnknown) }
        let url = file(room.name, "png")
        try data.write(to: url)
        return url
    }

    @MainActor
    static func pdf(_ room: Room, units: UnitSystem) throws -> URL {
        let url = file(room.name, "pdf")
        let view = PlanSheet(room: room, units: units).frame(width: 842, height: 595)
        let renderer = ImageRenderer(content: view)
        var ok = false
        renderer.render { size, draw in
            var box = CGRect(origin: .zero, size: size)
            guard let ctx = CGContext(url as CFURL, mediaBox: &box, nil) else { return }
            ctx.beginPDFPage(nil)
            draw(ctx)
            ctx.endPDFPage()
            ctx.closePDF()
            ok = true
        }
        guard ok else { throw CocoaError(.fileWriteUnknown) }
        return url
    }

    // MARK: data

    static func csv(_ room: Room, units: UnitSystem) throws -> URL {
        let k = units == .imperial ? 1 / 0.0254 : 100.0
        let unit = units == .imperial ? "in" : "cm"
        func q(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        func n(_ v: Double) -> String { String(format: "%.0f", v * k) }
        func e(_ v: Double) -> String { String(format: "%.1f", v * k) }
        var rows = ["What,Name,Width (\(unit)),Depth (\(unit)),Height (\(unit)),From floor (\(unit)),Give or take (\(unit)),How we know"]
        rows.append("Room,\(q(room.name)),,,\(n(room.height)),,\(e(Accuracy.heightError(room))),\(room.source.title)")
        for (i, w) in room.walls.enumerated() {
            rows.append("Wall,Wall \(i + 1),\(n(w.length)),,\(n(w.height)),0,\(e(Accuracy.wallError(w))),\(w.evidence.word)")
        }
        for o in room.openings {
            rows.append("\(o.kind.title),On wall \(o.wall + 1),\(n(o.width)),,\(n(o.height)),\(n(o.bottom)),\(e(Accuracy.openingError(o))),\(o.evidence.word)")
        }
        for it in room.items {
            rows.append("\(it.planned ? "Planned" : "Furniture"),\(q(it.label)),\(n(it.width)),\(n(it.depth)),\(n(it.height)),\(n(it.bottom)),\(it.planned ? "" : e(Accuracy.itemError(it))),\(it.planned ? "your size" : it.evidence.word)")
        }
        let sq = units == .imperial ? 10.7639 : 1
        rows.append("Floor area (\(units == .imperial ? "sq ft" : "m²")),,\(String(format: "%.2f", room.floorArea * sq)),,,,\(String(format: "%.2f", Accuracy.areaError(room) * sq)),")
        if let c = room.closure { rows.append("Drift found on the way round,,\(e(c)),,,,,shared out between the walls") }
        if let t = room.tapeCheck {
            rows.append("Tape check,\(q(t.what)),\(n(t.tape)),,,,,\(t.applied ? "room corrected to match" : "noted") (Cutaway had \(n(t.app)))")
        }
        let url = file(room.name, "csv")
        try rows.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    static func json(_ room: Room) throws -> URL {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        let url = file(room.name, "json")
        try enc.encode(Accuracy.filledIn(room)).write(to: url)
        return url
    }

    /// Zips a folder with the system's own zipper (the same one Files uses).
    static func zip(folder: URL, name: String) throws -> URL {
        let dest = file(name, "zip")
        var coordError: NSError?
        var copyError: Error?
        NSFileCoordinator().coordinate(readingItemAt: folder, options: [.forUploading], error: &coordError) { zipped in
            do { try FileManager.default.copyItem(at: zipped, to: dest) } catch { copyError = error }
        }
        if let e = coordError { throw e }
        if let e = copyError { throw e }
        return dest
    }

    // MARK: text summary

    static func summary(_ room: Room, units: UnitSystem) -> String {
        var lines = ["\(room.name)",
                     "Floor area: \(Fmt.area(room.floorArea, units)) \(Fmt.areaError(Accuracy.areaError(room), units))",
                     "Ceiling: \(Fmt.length(room.height, units)) \(Fmt.error(Accuracy.heightError(room), units))",
                     "Around the walls: \(Fmt.length(room.perimeter, units))"]
        for (i, w) in room.walls.enumerated() {
            lines.append("Wall \(i + 1): \(Fmt.length(w.length, units)) \(Fmt.error(Accuracy.wallError(w), units)) (\(w.evidence.word))")
        }
        if let t = room.tapeCheck { lines.append("Checked with a tape: \(t.what), \(Fmt.length(t.tape, units))") }
        for it in room.items { lines.append("\(it.label): \(Fmt.dims(it.width, it.depth, it.height, units))\(it.planned ? " (planned)" : "")") }
        lines.append("Measured with Cutaway")
        return lines.joined(separator: "\n")
    }
}

/// A printable sheet: the plan with a title block, as on an architect's drawing.
struct PlanSheet: View {
    var room: Room
    var units: UnitSystem

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            PlanImage(room: room, units: units, padding: 40)
                .background(Color.white)
                .overlay(Rectangle().stroke(Theme.ink, lineWidth: 1.5))
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(room.name).font(Theme.numbers(26))
                    Text("\(Fmt.area(room.floorArea, units)) floor, \(Fmt.length(room.height, units)) ceiling, \(Fmt.length(room.perimeter, units)) around the walls")
                        .font(.system(size: 12))
                }
                Spacer()
                Text("Drawn by Cutaway").font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
        .foregroundStyle(Theme.ink)
        .padding(24)
        .background(Theme.sheet)
        .environment(\.colorScheme, .light)
    }
}
