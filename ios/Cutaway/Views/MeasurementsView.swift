import SwiftUI
import UIKit

/// Every number in the room, each with how it was measured and how exact it is, ruled like the schedules on an
/// architect's drawing.
struct MeasurementsView: View {
    var room: Room
    var units: UnitSystem
    /// Opens "Check with a tape".
    var onTapeCheck: () -> Void = {}
    /// Opens "Compare measurements", when there's another room to compare with.
    var onCompare: (() -> Void)? = nil
    @State var copied = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                TitleBlock(cells: [
                    ("Wall to paint", Fmt.area(room.paintableWallArea, units)),
                    ("Volume", Fmt.volume(room.volume, units)),
                    ("Measured by", room.source.method),
                ])

                NavigationLink(value: PaintRoute(room: room.id)) {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Paint, flooring and skirting").font(.body.weight(.semibold))
                            Text("How much to buy for this room").font(.footnote).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                    .foregroundStyle(Theme.pen)
                    .padding(.horizontal, 14).padding(.vertical, 12)
                    .background(Theme.tape.opacity(0.22))
                    .sheetBorder()
                    .contentShape(Rectangle())
                }
                .buttonStyle(SheetPressStyle())
                .padding(.top, 12)
                .accessibilityIdentifier("numbers.paint")

                heading("How exact")
                ScheduleTable(rows: exactness)
                note("± is the typical error: most sizes are closer than that, and nearly all are within twice it.")
                HStack(spacing: 10) {
                    Button(action: onTapeCheck) { Text("Check with a tape") }
                        .buttonStyle(TapeButtonStyle(prominent: false, height: 46))
                        .accessibilityIdentifier("numbers.tape")
                    if let compare = onCompare {
                        Button(action: compare) { Text("Compare") }
                            .buttonStyle(TapeButtonStyle(prominent: false, height: 46))
                            .accessibilityIdentifier("numbers.compare")
                    }
                }
                .padding(.top, 10)

                heading("Walls")
                ScheduleTable(rows: room.walls.indices.map { i in
                    ScheduleRow(name: "Wall \(i + 1)", value: Fmt.length(room.walls[i].length, units),
                                error: Fmt.error(Accuracy.wallError(room.walls[i]), units), evidence: room.walls[i].evidence)
                })
                note(room.source == .traced ? "Wall lengths come from the corners you tapped. The ceiling height is the one you set."
                                            : "Lengths are measured along the inside of each wall.")

                if !room.openings.isEmpty {
                    heading("Doors and windows")
                    ScheduleTable(rows: room.openings.map { o in
                        ScheduleRow(name: "\(o.kind.title) on wall \(o.wall + 1)",
                                    value: "\(Fmt.length(o.width, units)) wide, \(Fmt.length(o.height, units)) high"
                                        + (o.kind == .window ? ", \(Fmt.length(o.bottom, units)) up" : ""),
                                    error: Fmt.error(Accuracy.openingError(o), units), evidence: o.evidence)
                    })
                }

                if !room.scannedItems.isEmpty {
                    heading("Furniture")
                    ScheduleTable(rows: room.scannedItems.map { it in
                        ScheduleRow(name: it.label, value: Fmt.dims(it.width, it.depth, it.height, units),
                                    error: Fmt.error(Accuracy.itemError(it), units), evidence: it.evidence)
                    })
                    note("Width × depth × height.")
                }

                if !room.plannedItems.isEmpty {
                    heading("Will it fit?")
                    ScheduleTable(rows: room.plannedItems.map { it in
                        let fit = FitCheck.evaluate(it, in: room, units: units)
                        let status: (text: String, color: Color) = !fit.fits ? ("Doesn't fit", Color.red)
                            : (fit.tight ? ("Only just", Theme.color(for: .estimated)) : ("Fits", Theme.color(for: .measured)))
                        return ScheduleRow(name: it.label, value: Fmt.dims(it.width, it.depth, it.height, units),
                                           detail: fit.message, status: status)
                    })
                }

                heading("How sure is each number?")
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Evidence.allCases, id: \.self) { e in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            EvidenceChip(evidence: e).frame(width: 92, alignment: .leading)
                            Text(e.explanation).font(.footnote).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                Button {
                    UIPasteboard.general.string = Exporters.summary(room, units: units)
                    copied = true
                } label: { Text(copied ? "Copied" : "Copy all measurements") }
                    .buttonStyle(TapeButtonStyle(prominent: false, height: 46))
                    .padding(.top, 22)
            }
            .padding(16)
        }
        .background(Theme.desk)
    }

    /// The room's errors in one table: area, walls, ceiling, drift on the way round, and the tape check.
    private var exactness: [ScheduleRow] {
        var rows = [ScheduleRow(name: "Floor area", value: Fmt.area(room.floorArea, units),
                                error: Fmt.areaError(Accuracy.areaError(room), units))]
        if let range = Accuracy.wallErrorRange(room) {
            let a = Fmt.error(range.0, units), b = Fmt.error(range.1, units)
            rows.append(ScheduleRow(name: "Walls", value: a == b ? a : "\(a) to \(b.dropFirst(2))"))
        }
        rows.append(ScheduleRow(name: "Ceiling", value: Fmt.length(room.height, units),
                                error: Fmt.error(Accuracy.heightError(room), units)))
        if room.source == .traced {
            if let c = room.closure {
                rows.append(ScheduleRow(name: "Drift on the way round", value: Fmt.length(max(c, 0.01), units),
                                        detail: "Found by coming back to the first corner, and shared out between the walls."))
            } else {
                rows.append(ScheduleRow(name: "Drift on the way round", value: "not checked",
                                        detail: "The tracing didn't finish at the first corner, so drift couldn't be measured."))
            }
        }
        if let t = room.tapeCheck {
            let off = abs(t.difference) < 0.005 ? "matched" : "\(Fmt.length(abs(t.difference), units)) \(t.difference > 0 ? "long" : "short")"
            rows.append(ScheduleRow(name: "Tape check", value: "\(t.what): \(Fmt.length(t.tape, units))",
                                    detail: "Cutaway had \(Fmt.length(t.app, units)), \(off)." + (t.applied ? " The room was corrected to match." : ""),
                                    status: ("Checked", Theme.color(for: .measured))))
        } else {
            rows.append(ScheduleRow(name: "Tape check", value: "not yet",
                                    detail: "Measure one wall with a tape to check the scale. It beats any scan."))
        }
        return rows
    }

    private func heading(_ text: String) -> some View {
        Text(text)
            .font(Theme.heading(19, relativeTo: .headline))
            .foregroundStyle(Theme.pen)
            .padding(.top, 22).padding(.bottom, 6)
            .accessibilityAddTraits(.isHeader)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.footnote).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 6)
    }
}

struct ScheduleRow {
    var name: String
    var value: String
    /// "± 3 cm", shown beside the value.
    var error: String? = nil
    var evidence: Evidence? = nil
    var detail: String? = nil
    /// A word in colour on the right, such as "Fits".
    var status: (text: String, color: Color)? = nil
}

/// Rows of a drawing's schedule: what, how big, how exact and how sure.
struct ScheduleTable: View {
    var rows: [ScheduleRow]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(rows.indices, id: \.self) { i in
                let r = rows[i]
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(r.name).font(.body)
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(r.value).font(Theme.numbers(19, relativeTo: .body)).monospacedDigit()
                            if let e = r.error {
                                Text(e).font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                            }
                        }
                        if let detail = r.detail {
                            Text(detail).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 8)
                    if let e = r.evidence { EvidenceChip(evidence: e) }
                    if let s = r.status {
                        Text(s.text).font(.footnote.weight(.semibold)).foregroundStyle(s.color)
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .accessibilityElement(children: .combine)
                if i < rows.count - 1 { Rectangle().fill(Theme.rule).frame(height: 1) }
            }
        }
        .foregroundStyle(Theme.pen)
        .sheetBorder()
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
        .onDesk()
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
