import SwiftUI

@main
struct CutawayApp: App {
    @StateObject var store = RoomStore()

    init() {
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

struct RootView: View {
    @EnvironmentObject var store: RoomStore
    @AppStorage("onboarded") var onboarded = false
    @State var path = NavigationPath()

    var body: some View {
        NavigationStack(path: $path) {
            HomeView(path: $path)
                .navigationDestination(for: UUID.self) { RoomDetailView(roomID: $0) }
                .navigationDestination(for: Shot.self) { ShotDetailView(shot: $0) }
                .navigationDestination(for: PaintRoute.self) { PaintScreen(roomID: $0.room) }
        }
        .fullScreenCover(isPresented: Binding(get: { !onboarded }, set: { onboarded = !$0 })) {
            OnboardingView(onMeasure: {
                onboarded = true
                // after the cover has gone, so the scanner can be shown
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { Router.shared.scanRequested = true }
            }, onExample: {
                onboarded = true
                let example = store.rooms.first { $0.source == .sample } ?? store.addSample()
                path.append(example.id)
            }, onFilm: {
                onboarded = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { Router.shared.filmRequested = true }
            }, onExampleShot: {
                onboarded = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { Router.shared.exampleShotRequested = true }
            })
        }
        .sheet(item: $store.pendingImport) { room in
            ImportView(room: room) { saved in path.append(saved.id) }
                .tint(Theme.accent)
        }
        .overlay {
            if let kind = ScreenshotMode.sharedThing, let example = store.rooms.first(where: { $0.source == .sample }) {
                SharedThingPreview(kind: kind, room: example)
            }
        }
        .onAppear(perform: openScreenshotDestination)
        .onOpenURL(perform: handle)
        .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
            if let url = activity.webpageURL { handle(url) }
        }
    }

    /// Only in the Simulator, for App Store pictures: see ScreenshotMode.
    private func openScreenshotDestination() {
        switch ScreenshotMode.destination() {
        case .none: break
        case .room(let id, let tab):
            ScreenshotMode.roomTab = tab
            path.append(id)
        case .paint(let id):
            ScreenshotMode.roomTab = .numbers
            path.append(id)
            path.append(PaintRoute(room: id))
        case .fit(let id):
            ScreenshotMode.roomTab = .plan
            ScreenshotMode.openFit = true
            path.append(id)
        case .sheet(let id, let sheet):
            ScreenshotMode.roomTab = sheet == "library" ? .model : .numbers
            ScreenshotMode.openSheet = sheet
            path.append(id)
        case .settings:
            Router.shared.settingsRequested = true
        case .importing(let room):
            store.pendingImport = room
        }
    }

    /// Shared rooms arrive as https://…/r/#1.… (universal links) or cutaway://r#1.… (from the website's button).
    /// cutaway://scan starts a scan, for the Shortcuts app and the Action button.
    private func handle(_ url: URL) {
        if url.scheme == "cutaway", url.host == "scan" {
            onboarded = true
            Router.shared.scanRequested = true
            return
        }
        if let room = ShareCodec.room(from: url) {
            onboarded = true
            store.pendingImport = room
        }
    }
}
