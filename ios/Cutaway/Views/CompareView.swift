import SwiftUI

/// Two measurements of the same room side by side: measure it again (or trace it as well as scanning it) and see
/// where they disagree. Like blender-anything checking a solve against a scan, a difference bigger than both
/// measurements' errors is marked to check with a tape, not averaged away.
struct CompareView: View {
    var room: Room
    var others: [Room]
    var units: UnitSystem
    @Environment(\.dismiss) var dismiss
    @State var otherID: UUID?

    var body: some View {
        NavigationStack {
            Group {
                if let other = others.first(where: { $0.id == otherID }) {
                    result(other)
                } else {
                    picker
                }
            }
            .onDesk()
            .navigationTitle("Compare measurements")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                // for screenshots: the example flat against its traced copy
                if ScreenshotMode.on, otherID == nil {
                    otherID = others.first { $0.source == .traced && $0.name.hasPrefix(room.name) }?.id
                }
            }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    private var picker: some View {
        List {
            Section {
                ForEach(others) { other in
                    Button { otherID = other.id } label: {
                        HStack(spacing: 12) {
                            PlanImage(room: other, units: units, labels: false, scaleBar: false, padding: 4, adaptive: true)
                                .frame(width: 48, height: 48)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(other.name).foregroundStyle(.primary)
                                Text("\(Fmt.area(other.floorArea, units)), \(other.walls.count) walls, \(other.source.title.lowercased())")
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .accessibilityIdentifier("compare.room")
                }
            } header: {
                Text("Another measurement of \(room.name)")
            } footer: {
                Text("Measure the room a second time, or trace it as well as scanning it, then pick that measurement here. Walls are paired up by their lengths, whichever corner each started from.")
            }
        }
    }

    private func result(_ other: Room) -> some View {
        let c = Accuracy.compare(room, with: other)
        return List {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(summary(c)).font(.headline).fixedSize(horizontal: false, vertical: true)
                    Text("\(room.name) against \(other.name). A difference is marked when it's more than twice the two measurements' errors together.")
                        .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 4)
            }
            if !c.walls.isEmpty {
                Section("Walls") { ForEach(c.walls) { row($0) } }
            } else if let counts = c.counts {
                Section {
                    Text("These have \(counts.0) and \(counts.1) walls, so only the totals can be compared. Was a corner missed in one of them?")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
            Section("Totals") {
                ForEach(c.totals) { p in
                    row(p, area: p.name == "Floor area")
                }
            }
            Section {
                Button("Compare with a different room") { otherID = nil }
            }
        }
    }

    private func summary(_ c: Accuracy.Comparison) -> String {
        let typical = c.typicalDifference.map { " Walls typically differ by \(Fmt.length($0, units))." } ?? ""
        switch c.toCheck {
        case 0: return "They agree to within their measuring errors." + typical
        case 1: return "One size differs by more than the measuring error: check it with a tape." + typical
        default: return "\(c.toCheck) sizes differ by more than the measuring error: check them with a tape." + typical
        }
    }

    private func row(_ p: Accuracy.Pair, area: Bool = false) -> some View {
        let show: (Double) -> String = { area ? Fmt.area($0, units) : Fmt.length($0, units) }
        let diff = abs(p.difference)
        return HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(p.name)
                Text("\(show(p.mine)) and \(show(p.theirs))").font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(diff < 0.0005 ? "same" : (area ? Fmt.area(diff, units) : Fmt.length(diff, units)) + " apart")
                    .font(.subheadline).monospacedDigit()
                Text(p.check ? "check" : "agrees")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(p.check ? Theme.color(for: .estimated) : Theme.color(for: .measured))
            }
        }
        .accessibilityElement(children: .combine)
    }
}
