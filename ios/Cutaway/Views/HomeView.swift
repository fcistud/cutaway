import SwiftUI
import RoomPlan

enum ScanMode: String, Identifiable {
    case lidar, trace
    var id: String { rawValue }
}

/// Your rooms, drawn as sheets in a drawing set, with the button to measure another.
struct HomeView: View {
    @EnvironmentObject var store: RoomStore
    @Binding var path: NavigationPath
    @AppStorage("units") var unitsRaw = UnitSystem.localDefault.rawValue
    @State var scanning: ScanMode?
    @State var filming = false
    @State var settings = false
    @State var renaming: Room?
    @State var newName = ""
    @State var deleting: Room?
    @State var example: ShotEditorModel?
    @AppStorage("lead") var leadRaw = ""
    @ObservedObject var router = Router.shared
    let hasLiDAR = RoomCaptureSession.isSupported
    private var units: UnitSystem { UnitSystem(rawValue: unitsRaw) ?? .metric }
    private var lead: Lead { Lead.current(leadRaw) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if lead == .video {
                    videoHero
                    if !store.shots.isEmpty {
                        label("Your videos")
                        ruledList(store.shots.map { shot in
                            RuledRow(title: shot.name, detail: "\(Int(shot.duration.rounded())) seconds, \(Fmt.date(shot.created))") { path.append(shot) }
                        })
                    }
                    if !store.rooms.isEmpty { label("Your rooms") }
                }
                if store.rooms.isEmpty {
                    if lead == .room { firstRoom }
                } else {
                    if lead == .room { label("Your rooms") }
                    LazyVStack(spacing: 16) {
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
                }

                if lead == .room && !store.shots.isEmpty {
                    label("Your videos")
                    ruledList(store.shots.map { shot in
                        RuledRow(title: shot.name, detail: "\(Int(shot.duration.rounded())) seconds, \(Fmt.date(shot.created))") { path.append(shot) }
                    })
                }

                label("Also in Cutaway")
                ruledList(lead == .video ? [
                    RuledRow(title: "Will it fit?", detail: "Measure a room, then try every size of bed, sofa or TV in it") { scanning = hasLiDAR ? .lidar : .trace },
                    RuledRow(title: "Look around the example flat", detail: "Try sizes and furniture without measuring anything", action: openExample),
                ] : [
                    RuledRow(title: "Put things in a video", detail: "Film a room, add a dinosaur or a sofa, share the clip") { filming = true },
                    RuledRow(title: "Try it on our example clip", detail: "A T. rex in a room, without filming anything", action: openExampleShot),
                    RuledRow(title: "Look around the example flat", detail: "Try every feature without measuring anything", action: openExample),
                ])
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 20)
        }
        .background(Theme.desk)
        .safeAreaInset(edge: .top, spacing: 0) { TapeHeader { settings = true } }
        .safeAreaInset(edge: .bottom, spacing: 0) { lead == .video ? AnyView(filmBar) : AnyView(measureBar) }
        .toolbar(.hidden, for: .navigationBar)
        .navigationTitle("Rooms")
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
        .fullScreenCover(item: $example) { m in
            ShotEditorView(model: m, title: "Example clip") { example = nil; store.reloadShots() }
        }
        .sheet(isPresented: $settings) {
            NavigationStack { SettingsView() }.environmentObject(store).tint(Theme.accent)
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
        .confirmationDialog("Delete \(deleting?.name ?? "this room")?",
                            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible) {
            Button("Delete room", role: .destructive) {
                if let r = deleting { store.delete(r) }
                deleting = nil
            }
        } message: { Text("It's only stored on this iPhone, so it can't be brought back.") }
        .onAppear {
            store.reloadShots()
            startRequestedScan()
            openRequestedSettings()
            if ScreenshotMode.screen == "shot" && example == nil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { openExampleShot() }
            }
        }
        .onChange(of: router.scanRequested) { _, _ in startRequestedScan() }
        .onChange(of: router.filmRequested) { _, asked in if asked { router.filmRequested = false; filming = true } }
        .onChange(of: router.exampleShotRequested) { _, asked in if asked { router.exampleShotRequested = false; openExampleShot() } }
        .onChange(of: router.settingsRequested) { _, _ in openRequestedSettings() }
    }

    // MARK: parts

    /// The video version's opening: the example clip with a T. rex walking through it, drawn live.
    private var videoHero: some View {
        VStack(alignment: .leading, spacing: 0) {
            HeroVideoView()
                .frame(height: 330)
                .overlay(alignment: .bottomLeading) {
                    Text("Added in Cutaway").font(.caption.weight(.semibold))
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Theme.tape).foregroundStyle(Theme.ink)
                        .padding(10)
                }
                .sheetBorder()
                .padding(.top, 18)
            Text("Put anything in your room")
                .font(Theme.numbers(32, relativeTo: .title))
                .foregroundStyle(Theme.pen)
                .padding(.top, 16)
            Text(hasLiDAR
                 ? "Film a room, then add a dinosaur, a sofa you're eyeing or a shark. It stands on your floor, hides behind your furniture and moves with your camera."
                 : "Film a room, then add a dinosaur, a sofa you're eyeing or a shark. It stands on your floor and moves with your camera.")
                .font(.body).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
            Button(action: openExampleShot) {
                Label("Try it on this clip", systemImage: "play.rectangle")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.pen)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .overlay(Rectangle().strokeBorder(Theme.pen, lineWidth: 1.5))
            }
            .padding(.top, 12)
            .accessibilityIdentifier("home.example")
        }
    }

    private var filmBar: some View {
        VStack(spacing: 4) {
            Button { filming = true } label: { Text("Film a room") }
                .buttonStyle(TapeButtonStyle())
                .accessibilityIdentifier("home.film")
            Button("Measure a room instead") { scanning = hasLiDAR ? .lidar : .trace }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.pen)
                .frame(minHeight: 30)
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .background(Theme.desk.opacity(0.97))
        .overlay(alignment: .top) { Rectangle().fill(Theme.rule).frame(height: 1) }
    }

    /// No rooms yet: an unmeasured room, waiting for its numbers.
    private var firstRoom: some View {
        VStack(alignment: .leading, spacing: 0) {
            UnmeasuredRoom()
                .frame(height: 230)
                .sheetBorder()
                .padding(.top, 18)
            Text("No rooms measured yet")
                .font(Theme.numbers(30, relativeTo: .title))
                .foregroundStyle(Theme.pen)
                .padding(.top, 18)
            Text(hasLiDAR
                 ? "Walk slowly around a room with your iPhone. Walls, doors, windows and furniture appear as you go, each with its size."
                 : "Stand in a room and tap each corner where the wall meets the floor. Cutaway draws the walls and measures them as you go.")
                .font(.body)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
        }
    }

    private var measureBar: some View {
        VStack(spacing: 4) {
            Button { scanning = hasLiDAR ? .lidar : .trace } label: { Text("Measure a room") }
                .buttonStyle(TapeButtonStyle())
                .accessibilityIdentifier("home.measure")
            if hasLiDAR {
                Button("Tap the corners instead") { scanning = .trace }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.pen)
                    .frame(minHeight: 30)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, hasLiDAR ? 0 : 8)
        .background(Theme.desk.opacity(0.97))
        .overlay(alignment: .top) { Rectangle().fill(Theme.rule).frame(height: 1) }
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(Theme.heading(18, relativeTo: .headline))
            .foregroundStyle(.secondary)
            .padding(.top, 22).padding(.bottom, 8)
            .accessibilityAddTraits(.isHeader)
    }

    /// Rows ruled like a table on a drawing.
    private func ruledList(_ rows: [RuledRow]) -> some View {
        VStack(spacing: 0) {
            ForEach(rows.indices, id: \.self) { i in
                Button(action: rows[i].action) {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(rows[i].title).font(.body.weight(.semibold)).foregroundStyle(Theme.pen)
                            Text(rows[i].detail).font(.footnote).foregroundStyle(.secondary)
                        }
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

    // MARK: actions

    private func openExample() {
        let example = store.rooms.first { $0.source == .sample } ?? store.addSample()
        path.append(example.id)
    }

    /// blender-anything's example clip, copied into your videos, open in the editor.
    private func openExampleShot() {
        guard let folder = ExampleShot.prepare(store) else { return }
        example = ShotEditorModel(folder: folder)
    }

    private func openRequestedSettings() {
        guard router.settingsRequested else { return }
        router.settingsRequested = false
        settings = true
    }

    /// From Siri, Shortcuts, a cutaway://scan link, or "Measure my first room" when you start.
    private func startRequestedScan() {
        guard router.scanRequested else { return }
        router.scanRequested = false
        if scanning == nil && !filming { scanning = hasLiDAR ? .lidar : .trace }
    }
}

struct RuledRow {
    var title: String
    var detail: String
    var action: () -> Void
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
