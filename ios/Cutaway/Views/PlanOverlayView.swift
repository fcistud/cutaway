import SwiftUI
import PhotosUI

/// The robot vacuum trick from blender-anything: lay a screenshot of a robot vacuum's map, or a photo of any floor
/// plan, under Cutaway's walls and line it up by hand. It's a second opinion on the walls' angles and proportions,
/// to check the measurement rather than replace it.
struct PlanOverlayView: View {
    var room: Room
    var units: UnitSystem
    @Environment(\.dismiss) var dismiss
    @State var pick: PhotosPickerItem?
    @State var picture: UIImage?
    @State var offset = CGSize.zero
    @State var dragStart: CGSize?
    @State var scale: CGFloat = 1
    @GestureState var pinch: CGFloat = 1
    @State var angle = Angle.zero
    @GestureState var twist = Angle.zero
    @State var opacity = 0.6

    /// Just the walls, doors and windows: furniture would hide the picture.
    private var bare: Room {
        var r = room
        r.items = []
        return r
    }

    private let line = Color(red: 0.86, green: 0.18, blue: 0.12)

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.desk.ignoresSafeArea()
                if let picture = picture {
                    Image(uiImage: picture)
                        .resizable()
                        .scaledToFit()
                        .opacity(opacity)
                        .scaleEffect(scale * pinch)
                        .rotationEffect(angle + twist)
                        .offset(offset)
                        .accessibilityLabel("Your floor plan picture")
                }
                // Before there's a picture, the explanation sits above the plan rather than over its top wall.
                VStack(spacing: 0) {
                    if picture == nil { intro }
                    PlanImage(room: bare, units: units, labels: true, scaleBar: true, padding: 44, names: false, area: false,
                              overlayInk: line)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture()
                    .onChanged { v in
                        let start = dragStart ?? offset
                        if dragStart == nil { dragStart = offset }
                        offset = CGSize(width: start.width + v.translation.width, height: start.height + v.translation.height)
                    }
                    .onEnded { _ in dragStart = nil }
            )
            .simultaneousGesture(
                MagnifyGesture()
                    .updating($pinch) { value, state, _ in state = value.magnification }
                    .onEnded { scale = min(20, max(0.05, scale * $0.magnification)) }
            )
            .simultaneousGesture(
                RotateGesture()
                    .updating($twist) { value, state, _ in state = value.rotation }
                    .onEnded { angle += $0.rotation }
            )
            .safeAreaInset(edge: .bottom, spacing: 0) { controls }
            .navigationTitle("Check against a plan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .onChange(of: pick) { _, item in
                Task { await load(item) }
            }
        }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("A second opinion on the shape").font(Theme.heading(22, relativeTo: .headline))
            Text("Robot vacuums map your home as they clean. Take a screenshot of the map in the vacuum's app, or a photo of any floor plan, and lay it under Cutaway's walls. Where the two disagree, measure with a tape.")
                .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Text("A vacuum's map shows where it could drive, so furniture against a wall can look like wall. It knows nothing about heights.")
                .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Theme.pen)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sheetBorder()
        .padding([.horizontal, .top], 16)
    }

    private var controls: some View {
        VStack(spacing: 10) {
            if picture != nil {
                Text("Pinch to size the picture, twist to turn it and drag to move it, until its walls sit on the red lines.")
                    .font(.footnote).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Text("Picture").font(.subheadline)
                    Slider(value: $opacity, in: 0.15...1)
                        .accessibilityLabel("How strongly the picture shows")
                }
            }
            PhotosPicker(selection: $pick, matching: .images) {
                Text(picture == nil ? "Choose a picture" : "Choose another picture")
            }
            .buttonStyle(TapeButtonStyle(prominent: picture == nil))
            .accessibilityIdentifier("overlay.pick")
        }
        .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 8)
        .background(Theme.desk.opacity(0.97))
        .overlay(alignment: .top) { Rectangle().fill(Theme.rule).frame(height: 1) }
    }

    @MainActor
    private func load(_ item: PhotosPickerItem?) async {
        guard let item = item, let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else { return }
        picture = image
        offset = .zero
        scale = 1
        angle = .zero
    }
}
