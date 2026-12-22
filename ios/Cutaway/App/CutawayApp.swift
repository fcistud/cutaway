import AVFoundation
import SwiftUI

@main
struct CutawayApp: App {
    @StateObject var store = RoomStore()

    init() {
        ScreenshotMode.resetForTests()
        ScreenshotMode.resetSettings()
        Theme.styleNavigationBars()
        // someone's music carries on while the film on Home plays without a sound
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .tint(Theme.accent)
        }
    }
}
