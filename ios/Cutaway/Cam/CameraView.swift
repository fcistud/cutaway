import PhotosUI
import SwiftUI

/// The camera: your room, live, with things in it.
struct CameraView: View {
    @StateObject private var model: CameraModel
    /// Closes the camera; true if a video was made, to land on it.
    var onClose: (Bool) -> Void

    init(start: CameraStart = .open, onClose: @escaping (Bool) -> Void) {
        _model = StateObject(wrappedValue: CameraModel(start: start))
        self.onClose = onClose
    }

    var body: some View { CameraScreen(model: model, stage: model.stage, onClose: onClose) }
}

private struct CameraScreen: View {
    @EnvironmentObject var store: RoomStore
    @ObservedObject var model: CameraModel
    @ObservedObject var stage: LiveStage
    var onClose: (Bool) -> Void
    @ObservedObject private var cutouts = Cutouts.shared
    @AppStorage("units") private var unitsRaw = UnitSystem.localDefault.rawValue
    @State private var library = false
    @State private var cutting = false
    @State private var ownSize = false
    /// Something has been filmed since the camera opened, so closing it goes to Videos.
    @State private var filmed = false
    @Environment(\.scenePhase) private var phase

    init(model: CameraModel, stage: LiveStage, onClose: @escaping (Bool) -> Void) {
        self.model = model
        self.stage = stage
        self.onClose = onClose
    }

    private var units: UnitSystem { UnitSystem(rawValue: unitsRaw) ?? .metric }

    var body: some View {
        GeometryReader { g in
            // the whole screen, and the finder: exactly what the video will show, 9:16, from the top edge down, with
            // the controls below it
            let edge = g.safeAreaInsets
            let W = g.size.width + edge.leading + edge.trailing, H = g.size.height + edge.top + edge.bottom
            let finder = min(H, W * 16 / 9)
            let below = max(142 + edge.bottom * 0.4, H - finder)
            ZStack(alignment: .top) {
                Color.black
                LivePicture(model: model, shown: model.phase != .opening)
                    .frame(width: W, height: finder)
                    .overlay { if model.flash { Color.white } }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(stage.cast.isEmpty ? "Camera picture" : "Camera picture with " + stage.cast.map(\.name).joined(separator: ", "))
                    .accessibilityValue(model.phase == .looking ? "Looking for the floor. Point at it and move slowly." : "")
                    .accessibilityIdentifier("camera.picture")
                if model.phase == .refused { refused.padding(.top, edge.top).background(Theme.paper) } else {
                    VStack(spacing: 0) {
                        topBar.padding(.top, max(14, edge.top + 2))
                        Spacer(minLength: 0)
                        middle
                        overlay.padding(.bottom, 10)
                    }
                    .frame(width: W, height: H - below)
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        controls
                            .padding(.bottom, max(8, edge.bottom - 6))
                            .frame(width: W, height: below, alignment: .bottom)
                            .background(Theme.ink.opacity(H - finder > 120 ? 1 : 0.86))
                    }
                }
            }
            .frame(width: W, height: H)
            .ignoresSafeArea()
        }
        .background(Color.black.ignoresSafeArea())
        .statusBarHidden(true)
        .persistentSystemOverlays(model.recording ? .hidden : .automatic)
        .preferredColorScheme(.dark)
        .onAppear { model.open(store) }
        .onDisappear { model.pause() }
        .onChange(of: phase) { _, now in if now == .active { model.resume() } else if now == .background { model.leave() } }
        .sheet(isPresented: $library) {
            LibrarySheet(funFirst: true) { model.add($0.id) }.tint(Theme.accent)
        }
        .sheet(isPresented: $cutting) {
            CutoutSheet(onDone: { model.add($0.model) }, onCamera: { $0 ? model.pause() : model.resume() }).tint(Theme.accent)
        }
        .sheet(isPresented: $ownSize) {
            OwnSizeSheet(units: units) { model.choose(own: $0) }.tint(Theme.accent)
        }
        .sheet(item: $model.picture) { p in PhotoReview(image: p.image) }
        .fullScreenCover(item: $model.review) { m in
            StudioView(model: m, fresh: true) { end in
                if end == .kept { filmed = true }
                model.review = nil
                model.resume()
            }
            .environmentObject(store)
        }
        .alert(model.problem ?? "", isPresented: Binding(get: { model.problem != nil }, set: { if !$0 { model.problem = nil } })) { Button("OK", role: .cancel) {} }
        .onChange(of: model.phase) { _, now in
            if now == .ready, model.mode == .cutouts, cutouts.all.isEmpty, !ScreenshotMode.on { cutting = true }
        }
    }

    // MARK: top

    private var topBar: some View {
        HStack(alignment: .top) {
            FinderButton(symbol: "xmark", label: "Close camera") { model.close(); onClose(filmed) }
                .opacity(model.recording ? 0 : 1)
                .accessibilityIdentifier("camera.close")
            Spacer()
            if model.recording {
                Text(clock(model.seconds)).font(Theme.numbers(24)).monospacedDigit().foregroundStyle(.white)
                    .padding(.horizontal, 12).padding(.vertical, 5)
                    .background(FinderButton.red)
                    .accessibilityLabel("Filming, \(Int(model.seconds)) seconds")
            } else if model.usingExample && model.phase == .ready && !ScreenshotMode.on {
                TapeLabel(text: "Example room", size: 16)
            }
            Spacer()
            VStack(spacing: 10) {
                FinderButton(symbol: model.soundOn ? "speaker.wave.2.fill" : "speaker.slash.fill", label: model.soundOn ? "Turn sounds off" : "Turn sounds on") { model.soundOn.toggle() }
                if !model.usingExample {
                    FinderButton(symbol: model.microphone ? "mic.fill" : "mic.slash.fill", label: model.microphone ? "Stop recording your voice" : "Record your voice too") { model.toggleMicrophone() }
                }
                Menu {
                    ForEach(StageEffect.allCases) { e in
                        Button { model.toggle(e) } label: { Label(e.title, systemImage: stage.effects.contains(e) ? "checkmark" : e.symbol) }
                    }
                } label: { FinderIcon(symbol: "wand.and.stars") }
                .accessibilityLabel("Weather and lights")
                .accessibilityIdentifier("camera.effects")
                if !stage.isEmpty {
                    FinderButton(symbol: "trash", label: "Clear everything") { model.clear() }.accessibilityIdentifier("camera.clear")
                }
            }
            .opacity(model.recording ? 0 : 1)
        }
        .padding(.horizontal, 12)
        .animation(.easeOut(duration: 0.15), value: model.recording)
    }

    private func clock(_ s: Double) -> String { String(format: "%d:%02d", Int(s) / 60, Int(s) % 60) }

    // MARK: over the picture

    @ViewBuilder private var middle: some View {
        if model.phase == .looking {
            if model.nudging { TapeLabel(text: "Point at the floor and move slowly", size: 20).padding(.bottom, 24) }
        } else if let h = model.hint, !model.recording {
            TapeLabel(text: h.text, size: 20)
                .padding(.bottom, 14)
                .id(h)
                .transition(.opacity)
                .accessibilityAddTraits(.updatesFrequently)
        }
    }

    @ViewBuilder private var overlay: some View {
        if model.phase == .ready {
            if model.recording {
                if let m = stage.cast.first(where: { $0.id == stage.selected ?? stage.focus }), m.id != model.taped {
                    ActionRow(stage: stage, member: m, compact: true)
                }
            } else if let id = stage.selected, id != model.taped, let m = stage.cast.first(where: { $0.id == id }) {
                ActorPanel(stage: stage, member: m, units: units)
            } else {
                switch model.mode {
                case .things: thingsTray
                case .scenes: scenesTray
                case .cutouts: cutoutsTray
                case .fit: FitPanel(model: model, stage: stage, units: units) { ownSize = true }
                }
            }
        }
    }

    private var thingsTray: some View {
        tray {
            ForEach(Library.starters) { lib in
                TrayItem(name: lib.name) { StickerView(model: lib.id) } action: { model.add(lib.id) }
                    .accessibilityIdentifier("tray.\(lib.id)")
            }
            TrayMore(name: "All things", symbol: "square.grid.3x3.fill") { library = true }.accessibilityIdentifier("tray.more")
        }
    }

    private var scenesTray: some View {
        tray(showing: stage.setup) {
            ForEach(StageSetup.all) { s in
                TrayItem(name: s.title, wide: true, on: stage.setup == s.id) { StickerPile(models: Array(s.cover.prefix(2))) } action: { model.play(s) }
                    .accessibilityIdentifier("scene.\(s.id)")
            }
        }
    }

    private var cutoutsTray: some View {
        tray {
            TrayMore(name: "From a photo", symbol: "scissors") { cutting = true }.accessibilityIdentifier("tray.cutout")
            ForEach(cutouts.all) { c in
                TrayItem(name: c.name) { StickerView(model: c.model) } action: { model.add(c.model) }
            }
        }
    }

    /// A strip of things to tap. A scene started from Home can be a long way along it, so the strip goes to the one that's on.
    private func tray<C: View>(showing id: String? = nil, @ViewBuilder _ content: () -> C) -> some View {
        let items = content()
        return ScrollViewReader { reader in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 6) { items }.padding(.horizontal, 12)
            }
            .onAppear { if let id { reader.scrollTo(id, anchor: .center) } }
            .onChange(of: id) { _, now in
                if let now { withAnimation(.easeOut(duration: 0.25)) { reader.scrollTo(now, anchor: .center) } }
            }
        }
    }

    // MARK: below the picture

    private var controls: some View {
        VStack(spacing: 4) {
            HStack {
                Group {
                    if model.recording || model.saving { Color.clear } else if let last = store.shots.first {
                        Button { model.pause(); model.review = ShotEditorModel(folder: last.folder) } label: {
                            ShotThumb(shot: last).frame(width: 46, height: 46).clipped().overlay(Rectangle().strokeBorder(.white, lineWidth: 2)).contentShape(Rectangle())
                        }
                        .accessibilityLabel("Your last video")
                        .accessibilityIdentifier("camera.last")
                    } else { Color.clear }
                }
                .frame(width: 64, height: 64)
                Spacer()
                Shutter(recording: model.recording, busy: model.saving, part: model.seconds / 60) { model.toggleFilm() }
                    .disabled(model.phase != .ready || model.saving)
                Spacer()
                Button { model.takePhoto() } label: {
                    ZStack {
                        Circle().strokeBorder(.white, lineWidth: 2.5).frame(width: 46, height: 46)
                        Image(systemName: "camera.fill").font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                    }
                    .frame(width: 64, height: 64)
                }
                .opacity(model.recording ? 0 : 1)
                .disabled(model.phase != .ready || model.recording)
                .accessibilityLabel("Take a photo")
                .accessibilityIdentifier("camera.photo")
            }
            .padding(.horizontal, 26)
            modes
                .opacity(model.recording ? 0 : 1)
                .disabled(model.recording)
        }
    }

    private var modes: some View {
        HStack(spacing: 0) {
            ForEach(CameraModel.Mode.allCases) { m in
                let on = model.mode == m
                Button { switchTo(m) } label: {
                    Text(m.title)
                        .font(Theme.heading(18, relativeTo: .subheadline))
                        .foregroundStyle(on ? Theme.tape : .white.opacity(0.78))
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .overlay(alignment: .top) { if on { Rectangle().fill(Theme.tape).frame(width: 2, height: 8) } }
                }
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier("mode.\(m.rawValue)")
            }
        }
        .padding(.horizontal, 8)
    }

    private func switchTo(_ m: CameraModel.Mode) {
        UISelectionFeedbackGenerator().selectionChanged()
        model.mode = m
        stage.selected = nil
        if m == .fit, model.taped == nil { model.tapeOut() }
        if m == .cutouts, cutouts.all.isEmpty, model.phase == .ready { cutting = true }
    }

    // MARK: no camera

    private var refused: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Cutaway needs the camera").font(Theme.numbers(32, relativeTo: .title))
            Text("It shows things in your room through it. What it sees stays on your iPhone.").foregroundStyle(.secondary)
            Button("Open Settings") { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } }
                .buttonStyle(TapeButtonStyle())
            Button("Try the example room instead") { model.useExample() }
                .buttonStyle(TapeButtonStyle(prominent: false))
                .accessibilityIdentifier("camera.example")
            Button("Close") { onClose(false) }.frame(maxWidth: .infinity, minHeight: 44)
        }
        .padding(24)
        .foregroundStyle(Theme.pen)
        .frame(maxHeight: .infinity)
    }
}

// MARK: pieces

/// The camera's own view, put on screen once there is one.
private struct LivePicture: UIViewRepresentable {
    @ObservedObject var model: CameraModel
    /// Changes when the camera opens, so this looks again.
    var shown: Bool

    func makeUIView(context: Context) -> UIView {
        let v = UIView()
        v.backgroundColor = .black
        v.clipsToBounds = true
        return v
    }

    func updateUIView(_ v: UIView, context: Context) {
        guard let c = model.camera?.view, c.superview !== v else { return }
        v.subviews.forEach { $0.removeFromSuperview() }
        c.frame = v.bounds
        c.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        v.addSubview(c)
    }
}

/// A white symbol on a small dark square, readable over any picture.
struct FinderIcon: View {
    var symbol: String
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 44, height: 44)
            .background(Theme.ink.opacity(0.62), ignoresSafeAreaEdges: [])
            .contentShape(Rectangle())
    }
}

struct FinderButton: View {
    static let red = Color(red: 0.84, green: 0.14, blue: 0.14)
    var symbol: String
    var label: String
    var action: () -> Void
    var body: some View {
        Button(action: action) { FinderIcon(symbol: symbol) }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
    }
}

/// The red button, ringed by sixty ticks: one for each second you can film, turning yellow as they go.
struct Shutter: View {
    var recording: Bool
    var busy: Bool
    /// How much of a minute has been filmed.
    var part: Double
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Canvas { c, size in
                    let mid = CGPoint(x: size.width / 2, y: size.height / 2), r = size.width / 2
                    for i in 0..<60 {
                        let a = Double(i) / 60 * 2 * .pi - .pi / 2, long = i % 5 == 0
                        let inner = r - (long ? 9 : 6)
                        var p = Path()
                        p.move(to: CGPoint(x: mid.x + cos(a) * inner, y: mid.y + sin(a) * inner))
                        p.addLine(to: CGPoint(x: mid.x + cos(a) * r, y: mid.y + sin(a) * r))
                        let lit = recording && Double(i) / 60 <= part
                        c.stroke(p, with: .color(lit ? Theme.tape : .white.opacity(recording ? 0.45 : 0.95)), lineWidth: long ? 2.6 : 1.6)
                    }
                }
                .frame(width: 84, height: 84)
                if busy {
                    ProgressView().tint(.white)
                } else {
                    RoundedRectangle(cornerRadius: recording ? 7 : 29, style: .continuous)
                        .fill(FinderButton.red)
                        .frame(width: recording ? 30 : 58, height: recording ? 30 : 58)
                }
            }
            .frame(width: 88, height: 88)
            .contentShape(Circle())
        }
        .buttonStyle(ShutterPress())
        .animation(.spring(response: 0.28, dampingFraction: 0.75), value: recording)
        .accessibilityLabel(recording ? "Stop filming" : "Film")
        .accessibilityIdentifier("camera.record")
    }

    private struct ShutterPress: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label.scaleEffect(configuration.isPressed ? 0.93 : 1).animation(.easeOut(duration: 0.12), value: configuration.isPressed)
        }
    }
}

/// One sticker in the tray, its name under it.
struct TrayItem<Picture: View>: View {
    var name: String
    var wide = false
    var on = false
    @ViewBuilder var picture: () -> Picture
    var action: () -> Void

    init(name: String, wide: Bool = false, on: Bool = false, @ViewBuilder picture: @escaping () -> Picture, action: @escaping () -> Void) {
        self.name = name; self.wide = wide; self.on = on; self.picture = picture; self.action = action
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                picture().frame(width: wide ? 104 : 74, height: 74)
                Text(name)
                    .font(Theme.heading(15, relativeTo: .caption))
                    .foregroundStyle(on ? Theme.ink : .white)
                    .lineLimit(1).fixedSize()
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(on ? Theme.tape : Theme.ink.opacity(0.62))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(StickerPress())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}

struct TrayMore: View {
    var name: String
    var symbol: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: symbol).font(.system(size: 24, weight: .semibold)).foregroundStyle(Theme.ink)
                    .frame(width: 58, height: 58).background(Theme.tape).padding(8)
                Text(name).font(Theme.heading(15, relativeTo: .caption)).foregroundStyle(.white).lineLimit(1).fixedSize()
                    .padding(.horizontal, 6).padding(.vertical, 2).background(Theme.ink.opacity(0.62))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(StickerPress())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityAddTraits(.isButton)
    }
}

/// Peels up a little under your thumb.
struct StickerPress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var still
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !still ? 1.08 : 1)
            .rotationEffect(.degrees(configuration.isPressed && !still ? -3 : 0))
            .opacity(configuration.isPressed && still ? 0.7 : 1)
            .animation(.spring(response: 0.22, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

/// What the chosen creature can do: its own actions, and whether it follows you.
struct ActionRow: View {
    @ObservedObject var stage: LiveStage
    var member: LiveStage.Member
    var compact = false

    private struct Act: Identifiable { var id: String; var title: String }

    private var acts: [Act] {
        guard let a = stage.actor(member.id) else { return [] }
        var list: [Act] = []
        if a.lib?.anims?["act"] != nil || a.lib?.trick != nil { list.append(Act(id: "act", title: a.lib?.act ?? "Trick")) } else { list.append(Act(id: "hop", title: "Hop")) }
        if a.has("wave") { list.append(Act(id: "wave", title: "Wave")) }
        if a.has("jump") { list.append(Act(id: "jump", title: "Jump")) }
        if a.has("eat"), !compact { list.append(Act(id: "eat", title: "Eat")) }
        if a.lib == nil || a.lib?.animated == false, a.lib?.trick != "spin" { list.append(Act(id: "spin", title: "Spin")) }
        return list
    }

    var body: some View {
        let mind = stage.actor(member.id)?.mind ?? .stay
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(acts) { a in
                    chip(a.title, on: false) { stage.perform(member.id, a.id) }.accessibilityIdentifier("act.\(a.id)")
                }
                chip("Follow me", on: mind == .follow) { stage.toggle(.follow, for: member.id) }.accessibilityIdentifier("act.follow")
                chip("Dance", on: mind == .dance) { stage.toggle(.dance, for: member.id) }.accessibilityIdentifier("act.dance")
            }
            .padding(.horizontal, 12)
        }
    }

    private func chip(_ t: String, on: Bool, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            Text(t).font(Theme.heading(19, relativeTo: .headline))
                .foregroundStyle(on ? Theme.ink : .white)
                .padding(.horizontal, 15).frame(minHeight: 44)
                .background(on ? Theme.tape : Theme.ink.opacity(0.72))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Everything about the thing you've picked: what it does, how big it is, and the way out.
struct ActorPanel: View {
    @ObservedObject var stage: LiveStage
    var member: LiveStage.Member
    var units: UnitSystem

    var body: some View {
        if let a = stage.actor(member.id) {
            VStack(spacing: 8) {
                ActionRow(stage: stage, member: member)
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(member.name).font(Theme.heading(19, relativeTo: .headline)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
                            Text(size(a)).font(Theme.heading(16, relativeTo: .subheadline)).monospacedDigit().foregroundStyle(Theme.tape)
                        }
                        Spacer(minLength: 6)
                        icon("rotate.right", "Turn it") { a.set(yaw: a.yaw + .pi / 4) }
                        icon("plus.square.on.square", "Another one") { stage.duplicate(member.id) }
                        icon("trash", "Take it away") { stage.remove(member.id) }.accessibilityIdentifier("actor.remove")
                        Button { stage.selected = nil } label: {
                            Text("Done").font(Theme.heading(19, relativeTo: .headline)).foregroundStyle(Theme.ink)
                                .padding(.horizontal, 14).frame(minHeight: 36).background(Theme.tape).frame(minHeight: 48)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("actor.done")
                    }
                    .padding(.leading, 12).padding(.trailing, 8)
                    TapeDial(value: Binding(get: { Double(a.size) }, set: { a.set(size: Float($0)); stage.objectWillChange.send() }),
                             range: range(a), marks: marks(a), units: units, pointsPerMetre: scale(a), name: "How big it is")
                        .frame(height: 64)
                }
                .background(Theme.ink.opacity(0.78))
            }
        }
    }

    /// "1.50 m tall", or long for things that swim.
    private func size(_ a: StageActor) -> String {
        let long = a.lib != nil && a.lib?.height == 0
        let m = Double(a.size)
        let text = units == .metric && m < 0.1 ? String(format: "%.1f cm", m * 100) : Fmt.length(m, units)
        return text + (long ? " long" : " tall")
    }

    private func range(_ a: StageActor) -> ClosedRange<Double> {
        let real = a.lib?.real ?? 1, usual = Double(StageModels.usualSize(member.model))
        return min(0.01, real)...max(3, usual * 2.5, real * 1.25)
    }

    private func marks(_ a: StageActor) -> [TapeDial.Mark] {
        var m = [TapeDial.Mark(value: Double(StageModels.usualSize(member.model)), label: a.lib?.real != nil ? "Room size" : "Usual size")]
        if let real = a.lib?.real { m.append(TapeDial.Mark(value: real, label: "Real size")) }
        return m
    }

    private func scale(_ a: StageActor) -> CGFloat { range(a).upperBound > 6 ? 180 : 320 }

    private func icon(_ symbol: String, _ label: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).foregroundStyle(.white).frame(width: 42, height: 48).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

extension LiveStage {
    /// Starts or stops one of the things it can keep doing.
    func toggle(_ m: Mind, for id: UUID) {
        guard let a = actor(id) else { return }
        let on = a.mind != m
        a.hold()
        if on { a.mind = m }
        objectWillChange.send()
    }
}

extension Library {
    /// The first things in the camera's tray: the ones people reach for.
    static let starters: [LibraryItem] = ["trex", "shiba", "mech-panda", "great-white", "spider", "raptor", "astro-panda", "crab", "cow", "bunny", "dolphin", "frog",
                                          "husky", "mech-flamingo", "goblin", "blobfish", "whale", "stag", "skull", "planet-giant", "sofa-three", "plant-monstera"].compactMap { item($0) }
}

/// A still from the start of a video.
struct ShotThumb: View {
    var shot: Shot
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Theme.pen.opacity(0.15)
            if let i = image { Image(uiImage: i).resizable().scaledToFill() }
        }
        .onAppear { ShotThumbs.shared.image(for: shot) { image = $0 } }
        .onChange(of: shot.id) { _, _ in ShotThumbs.shared.image(for: shot) { image = $0 } }
    }
}
