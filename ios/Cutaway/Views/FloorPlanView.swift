import SwiftUI

/// The floor plan, with "Will it fit?": drag planned furniture around, turn it, and see at once if it fits.
/// Scanned furniture stays where it was measured; tap it to see its size, or add a copy you can move.
struct FloorPlanView: View {
    var room: Room
    var units: UnitSystem
    @Binding var selected: UUID?
    var onChange: (Room) -> Void

    @State var zoom: CGFloat = 1
    @GestureState var pinch: CGFloat = 1
    @State var pan: CGSize = .zero
    @State var panStart: CGSize?
    @State var dragID: UUID?
    @State var dragOffset: Pt = Pt(x: 0, y: 0)
    @State var editing: Item?

    /// Whether the selected thing you're trying fits where it is now (nil when nothing you're trying is selected).
    private var selectedFits: Bool? {
        guard let id = selected, let it = shown.items.first(where: { $0.id == id }), it.planned else { return nil }
        return FitCheck.evaluate(it, in: shown, units: units).fits
    }

    private var shown: Room {
        var r = room
        if let id = dragID, let i = r.items.firstIndex(where: { $0.id == id }) { r.items[i].centre = r.items[i].centre + dragOffset }
        return r
    }

    var body: some View {
        GeometryReader { geo in
            // with something selected, its panel covers the bottom: centre the room in what's left
            let f = PlanFrame(room: room, size: geo.size, zoom: zoom * pinch, pan: pan, bottomReserve: selected == nil ? 24 : 150)
            Canvas { ctx, size in
                PlanDrawing.draw(shown, in: &ctx, frame: f, size: size, style: PlanStyle(units: units, selected: selected).onScreen())
            }
            .background(Theme.desk)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        if dragID == nil && panStart == nil {
                            if let it = item(at: f.plan(v.startLocation), plannedOnly: true) {
                                dragID = it.id
                                selected = it.id
                            } else {
                                panStart = pan
                            }
                        }
                        if dragID != nil {
                            dragOffset = Pt(x: Double(v.translation.width / f.scale), y: Double(v.translation.height / f.scale))
                        } else if let s = panStart {
                            pan = CGSize(width: s.width + v.translation.width, height: s.height + v.translation.height)
                        }
                    }
                    .onEnded { v in
                        let moved = hypot(v.translation.width, v.translation.height) > 4
                        if let id = dragID, moved, let i = room.items.firstIndex(where: { $0.id == id }) {
                            var r = room
                            r.items[i].centre = r.items[i].centre + dragOffset
                            onChange(r)
                        } else if !moved {
                            selected = item(at: f.plan(v.location), plannedOnly: false)?.id
                        }
                        dragID = nil
                        dragOffset = Pt(x: 0, y: 0)
                        panStart = nil
                    }
            )
            .simultaneousGesture(
                MagnificationGesture()
                    .updating($pinch) { value, state, _ in state = value }
                    .onEnded { zoom = min(6, max(0.5, zoom * $0)) }
            )
            .accessibilityLabel("Floor plan of \(room.name), \(Fmt.area(room.floorArea, units)). Use the Numbers tab for every measurement.")
        }
        // a tap you can feel as furniture crosses from fitting to not fitting, and back
        .sensoryFeedback(trigger: selectedFits) { old, new in
            guard let old = old, let new = new, old != new else { return nil }
            return new ? .success : .warning
        }
        .overlay(alignment: .topTrailing) {
            if zoom != 1 || pan != .zero {
                Button("Whole room") { withAnimation { zoom = 1; pan = .zero } }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.pen)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .sheetBorder()
                    .padding(10)
            }
        }
        .overlay(alignment: .bottom) {
            if let id = selected, let it = shown.items.first(where: { $0.id == id }) {
                panel(it).padding(10)
            } else if room.plannedItems.isEmpty {
                Text("Tap Will it fit? to try a sofa, bed or wardrobe in this room.")
                    .font(.footnote).foregroundStyle(.secondary).padding(.bottom, 12)
            }
        }
        .sheet(item: $editing) { it in
            ItemEditor(item: it, units: units,
                       onSave: { edited in update(edited.id) { $0 = edited } },
                       onDelete: { remove(it.id) })
        }
    }

    private func remove(_ id: UUID) {
        var r = room
        r.items.removeAll { $0.id == id }
        if selected == id { selected = nil }
        onChange(r)
    }

    private func item(at p: Pt, plannedOnly: Bool) -> Item? {
        room.items.reversed().first { it in
            if plannedOnly && !it.planned { return false }
            let local = (p - it.centre).rotated(by: -it.angle)
            return abs(local.x) <= it.width / 2 + 0.08 && abs(local.y) <= it.depth / 2 + 0.08
        }
    }

    private func update(_ id: UUID, _ change: (inout Item) -> Void) {
        var r = room
        guard let i = r.items.firstIndex(where: { $0.id == id }) else { return }
        change(&r.items[i])
        onChange(r)
    }

    @ViewBuilder
    private func panel(_ it: Item) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(it.label).font(Theme.heading(22, relativeTo: .headline))
                if it.planned {
                    Text("Trying it").font(.caption.weight(.semibold))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Theme.tape).foregroundStyle(Theme.ink)
                } else {
                    EvidenceChip(evidence: it.evidence)
                }
                Spacer()
                Button { selected = nil } label: {
                    Image(systemName: "xmark").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).frame(width: 32, height: 32)
                }
                .accessibilityLabel("Close")
            }
            Text(Fmt.dims(it.width, it.depth, it.height, units)).font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
            if it.planned {
                let fit = FitCheck.evaluate(it, in: shown, units: units)
                Label(fit.message, systemImage: !fit.fits ? "xmark.octagon.fill" : (fit.tight ? "exclamationmark.triangle.fill" : "checkmark.circle.fill"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(!fit.fits ? Color.red : Theme.color(for: fit.tight ? .estimated : .measured))
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button { update(it.id) { $0.angle += .pi / 2 } } label: { Label("Turn", systemImage: "rotate.right") }
                    Button { update(it.id) { $0.angle += .pi / 12 } } label: { Label("15°", systemImage: "dial.low") }
                    Button { editing = it } label: { Label("Size", systemImage: "ruler") }
                    Spacer()
                    Button(role: .destructive) { remove(it.id) } label: { Label("Remove", systemImage: "trash") }
                        .labelStyle(.iconOnly)
                }
                .buttonStyle(.bordered)
                .tint(Theme.pen)
            } else {
                Text("Drag it? Scanned furniture stays where it was measured. Add a copy to try it somewhere else.")
                    .font(.footnote).foregroundStyle(.secondary)
                Button {
                    var r = room
                    var copy = it
                    copy.id = UUID()
                    copy.planned = true
                    copy.label = it.label
                    copy.x += 0.3
                    copy.y += 0.3
                    r.items.append(copy)
                    selected = copy.id
                    onChange(r)
                } label: { Label("Add a copy I can move", systemImage: "plus.square.on.square") }
                .buttonStyle(.bordered)
                .tint(Theme.pen)
                Button { editing = it } label: { Label("Wrong size or name? Edit it", systemImage: "pencil") }
                    .font(.footnote)
            }
        }
        .padding(14)
        .foregroundStyle(Theme.pen)
        .sheetBorder()
    }
}

/// Pick something to try in the room: common sizes, or your own.
struct FitSheet: View {
    var units: UnitSystem
    /// Your other rooms, so furniture you already own can be tried here: handy when moving house.
    var others: [Room] = []
    var onAdd: (Item) -> Void
    @Environment(\.dismiss) var dismiss
    @State var name = ""
    @State var w: Double?
    @State var d: Double?
    @State var h: Double?

    private var unitWord: String { units == .imperial ? "in" : "cm" }
    private var toMetres: Double { units == .imperial ? 0.0254 : 0.01 }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("What is it?", text: $name)
                    HStack {
                        TextField("Width", value: $w, format: .number).keyboardType(.decimalPad)
                        Text("×").foregroundStyle(.secondary)
                        TextField("Depth", value: $d, format: .number).keyboardType(.decimalPad)
                        Text("×").foregroundStyle(.secondary)
                        TextField("Height", value: $h, format: .number).keyboardType(.decimalPad)
                        Text(unitWord).foregroundStyle(.secondary)
                    }
                    Button("Add it to the room") {
                        guard let w = w, let d = d, w > 0, d > 0 else { return }
                        add(name.isEmpty ? "My item" : name, .box, w * toMetres, d * toMetres, (h ?? 80) * toMetres)
                    }
                    .disabled((w ?? 0) <= 0 || (d ?? 0) <= 0)
                } header: { Text("Your own size") } footer: { Text("Copy the sizes from the shop's listing: width, then depth, then height.") }

                let owned = others.filter { !$0.items.isEmpty }
                if !owned.isEmpty {
                    Section {
                        ForEach(owned) { other in
                            ForEach(other.items) { it in
                                Button { add(it.label, it.kind, it.width, it.depth, it.height) } label: {
                                    HStack(spacing: 12) {
                                        Footprint(width: it.width, depth: it.depth)
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(it.label).foregroundStyle(.primary)
                                            Text("\(Fmt.dims(it.width, it.depth, it.height, units)), from \(other.name)")
                                                .font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                                        }
                                    }
                                }
                            }
                        }
                    } header: { Text("Furniture from your other rooms") } footer: {
                        Text("Moving house? Scan the rooms you're leaving, then check your furniture fits in the new place.")
                    }
                }

                Section {
                    ForEach(FitPreset.all) { p in
                        Button { add(p.name, p.kind, p.w, p.d, p.h) } label: {
                            HStack(spacing: 12) {
                                Footprint(width: p.w, depth: p.d)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(p.name).foregroundStyle(.primary)
                                    Text(Fmt.dims(p.w, p.d, p.h, units)).font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                                }
                            }
                        }
                        .accessibilityIdentifier("fit.preset")
                    }
                } header: { Text("Common sizes") } footer: { Text("Drawn to the same scale, so you can compare them.") }
            }
            .navigationTitle("Will it fit?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }

    private func add(_ label: String, _ kind: ItemKind, _ w: Double, _ d: Double, _ h: Double) {
        onAdd(Item(kind: kind, label: label, x: 0, y: 0, bottom: 0, width: w, depth: d, height: h, angle: 0, evidence: .estimated, planned: true))
        dismiss()
    }
}

/// A piece of furniture seen from above, at one scale for every row (2.6 m across the box), so sizes compare at a
/// glance.
struct Footprint: View {
    var width: Double
    var depth: Double

    var body: some View {
        Canvas { ctx, size in
            let k = min(size.width, size.height) / 2.6
            let w = CGFloat(min(width, 2.6)) * k, d = CGFloat(min(depth, 2.6)) * k
            let r = CGRect(x: (size.width - w) / 2, y: (size.height - d) / 2, width: max(w, 2), height: max(d, 2))
            ctx.fill(Path(r), with: .color(Theme.tape))
            ctx.stroke(Path(r), with: .color(Theme.ink), lineWidth: 1.2)
        }
        .frame(width: 44, height: 44)
        .accessibilityHidden(true)
    }
}
