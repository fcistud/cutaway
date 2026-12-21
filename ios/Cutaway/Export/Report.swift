import SwiftUI
import UIKit

/// The two-page room report: the 3D view, the plan and the headline numbers on page one; every wall, door,
/// window and piece of furniture, the fit checks and the paint and flooring amounts on page two.
/// Made for the people a room gets sent to: a landlord, a builder, a removals firm, a partner.
enum Report {
    static let page = CGSize(width: 595, height: 842)          // A4 in points
    /// Rows per table before "and N more"; keeps page two on one sheet even for a busy LiDAR scan.
    static let maxRows = 14

    @MainActor
    static func pdf(_ room: Room, units: UnitSystem) throws -> URL {
        let url = Exporters.file(room.name + " report", "pdf")
        var box = CGRect(origin: .zero, size: page)
        let info = [kCGPDFContextTitle as String: room.name + " room report",
                    kCGPDFContextCreator as String: "Cutaway"] as CFDictionary
        guard let ctx = CGContext(url as CFURL, mediaBox: &box, info) else { throw CocoaError(.fileWriteUnknown) }
        let snapshot = RoomScene.snapshot(room, size: CGSize(width: 1640, height: 960))
        let link = ShareCodec.link(for: room)?.absoluteString
        let qr = link.flatMap { $0.count < 1500 ? ShareMedia.qr($0) : nil }
        let made = Date()
        let pages: [AnyView] = [
            AnyView(ReportPageOne(room: room, units: units, snapshot: snapshot, made: made)),
            AnyView(ReportPageTwo(room: room, units: units, qr: qr, made: made)),
        ]
        for view in pages {
            let renderer = ImageRenderer(content: view.frame(width: page.width, height: page.height))
            renderer.render { _, draw in
                ctx.beginPDFPage(nil)
                draw(ctx)
                ctx.endPDFPage()
            }
        }
        ctx.closePDF()
        return url
    }

    /// How exact the room is, for the report: area, ceiling, drift found on the way round and the tape check.
    static func exactness(_ room: Room, units: UnitSystem) -> [(String, String)] {
        var rows = [("Floor area", "\(Fmt.area(room.floorArea, units)) \(Fmt.areaError(Accuracy.areaError(room), units))"),
                    ("Ceiling", "\(Fmt.length(room.height, units)) \(Fmt.error(Accuracy.heightError(room), units))")]
        if room.source == .traced {
            rows.append(("Drift on the way round", room.closure.map { "\(Fmt.length(max($0, 0.01), units)), shared out" } ?? "not checked"))
        }
        if let t = room.tapeCheck {
            rows.append(("Tape check", "\(t.what) \(Fmt.length(t.tape, units)), Cutaway had \(Fmt.length(t.app, units))" + (t.applied ? ", corrected" : "")))
        } else {
            rows.append(("Tape check", "not yet"))
        }
        return rows
    }

    /// The paint, flooring, skirting and wallpaper amounts, using whatever the person last set in the calculators.
    static func estimates(_ room: Room, units: UnitSystem) -> [(String, String)] {
        let d = UserDefaults.standard
        func num(_ key: String, _ fallback: Double) -> Double { d.object(forKey: key) as? Double ?? fallback }
        let coats = d.object(forKey: "calc.coats") as? Int ?? 2
        let paint = Calculators.paint(room, coats: coats, coverage: num("calc.coverage", 10), ceiling: d.bool(forKey: "calc.ceiling"))
        let floor = Calculators.flooring(room, wastePercent: num("calc.waste", 10), packArea: num("calc.pack", 2))
        let board = num("calc.board", 2.4)
        let skirt = Calculators.skirting(room, boardLength: board)
        let paper = Calculators.wallpaper(room, rollWidth: num("calc.rollW", 0.53), rollLength: num("calc.rollL", 10.05))
        let litres = units == .imperial ? String(format: "%.1f gallons", paint.litres * 0.264172) : String(format: "%.1f litres", paint.litres)
        return [
            ("Paint", "\(litres) for \(coats) coats over \(Fmt.area(paint.area, units))"),
            ("Flooring", "\(Fmt.area(floor.area, units)), \(floor.packs) packs, with extra for cutting"),
            ("Skirting board", "\(Fmt.length(skirt.length, units)), \(skirt.boards) boards of \(Fmt.length(board, units))"),
            ("Wallpaper", "\(paper.rolls) rolls, with 15% for matching"),
        ]
    }
}

private struct ReportHeader: View {
    var room: Room
    var units: UnitSystem
    var subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(room.name).font(Theme.numbers(30)).lineLimit(1).minimumScaleFactor(0.6)
                    Text(subtitle).font(.system(size: 10, weight: .semibold))
                }
                Spacer(minLength: 16)
                Text(Fmt.area(room.floorArea, units)).font(Theme.numbers(30)).monospacedDigit()
            }
            .padding(.horizontal, 28).padding(.top, 22).padding(.bottom, 10)
            TapeTicks().frame(height: 9)
        }
        .background(Theme.tape)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.ink).frame(height: 1.5) }
    }
}

private struct ReportFooter: View {
    var made: Date
    var pageNumber: Int

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Measured with Cutaway, free on iPhone. Made \(made.formatted(date: .long, time: .omitted)).")
            Spacer()
            Text("Page \(pageNumber) of 2")
        }
        .font(.system(size: 8.5))
        .foregroundStyle(Theme.ink.opacity(0.75))
        .padding(.horizontal, 28).padding(.bottom, 18)
    }
}

private struct ReportPageOne: View {
    var room: Room
    var units: UnitSystem
    var snapshot: UIImage?
    var made: Date

    var body: some View {
        VStack(spacing: 0) {
            ReportHeader(room: room, units: units, subtitle: "Room report")
            VStack(spacing: 14) {
                if let s = snapshot {
                    Image(uiImage: s).resizable().aspectRatio(contentMode: .fill)
                        .frame(height: 236).clipped()
                        .overlay(Rectangle().stroke(Theme.ink, lineWidth: 1))
                }
                PlanImage(room: room, units: units, labels: true, scaleBar: true, padding: 34)
                    .frame(height: 320)
                    .background(Color.white)
                    .overlay(Rectangle().stroke(Theme.ink, lineWidth: 1))
                TitleBlock(cells: [
                    ("Floor area", Fmt.area(room.floorArea, units)),
                    ("Ceiling", Fmt.length(room.height, units)),
                    ("Around the walls", Fmt.length(room.perimeter, units)),
                    ("Wall to paint", Fmt.area(room.paintableWallArea, units)),
                    ("Volume", Fmt.volume(room.volume, units)),
                    ("Measured by", room.source.title),
                ])
            }
            .padding(.horizontal, 28).padding(.top, 18)
            Spacer(minLength: 0)
            ReportFooter(made: made, pageNumber: 1)
        }
        .foregroundStyle(Theme.ink)
        .background(Theme.sheet)
        .environment(\.colorScheme, .light)
    }
}

private struct ReportPageTwo: View {
    var room: Room
    var units: UnitSystem
    var qr: UIImage?
    var made: Date

    var body: some View {
        VStack(spacing: 0) {
            ReportHeader(room: room, units: units, subtitle: "Every measurement, and how sure it is")
            HStack(alignment: .top, spacing: 18) {
                VStack(alignment: .leading, spacing: 12) {
                    ReportTable(title: "Walls", rows: room.walls.enumerated().map { i, w in
                        ReportRow(name: "Wall \(i + 1)", value: "\(Fmt.length(w.length, units)) \(Fmt.error(Accuracy.wallError(w), units))",
                                  evidence: w.evidence)
                    })
                    if !room.openings.isEmpty {
                        ReportTable(title: "Doors and windows", rows: room.openings.map { o in
                            ReportRow(name: "\(o.kind.title), wall \(o.wall + 1)",
                                      value: "\(Fmt.length(o.width, units)) × \(Fmt.length(o.height, units))" + (o.kind == .window ? ", sill \(Fmt.length(o.bottom, units))" : ""),
                                      evidence: o.evidence)
                        })
                    }
                    if !room.scannedItems.isEmpty {
                        ReportTable(title: "Furniture (width × depth × height)", rows: room.scannedItems.map { it in
                            ReportRow(name: it.label, value: Fmt.dims(it.width, it.depth, it.height, units), evidence: it.evidence)
                        })
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .leading, spacing: 12) {
                    if !room.plannedItems.isEmpty {
                        ReportTable(title: "Will it fit?", rows: room.plannedItems.map { it -> ReportRow in
                            let fit = FitCheck.evaluate(it, in: room, units: units)
                            return ReportRow(name: it.label + (fit.fits ? ": fits" : ": doesn't fit"),
                                             value: Fmt.dims(it.width, it.depth, it.height, units), evidence: nil)
                        })
                    }
                    ReportTable(title: "Paint and flooring", rows: Report.estimates(room, units: units).map {
                        ReportRow(name: $0.0, value: $0.1, evidence: nil)
                    })
                    ReportTable(title: "How exact", rows: Report.exactness(room, units: units).map {
                        ReportRow(name: $0.0, value: $0.1, evidence: nil)
                    })
                    VStack(alignment: .leading, spacing: 4) {
                        Text("How sure is each number?").font(.system(size: 10, weight: .bold))
                        ForEach(Evidence.allCases, id: \.self) { e in
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text(e.word).font(.system(size: 8.5, weight: .semibold)).foregroundStyle(Theme.color(for: e))
                                    .frame(width: 52, alignment: .leading)
                                Text(e.explanation).font(.system(size: 8.5))
                            }
                        }
                    }
                    if let qr = qr {
                        HStack(spacing: 10) {
                            Image(uiImage: qr).interpolation(.none).resizable().frame(width: 92, height: 92)
                            Text("Scan to open this room in 3D in any browser. Nothing to install.")
                                .font(.system(size: 9)).fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.top, 4)
                    }
                }
                .frame(width: 214, alignment: .leading)
            }
            .padding(.horizontal, 28).padding(.top, 18)
            Spacer(minLength: 0)
            Text("Amounts are estimates from the scan, using the settings in Cutaway's calculators. ± is the typical error: most sizes are closer, nearly all within twice it. Check anything marked guess before you buy or build.")
                .font(.system(size: 8.5)).foregroundStyle(Theme.ink.opacity(0.75))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 28).padding(.bottom, 6)
            ReportFooter(made: made, pageNumber: 2)
        }
        .foregroundStyle(Theme.ink)
        .background(Theme.sheet)
        .environment(\.colorScheme, .light)
    }
}

private struct ReportRow {
    var name: String
    var value: String
    var evidence: Evidence?
}

private struct ReportTable: View {
    var title: String
    var rows: [ReportRow]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.system(size: 10, weight: .bold)).padding(.bottom, 4)
            Rectangle().fill(Theme.ink).frame(height: 1)
            ForEach(Array(rows.prefix(Report.maxRows).enumerated()), id: \.offset) { _, r in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(r.name).font(.system(size: 9)).lineLimit(1)
                    Spacer(minLength: 4)
                    Text(r.value).font(.system(size: 9)).monospacedDigit().lineLimit(2).multilineTextAlignment(.trailing)
                    if let e = r.evidence {
                        Text(e.word).font(.system(size: 7.5, weight: .semibold)).foregroundStyle(Theme.color(for: e))
                            .frame(width: 44, alignment: .trailing)
                    }
                }
                .padding(.vertical, 3)
                .overlay(alignment: .bottom) { Rectangle().fill(Theme.grid).frame(height: 0.75) }
            }
            if rows.count > Report.maxRows {
                Text("and \(rows.count - Report.maxRows) more: export Measurements (.csv) for the full list")
                    .font(.system(size: 8)).foregroundStyle(Theme.ink.opacity(0.75)).padding(.top, 3)
            }
        }
    }
}
