import SwiftUI

@main
struct CutawayApp: App {
    @StateObject var store = RoomStore()

    var body: some Scene {
        WindowGroup {
            RootView().environmentObject(store)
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
        }
        .fullScreenCover(isPresented: Binding(get: { !onboarded }, set: { onboarded = !$0 })) {
            OnboardingView { onboarded = true }
        }
        .sheet(item: $store.pendingImport) { room in
            ImportView(room: room) { saved in path.append(saved.id) }
        }
        .onOpenURL(perform: handle)
        .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
            if let url = activity.webpageURL { handle(url) }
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
