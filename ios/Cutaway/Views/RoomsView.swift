import RoomPlan
import SwiftUI

/// Rooms you've measured, drawn as sheets in a drawing set.
struct RoomsView: View {
    @EnvironmentObject var store: RoomStore
    @Binding var path: NavigationPath
    var scan: (ScanMode?) -> Void
    var openCamera: (CameraStart) -> Void
    @AppStorage("units") private var unitsRaw = UnitSystem.localDefault.rawValue
    @State private var renaming: Room?
    @State private var newName = ""
    @State private var deleting: Room?
    private let hasLiDAR = RoomCaptureSession.isSupported
    private var units: UnitSystem { UnitSystem(rawValue: unitsRaw) ?? .metric }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if store.rooms.isEmpty { firstRoom } else {
                    ForEach(store.rooms) { room in
                        NavigationLink(value: room.id) { RoomSheet(room: room, units: units) }
                            .buttonStyle(SheetPressStyle())
                            .contextMenu {
                                Button { newName = room.name; renaming = room } label: { Label("Rename", systemImage: "pencil") }
                                Button(role: .destructive) { deleting = room } label: { Label("Delete", systemImage: "trash") }
                            }
                            .accessibilityIdentifier("home.room")
                    }
                }
                RuledList(rows: rows)
            }
            .padding(16)
        }
        .background(Theme.desk)
        .navigationTitle("Rooms")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { scan(nil) } label: { Label("Measure a room", systemImage: "plus") }.accessibilityIdentifier("rooms.measure")
            }
        }
        .alert("Rename room", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $newName)
            Button("Save") {
                if var r = renaming {
                    let t = newName.trimmingCharacters(in: .whitespaces)
                    if !t.isEmpty { r.name = t; store.save(r) }
                }
                renaming = nil
            }
            Button("Cancel", role: .cancel) { renaming = nil }
        }
        .confirmationDialog("Delete \(deleting?.name ?? "this room")?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            Button("Delete room", role: .destructive) { if let r = deleting { store.delete(r) }; deleting = nil }
        } message: { Text("It's only stored on this iPhone, so it can't be brought back.") }
    }

    private var rows: [RuledRow] {
        var r = [RuledRow(title: "Tape one thing out instead", detail: "See a bed or a sofa on your floor, without measuring the room", symbol: "camera") { openCamera(.fit(nil)) }]
        if hasLiDAR { r.append(RuledRow(title: "Measure by tapping corners", detail: "For rooms the scanner struggles with", symbol: "hand.tap") { scan(.trace) }) }
        if !store.rooms.contains(where: { $0.source == .sample }) {
            r.append(RuledRow(title: "Look around the example flat", detail: "Try every size and every feature without measuring", symbol: "square.split.bottomrightquarter") {
                path.append(store.addSample().id)
            })
        }
        return r
    }

    /// No rooms yet: an unmeasured room, waiting for its numbers.
    private var firstRoom: some View {
        VStack(alignment: .leading, spacing: 0) {
            UnmeasuredRoom().frame(height: 210).frame(maxWidth: .infinity)
            Rectangle().fill(Theme.pen).frame(height: 1.5)
            VStack(alignment: .leading, spacing: 6) {
                Text("Measure your first room").font(Theme.numbers(29, relativeTo: .title2)).foregroundStyle(Theme.pen)
                Text(hasLiDAR
                     ? "Walk slowly round it with your iPhone. You get a plan with every wall, door and window measured, and can try furniture in it."
                     : "Stand in it and tap each corner. You get a plan with every wall measured, and can try furniture in it.")
                    .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Button("Measure a room") { scan(nil) }.buttonStyle(TapeButtonStyle()).padding(.top, 8).accessibilityIdentifier("rooms.first")
            }
            .padding(14)
        }
        .sheetBorder(2)
    }
}
