import Foundation
import AVFoundation
import PDFKit
import SceneKit
import SwiftUI

/// For App Store pictures and design checks in the Simulator. Launched with `-screenshots <screen>`, the app forgets
/// its rooms and settings, fills itself with two example rooms and opens that screen. See tools/screenshots.sh.
/// Screens: onboarding, home, things, thing, cutout, rooms, videos, videos-empty;
/// the camera on the example clip: camera, camera-hint, camera-picked, camera-dance, camera-sharks, camera-snow, camera-fit,
/// camera-allsizes, camera-balloon, camera-film; studio and studio-edit (a video);
/// a room: room3d, decorate, plan, numbers, paint, fit, sizes, comparebeds, library, tape, compare, overlay;
/// settings, import, empty;
/// and what people share:
/// card (the picture), report and report2 (the PDF's two pages), video (a frame from the middle of the spinning video).
/// Add `-screenshotUnits imperial` for feet and inches.
enum ScreenshotMode {
    static let screen: String? = value(after: "-screenshots")
    static var on: Bool { screen != nil }
    /// Hints would cover what the pictures show, except on the screen that shows them.
    static var showsHints: Bool { screen == "camera-hint" }

    /// The room that deep links open: the sample flat, made fresh for each launch.
    static var featuredRoom: UUID?
    /// Each screen is opened once, when the app starts.
    private static var opened = false

    private static func value(after flag: String) -> String? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    /// The tests that tap through the app run on computers that draw slowly: they ask for fewer, plainer pictures.
    static let framesPerSecond: Int? = ProcessInfo.processInfo.arguments.contains("-uitest") ? 10 : nil

    @MainActor static func ease(_ v: SCNView) {
        guard let f = framesPerSecond else { return }
        v.preferredFramesPerSecond = f
        v.antialiasingMode = .none
        v.contentScaleFactor = 1
    }

    /// For the tests that tap through the app: a clean slate, with or without the welcome screen.
    static func resetForTests() {
        let args = ProcessInfo.processInfo.arguments
        guard args.contains("-uitest") else { return }
        let d = UserDefaults.standard
        for k in ["lead", "camera.hints", "camera.quiet", "camera.voice", "goodMoments"] { d.removeObject(forKey: k) }
        d.set(!args.contains("-first-launch"), forKey: "onboarded")
        d.set(Date().timeIntervalSince1970, forKey: "lastReviewAsk")
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        try? FileManager.default.removeItem(at: docs.appendingPathComponent("Shots", isDirectory: true))
    }

    /// Settings as a new user has them, before any view reads them.
    static func resetSettings() {
        guard let screen = screen else { return }
        let d = UserDefaults.standard
        for key in ["calc.coats", "calc.coverage", "calc.ceiling", "calc.waste", "calc.pack", "calc.board", "calc.rollW", "calc.rollL"] {
            d.removeObject(forKey: key)
        }
        d.set(screen != "onboarding", forKey: "onboarded")
        d.removeObject(forKey: "camera.hints")
        d.removeObject(forKey: "camera.voice")
        d.set(true, forKey: "camera.quiet")
        d.set(value(after: "-screenshotUnits") == "imperial" ? UnitSystem.imperial.rawValue : UnitSystem.metric.rawValue, forKey: "units")
        d.set(true, forKey: "watermark")
        d.set(true, forKey: "squareCorners")
        d.removeObject(forKey: "lead")
        d.removeObject(forKey: "sizeRegion")
        d.set(0, forKey: "goodMoments")
        d.set(Date().timeIntervalSince1970, forKey: "lastReviewAsk")      // never ask for a rating in a screenshot
    }

    /// Replaces whatever is stored with the sample flat and a bedroom (whose furniture "Will it fit?" offers).
    static func fill(_ store: RoomStore) {
        guard let screen = screen else { return }
        store.deleteEverything()
        Products.shared.deleteEverything()
        Cutouts.shared.deleteEverything()
        guard screen != "empty" && screen != "onboarding" && screen != "videos-empty" else { return }
        if ["things", "camera-balloon", "camera-cutout", "cutout", "videos", "home"].contains(screen) { makeCutouts() }
        if ["home", "videos", "studio", "studio-edit"].contains(screen) { makeVideos(store) }
        var bedroom = bedroomExample
        bedroom.created = Date().addingTimeInterval(-3 * 86400)
        if screen == "comparebeds" {
            // the bed taken out and a King tried in its place, with every UK size to compare
            bedroom.items.removeAll { $0.kind == .bed }
            if let c = Sizes.category("beds"), let king = c.options.first(where: { $0.label == "King (UK)" }) {
                var it = Sizes.item(king, in: c)
                let spot = HowItFits.bestSpot(for: it, in: bedroom)
                it.centre = spot.centre; it.angle = spot.angle
                bedroom.items.append(it)
                compareLabels = ["Double (UK)", "King (UK)", "Super king (UK)"]
            }
            store.save(bedroom)
            featuredRoom = bedroom.id
            var flat = Room.sample
            flat.id = UUID()
            flat.created = Date().addingTimeInterval(-3600)
            store.save(flat)
            return
        }
        store.save(bedroom)
        var flat = Room.sample
        flat.id = UUID()
        flat.created = Date().addingTimeInterval(-3600)
        if ["compare", "tape"].contains(screen) {
            var traced = tracedCopy(of: flat)
            traced.created = Date().addingTimeInterval(-7200)
            store.save(traced)
        }
        if screen == "decorate" {
            // a dog, a dinosaur, a tree and two plants, in the flat's open floor (its own coordinates, metres)
            for (id, x, y, a, k) in [("christmas-tree", 0.32, -1.72, 0.0, 0.9), ("shiba", -0.3, -0.95, 0.7, 1.0), ("raptor", -1.2, -1.45, 1.35, 0.72),
                                     ("plant-monstera", -2.28, -1.88, 0.3, 0.75), ("lamp-floor", -2.4, 1.55, 0.0, 1.0), ("plant-leafy", 0.55, 1.05, 0.0, 0.7)] {
                guard let lib = Library.item(id) else { continue }
                var it = Item.from(lib)
                it.centre = Pt(x: x, y: y)
                it.angle = a
                it.width *= k; it.depth *= k; it.height *= k
                flat.items.append(it)
            }
        }
        store.save(flat)
        featuredRoom = flat.id
    }

    /// Sizes to compare on the plan, for "comparebeds".
    static var compareLabels: [String]?
    /// A standard-size category to open in "Will it fit?", for "sizes".
    static var openSizes: String?

    enum Destination {
        case none, tab(AppTab), camera(CameraStart), tracing, cutout, thing(String), video
        case room(UUID, RoomDetailView.Tab), paint(UUID), fit(UUID), sheet(UUID, String), settings, importing(Room)
    }

    /// A model to open on the Things screen; a video to open on Videos (true: to change it).
    static var openThing: String?
    static var openVideo: Bool?
    /// A cutout that's already been made, for the "How big?" screen.
    static var exampleCutout: Cutout? { screen == "cutout" ? Cutouts.shared.all.first?.with(.balloon) : nil }

    /// Measuring by corners, at one of its steps.
    static var tracing: TraceSession.Step? {
        switch screen {
        case "trace": return .corners
        case "trace-height": return .height
        case "trace-doors": return .openings
        default: return nil
        }
    }

    /// How far into a scene the camera's pictures are taken: at a moment that shows it well, however slow the computer
    /// is. nil while filming, which has to run.
    static var moment: Float? {
        guard on, screen != "camera-film" else { return nil }
        return ["camera-sharks": 2.8, "camera-dance": 4.2, "camera-snow": 1.6][screen ?? ""] ?? 1.2
    }

    /// Pictures can't wait for a clip to play: the moment to show.
    static func stillTime(in seconds: Double) -> Double { min(ExampleShot.still, seconds * 0.8) }

    /// Cutouts of two library models, drawn plainly, as a photo of a dog would come out.
    private static func makeCutouts() {
        for (id, name, height) in [("cow", "Daisy", Float(0.9)), ("shiba", "Mochi", Float(1.6))] {
            if let lib = Library.item(id), let picture = ModelCache.shared.plain(lib) { Cutouts.shared.add(picture, name: name, height: height) }
        }
    }

    /// Three finished videos on the example clip.
    private static func makeVideos(_ store: RoomStore) {
        guard let src = Bundle.main.url(forResource: "Example", withExtension: nil), let raw = try? Data(contentsOf: src.appendingPathComponent("camera.json")),
              var info = try? JSONSerialization.jsonObject(with: raw) as? [String: Any] else { return }
        var mech = ShotThing(model: "mech-panda", x: -3.0, z: 1.35, yaw: 0.75, size: 1.25)
        mech.action = "act"
        var dog = ShotThing(model: "shiba", x: -2.6, z: 1.9, yaw: 0.7, size: 0.55)
        dog.action = "act"
        let takes: [(String, Take)] = [
            ("Snow", Take(things: [ShotThing(model: "snowman", x: -3.0, z: 1.4, yaw: 0.7, size: 1.1), dog], effects: [.snow], loops: ["music-winter"])),
            ("Dance-off", Take(things: [mech], effects: [.disco], loops: ["music-disco"])),
            ("T. rex in the kitchen", Take(things: [ExampleShot.rex], loops: [])),
        ]
        for (i, t) in takes.enumerated() {
            let folder = store.shotsDir.appendingPathComponent("example-\(i)", isDirectory: true)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            info["name"] = t.0
            info["created"] = Date().timeIntervalSince1970 - Double(takes.count - i) * 4000
            if let out = try? JSONSerialization.data(withJSONObject: info) { try? out.write(to: folder.appendingPathComponent("camera.json")) }
            try? FileManager.default.copyItem(at: src.appendingPathComponent("shot.mp4"), to: folder.appendingPathComponent("shot.mp4"))
            t.1.save(folder)
        }
        store.reloadShots()
    }

    /// What to open on launch, once.
    static func destination() -> Destination {
        guard let screen = screen, !opened else { return .none }
        opened = true
        switch screen {
        case "things": return .tab(.things)
        case "rooms", "empty": return .tab(.rooms)
        case "videos", "videos-empty": return .tab(.videos)
        case "studio": openVideo = false; return .video
        case "studio-edit": openVideo = true; return .video
        case "thing": return .thing("trex")
        case "cutout": return .cutout
        case "camera", "camera-hint", "camera-picked", "camera-film": return .camera(.open)
        case "trace", "trace-height", "trace-doors": return .tracing
        case "camera-dance": return .camera(.scene("dance"))
        case "camera-sharks": return .camera(.scene("sharks"))
        case "camera-snow": return .camera(.scene("snow"))
        case "camera-fit", "camera-allsizes": return .camera(.fit("sofas"))
        case "camera-balloon": return .camera(.thing(Cutouts.shared.all.first?.with(.balloon).model ?? "shiba"))
        case "camera-cutout": return .camera(.thing(Cutouts.shared.all.first?.model ?? "shiba"))
        default: break
        }
        guard let id = featuredRoom else { return .none }
        switch screen {
        case "room3d", "decorate", "comparebeds3d": return .room(id, .model)
        case "comparebeds": return .room(id, .plan)
        case "sizes":
            openSizes = "beds"
            return .fit(id)
        case "library": return .sheet(id, "library")
        case "plan": return .room(id, .plan)
        case "numbers": return .room(id, .numbers)
        case "paint": return .paint(id)
        case "fit": return .fit(id)
        case "tape", "compare", "overlay": return .sheet(id, screen)
        case "settings": return .settings
        case "import":
            var shared = bedroomExample
            shared.id = UUID()
            shared.name = "Sam's spare room"
            shared.source = .shared
            return .importing(shared)
        default: return .none
        }
    }

    /// Something the app makes for sharing, shown on its own so it can be checked.
    static var sharedThing: String? {
        guard let screen = screen, ["card", "report", "report2", "video"].contains(screen) else { return nil }
        return screen
    }

    /// Asked for by the room screen when it opens: which tab to show, whether to select the planned furniture,
    /// and whether to open "Will it fit?".
    static var roomTab: RoomDetailView.Tab?
    static var openFit = false
    /// "tape", "compare" or "overlay": a sheet to open over the room.
    static var openSheet: String?

    /// The example flat measured a second time by tapping its corners: a few centimetres different, and one corner
    /// 9 cm out, so "Compare measurements" has something to find.
    static func tracedCopy(of room: Room) -> Room {
        let nudges = [Pt(x: 0.01, y: -0.02), Pt(x: 0.02, y: 0.01), Pt(x: -0.01, y: 0.02),
                      Pt(x: 0.0, y: -0.01), Pt(x: 0.09, y: 0.0), Pt(x: -0.02, y: 0.01)]
        let floor = room.floor.enumerated().map { $0.element + nudges[$0.offset % nudges.count] }
        let n = floor.count
        let walls = (0..<n).map { Wall(a: floor[$0], b: floor[($0 + 1) % n], height: 2.53, evidence: .measured, error: 0.025) }
        var copy = Room(name: room.name + ", traced", source: .traced, height: 2.53, floor: floor, walls: walls, openings: [], items: [])
        copy.floorErrors = Array(repeating: 0.018, count: n)
        copy.heightError = 0.02
        copy.closure = 0.06
        return copy
    }

    static let bedroomExample: Room = {
        let w = 3.4, d = 3.1, h = 2.4
        let floor = [Pt(x: -w / 2, y: -d / 2), Pt(x: w / 2, y: -d / 2), Pt(x: w / 2, y: d / 2), Pt(x: -w / 2, y: d / 2)]
        let walls = floor.indices.map { Wall(a: floor[$0], b: floor[($0 + 1) % floor.count], height: h, evidence: .measured) }
        let openings = [
            Opening(kind: .window, wall: 0, offset: 1.7, width: 1.2, bottom: 0.9, height: 1.2, evidence: .measured),
            Opening(kind: .door, wall: 3, offset: 0.65, width: 0.82, bottom: 0, height: 2.03, evidence: .measured),
        ]
        func item(_ kind: ItemKind, _ label: String, _ x: Double, _ y: Double, _ iw: Double, _ dp: Double, _ ih: Double) -> Item {
            Item(kind: kind, label: label, x: x, y: y, bottom: 0, width: iw, depth: dp, height: ih, angle: 0, evidence: .measured, planned: false)
        }
        let items = [
            item(.bed, "Double bed", -0.15, -0.5, 1.45, 2.05, 0.5),
            item(.storage, "Bedside table", -1.2, -1.3, 0.45, 0.4, 0.55),
            item(.storage, "Bedside table", 0.88, -1.3, 0.45, 0.4, 0.55),
            item(.storage, "Wardrobe", 1.15, 1.25, 1.0, 0.6, 2.0),
            item(.storage, "Chest of drawers", 0.0, 1.31, 0.8, 0.48, 0.9),
        ]
        return Room(name: "Bedroom", source: .traced, height: h, floor: floor, walls: walls, openings: openings, items: items)
    }()
}

/// Shows a picture, report page or video frame exactly as it would be shared, on a grey desk.
struct SharedThingPreview: View {
    var kind: String
    var room: Room
    @State var image: UIImage?
    @State var problem: String?

    var body: some View {
        ZStack {
            Color(white: 0.82).ignoresSafeArea()
            if let image = image {
                Image(uiImage: image).resizable().scaledToFit().padding(10)
            } else {
                Text(problem ?? "Making it").font(.headline)
            }
        }
        .task { await make() }
    }

    @MainActor
    private func make() async {
        switch kind {
        case "card":
            image = ShareMedia.card(room, units: .metric, watermark: true)
        case "report", "report2":
            do {
                let urls = try Exporters.export(.report, room: room, units: .metric)
                if let url = urls.first(where: { $0.pathExtension == "pdf" }), let doc = PDFDocument(url: url),
                   let page = doc.page(at: kind == "report" ? 0 : 1) {
                    image = page.thumbnail(of: CGSize(width: 1240, height: 1754), for: .mediaBox)
                } else { problem = "No PDF page" }
            } catch { problem = error.localizedDescription }
        case "video":
            let r = room
            let made = await Task.detached(priority: .userInitiated) { () -> Result<URL, Error> in
                do { return .success(try ShareMedia.turntable(r, units: .metric, watermark: true) { _ in }) }
                catch { return .failure(error) }
            }.value
            switch made {
            case .success(let url):
                let gen = AVAssetImageGenerator(asset: AVURLAsset(url: url))
                gen.appliesPreferredTrackTransform = true
                if let cg = try? gen.copyCGImage(at: CMTime(seconds: 2, preferredTimescale: 600), actualTime: nil) {
                    image = UIImage(cgImage: cg)
                } else { problem = "No frame" }
            case .failure(let error):
                problem = error.localizedDescription
            }
        default:
            problem = "Unknown: \(kind)"
        }
    }
}
