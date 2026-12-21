import AppIntents
import SwiftUI

/// Small things that ask the app to do something from outside: Siri, the Shortcuts app, Spotlight, the Action
/// button, or a cutaway://scan link.
final class Router: ObservableObject {
    static let shared = Router()
    @Published var scanRequested = false
    @Published var settingsRequested = false
    @Published var filmRequested = false
    @Published var exampleShotRequested = false
}

struct ScanRoomIntent: AppIntent {
    static var title: LocalizedStringResource = "Scan a room"
    static var description = IntentDescription("Opens Cutaway, ready to measure a room.")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        Router.shared.scanRequested = true
        return .result()
    }
}

/// Shows "Scan a room" in Spotlight and Shortcuts without any setup, and lets Siri start it.
struct CutawayShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ScanRoomIntent(),
                    phrases: ["Scan a room with \(.applicationName)",
                              "Measure a room with \(.applicationName)",
                              "Start a \(.applicationName) scan"],
                    shortTitle: "Scan a room",
                    systemImageName: "viewfinder")
    }
}
