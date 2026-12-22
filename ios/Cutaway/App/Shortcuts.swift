import AppIntents
import SwiftUI

/// Small things that ask the app to do something from elsewhere: Siri, the Shortcuts app, Spotlight, the Action
/// button, or a cutaway:// link.
final class Router: ObservableObject {
    static let shared = Router()
    @Published var scanRequested = false
    @Published var settingsRequested = false
    /// Opens the camera with this ready.
    @Published var camera: CameraStart?
}

struct ScanRoomIntent: AppIntent {
    static var title: LocalizedStringResource = "Measure a room"
    static var description = IntentDescription("Opens Cutaway, ready to measure a room.")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        Router.shared.scanRequested = true
        return .result()
    }
}

struct OpenCameraIntent: AppIntent {
    static var title: LocalizedStringResource = "Open the camera"
    static var description = IntentDescription("Opens Cutaway's camera, to put things in your room.")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        Router.shared.camera = .open
        return .result()
    }
}

struct TapeOutIntent: AppIntent {
    static var title: LocalizedStringResource = "See if it fits"
    static var description = IntentDescription("Tapes real sizes of beds, sofas and TVs out on your floor.")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        Router.shared.camera = .fit(nil)
        return .result()
    }
}

/// Shows these in Spotlight and Shortcuts without any setup, and lets Siri start them.
struct CutawayShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: OpenCameraIntent(),
                    phrases: ["Open the \(.applicationName) camera", "Put something in my room with \(.applicationName)"],
                    shortTitle: "Open the camera", systemImageName: "camera")
        AppShortcut(intent: TapeOutIntent(),
                    phrases: ["See if it fits with \(.applicationName)", "Will it fit in \(.applicationName)"],
                    shortTitle: "See if it fits", systemImageName: "ruler")
        AppShortcut(intent: ScanRoomIntent(),
                    phrases: ["Scan a room with \(.applicationName)", "Measure a room with \(.applicationName)", "Start a \(.applicationName) scan"],
                    shortTitle: "Measure a room", systemImageName: "viewfinder")
    }
}
