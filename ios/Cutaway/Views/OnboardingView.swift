import SwiftUI
import RoomPlan

/// Shown once. The example flat turns slowly while you read one sentence, then you measure a room or look around
/// the example first. Camera permission is asked for later, when a scan starts.
struct OnboardingView: View {
    var onMeasure: () -> Void
    var onExample: () -> Void
    @AppStorage("units") var unitsRaw = UnitSystem.localDefault.rawValue
    let example = Room.sample
    let hasLiDAR = RoomCaptureSession.isSupported

    private var units: UnitSystem { UnitSystem(rawValue: unitsRaw) ?? .metric }

    var body: some View {
        VStack(spacing: 0) {
            TapeTicks(color: Theme.ink)
                .frame(height: 10)
                .padding(.top, 4)
                .background(Theme.tape.ignoresSafeArea(edges: .top))
                .overlay(alignment: .bottom) { Rectangle().fill(Theme.ink).frame(height: 2) }

            Room3DView(room: example, interactive: false, autoSpin: true, zoom: 1.12)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .bottomLeading) {
                    // The drawing's title block: what you get for every room you measure.
                    HStack(spacing: 0) {
                        cell("Example flat", nil)
                        cell("Floor", Fmt.area(example.floorArea, units))
                        cell("Ceiling", Fmt.length(example.height, units))
                    }
                    .foregroundStyle(Theme.pen)
                    .sheetBorder()
                    .fixedSize()
                    .padding(16)
                    .accessibilityElement(children: .combine)
                }
                .accessibilityLabel("An example flat in 3D, with its floor area and ceiling height")

            Rectangle().fill(Theme.pen).frame(height: 1.5)

            VStack(alignment: .leading, spacing: 0) {
                Text("Measure a room by walking around it.")
                    .font(Theme.numbers(40, relativeTo: .largeTitle))
                    .foregroundStyle(Theme.pen)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text(hasLiDAR
                     ? "Cutaway draws the floor plan and a 3D model as you go, with every wall, door and window measured. It's free: no account, no ads, nothing to unlock."
                     : "Tap the corners of a room and Cutaway draws the floor plan and a 3D model, with every wall measured. It's free: no account, no ads, nothing to unlock.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 10)
                Button("Measure my first room", action: onMeasure)
                    .buttonStyle(TapeButtonStyle())
                    .padding(.top, 22)
                    .accessibilityIdentifier("onboarding.measure")
                Button("Look around the example flat first", action: onExample)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.pen)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .padding(.top, 4)
                    .accessibilityIdentifier("onboarding.example")
            }
            .padding(.horizontal, 24)
            .padding(.top, 24)
            .padding(.bottom, 8)
            .background(Theme.paper)
        }
        .background(Theme.stage)
    }

    private func cell(_ name: String, _ value: String?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let value = value {
                Text(name).font(.caption2).foregroundStyle(.secondary)
                Text(value).font(Theme.numbers(19)).monospacedDigit()
            } else {
                Text(name).font(Theme.heading(19))
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .frame(maxHeight: .infinity, alignment: value == nil ? .center : .leading)
        .overlay(alignment: .leading) { if value != nil { Rectangle().fill(Theme.rule).frame(width: 1) } }
    }
}
