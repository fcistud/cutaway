import SwiftUI
import RoomPlan

enum ScanMode: String, Identifiable {
    case lidar, trace
    var id: String { rawValue }
}

struct RuledRow {
    var title: String
    var detail: String
    var symbol: String? = nil
    var action: () -> Void
}

/// Rows ruled like a table on a drawing.
struct RuledList: View {
    var rows: [RuledRow]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(rows.indices, id: \.self) { i in
                Button(action: rows[i].action) {
                    HStack(spacing: 12) {
                        if let s = rows[i].symbol {
                            Image(systemName: s).font(.system(size: 19, weight: .medium)).foregroundStyle(Theme.pen).frame(width: 28)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(rows[i].title).font(.body.weight(.semibold)).foregroundStyle(Theme.pen)
                            Text(rows[i].detail).font(.footnote).foregroundStyle(.secondary)
                        }
                        .multilineTextAlignment(.leading)
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(SheetPressStyle())
                if i < rows.count - 1 { Rectangle().fill(Theme.rule).frame(height: 1) }
            }
        }
        .sheetBorder()
    }
}

/// A heading between parts of a screen.
struct PartHeading: View {
    var text: String
    init(_ t: String) { text = t }
    var body: some View {
        Text(text)
            .font(Theme.numbers(24, relativeTo: .title3))
            .foregroundStyle(Theme.pen)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The band across the top, like the case of a tape measure.
struct TapeHeader: View {
    var onSettings: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center) {
                Text("Cutaway")
                    .font(Theme.numbers(32, relativeTo: .largeTitle))
                    .foregroundStyle(Theme.bandInk)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button(action: onSettings) {
                    Image(systemName: "gearshape")
                        .font(.system(size: 21, weight: .medium))
                        .foregroundStyle(Theme.bandInk)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Settings")
                .accessibilityIdentifier("home.settings")
            }
            .padding(.leading, 16).padding(.trailing, 6)
            .padding(.bottom, 2)
            TapeTicks(numbered: true, color: Theme.bandInk).frame(height: 16)
        }
        .background(Theme.band.ignoresSafeArea(edges: .top))
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.ink).frame(height: 2) }
    }
}

/// One room as a drawing sheet: the plan with its wall lengths, and a title block underneath.
struct RoomSheet: View {
    var room: Room
    var units: UnitSystem

    private var caption: String {
        room.source == .sample ? "Example to try things on" : "\(room.source.title), \(Fmt.date(room.created))"
    }

    var body: some View {
        VStack(spacing: 0) {
            PlanImage(room: room, units: units, labels: true, scaleBar: false, padding: 34, names: false, area: false, adaptive: true)
                .frame(height: 200)
                .frame(maxWidth: .infinity)
            Rectangle().fill(Theme.pen).frame(height: 1.5)
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(room.name).font(Theme.heading(23, relativeTo: .title3)).lineLimit(1).minimumScaleFactor(0.7)
                    Text(caption).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                stat("Floor", Fmt.area(room.floorArea, units))
                stat("Ceiling", Fmt.length(room.height, units))
            }
            .frame(minHeight: 58)
        }
        .foregroundStyle(Theme.pen)
        .sheetBorder()
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(room.name), \(Fmt.area(room.floorArea, units)), ceiling \(Fmt.length(room.height, units))")
        .accessibilityHint("Opens the room")
    }

    private func stat(_ name: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(name).font(.caption).foregroundStyle(.secondary)
            Text(value).font(Theme.numbers(22)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 10)
        .frame(width: 92, alignment: .leading)
        .frame(maxHeight: .infinity)
        .overlay(alignment: .leading) { Rectangle().fill(Theme.rule).frame(width: 1) }
    }
}

/// A room nobody has measured yet: dashed walls, the corners you would tap, and dimension lines waiting for numbers.
struct UnmeasuredRoom: View {
    @AppStorage("units") var unitsRaw = UnitSystem.localDefault.rawValue

    var body: some View {
        let unknown = unitsRaw == UnitSystem.imperial.rawValue ? "? ft" : "? m"
        Canvas { ctx, size in
            let pen = Theme.pen
            let w = min(size.width - 110, 260.0), h = min(size.height - 90, 140.0)
            let x0 = (size.width - w) / 2 + 12, y0 = (size.height - h) / 2 + 10
            // an L-shaped room, the way most flats are
            let notchW = w * 0.32, notchH = h * 0.38
            let pts = [CGPoint(x: x0, y: y0), CGPoint(x: x0 + w, y: y0), CGPoint(x: x0 + w, y: y0 + h - notchH),
                       CGPoint(x: x0 + w - notchW, y: y0 + h - notchH), CGPoint(x: x0 + w - notchW, y: y0 + h),
                       CGPoint(x: x0, y: y0 + h)]
            var walls = Path()
            walls.addLines(pts)
            walls.closeSubpath()
            ctx.stroke(walls, with: .color(pen), style: StrokeStyle(lineWidth: 3, lineCap: .square, dash: [9, 6]))
            // corner marks where you would tap
            for p in pts {
                ctx.stroke(Path(ellipseIn: CGRect(x: p.x - 7, y: p.y - 7, width: 14, height: 14)), with: .color(Theme.tapeDeep), lineWidth: 2)
            }
            // dimension lines, above and to the left
            func dimension(_ a: CGPoint, _ b: CGPoint, label at: CGPoint, vertical: Bool) {
                var line = Path()
                line.move(to: a); line.addLine(to: b)
                let tick: CGFloat = 6
                for p in [a, b] {
                    if vertical { line.move(to: CGPoint(x: p.x - tick, y: p.y)); line.addLine(to: CGPoint(x: p.x + tick, y: p.y)) }
                    else { line.move(to: CGPoint(x: p.x, y: p.y - tick)); line.addLine(to: CGPoint(x: p.x, y: p.y + tick)) }
                }
                ctx.stroke(line, with: .color(pen.opacity(0.7)), lineWidth: 1.2)
                ctx.draw(Text(unknown).font(Theme.heading(17)).foregroundColor(pen), at: at, anchor: .center)
            }
            dimension(CGPoint(x: x0, y: y0 - 24), CGPoint(x: x0 + w, y: y0 - 24), label: CGPoint(x: x0 + w / 2, y: y0 - 38), vertical: false)
            dimension(CGPoint(x: x0 - 24, y: y0), CGPoint(x: x0 - 24, y: y0 + h), label: CGPoint(x: x0 - 46, y: y0 + h / 2), vertical: true)
        }
        .accessibilityHidden(true)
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
                        FinderButton(symbol: "xmark", label: "Cancel") { onFinish(nil) }
                        Spacer()
                        if !stopRequested {
                            Button { stopRequested = true } label: {
                                Text("Done").font(Theme.heading(20, relativeTo: .headline)).foregroundStyle(Theme.ink)
                                    .padding(.horizontal, 16).frame(minHeight: 44).background(Theme.tape, ignoresSafeAreaEdges: [])
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    Spacer()
                    if stopRequested && captured == nil && failure == nil {
                        HStack(spacing: 12) {
                            ProgressView().tint(Theme.pen)
                            Text("Building your room").font(Theme.heading(20, relativeTo: .headline)).foregroundStyle(Theme.pen)
                        }
                        .padding(.horizontal, 18).padding(.vertical, 14)
                        .background(Theme.paper)
                        .overlay(Rectangle().strokeBorder(Theme.pen, lineWidth: 1.5))
                    }
                }
                .padding()
            case .trace:
                TraceScanView(onDone: { captured = $0 }, onCancel: { onFinish(nil) })
            }
        }
        .staysAwake(for: "measuring")
        .sheet(item: $captured) { room in
            NameRoomSheet(room: room, suggested: store.nextRoomName()) { saved in
                store.save(saved)
                onFinish(saved)
            }
            .tint(Theme.accent)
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
                                Button(idea) { name = idea }.buttonStyle(SheetButtonStyle(on: name == idea))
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
            .onDesk()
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
