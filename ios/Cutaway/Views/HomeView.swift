import SwiftUI
import RoomPlan

enum ScanMode: String, Identifiable {
    case lidar, trace
    var id: String { rawValue }
}

struct HomeView: View {
    @EnvironmentObject var store: RoomStore
    @Binding var path: NavigationPath
    @AppStorage("units") var unitsRaw = UnitSystem.localDefault.rawValue
    @State var scanning: ScanMode?
    @State var filming = false
    @State var settings = false
    @ObservedObject var router = Router.shared
    let hasLiDAR = RoomCaptureSession.isSupported
    private var units: UnitSystem { UnitSystem(rawValue: unitsRaw) ?? .metric }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Measure a room by walking around it.")
                        .font(Theme.numbers(32, relativeTo: .largeTitle))
                        .fixedSize(horizontal: false, vertical: true)
                    Text(hasLiDAR
                         ? "Walk slowly around the room. Walls, doors, windows and furniture appear as you go."
                         : "Aim at each corner where the wall meets the floor, then at the ceiling, doors and windows. Cutaway draws the room as you go.")
                        .font(.subheadline).foregroundStyle(.secondary)
                    Button { scanning = hasLiDAR ? .lidar : .trace } label: {
                        Label("Scan a room", systemImage: "viewfinder")
                    }
                    .buttonStyle(TapeButtonStyle())
                    if hasLiDAR {
                        Button("Or tap the corners yourself") { scanning = .trace }
                            .font(.footnote).frame(maxWidth: .infinity)
                    }
                    HStack(spacing: 10) {
                        Button { filming = true } label: { Label("Track a shot", systemImage: "video") }
                        Button {
                            let r = store.addSample()
                            path.append(r.id)
                        } label: { Label("Sample room", systemImage: "sparkles") }
                    }
                    .buttonStyle(.bordered)
                    .tint(.primary)
                }
                .padding(.vertical, 6)
            }

            Section {
                if store.rooms.isEmpty {
                    Text("Rooms you scan appear here. They stay on this iPhone.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(store.rooms) { room in
                        NavigationLink(value: room.id) { RoomRow(room: room, units: units) }
                    }
                    .onDelete { idx in idx.map { store.rooms[$0] }.forEach(store.delete) }
                }
            } header: { Text("Your rooms") }

            if !store.shots.isEmpty {
                Section {
                    ForEach(store.shots) { shot in
                        NavigationLink(value: shot) {
                            Label("\(shot.name), \(Int(shot.duration.rounded())) s", systemImage: "video")
                        }
                    }
                    .onDelete { idx in idx.map { store.shots[$0] }.forEach(store.delete) }
                } header: { Text("Your shots for Blender") }
            }
        }
        .navigationTitle("Cutaway")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { settings = true } label: { Image(systemName: "gearshape") }
                    .accessibilityLabel("Settings")
            }
        }
        .fullScreenCover(item: $scanning) { mode in
            ScanFlowView(mode: mode) { room in
                scanning = nil
                if let room = room { path.append(room.id) }
            }
            .environmentObject(store)
        }
        .fullScreenCover(isPresented: $filming) {
            ShotRecordView { filming = false }.environmentObject(store)
        }
        .sheet(isPresented: $settings) {
            NavigationStack { SettingsView() }.environmentObject(store)
        }
        .onAppear {
            store.reloadShots()
            startRequestedScan()
            openRequestedSettings()
        }
        .onChange(of: router.scanRequested) { _, _ in startRequestedScan() }
        .onChange(of: router.settingsRequested) { _, _ in openRequestedSettings() }
    }

    private func openRequestedSettings() {
        guard router.settingsRequested else { return }
        router.settingsRequested = false
        settings = true
    }

    /// From Siri, Shortcuts or a cutaway://scan link.
    private func startRequestedScan() {
        guard router.scanRequested else { return }
        router.scanRequested = false
        if scanning == nil && !filming { scanning = hasLiDAR ? .lidar : .trace }
    }
}

struct RoomRow: View {
    var room: Room
    var units: UnitSystem

    var body: some View {
        HStack(spacing: 12) {
            PlanImage(room: room, units: units, labels: false, scaleBar: false, padding: 6)
                .frame(width: 60, height: 60)
                .background(Color.white)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.4)))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .environment(\.colorScheme, .light)
            VStack(alignment: .leading, spacing: 3) {
                Text(room.name).font(.headline)
                Text("\(Fmt.area(room.floorArea, units)), \(Fmt.date(room.created))")
                    .font(.subheadline).foregroundStyle(.secondary)
                Label(room.source.title, systemImage: room.source.symbol)
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}

/// Runs one capture, then asks for a name and saves.
struct ScanFlowView: View {
    @EnvironmentObject var store: RoomStore
    var mode: ScanMode
    var onFinish: (Room?) -> Void
    @State var captured: Room?
    @State var stopRequested = false
    @State var failure: String?

    var body: some View {
        ZStack {
            switch mode {
            case .lidar:
                LiDARCaptureView(stopRequested: stopRequested,
                                 onFinished: { captured = RoomPlanConverter.room(from: $0, name: "") },
                                 onFailed: { failure = $0 })
                    .ignoresSafeArea()
                VStack {
                    HStack {
                        Button("Cancel") { onFinish(nil) }.buttonStyle(.bordered).tint(.white)
                        Spacer()
                        if !stopRequested {
                            Button("Done") { stopRequested = true }.buttonStyle(.borderedProminent).tint(Theme.ink)
                        }
                    }
                    Spacer()
                    if stopRequested && captured == nil && failure == nil {
                        ProgressView("Building your room").padding().background(.regularMaterial).clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                }
                .padding()
            case .trace:
                TraceScanView(onDone: { captured = $0 }, onCancel: { onFinish(nil) })
            }
        }
        .sheet(item: $captured) { room in
            NameRoomSheet(room: room, suggested: store.nextRoomName()) { saved in
                store.save(saved)
                onFinish(saved)
            }
        }
        .alert("The scan didn't finish", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK") { onFinish(nil) }
        } message: {
            Text((failure ?? "") + " Try again in good light, moving slowly.")
        }
    }
}

struct NameRoomSheet: View {
    var room: Room
    var suggested: String
    var onSave: (Room) -> Void
    @State var name = ""
    @AppStorage("units") var unitsRaw = UnitSystem.localDefault.rawValue
    let ideas = ["Living room", "Bedroom", "Kitchen", "Bathroom", "Office", "Hallway", "Kids' room", "Garage"]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(suggested, text: $name)
                        .font(.title3)
                        .submitLabel(.done)
                        .onSubmit(save)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach(ideas, id: \.self) { idea in
                                Button(idea) { name = idea }.buttonStyle(.bordered).tint(.primary)
                            }
                        }
                    }
                } header: { Text("Name this room") }
                Section {
                    let u = UnitSystem(rawValue: unitsRaw) ?? .metric
                    LabeledContent("Floor area", value: Fmt.area(room.floorArea, u))
                    LabeledContent("Walls", value: "\(room.walls.count)")
                    if !room.items.isEmpty { LabeledContent("Furniture", value: "\(room.items.count)") }
                }
            }
            .navigationTitle("Room saved on this iPhone")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Save", action: save) } }
        }
        .interactiveDismissDisabled()
        .presentationDetents([.medium, .large])
    }

    private func save() {
        var r = room
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        r.name = trimmed.isEmpty ? suggested : trimmed
        onSave(r)
    }
}
