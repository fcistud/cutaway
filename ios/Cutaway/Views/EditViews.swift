import SwiftUI

/// A length typed in centimetres or inches, kept in metres.
struct LengthField: View {
    var title: String
    @Binding var metres: Double
    var units: UnitSystem

    private var factor: Double { units == .imperial ? 0.0254 : 0.01 }

    var body: some View {
        let typed = Binding<Double>(
            get: { (metres / factor * 10).rounded() / 10 },
            set: { metres = max(0, $0 * factor) })
        HStack {
            Text(title)
            Spacer()
            TextField(title, value: typed, format: .number.precision(.fractionLength(0...1)))
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .frame(maxWidth: 96)
            Text(units == .imperial ? "in" : "cm").foregroundStyle(.secondary)
        }
    }
}

/// Fix what a scan got wrong about one piece of furniture: its name, kind or size. Sizes you set are marked
/// "estimated", because you set them rather than the scan.
struct ItemEditor: View {
    @State var item: Item
    var units: UnitSystem
    var onSave: (Item) -> Void
    var onDelete: () -> Void
    @Environment(\.dismiss) var dismiss
    @State var original: Item? = nil

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $item.label)
                    Picker("Kind", selection: $item.kind) {
                        ForEach(ItemKind.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                }
                Section {
                    LengthField(title: "Width", metres: $item.width, units: units)
                    LengthField(title: "Depth", metres: $item.depth, units: units)
                    LengthField(title: "Height", metres: $item.height, units: units)
                    if item.bottom > 0.01 || item.kind == .tv || item.kind == .storage {
                        LengthField(title: "Off the floor", metres: $item.bottom, units: units)
                    }
                } header: { Text("Size") } footer: {
                    Text(item.planned ? "Copy the sizes from the shop's listing: width, then depth, then height."
                                      : "Changing a size marks it as estimated, so it's clear the scan didn't measure it.")
                }
                Section {
                    Button("Delete \(item.label.isEmpty ? "this" : item.label)", role: .destructive) {
                        onDelete()
                        dismiss()
                    }
                }
            }
            .onDesk()
            .doneOverKeyboard()
            .navigationTitle(item.planned ? "Edit planned item" : "Edit scanned item")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(item.width < 0.01 || item.depth < 0.01) }
            }
            .onAppear { if original == nil { original = item } }
        }
    }

    private func save() {
        var it = item
        if it.label.trimmingCharacters(in: .whitespaces).isEmpty { it.label = it.kind.title }
        if let o = original, !it.planned,
           abs(o.width - it.width) > 0.005 || abs(o.depth - it.depth) > 0.005 || abs(o.height - it.height) > 0.005 || abs(o.bottom - it.bottom) > 0.005 {
            it.evidence = .estimated
        }
        onSave(it)
        dismiss()
    }
}

/// Name, ceiling height, and the doors and windows of a room.
struct RoomEditor: View {
    @State var room: Room
    var units: UnitSystem
    var onSave: (Room) -> Void
    @Environment(\.dismiss) var dismiss
    @State var originalHeight: Double? = nil

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $room.name)
                    LengthField(title: "Ceiling height", metres: $room.height, units: units)
                } header: { Text("Room") }

                Section {
                    if room.openings.isEmpty {
                        Text("No doors or windows yet.").foregroundStyle(.secondary)
                    }
                    ForEach(room.openings.indices, id: \.self) { i in
                        NavigationLink {
                            OpeningEditor(opening: openingBinding(i), wallLengths: room.walls.map(\.length), units: units)
                        } label: {
                            HStack {
                                Label(room.openings[i].kind.title, systemImage: symbol(room.openings[i].kind))
                                Spacer()
                                Text("\(Fmt.small(room.openings[i].width, units)) wide, \(wallName(room.openings[i].wall))")
                                    .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                            }
                        }
                    }
                    .onDelete { room.openings.remove(atOffsets: $0) }
                    if !room.walls.isEmpty {
                        Menu {
                            ForEach(OpeningKind.allCases, id: \.self) { kind in
                                Button(kind.title) { addOpening(kind) }
                            }
                        } label: { Label("Add a door or window", systemImage: "plus") }
                    }
                } header: { Text("Doors and windows") } footer: {
                    Text("Doors and windows are taken off the wall area for paint and wallpaper.")
                }
            }
            .onDesk()
            .doneOverKeyboard()
            .navigationTitle("Edit room")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(room.height < 1) }
            }
            .onAppear { if originalHeight == nil { originalHeight = room.height } }
        }
    }

    /// Safe even if the row was deleted while its editor was being built.
    private func openingBinding(_ i: Int) -> Binding<Opening> {
        Binding(get: { i < room.openings.count ? room.openings[i]
                                               : Opening(kind: .door, wall: 0, offset: 0, width: 0.8, bottom: 0, height: 2, evidence: .estimated) },
                set: { if i < room.openings.count { room.openings[i] = $0 } })
    }

    private func wallName(_ i: Int) -> String {
        i < room.walls.count ? "on the \(Fmt.length(room.walls[i].length, units)) wall" : "on a wall"
    }

    private func symbol(_ k: OpeningKind) -> String {
        switch k {
        case .door: return "door.left.hand.open"
        case .window: return "window.vertical.closed"
        case .opening: return "rectangle.portrait"
        }
    }

    private func addOpening(_ kind: OpeningKind) {
        let longest = room.walls.indices.max { room.walls[$0].length < room.walls[$1].length } ?? 0
        let L = room.walls[longest].length
        let o: Opening
        switch kind {
        case .door: o = Opening(kind: .door, wall: longest, offset: L / 2, width: 0.82, bottom: 0, height: min(2.03, room.height - 0.05), evidence: .estimated)
        case .window: o = Opening(kind: .window, wall: longest, offset: L / 2, width: 1.2, bottom: 0.9, height: min(1.2, room.height - 1.0), evidence: .estimated)
        case .opening: o = Opening(kind: .opening, wall: longest, offset: L / 2, width: 1.0, bottom: 0, height: min(2.1, room.height - 0.05), evidence: .estimated)
        }
        room.openings.append(o)
    }

    private func save() {
        var r = room
        if r.name.trimmingCharacters(in: .whitespaces).isEmpty { r.name = "Room" }
        if let h0 = originalHeight, abs(h0 - r.height) > 0.005 {
            r.walls = r.walls.map { var w = $0; w.height = r.height; w.evidence = .estimated; return w }
        }
        for i in r.openings.indices {
            let o = r.openings[i]
            guard o.wall < r.walls.count else { continue }
            let L = r.walls[o.wall].length
            r.openings[i].width = min(o.width, L)
            r.openings[i].offset = min(max(o.offset, r.openings[i].width / 2), L - r.openings[i].width / 2)
            r.openings[i].height = min(o.height, r.height - o.bottom)
        }
        onSave(r)
        dismiss()
    }
}

struct OpeningEditor: View {
    @Binding var opening: Opening
    var wallLengths: [Double]
    var units: UnitSystem

    var body: some View {
        Form {
            Picker("Kind", selection: $opening.kind) {
                ForEach(OpeningKind.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            Picker("Wall", selection: $opening.wall) {
                ForEach(wallLengths.indices, id: \.self) { i in
                    Text("Wall \(i + 1), \(Fmt.length(wallLengths[i], units))").tag(i)
                }
            }
            Section {
                LengthField(title: "Width", metres: marked(\.width), units: units)
                LengthField(title: "Height", metres: marked(\.height), units: units)
                LengthField(title: "Off the floor", metres: marked(\.bottom), units: units)
                LengthField(title: "Centre from wall start", metres: marked(\.offset), units: units)
            } footer: { Text("Sizes you type are marked estimated.") }
        }
        .onDesk()
            .doneOverKeyboard()
        .navigationTitle(opening.kind.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    /// A binding that marks the opening as estimated once you change it.
    private func marked(_ key: WritableKeyPath<Opening, Double>) -> Binding<Double> {
        Binding(get: { opening[keyPath: key] },
                set: { opening[keyPath: key] = $0; opening.evidence = .estimated })
    }
}
