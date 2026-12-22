import RoomPlan
import SwiftUI

enum AppTab: String, CaseIterable, Identifiable {
    case home, things, rooms, videos
    var id: String { rawValue }
    var title: String {
        switch self {
        case .home: return "Home"
        case .things: return "Things"
        case .rooms: return "Rooms"
        case .videos: return "Videos"
        }
    }
    var symbol: String {
        switch self {
        case .home: return "house"
        case .things: return "square.grid.2x2"
        case .rooms: return "ruler"
        case .videos: return "film.stack"
        }
    }
}

/// Four places and a camera.
struct RootView: View {
    @EnvironmentObject var store: RoomStore
    @AppStorage("onboarded") private var onboarded = false
    @AppStorage("lead") private var leadRaw = ""
    @ObservedObject private var router = Router.shared
    @State private var tab = AppTab.home
    @State private var rooms = NavigationPath()
    @State private var scanning: ScanMode?
    @State private var settings = false
    @State private var cutting = false
    private let hasLiDAR = RoomCaptureSession.isSupported

    var body: some View {
        TabView(selection: $tab) {
            HomeView(openCamera: camera, openRoom: openRoom, scan: scan, cutOut: { cutting = true }, show: { tab = $0 }, settings: { settings = true })
                .shellTab(.home)
            ThingsView(openCamera: camera, cutOut: { cutting = true }).shellTab(.things)
            NavigationStack(path: $rooms) {
                RoomsView(path: $rooms, scan: scan, openCamera: camera)
                    .navigationDestination(for: UUID.self) { RoomDetailView(roomID: $0) }
                    .navigationDestination(for: PaintRoute.self) { PaintScreen(roomID: $0.room) }
            }
            .shellTab(.rooms)
            VideosView(openCamera: camera).shellTab(.videos)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !(tab == .rooms && !rooms.isEmpty) {
                TapeBar(tab: $tab) { camera(tab == .rooms ? .fit(nil) : .open) }
            }
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .fullScreenCover(item: $router.camera) { start in
            CameraView(start: start) { filmed in
                router.camera = nil
                store.reloadShots()
                if filmed { tab = .videos }
            }
            .environmentObject(store)
        }
        .fullScreenCover(item: $scanning) { mode in
            ScanFlowView(mode: mode) { room in
                scanning = nil
                if let room = room { openRoom(room.id) }
            }
            .environmentObject(store)
        }
        .fullScreenCover(isPresented: Binding(get: { !onboarded }, set: { onboarded = !$0 })) {
            OnboardingView { choice in
                onboarded = true
                // after the cover has gone, so the next screen can be shown
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                    switch choice {
                    case .play: leadRaw = Lead.video.rawValue; camera(.open)
                    case .fit: leadRaw = Lead.room.rawValue; camera(.fit(nil))
                    case .look: break
                    }
                }
            }
        }
        .sheet(isPresented: $settings) { NavigationStack { SettingsView() }.environmentObject(store).tint(Theme.accent) }
        .sheet(isPresented: $cutting) {
            CutoutSheet { c in after { camera(.thing(c.model)) } }.tint(Theme.accent)
        }
        .sheet(item: $store.pendingImport) { room in
            ImportView(room: room) { saved in openRoom(saved.id) }.tint(Theme.accent)
        }
        .overlay {
            if let kind = ScreenshotMode.sharedThing, let example = store.rooms.first(where: { $0.source == .sample }) {
                SharedThingPreview(kind: kind, room: example)
            }
        }
        .onAppear { store.reloadShots(); openScreenshotDestination(); follow() }
        .onChange(of: router.scanRequested) { _, _ in follow() }
        .onChange(of: router.settingsRequested) { _, _ in follow() }
        .onOpenURL(perform: handle)
        .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in if let url = activity.webpageURL { handle(url) } }
    }

    // MARK: going places

    private func camera(_ start: CameraStart) { router.camera = start }
    private func scan(_ mode: ScanMode?) { scanning = mode ?? (hasLiDAR ? .lidar : .trace) }
    private func openRoom(_ id: UUID) { tab = .rooms; rooms = NavigationPath(); rooms.append(id) }
    private func after(_ go: @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: go) }

    /// From Siri, Shortcuts or a cutaway:// link.
    private func follow() {
        if router.settingsRequested { router.settingsRequested = false; settings = true }
        if router.scanRequested { router.scanRequested = false; if scanning == nil { tab = .rooms; scan(nil) } }
    }

    /// Shared rooms arrive as https://…/r/#1.… (universal links) or cutaway://r#1.… (from the website's button).
    /// cutaway://scan starts a scan; cutaway://camera, cutaway://camera/trex and cutaway://scene/sharks open the camera.
    private func handle(_ url: URL) {
        if url.scheme == "cutaway", let host = url.host {
            let what = url.lastPathComponent
            switch host {
            case "scan": onboarded = true; router.scanRequested = true; return
            case "camera": onboarded = true; camera(Library.item(what) != nil ? .thing(what) : .open); return
            case "scene": onboarded = true; camera(StageSetup.named(what) != nil ? .scene(what) : .open); return
            case "fit": onboarded = true; camera(.fit(Sizes.category(what) != nil ? what : nil)); return
            default: break
            }
        }
        if let room = ShareCodec.room(from: url) {
            onboarded = true
            store.pendingImport = room
        }
    }

    /// Only in the Simulator, for App Store pictures: see ScreenshotMode.
    private func openScreenshotDestination() {
        switch ScreenshotMode.destination() {
        case .none: break
        case .tab(let t): tab = t
        case .camera(let start): camera(start)
        case .tracing: scan(.trace)
        case .cutout: cutting = true
        case .thing(let id): tab = .things; ScreenshotMode.openThing = id
        case .video: tab = .videos
        case .room(let id, let t):
            ScreenshotMode.roomTab = t
            openRoom(id)
        case .paint(let id):
            ScreenshotMode.roomTab = .numbers
            openRoom(id)
            rooms.append(PaintRoute(room: id))
        case .fit(let id):
            ScreenshotMode.roomTab = .plan
            ScreenshotMode.openFit = true
            openRoom(id)
        case .sheet(let id, let sheet):
            ScreenshotMode.roomTab = sheet == "library" ? .model : .numbers
            ScreenshotMode.openSheet = sheet
            openRoom(id)
        case .settings: settings = true
        case .importing(let room): store.pendingImport = room
        }
    }
}

private extension View {
    func shellTab(_ t: AppTab) -> some View { tag(t).toolbar(.hidden, for: .tabBar) }
}

/// The bar along the bottom: the edge of a steel rule, with the camera sitting on it like a tape measure's case.
struct TapeBar: View {
    @Binding var tab: AppTab
    var onCamera: () -> Void

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            place(.home)
            place(.things)
            Button(action: { UIImpactFeedbackGenerator(style: .medium).impactOccurred(); onCamera() }) {
                ZStack {
                    Rectangle().fill(Theme.tape)
                    Rectangle().strokeBorder(Theme.ink, lineWidth: 2.5)
                    Image(systemName: "camera.fill").font(.system(size: 26, weight: .semibold)).foregroundStyle(Theme.ink)
                }
                .frame(width: 68, height: 60)
                .contentShape(Rectangle())
            }
            .buttonStyle(CasePress())
            .padding(.bottom, 3)
            .accessibilityLabel("Camera")
            .accessibilityHint("Shows your room with things in it")
            .accessibilityIdentifier("tab.camera")
            place(.rooms)
            place(.videos)
        }
        .padding(.horizontal, 6)
        .padding(.top, 7)
        .background(alignment: .top) {
            VStack(spacing: 0) {
                Rectangle().fill(Theme.pen).frame(height: 1.5)
                TapeTicks(color: Theme.pen.opacity(0.32)).frame(height: 6).scaleEffect(y: -1)
                Spacer(minLength: 0)
            }
        }
        .background(Theme.paper.ignoresSafeArea(edges: .bottom))
    }

    private func place(_ t: AppTab) -> some View {
        let on = tab == t
        return Button { if tab != t { UISelectionFeedbackGenerator().selectionChanged() }; tab = t } label: {
            VStack(spacing: 3) {
                Image(systemName: on ? t.symbol + ".fill" : t.symbol)
                    .font(.system(size: 19, weight: .medium))
                    .frame(width: 44, height: 28)
                    .foregroundStyle(on ? Theme.ink : Theme.pen)
                    .background { if on { Rectangle().fill(Theme.tape) } }
                Text(t.title).font(Theme.heading(14, relativeTo: .caption)).foregroundStyle(Theme.pen).opacity(on ? 1 : 0.72)
            }
            .frame(maxWidth: .infinity, minHeight: 54)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(t.title)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("tab.\(t.rawValue)")
    }

    private struct CasePress: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label.offset(y: configuration.isPressed ? 2 : 0).brightness(configuration.isPressed ? -0.05 : 0)
        }
    }
}
