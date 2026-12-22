import PhotosUI
import SwiftUI

/// Cut someone out of a photo and make them any size: cardboard, or a balloon. Everything happens on the phone.
struct CutoutSheet: View {
    /// What the button at the end does: "Put it in my room" unless said otherwise.
    var button = "Put it in my room"
    var onDone: (Cutout) -> Void
    /// Taking a photo needs the camera to itself: true as that starts, false once it's over.
    var onCamera: (Bool) -> Void = { _ in }
    @Environment(\.dismiss) private var dismiss
    @AppStorage("units") private var unitsRaw = UnitSystem.localDefault.rawValue
    @State private var picked: PhotosPickerItem?
    @State private var camera = false
    @State private var working = false
    @State private var made: Cutout?
    @State private var problem: String?
    @State private var kept = false

    private var units: UnitSystem { UnitSystem(rawValue: unitsRaw) ?? .metric }

    var body: some View {
        NavigationStack {
            Group {
                if let c = made { finish(c) } else { choose }
            }
            .background(Theme.desk)
            .navigationTitle(made == nil ? "Cut something out" : "How big?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .onChange(of: picked) { _, item in if let i = item { load(i) } }
        .onChange(of: camera) { _, on in onCamera(on) }
        .fullScreenCover(isPresented: $camera) { PhotoCamera { image in camera = false; if let i = image { cut(i) } }.ignoresSafeArea() }
        .onDisappear { if let c = made, !kept { Cutouts.shared.delete(c) } }
        .onAppear { if let c = ScreenshotMode.exampleCutout { made = c; kept = true } }
        .interactiveDismissDisabled(working)
    }

    private var choose: some View {
        VStack(alignment: .leading, spacing: 0) {
            CutoutExample().frame(maxWidth: .infinity).frame(height: 270).padding(.top, 8)
            Text("Your cat, but four metres tall").font(Theme.numbers(32, relativeTo: .title)).foregroundStyle(Theme.pen).padding(.top, 14)
                .fixedSize(horizontal: false, vertical: true)
            Text("Pick a photo of a pet, a person or a thing. Cutaway cuts it out, here on your iPhone, and you choose the size.")
                .foregroundStyle(.secondary).padding(.top, 4).fixedSize(horizontal: false, vertical: true)
            if let p = problem { Text(p).font(.subheadline.weight(.semibold)).foregroundStyle(FinderButton.red).padding(.top, 10) }
            Spacer(minLength: 16)
            PhotosPicker(selection: $picked, matching: .images, preferredItemEncoding: .compatible) {
                if working { ProgressView().tint(Theme.ink) } else { Text("Choose a photo") }
            }
            .buttonStyle(TapeButtonStyle())
            .disabled(working)
            .accessibilityIdentifier("cutout.choose")
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button("Take one now") { camera = true }.font(.headline).foregroundStyle(Theme.pen).frame(maxWidth: .infinity, minHeight: 48).disabled(working)
            }
        }
        .padding(.horizontal, 20).padding(.bottom, 12)
    }

    private func finish(_ c: Cutout) -> some View {
        VStack(spacing: 0) {
            SpinView(model: c.model, size: c.height).frame(maxWidth: .infinity, maxHeight: .infinity)
            VStack(spacing: 14) {
                Picker("Made of", selection: Binding(get: { c.style }, set: { s in update { $0.style = s } })) {
                    ForEach(Cutout.Style.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                HStack(alignment: .firstTextBaseline) {
                    Text("Height").font(Theme.heading(20, relativeTo: .headline))
                    Spacer()
                    Text(Fmt.length(Double(c.height), units)).font(Theme.numbers(26)).monospacedDigit()
                }
                .foregroundStyle(Theme.pen)
                TapeDial(value: Binding(get: { Double(c.height) }, set: { h in update { $0.height = Float(h) } }), range: 0.1...5,
                         marks: [.init(value: 0.3, label: "A cat"), .init(value: 1.7, label: "A person"), .init(value: 2.4, label: "The ceiling"), .init(value: 4, label: "A T. rex")],
                         units: units, pointsPerMetre: 260, name: "Height")
                    .frame(height: 64).overlay(Rectangle().strokeBorder(Theme.ink, lineWidth: 1.5))
                Button(button) { kept = true; onDone(c); dismiss() }.buttonStyle(TapeButtonStyle()).accessibilityIdentifier("cutout.done")
            }
            .padding(16)
            .background(Theme.paper)
            .overlay(alignment: .top) { Rectangle().fill(Theme.pen).frame(height: 1.5) }
        }
    }

    private func update(_ edit: (inout Cutout) -> Void) {
        guard var c = made else { return }
        edit(&c)
        made = c
        Cutouts.shared.update(c)
    }

    private func load(_ item: PhotosPickerItem) {
        working = true
        problem = nil
        Task {
            if let data = try? await item.loadTransferable(type: Data.self), let image = Sticker.open(data, longest: 1600) { cut(image) } else {
                working = false
                problem = "That picture couldn't be opened. Try another one."
            }
            picked = nil
        }
    }

    private func cut(_ image: UIImage) {
        working = true
        problem = nil
        Task {
            do {
                let lifted = try await CutoutMaker.lift(image)
                if let c = Cutouts.shared.add(lifted) { withAnimation { made = c }; UINotificationFeedbackGenerator().notificationOccurred(.success) }
                else { problem = "That one came out empty. Try another picture." }
            } catch { problem = error.localizedDescription }
            working = false
        }
    }
}

/// What a cutout looks like, before you've made one: a dog, small and then not.
private struct CutoutExample: View {
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .bottom) {
                Rectangle().fill(Theme.stage)
                Rectangle().fill(Theme.pen.opacity(0.16)).frame(height: 1).offset(y: -g.size.height * 0.24)
                Image(systemName: "sofa.fill").resizable().scaledToFit().foregroundStyle(Theme.pen.opacity(0.32)).frame(width: 120)
                    .offset(x: -g.size.width * 0.24, y: -g.size.height * 0.1)
                StickerView(model: "shiba").frame(height: g.size.height * 0.96).offset(x: g.size.width * 0.14)
                StickerView(model: "shiba").frame(height: g.size.height * 0.2).offset(x: -g.size.width * 0.34, y: 0)
            }
        }
        .sheetBorder()
        .accessibilityHidden(true)
    }
}

/// The system camera, for one photo.
struct PhotoCamera: UIViewControllerRepresentable {
    var onDone: (UIImage?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let c = UIImagePickerController()
        c.sourceType = .camera
        c.delegate = context.coordinator
        return c
    }

    func updateUIViewController(_ c: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(onDone) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let done: (UIImage?) -> Void
        init(_ d: @escaping (UIImage?) -> Void) { done = d }
        func imagePickerController(_ p: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) { done(info[.originalImage] as? UIImage) }
        func imagePickerControllerDidCancel(_ p: UIImagePickerController) { done(nil) }
    }
}
