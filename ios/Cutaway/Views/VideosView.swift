import SwiftUI

/// Everything you've filmed.
struct VideosView: View {
    @EnvironmentObject var store: RoomStore
    var openCamera: (CameraStart) -> Void
    @State private var open: Opened?
    @State private var share: SharePayload?
    @State private var renaming: Shot?
    @State private var newName = ""
    @State private var deleting: Shot?

    struct Opened: Identifiable { let model: ShotEditorModel; var edit = false; var id: ObjectIdentifier { ObjectIdentifier(model) } }

    var body: some View {
        NavigationStack {
            Group { if store.shots.isEmpty { empty } else { grid } }
                .background(Theme.desk)
                .navigationTitle("Videos")
                .navigationBarTitleDisplayMode(.inline)
        }
        .fullScreenCover(item: $open) { o in
            StudioView(model: o.model, startEditing: o.edit) { _ in open = nil; store.reloadShots() }.environmentObject(store)
        }
        .sheet(item: $share) { ActivityView(items: $0.items).ignoresSafeArea() }
        .alert("Rename video", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $newName)
            Button("Save") { if let s = renaming { store.rename(s, to: newName) }; renaming = nil }
            Button("Cancel", role: .cancel) { renaming = nil }
        }
        .confirmationDialog("Delete this video?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            Button("Delete video", role: .destructive) { if let s = deleting { store.delete(s) }; deleting = nil }
        } message: { Text("It's only stored on this iPhone, so it can't be brought back. Copies you saved to Photos stay there.") }
        .onAppear {
            store.reloadShots()
            if let edit = ScreenshotMode.openVideo, open == nil, let s = store.shots.first {
                ScreenshotMode.openVideo = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { play(s, edit: edit) }
            }
        }
    }

    private var grid: some View {
        ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 14) {
                ForEach(store.shots) { s in
                    Button { play(s) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Color.clear.aspectRatio(9 / 16, contentMode: .fit)
                                .overlay { ShotThumb(shot: s) }
                                .clipped()
                                .overlay(alignment: .bottomTrailing) {
                                    Text("\(Int(s.duration.rounded())) s").font(Theme.numbers(15)).foregroundStyle(Theme.ink)
                                        .padding(.horizontal, 6).padding(.vertical, 1).background(Theme.tape)
                                }
                                .overlay(Rectangle().strokeBorder(Theme.pen, lineWidth: 1.5))
                            Text(s.name).font(.footnote.weight(.semibold)).foregroundStyle(Theme.pen).lineLimit(1)
                        }
                    }
                    .buttonStyle(SheetPressStyle())
                    .contextMenu {
                        Button { play(s, edit: true) } label: { Label("Change what's in it", systemImage: "wand.and.stars") }
                        Button { newName = s.name; renaming = s } label: { Label("Rename", systemImage: "pencil") }
                        Button { if let z = try? Exporters.zip(folder: s.folder, name: s.name) { share = SharePayload(items: [z]) } } label: { Label("Share for Blender", systemImage: "cube") }
                        Button(role: .destructive) { deleting = s } label: { Label("Delete", systemImage: "trash") }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(s.name), \(Int(s.duration.rounded())) seconds")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityIdentifier("video.\(s.id)")
                }
            }
            .padding(16)
        }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer()
            StickerPile(models: ["mech-panda", "trex", "shiba"]).frame(height: 190)
            Text("Nothing filmed yet").font(Theme.numbers(32, relativeTo: .title)).foregroundStyle(Theme.pen).padding(.top, 14)
            Text("Open the camera, put something in your room and press the red button. It's saved here.")
                .foregroundStyle(.secondary).padding(.top, 4).fixedSize(horizontal: false, vertical: true)
            Button("Open the camera") { openCamera(.open) }.buttonStyle(TapeButtonStyle()).padding(.top, 20)
            Button("Try it on an example clip") {
                if let f = ExampleShot.prepare(store), let m = ShotEditorModel(folder: f) { open = Opened(model: m, edit: true) }
            }
            .font(.headline).foregroundStyle(Theme.pen).frame(maxWidth: .infinity, minHeight: 50)
            .accessibilityIdentifier("videos.example")
            Spacer()
        }
        .padding(.horizontal, 24)
    }

    private func play(_ s: Shot, edit: Bool = false) {
        guard let m = ShotEditorModel(folder: s.folder) else { return }
        open = Opened(model: m, edit: edit)
    }
}
