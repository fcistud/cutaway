import SwiftUI

@main
struct CutawayApp: App {
    @StateObject var store = RoomStore()

    init() {
        ScreenshotMode.resetForTests()
        ScreenshotMode.resetSettings()
        Theme.styleNavigationBars()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .tint(Theme.accent)
        }
    }
}
