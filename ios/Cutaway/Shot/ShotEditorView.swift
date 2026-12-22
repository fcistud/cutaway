import AVFoundation
import SceneKit
import StoreKit
import SwiftUI
import UIKit

/// The video with the stage drawn over it, matched frame by frame, framed exactly as the finished clip will be.
struct ShotStageView: UIViewRepresentable {
    @ObservedObject var model: ShotEditorModel
    var editing: Bool

    func makeUIView(context: Context) -> Stage { Stage(model: model) }
    func updateUIView(_ v: Stage, context: Context) { v.editing = editing }

    final class Stage: UIView, UIGestureRecognizerDelegate {
        let model: ShotEditorModel
        var editing = false
        private let scn = SCNView(frame: .zero, options: [SCNView.Option.preferredRenderingAPI.rawValue: SCNRenderingAPI.metal.rawValue])

        init(model: ShotEditorModel) {
            self.model = model
            super.init(frame: .zero)
            backgroundColor = .black
            clipsToBounds = true
            scn.backgroundColor = .black
            scn.scene = model.shot.scene
            scn.pointOfView = model.shot.camera
            scn.antialiasingMode = .multisampling4X
            scn.rendersContinuously = true
            scn.isPlaying = false
            scn.autoenablesDefaultLighting = false
            ScreenshotMode.ease(scn)
            addSubview(scn)
            model.scnView = scn
            let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
            let pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))
            pan.maximumNumberOfTouches = 1
            let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinched(_:)))
            let rotate = UIRotationGestureRecognizer(target: self, action: #selector(rotated(_:)))
            for g in [tap, pan, pinch, rotate] as [UIGestureRecognizer] { g.delegate = self; scn.addGestureRecognizer(g) }
        }

        required init?(coder: NSCoder) { fatalError() }

        override func layoutSubviews() {
            super.layoutSubviews()
            let v = model.crop.size
            guard v.width > 0, bounds.width > 0, bounds.height > 0 else { return }
            let k = min(bounds.width / v.width, bounds.height / v.height)
            // from the top edge down, where the camera's picture was, so nothing moves when you stop filming
            let r = CGRect(x: (bounds.width - v.width * k) / 2, y: min(v.height > v.width ? 0 : .greatestFiniteMagnitude, (bounds.height - v.height * k) / 2), width: v.width * k, height: v.height * k)
            scn.frame = r
            model.viewSize = r.size
            model.wake()
        }

        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            (g is UIPinchGestureRecognizer && other is UIRotationGestureRecognizer) || (g is UIRotationGestureRecognizer && other is UIPinchGestureRecognizer)
        }

        @objc private func tapped(_ g: UITapGestureRecognizer) { model.tap(g.location(in: scn), in: scn, editing: editing) }

        @objc private func panned(_ g: UIPanGestureRecognizer) {
            guard editing else { return }
            let p = g.location(in: scn)
            switch g.state {
            case .began: model.dragBegan(p, in: scn)
            case .changed: model.dragMoved(p)
            default: model.dragEnded()
            }
        }

        @objc private func pinched(_ g: UIPinchGestureRecognizer) { if editing, g.state == .changed { model.pinch(g.scale); g.scale = 1 } }
        @objc private func rotated(_ g: UIRotationGestureRecognizer) { if editing, g.state == .changed { model.rotate(g.rotation); g.rotation = 0 } }
    }
}

/// Your video, playing: share it, save it, or change what's in it.
struct StudioView: View {
    enum End { case kept, deleted }
    enum Tool: String, CaseIterable, Identifiable {
        case things, weather, sound
        var id: String { rawValue }
        var title: String { self == .things ? "Things" : (self == .weather ? "Weather" : "Sound") }
    }

    @StateObject private var model: ShotEditorModel
    /// Just filmed: closing it goes back to the camera.
    var fresh: Bool
    var onEnd: (End) -> Void
    @EnvironmentObject private var store: RoomStore
    @AppStorage("watermark") private var watermark = true
    @AppStorage("units") private var unitsRaw = UnitSystem.localDefault.rawValue
    @State private var editing = false
    @State private var tool = Tool.things
    @State private var adding = false
    @State private var wantsShare = false
    @State private var wantsSave = false
    @State private var share: SharePayload?
    @State private var notice: String?
    @State private var deleting = false
    @Environment(\.requestReview) private var requestReview
    @Environment(\.scenePhase) private var phase

    init(model: ShotEditorModel, fresh: Bool = false, startEditing: Bool = false, onEnd: @escaping (End) -> Void) {
        _model = StateObject(wrappedValue: model)
        _editing = State(initialValue: startEditing)
        self.fresh = fresh
        self.onEnd = onEnd
    }

    private var units: UnitSystem { UnitSystem(rawValue: unitsRaw) ?? .metric }

    var body: some View {
        GeometryReader { g in studio(top: g.safeAreaInsets.top) }
        .background(Color.black.ignoresSafeArea())
        .statusBarHidden(true)
        .preferredColorScheme(.dark)
        .sheet(isPresented: $adding) { LibrarySheet(funFirst: true) { model.add($0.id) }.tint(Theme.accent) }
        .sheet(item: $share) { p in ActivityView(items: p.items) { shared() }.ignoresSafeArea() }
        .alert(notice ?? "", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) { Button("OK", role: .cancel) {} }
        .confirmationDialog("Delete this video?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Delete video", role: .destructive, action: delete)
        } message: { Text("It can't be brought back. Copies you saved to Photos stay there.") }
        .onAppear(perform: begin)
        .onDisappear { model.close(); store.reloadShots(); StayAwake.set(false, for: "video") }
        .onChange(of: model.render) { _, now in
            StayAwake.set(now == .working, for: "video")
            finish(now)
        }
        .onChange(of: phase) { _, now in if now == .active { model.back(endCard: watermark) } else if now == .background { model.leave() } }
        .onChange(of: watermark) { _, _ in model.unmake() }
    }

    private func studio(top: CGFloat) -> some View {
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                ShotStageView(model: model, editing: editing)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Your video" + (model.take.things.isEmpty ? "" : ", with " + model.take.things.map { StageModels.name($0.model) }.joined(separator: ", ")))
                    .accessibilityIdentifier("studio.picture")
                HStack {
                    FinderButton(symbol: fresh ? "chevron.left" : "xmark", label: fresh ? "Back to the camera" : "Close", action: leave).accessibilityIdentifier("studio.close")
                    Spacer()
                    Button { withAnimation(.easeInOut(duration: 0.2)) { editing.toggle(); model.selected = nil }; if !editing { model.play(); prepare() } } label: {
                        Text(editing ? "Done" : "Edit").font(Theme.heading(20, relativeTo: .headline))
                            .foregroundStyle(editing ? Theme.ink : .white)
                            .padding(.horizontal, 16).frame(minHeight: 44)
                            .background(editing ? Theme.tape : Theme.ink.opacity(0.62))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("studio.edit")
                }
                .padding(.horizontal, 12).padding(.top, max(12, top + 2))
                if model.take.things.isEmpty && model.take.effects.isEmpty {
                    VStack {
                        Spacer()
                        Button { editing = true; adding = true } label: { TapeLabel(text: "Put something in it", size: 24) }
                            .accessibilityIdentifier("studio.addFirst")
                        Spacer()
                    }
                }
                if working {
                    VStack(spacing: 10) {
                        Spacer()
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Making your video").font(Theme.heading(20, relativeTo: .headline)).foregroundStyle(Theme.ink)
                            TapeProgress(part: model.progress).frame(height: 18)
                        }
                        .padding(14).frame(maxWidth: 280).background(Color.white)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Making your video, \(Int(model.progress * 100)) percent")
                        Spacer()
                    }
                }
            }
            .frame(maxHeight: .infinity)
            if editing { editor } else { actions }
        }
        .ignoresSafeArea(edges: .top)
    }

    // MARK: after filming

    private var actions: some View {
        VStack(spacing: 10) {
            Button { wantsShare = true; prepare(); finish(model.render) } label: { Label("Share", systemImage: "square.and.arrow.up") }
                .buttonStyle(TapeButtonStyle(height: 56))
                .disabled(model.take == Take() )
                .accessibilityIdentifier("studio.share")
            HStack(spacing: 0) {
                small(model.saved ? "Saved" : "Save to Photos", model.saved ? "checkmark" : "square.and.arrow.down") { wantsSave = true; prepare(); finish(model.render) }
                    .disabled(model.saved)
                    .accessibilityIdentifier("studio.save")
                small("Delete", "trash") { model.pause(); deleting = true }.accessibilityIdentifier("studio.delete")
            }
        }
        .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 4)
        .background(Theme.ink)
    }

    private func small(_ t: String, _ symbol: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            Label(t, systemImage: symbol).font(.subheadline.weight(.semibold)).foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 46).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var working: Bool { (wantsShare || wantsSave) && model.render == .working }

    // MARK: changing it

    private var editor: some View {
        VStack(spacing: 0) {
            Scrubber(model: model, clock: model.clock)
            Picker("Tool", selection: $tool) { ForEach(Tool.allCases) { Text($0.title).tag($0) } }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16).padding(.vertical, 10)
            Group {
                switch tool {
                case .things: things
                case .weather: weather
                case .sound: sound
                }
            }
            .frame(height: 178, alignment: .top)
        }
        .background(Theme.ink)
    }

    private var things: some View {
        VStack(alignment: .leading, spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 6) {
                    TrayMore(name: "Add", symbol: "plus") { adding = true }.accessibilityIdentifier("studio.add")
                    ForEach(model.take.things) { t in
                        let on = t.id == model.selected
                        TrayItem(name: StageModels.name(t.model), on: on) { StickerView(model: t.model) } action: { model.selected = on ? nil : t.id }
                    }
                }
                .padding(.horizontal, 12)
            }
            if let t = model.selectedThing { doing(t) } else {
                Text(model.take.things.isEmpty ? "Whatever you add stands on your floor and moves with the camera." : "Pick something to change what it does, or drag it to move it.")
                    .font(.footnote).foregroundStyle(.white.opacity(0.7)).padding(.horizontal, 16).padding(.top, 4)
            }
        }
    }

    private func doing(_ t: ShotThing) -> some View {
        let lib = Library.item(t.model)
        var list: [(String, String)] = []
        if t.filmed != nil || t.before != nil { list.append(("filmed", "As filmed")) }
        list.append(("stand", "Stay"))
        if lib?.anims?["walk"] != nil || lib?.animated != true { list.append(("walk", "Walk")) }
        if lib?.anims?["run"] != nil { list.append(("run", "Run")) }
        list.append(("act", lib?.act ?? "Hop"))
        if lib?.anims?["jump"] != nil { list.append(("jump", "Jump")) }
        if lib?.anims?["wave"] != nil { list.append(("wave", "Wave")) }
        if lib?.animated != true { list.append(("dance", "Dance")); list.append(("spin", "Spin")) }
        let now = t.filmed != nil ? "filmed" : t.action
        return HStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(list, id: \.0) { a in
                        let on = a.0 == now
                        Button { model.setAction(a.0) } label: {
                            Text(a.1).font(Theme.heading(18, relativeTo: .subheadline)).foregroundStyle(on ? Theme.ink : .white)
                                .padding(.horizontal, 13).frame(minHeight: 44).background(on ? Theme.tape : Color.white.opacity(0.14))
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .padding(.leading, 12)
            }
            Button { model.change(t.id) { $0.turn(by: .pi / 4, at: model.time) } } label: { Image(systemName: "rotate.right").frame(width: 46, height: 44) }.accessibilityLabel("Turn it")
            Button { model.remove(t.id) } label: { Image(systemName: "trash").frame(width: 46, height: 44) }.accessibilityLabel("Take it out")
        }
        .font(.system(size: 17, weight: .semibold))
        .foregroundStyle(.white)
    }

    private var weather: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
            ForEach(StageEffect.allCases) { e in
                let on = model.take.effects.contains(e)
                Button { if on { model.take.effects.removeAll { $0 == e } } else { model.take.effects.append(e) } } label: {
                    VStack(spacing: 4) {
                        Image(systemName: e.symbol).font(.system(size: 20, weight: .semibold))
                        Text(e.title).font(Theme.heading(16, relativeTo: .subheadline))
                    }
                    .foregroundStyle(on ? Theme.ink : .white)
                    .frame(maxWidth: .infinity, minHeight: 66)
                    .background(on ? Theme.tape : Color.white.opacity(0.12))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.horizontal, 16)
    }

    private var sound: some View {
        VStack(spacing: 0) {
            Toggle("Roars, footsteps and music", isOn: $model.take.soundOn).frame(minHeight: 48)
            if model.hasVoice { Toggle("What the microphone heard", isOn: $model.take.voiceOn).frame(minHeight: 48) }
            Toggle("\"Made with Cutaway\" at the end", isOn: $watermark).frame(minHeight: 48)
        }
        .tint(Theme.tapeDeep)
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
    }

    // MARK: doing it

    private func begin() {
        if !ScreenshotMode.on { try? AVAudioSession.sharedInstance().setCategory(.playback, options: [.mixWithOthers]); try? AVAudioSession.sharedInstance().setActive(true) }
        if ScreenshotMode.on {
            model.seek(ScreenshotMode.stillTime(in: model.data.duration))
            if editing { model.selected = model.take.things.first?.id }
            return
        }
        model.mixSoon()
        model.play()
        if !editing { DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { prepare() } }
    }

    /// Makes the finished video ahead of time, so sharing doesn't wait.
    private func prepare() {
        guard model.take != Take(), !editing || wantsShare || wantsSave else { return }
        model.save()
        model.make(endCard: watermark)
    }

    private func finish(_ r: ShotEditorModel.Render) {
        switch r {
        case .ready(let url):
            if wantsShare { wantsShare = false; model.pause(); share = SharePayload(items: [url]) }
            if wantsSave {
                wantsSave = false
                Task {
                    if await model.saveToPhotos(url) { UINotificationFeedbackGenerator().notificationOccurred(.success); ReviewAsk.good(requestReview) }
                    else { notice = "To save it, allow Cutaway to add to your photos in Settings." }
                }
            }
        case .failed(let why):
            if wantsShare || wantsSave { notice = "The video didn't finish. " + why }
            wantsShare = false; wantsSave = false
        default: break
        }
    }

    private func shared() { ReviewAsk.good(requestReview) }
    private func leave() { close(); onEnd(.kept) }

    private func close() {
        model.close()
        // sounds keep to the silent switch again; the camera asks for the microphone itself, if it's on
        StageSound.session(microphone: false)
    }

    private func delete() {
        close()
        if let s = store.shots.first(where: { $0.folder.lastPathComponent == model.folder.lastPathComponent }) { store.delete(s) }
        else { try? FileManager.default.removeItem(at: model.folder) }
        onEnd(.deleted)
    }
}

/// A tape pulled out as something gets done.
struct TapeProgress: View {
    var part: Double
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Rectangle().fill(Theme.ink.opacity(0.12))
                Rectangle().fill(Theme.tape).overlay { TapeTicks(color: Theme.ink) }.clipped()
                    .frame(width: max(0, min(1, part)) * g.size.width)
            }
        }
    }
}

/// Play, and a tape of seconds to pull through.
private struct Scrubber: View {
    let model: ShotEditorModel
    @ObservedObject var clock: ShotEditorModel.Clock

    var body: some View {
        HStack(spacing: 10) {
            Button { model.togglePlay() } label: {
                Image(systemName: model.playing ? "pause.fill" : "play.fill").font(.title3).foregroundStyle(.white).frame(width: 46, height: 46)
            }
            .accessibilityLabel(model.playing ? "Pause" : "Play")
            GeometryReader { g in
                let k = CGFloat(clock.time / max(0.1, model.data.duration))
                ZStack(alignment: .leading) {
                    Rectangle().fill(Theme.tape).overlay { TapeTicks(color: Theme.ink) }.clipped()
                    Rectangle().fill(FinderButton.red).frame(width: 3).padding(.vertical, -4).offset(x: k * (g.size.width - 3))
                }
                .contentShape(Rectangle().inset(by: -10))
                .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                    if model.playing { model.pause() }
                    model.seek(Double(max(0, min(1, v.location.x / g.size.width))) * model.data.duration)
                })
            }
            .frame(height: 24)
            Text(String(format: "%.1f s", clock.time)).font(Theme.numbers(17)).monospacedDigit().foregroundStyle(.white).frame(width: 50, alignment: .trailing)
        }
        .padding(.leading, 6).padding(.trailing, 14).padding(.top, 6)
        .accessibilityElement(children: .contain)
        .accessibilityAdjustableAction { d in model.pause(); model.seek(clock.time + (d == .increment ? 0.5 : -0.5)) }
    }
}

/// Asks for a rating now and then, only after something has gone well.
enum ReviewAsk {
    @MainActor static func good(_ ask: RequestReviewAction) {
        let d = UserDefaults.standard, now = Date().timeIntervalSince1970
        let count = d.integer(forKey: "goodMoments") + 1
        d.set(count, forKey: "goodMoments")
        guard count >= AppConfig.reviewAfterActions, now - d.double(forKey: "lastReviewAsk") > 120 * 86400 else { return }
        d.set(now, forKey: "lastReviewAsk")
        ask()
    }
}

/// A photo from the camera: share it or keep it.
struct PhotoReview: View {
    var image: UIImage
    @Environment(\.dismiss) private var dismiss
    @Environment(\.requestReview) private var requestReview
    @State private var share: SharePayload?
    @State private var saved = false
    @State private var notice: String?

    var body: some View {
        VStack(spacing: 14) {
            Image(uiImage: image).resizable().scaledToFit()
                .padding(10).background(Color.white)
                .rotationEffect(.degrees(-1.2))
                .shadow(color: .black.opacity(0.25), radius: 6, y: 3)
                .padding(.horizontal, 24).padding(.top, 24)
                .accessibilityLabel("Your photo")
            Button { share = SharePayload(items: [image]) } label: { Label("Share", systemImage: "square.and.arrow.up") }
                .buttonStyle(TapeButtonStyle()).accessibilityIdentifier("photo.share")
            HStack {
                Button(saved ? "Saved" : "Save to Photos") {
                    PhotoSaver.save(image) { ok in
                        saved = ok
                        if !ok { notice = "To save it, allow Cutaway to add to your photos in Settings." }
                    }
                }
                .disabled(saved)
                Spacer()
                Button("Done") { dismiss() }.accessibilityIdentifier("photo.done")
            }
            .font(.headline).frame(minHeight: 44)
        }
        .padding(.horizontal, 20).padding(.bottom, 12)
        .presentationBackground(Theme.desk)
        .sheet(item: $share) { p in ActivityView(items: p.items) { ReviewAsk.good(requestReview) }.ignoresSafeArea() }
        .alert(notice ?? "", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) { Button("OK", role: .cancel) {} }
        .presentationDetents([.large])
    }
}
