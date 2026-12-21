import SwiftUI

/// The floor plan, with "Will it fit?": drag planned furniture around, turn it, and see at once if it fits.
/// Scanned furniture stays where it was measured; tap it to see its size, or add a copy you can move.
struct FloorPlanView: View {
    var room: Room
    var units: UnitSystem
    @Binding var selected: UUID?
    /// Sizes being compared for the selected item (option labels).
    @Binding var compare: [String]
    var onChange: (Room) -> Void

    @State var zoom: CGFloat = 1
    @GestureState var pinch: CGFloat = 1
    @State var pan: CGSize = .zero
    @State var panStart: CGSize?
    @State var dragID: UUID?
    @State var dragOffset: Pt = Pt(x: 0, y: 0)
    @State var editing: Item?

    /// The plan's look, with the selected thing's clearances and any sizes being compared drawn on it.
    private var style: PlanStyle {
        var st = PlanStyle(units: units, selected: selected).onScreen()
        if let id = selected, let it = shown.items.first(where: { $0.id == id }), it.planned {
            st.clearances = HowItFits.clearances(it, in: shown)
            if !compare.isEmpty, let c = Sizes.category(of: it) {
                st.ghosts = HowItFits.compare(it, sizes: c.options.filter { compare.contains($0.label) }, in: c, room: shown, units: units)
                    .filter { $0.0.label != it.sizeName }
                    .map { (item: $0.1, label: $0.0.name, verdict: $0.2.verdict) }
            }
        }
        return st
    }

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
            let f = PlanFrame(room: room, size: geo.size, zoom: zoom * pinch, pan: pan, bottomReserve: selected == nil ? 24 : (compare.isEmpty ? 250 : 320))
            Canvas { ctx, size in
                PlanDrawing.draw(shown, in: &ctx, frame: f, size: size, style: style)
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
                        if !moved, let it = item(at: f.plan(v.location), plannedOnly: false), it.id != selected { compare = [] }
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
                Text("Tap Will it fit? to try a bed, sofa or wardrobe in this room, at every standard size.")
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
        ItemPanel(room: shown, item: it, units: units, compare: $compare, onChange: onChange,
                  onEdit: { editing = it }, onClose: { selected = nil; compare = [] })
    }
}

