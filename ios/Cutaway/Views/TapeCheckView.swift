import SwiftUI

/// Check one size with a tape measure, and correct the room to match if it's out. blender-anything sets a scene's
/// scale from one known size and says a tape measure beats any scan; this is that, for a room.
struct TapeCheckView: View {
    var room: Room
    var units: UnitSystem
    var onDone: (Room) -> Void
    @Environment(\.dismiss) var dismiss
    /// A wall's index, or `room.walls.count` for the ceiling.
    @State var choice = 0
    @State var tape = 0.0
    @State var started = false

    private var isCeiling: Bool { choice >= room.walls.count }
    private var appValue: Double { isCeiling ? room.height : room.walls[choice].length }
    private var appError: Double { isCeiling ? Accuracy.heightError(room) : Accuracy.wallError(room.walls[choice]) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("What did you measure?", selection: $choice) {
                        ForEach(room.walls.indices, id: \.self) { i in
                            Text("Wall \(i + 1), \(Fmt.length(room.walls[i].length, units))").tag(i)
                        }
                        Text("Ceiling height, \(Fmt.length(room.height, units))").tag(room.walls.count)
                    }
                    .pickerStyle(.navigationLink)
                    .accessibilityIdentifier("tape.what")
                    LengthField(title: "Your tape says", metres: $tape, units: units)
                        .accessibilityIdentifier("tape.value")
                } footer: {
                    Text(isCeiling
                         ? "Measure from the floor to the ceiling, against a wall."
                         : "Measure along the bottom of the wall, from corner to corner. The longest wall you can measure in one go makes the best check. The plan shows which wall is which.")
                }

                if tape > 0.05 {
                    Section {
                        verdict
                        Button {
                            onDone(Accuracy.checked(room, wall: isCeiling ? nil : choice, tape: tape, correct: true))
                            dismiss()
                        } label: {
                            Text(isCeiling ? "Set the ceiling to \(Fmt.length(tape, units))" : "Correct the whole room to match")
                        }
                        .accessibilityIdentifier("tape.correct")
                        Button("Keep Cutaway's sizes, but note the check") {
                            onDone(Accuracy.checked(room, wall: isCeiling ? nil : choice, tape: tape, correct: false))
                            dismiss()
                        }
                    } footer: {
                        Text(isCeiling ? "Only the ceiling height changes."
                                       : "Every wall, door, window and piece of scanned furniture is scaled by the same amount. Furniture you're trying keeps the size you gave it.")
                    }
                }
            }
            .onDesk()
            .doneOverKeyboard()
            .navigationTitle("Check with a tape")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .onAppear {
                // start with the longest wall, the best single check of the scale (once: the picker comes back here)
                guard !started else { return }
                started = true
                if let longest = room.walls.indices.max(by: { room.walls[$0].length < room.walls[$1].length }) { choice = longest }
                if room.walls.isEmpty { choice = 0 }
                if ScreenshotMode.on { tape = ((appValue - 0.03) * 100).rounded() / 100 }      // a check that's 3 cm out
            }
        }
    }

    /// How Cutaway's number compares with the tape, and whether the difference is more than its error.
    private var verdict: some View {
        let diff = appValue - tape
        let pct = abs(diff) / tape * 100
        let within = abs(diff) <= 2 * (appError * appError + Accuracy.tapeError * Accuracy.tapeError).squareRoot()
        let direction = diff > 0 ? "long" : "short"
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("Cutaway")
                Spacer()
                Text("\(Fmt.length(appValue, units)) \(Fmt.error(appError, units))").monospacedDigit()
            }
            HStack(alignment: .firstTextBaseline) {
                Text("Your tape")
                Spacer()
                Text(Fmt.length(tape, units)).monospacedDigit()
            }
            Text(abs(diff) < 0.005
                 ? "They agree."
                 : "Cutaway is \(Fmt.length(abs(diff), units)) \(direction) (\(String(format: "%.1f", pct))%). " +
                   (within ? "That's within its measuring error, so correcting is optional."
                           : "That's more than its measuring error, so correct the room to match."))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(within ? Theme.color(for: .measured) : Theme.color(for: .estimated))
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}
