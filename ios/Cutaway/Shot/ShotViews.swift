import SwiftUI
import AVKit

/// Film a shot: hold record, move slowly, and get the camera path for Blender.
struct ShotRecordView: View {
    @EnvironmentObject var store: RoomStore
    @StateObject var recorder = ShotRecorder()
    @AppStorage("units") var unitsRaw = UnitSystem.localDefault.rawValue
    @State var share: SharePayload?
    var onClose: () -> Void

    /// Explicit, so the recorder is made once by @StateObject rather than on every redraw.
    init(onClose: @escaping () -> Void) {
        self.onClose = onClose
    }

    var body: some View {
        ZStack {
            ShotARView(recorder: recorder).ignoresSafeArea()
            VStack(spacing: 12) {
                HStack {
                    Button("Close") { recorder.pause(); onClose() }.buttonStyle(.bordered).tint(.white)
                    Spacer()
                    if recorder.recording {
                        Text("\(clock(recorder.seconds)) of \(clock(recorder.maxSeconds))")
                            .font(Theme.numbers(24)).monospacedDigit()
                            .padding(.horizontal, 12).padding(.vertical, 4)
                            .background(Color.red).foregroundStyle(.white).clipShape(Capsule())
                    }
                }
                Spacer()
                VStack(alignment: .leading, spacing: 10) {
                    if let shot = recorder.finished {
                        Text("Shot saved: \(Int(shot.duration.rounded())) seconds.").font(.headline)
                        Text("Share it to your computer, unzip it, and run the .py file in Blender. The video goes behind the camera, and a test cube sits on your floor.")
                            .font(.subheadline).foregroundStyle(.secondary)
                        Button("Share for Blender") { shareZip(shot) }.buttonStyle(TapeButtonStyle())
                        Button("Film another") { recorder.finished = nil }.frame(maxWidth: .infinity)
                    } else {
                        Text(recorder.recording ? "Move slowly and keep the floor in view." :
                                (recorder.floorFound ? "Floor found. Frame your shot, then record." : "Point at the floor first, so added things can cast shadows on it."))
                            .font(.headline)
                        if let f = recorder.failed { Text(f).font(.subheadline).foregroundStyle(.red) }
                        Button { recorder.recording ? recorder.stop() : recorder.record() } label: {
                            Label(recorder.recording ? "Stop" : "Record", systemImage: recorder.recording ? "stop.fill" : "record.circle")
                        }
                        .buttonStyle(TapeButtonStyle())
                    }
                }
                .padding(16)
                .background(.regularMaterial)
                .clipShape(RoundedRectangle(cornerRadius: 18))
            }
            .padding()
        }
        .onAppear {
            recorder.shotsDir = store.shotsDir
            recorder.name = "Shot \(store.shots.count + 1)"
            recorder.units = UnitSystem(rawValue: unitsRaw) ?? .metric
            recorder.start()
        }
        .onDisappear { recorder.pause(); store.reloadShots() }
        .onChange(of: recorder.finished) { _, shot in if shot != nil { store.reloadShots() } }
        .sheet(item: $share) { ActivityView(items: $0.items).ignoresSafeArea() }
    }

    private func clock(_ s: Double) -> String { String(format: "%d:%02d", Int(s) / 60, Int(s) % 60) }

    private func shareZip(_ shot: Shot) {
        if let zip = try? Exporters.zip(folder: shot.folder, name: shot.name) { share = SharePayload(items: [zip]) }
    }
}

/// A saved shot: play it, share it for Blender, or delete it.
struct ShotDetailView: View {
    @EnvironmentObject var store: RoomStore
    @Environment(\.dismiss) var dismiss
    var shot: Shot
    @State var share: SharePayload?
    @State var player: AVPlayer?

    var body: some View {
        List {
            Section {
                VideoPlayer(player: player)
                    .frame(height: 320)
                    .listRowInsets(EdgeInsets())
            }
            Section {
                LabeledContent("Length", value: "\(Int(shot.duration.rounded())) seconds")
                LabeledContent("Frames", value: "\(shot.frames) at \(Int(shot.fps)) fps")
                LabeledContent("Recorded", value: Fmt.date(shot.created))
            }
            Section {
                Button { if let z = try? Exporters.zip(folder: shot.folder, name: shot.name) { share = SharePayload(items: [z]) } } label: {
                    Label("Share for Blender (.zip)", systemImage: "square.and.arrow.up")
                }
                Button { share = SharePayload(items: [shot.video]) } label: { Label("Share the video only", systemImage: "film") }
            } footer: {
                Text("The .zip holds the video, the camera path and a Blender script. Keep them together, then run the script in Blender 4.2 or later.")
            }
            Section {
                Button("Delete shot", role: .destructive) { store.delete(shot); dismiss() }
            }
        }
        .navigationTitle(shot.name)
        .onAppear { player = AVPlayer(url: shot.video) }
        .sheet(item: $share) { ActivityView(items: $0.items).ignoresSafeArea() }
    }
}
