import SwiftUI
import UIKit

/// Every number in the room, each with how it was measured.
struct MeasurementsView: View {
    var room: Room
    var units: UnitSystem
    @State var copied = false

    var body: some View {
        List {
            Section {
                TitleBlock(cells: [
                    ("Floor area", Fmt.area(room.floorArea, units)),
                    ("Ceiling", Fmt.length(room.height, units)),
                    ("Around the walls", Fmt.length(room.perimeter, units)),
                    ("Wall to paint", Fmt.area(room.paintableWallArea, units)),
                    ("Volume", Fmt.volume(room.volume, units)),
                    ("Scanned by", room.source == .lidar ? "LiDAR" : (room.source == .traced ? "Tapping" : "Shared")),
                ])
                .listRowInsets(EdgeInsets())
            }

            Section {
                NavigationLink(value: PaintRoute(room: room.id)) {
                    Label("Paint, flooring and skirting", systemImage: "paintbrush.pointed")
                }
            }

            Section {
                ForEach(Array(room.walls.enumerated()), id: \.offset) { i, w in
                    row("Wall \(i + 1)", Fmt.length(w.length, units), w.evidence)
                }
            } header: { Text("Walls") } footer: {
                Text(room.source == .traced ? "Wall lengths come from the corners you tapped. The ceiling height is the one you set." : "Lengths are measured along the inside of each wall.")
            }

            if !room.openings.isEmpty {
                Section {
                    ForEach(Array(room.openings.enumerated()), id: \.offset) { _, o in
                        row("\(o.kind.title) on wall \(o.wall + 1)",
                            "\(Fmt.length(o.width, units)) wide, \(Fmt.length(o.height, units)) high" + (o.kind == .window ? ", \(Fmt.length(o.bottom, units)) up" : ""),
                            o.evidence)
                    }
                } header: { Text("Doors and windows") }
            }

            if !room.scannedItems.isEmpty {
                Section {
                    ForEach(room.scannedItems) { it in row(it.label, Fmt.dims(it.width, it.depth, it.height, units), it.evidence) }
                } header: { Text("Furniture") } footer: { Text("Width × depth × height.") }
            }

            if !room.plannedItems.isEmpty {
                Section {
                    ForEach(room.plannedItems) { it in
                        let fit = FitCheck.evaluate(it, in: room, units: units)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(it.label)
                                Spacer()
                                Image(systemName: fit.fits ? "checkmark.circle.fill" : "xmark.octagon.fill")
                                    .foregroundStyle(fit.fits ? Theme.color(for: .measured) : .red)
                            }
                            Text(Fmt.dims(it.width, it.depth, it.height, units)).font(.footnote).foregroundStyle(.secondary)
                            Text(fit.message).font(.footnote)
                        }
                    }
                } header: { Text("Will it fit?") }
            }

            Section {
                ForEach(Evidence.allCases, id: \.self) { e in
                    HStack(alignment: .firstTextBaseline) {
                        EvidenceChip(evidence: e).frame(width: 96, alignment: .leading)
                        Text(e.explanation).font(.footnote).foregroundStyle(.secondary)
                    }
                }
            } header: { Text("How sure is each number?") }

            Section {
                Button {
                    UIPasteboard.general.string = Exporters.summary(room, units: units)
                    copied = true
                } label: { Label(copied ? "Copied" : "Copy all measurements", systemImage: copied ? "checkmark" : "doc.on.doc") }
            }
        }
    }

    private func row(_ title: String, _ value: String, _ e: Evidence) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(value).font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
            }
            Spacer()
            EvidenceChip(evidence: e)
        }
    }
}

/// Opens the paint and flooring calculator for a room.
struct PaintRoute: Hashable {
    var room: UUID
}

struct PaintScreen: View {
    @EnvironmentObject var store: RoomStore
    @AppStorage("units") var unitsRaw = UnitSystem.localDefault.rawValue
    var roomID: UUID

    var body: some View {
        if let room = store.room(roomID) {
            CalculatorsView(room: room, units: UnitSystem(rawValue: unitsRaw) ?? .metric)
        } else {
            ContentUnavailableView("This room was deleted", systemImage: "trash")
        }
    }
}

/// Paint, flooring, skirting and wallpaper, worked out from the room.
struct CalculatorsView: View {
    var room: Room
    var units: UnitSystem
    @AppStorage("calc.coats") var coats = 2
    @AppStorage("calc.coverage") var coverage = 10.0           // m² per litre
    @AppStorage("calc.ceiling") var ceiling = false
    @AppStorage("calc.waste") var waste = 10.0
    @AppStorage("calc.pack") var pack = 2.0                    // m² per pack
    @AppStorage("calc.board") var board = 2.4                  // m
    @AppStorage("calc.rollW") var rollW = 0.53
    @AppStorage("calc.rollL") var rollL = 10.05

    private var imperial: Bool { units == .imperial }

    var body: some View {
        let paint = Calculators.paint(room, coats: coats, coverage: coverage, ceiling: ceiling)
        let floor = Calculators.flooring(room, wastePercent: waste, packArea: pack)
        let skirt = Calculators.skirting(room, boardLength: board)
        let paper = Calculators.wallpaper(room, rollWidth: rollW, rollLength: rollL)
        Form {
            Section {
                result(imperial ? String(format: "%.1f gallons", paint.litres * 0.264172) : String(format: "%.1f litres", paint.litres),
                       "for \(Fmt.area(paint.area, units)) of \(ceiling ? "walls and ceiling" : "wall"), \(coats) coats")
                Stepper("Coats: \(coats)", value: $coats, in: 1...4)
                Toggle("Paint the ceiling too", isOn: $ceiling)
                Stepper(imperial ? "Coverage: \(Int(coverage * 40.746)) sq ft per gallon" : String(format: "Coverage: %.0f m² per litre", coverage),
                        value: $coverage, in: 6...16, step: 0.5)
            } header: { Text("Paint") } footer: { Text("Doors and windows are taken off. The tin tells you its coverage; most say 10 to 13 m² per litre (about 400 to 500 sq ft per gallon).") }

            Section {
                result(Fmt.area(floor.area, units), "\(floor.packs) packs, including \(Int(waste))% for cutting")
                Stepper("Extra for cutting: \(Int(waste))%", value: $waste, in: 0...25, step: 1)
                Stepper(imperial ? String(format: "Pack covers %.0f sq ft", pack * 10.7639) : String(format: "Pack covers %.2f m²", pack),
                        value: $pack, in: 0.5...5, step: 0.05)
            } header: { Text("Flooring") }

            Section {
                result(Fmt.length(skirt.length, units), "\(skirt.boards) boards of \(Fmt.length(board, units)), with 10% spare")
                Stepper("Board length: \(Fmt.length(board, units))", value: $board, in: 1...5, step: imperial ? 0.3048 : 0.1)
            } header: { Text("Skirting board") } footer: { Text("Door openings are left out.") }

            Section {
                result("\(paper.rolls) rolls", "of \(Fmt.length(rollW, units)) × \(Fmt.length(rollL, units)), with 15% for matching")
                Stepper("Roll width: \(Fmt.length(rollW, units))", value: $rollW, in: 0.4...1.2, step: 0.01)
                Stepper("Roll length: \(Fmt.length(rollL, units))", value: $rollL, in: 5...15, step: 0.05)
            } header: { Text("Wallpaper") }

            Section {
                Text("These are estimates from your scan. Check anything marked guess, and buy a little extra from the same batch.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Paint and flooring")
    }

    private func result(_ big: String, _ small: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(big).font(Theme.numbers(34, relativeTo: .largeTitle)).monospacedDigit()
            Text(small).font(.subheadline).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}
