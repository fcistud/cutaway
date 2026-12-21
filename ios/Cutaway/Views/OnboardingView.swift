import SwiftUI
import RoomPlan

/// Three short pages, shown once. Camera permission is asked for later, when you first scan.
struct OnboardingView: View {
    var onDone: () -> Void
    @State var page = 0
    let sample = Room.sample
    let hasLiDAR = RoomCaptureSession.isSupported

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .bottom) {
                Theme.tape.ignoresSafeArea(edges: .top)
                TapeTicks().frame(height: 12)
            }
            .frame(height: 16)
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.ink).frame(height: 2) }

            TabView(selection: $page) {
                VStack(alignment: .leading, spacing: 16) {
                    Room3DView(room: sample, interactive: false, autoSpin: true)
                        .frame(maxWidth: .infinity, minHeight: 300)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                    Text("Measure a room by walking around it.").font(Theme.numbers(36, relativeTo: .largeTitle))
                    Text(hasLiDAR ? "Your iPhone has LiDAR, so walls, doors, windows and furniture appear as you walk."
                                  : "Tap each corner of the floor and Cutaway draws the walls, measuring as you go. Then aim at the ceiling, doors and windows.")
                        .foregroundStyle(.secondary)
                }
                .padding(24).tag(0)

                VStack(alignment: .leading, spacing: 18) {
                    Text("Then do something with it.").font(Theme.numbers(36, relativeTo: .largeTitle))
                    feature("square.grid.3x3", "A floor plan with every wall length", "Save it as an image, PDF or SVG.")
                    feature("sofa", "Will it fit?", "Try a sofa or a bed at its real size before you buy.")
                    feature("paintbrush.pointed", "Paint and flooring", "How much to buy, worked out from your walls.")
                    feature("link", "Send it in 3D", "A link anyone can open, on any phone.")
                    feature("cube.transparent", "Blender at real size", "And camera tracking for your own videos.")
                    Spacer()
                }
                .padding(24).tag(1)

                VStack(alignment: .leading, spacing: 18) {
                    Text("Free means free.").font(Theme.numbers(36, relativeTo: .largeTitle))
                    ForEach(["No ads", "No subscriptions", "No pro version", "No account", "Your rooms stay on this iPhone"], id: \.self) { line in
                        Label(line, systemImage: "checkmark").font(.title3.weight(.semibold))
                    }
                    Spacer()
                    Button("Start measuring", action: onDone).buttonStyle(TapeButtonStyle())
                }
                .padding(24).tag(2)
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .always))

            if page < 2 {
                HStack {
                    Button("Skip", action: onDone)
                    Spacer()
                    Button("Next") { withAnimation { page += 1 } }.buttonStyle(.borderedProminent).tint(Theme.ink)
                }
                .padding(.horizontal, 24).padding(.bottom, 12)
            }
        }
        .background(Color(.systemBackground))
    }

    private func feature(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol).font(.title2).frame(width: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }
}
