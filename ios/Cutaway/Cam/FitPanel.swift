import SwiftUI

/// "Will it fit?", live: pick a kind of thing, then pull a strip of its real sizes along. Each is taped out on your
/// own floor as it goes past.
struct FitPanel: View {
    @ObservedObject var model: CameraModel
    @ObservedObject var stage: LiveStage
    var units: UnitSystem
    var onOwnSize: () -> Void
    @State private var shown: SizeOption.ID?
    @State private var shopping = false

    /// The kinds of thing people most often measure for come first.
    static let order = ["beds", "sofas", "tvs", "desks", "dining", "wardrobes", "kitchen", "rugs", "coffee", "drawers", "shelves", "kids", "music", "fitness", "trees"]
    private var categories: [SizeCategory] { FitPanel.order.compactMap { Sizes.category($0) } }

    var body: some View {
        VStack(spacing: 8) {
            if !model.gaps.isEmpty { gaps }
            ScrollViewReader { reader in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(categories) { c in
                            let on = model.category == c.id
                            Button { model.choose(category: c.id) } label: {
                                Text(FitPanel.short(c)).font(Theme.heading(18, relativeTo: .subheadline))
                                    .foregroundStyle(on ? Theme.ink : .white)
                                    .padding(.horizontal, 13).frame(minHeight: 40)
                                    .background(on ? Theme.tape : Theme.ink.opacity(0.72))
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(on ? .isSelected : [])
                            .accessibilityIdentifier("fit.\(c.id)")
                            .id(c.id)
                        }
                    }
                    .padding(.horizontal, 12)
                }
                .onAppear { reader.scrollTo(model.category, anchor: .center) }
            }
            VStack(spacing: 0) {
                sizes
                HStack(spacing: 0) {
                    toggle("Furniture", "sofa.fill", model.showsFurniture) { model.showsFurniture.toggle() }
                    toggle("All sizes", "square.on.square.dashed", model.showsAllSizes) { model.showsAllSizes.toggle() }
                    toggle("Your size", "ruler", false, onOwnSize)
                    toggle("From a shop", "link", false) { shopping = true }.accessibilityIdentifier("fit.shop")
                    if let c = model.sizeCategory, c.hasRegions {
                        Menu {
                            Picker("Sizes sold in", selection: $model.region) { ForEach(SizeRegion.allCases) { Text($0.title).tag($0) } }
                        } label: { foot(model.region.title, "globe", false) }
                        .accessibilityLabel("Sizes sold in \(model.region.title)")
                    }
                }
            }
            .background(Theme.ink.opacity(0.82))
        }
        .sheet(isPresented: $shopping) {
            ShopImportView(units: units) { p in shopping = false; model.choose(p) }.tint(Theme.accent)
        }
        .onAppear { shown = model.option?.id }
        .onChange(of: model.option) { _, o in if shown != o?.id { shown = o?.id } }
        .onChange(of: model.region) { _, _ in model.tapeOut() }
    }

    static func short(_ c: SizeCategory) -> String {
        ["kids": "Cots", "sofas": "Sofas", "drawers": "Drawers", "shelves": "Bookcases", "kitchen": "Kitchen", "music": "Pianos", "fitness": "Exercise",
         "trees": "Trees", "dining": "Dining tables", "coffee": "Coffee tables"][c.id] ?? c.name
    }

    /// The few names that are too long for the strip.
    static func short(_ o: SizeOption) -> String { ["Two-and-a-half-seat": "2½-seat sofa"][o.name] ?? o.name }

    /// The strip: one size a hand's width, on a tape that stops at each.
    private var sizes: some View {
        GeometryReader { g in
            let cell: CGFloat = 144
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 0) {
                    ForEach(model.options) { o in
                        let on = o.id == model.option?.id
                        VStack(spacing: 0) {
                            Text(FitPanel.short(o)).font(Theme.numbers(21, relativeTo: .headline)).lineLimit(1).minimumScaleFactor(0.7)
                            Text(o.nominal ?? floor(o)).font(Theme.heading(16, relativeTo: .subheadline)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7).opacity(0.75)
                        }
                        .foregroundStyle(Theme.ink)
                        .padding(.top, 10).padding(.horizontal, 6)
                        .frame(width: cell, height: 62)
                        .contentShape(Rectangle())
                        .onTapGesture { withAnimation(.snappy) { shown = o.id } }
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
                        .id(o.id)
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, max(0, (g.size.width - cell) / 2), for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $shown, anchor: .center)
            .background(alignment: .top) { TapeTicks(color: Theme.ink).frame(height: 9).scaleEffect(y: -1) }
            .background(Theme.tape)
            .overlay(alignment: .top) { Triangle().fill(FinderButton.red).frame(width: 14, height: 9) }
        }
        .frame(height: 62)
        .onChange(of: shown) { _, id in
            if let id = id, id != model.option?.id, let o = model.options.first(where: { $0.id == id }) { model.choose(o) }
        }
        .accessibilityIdentifier("fit.sizes")
    }

    private func floor(_ o: SizeOption) -> String {
        let k = units == .imperial ? 1 / 0.0254 : 100
        return "\(Int((o.w * k).rounded())) × \(Int((o.d * k).rounded()))" + (units == .imperial ? " in" : " cm")
    }

    /// How much floor is left on each side, once there are walls to measure to.
    private var gaps: some View {
        HStack(spacing: 6) {
            ForEach(model.gaps.filter { $0.side != .back || $0.metres > 0.03 }) { g in
                let tight = g.metres < 0.6
                HStack(spacing: 5) {
                    Text(g.side.rawValue).opacity(0.8)
                    Text(Fmt.length(Double(g.metres), units)).monospacedDigit()
                }
                .font(Theme.heading(17, relativeTo: .subheadline))
                .foregroundStyle(tight ? .white : Theme.ink)
                .padding(.horizontal, 9).padding(.vertical, 4)
                .background(tight ? FinderButton.red : .white)
                .accessibilityElement(children: .combine)
                .accessibilityHint(tight ? "Too tight to walk past comfortably" : "")
            }
        }
        .padding(.horizontal, 12)
    }

    private func toggle(_ t: String, _ symbol: String, _ on: Bool, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { foot(t, symbol, on) }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func foot(_ t: String, _ symbol: String, _ on: Bool) -> some View {
        VStack(spacing: 2) {
            Image(systemName: symbol).font(.system(size: 16, weight: .semibold)).frame(height: 20)
            Text(t).font(Theme.heading(15, relativeTo: .caption)).lineLimit(1).minimumScaleFactor(0.8)
        }
        .foregroundStyle(on ? Theme.tape : .white.opacity(0.85))
        .frame(maxWidth: .infinity, minHeight: 48)
        .contentShape(Rectangle())
    }
}

struct Triangle: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY)); p.addLine(to: CGPoint(x: r.midX, y: r.maxY)); p.closeSubpath()
        return p
    }
}

/// Three tapes for a size of your own.
struct OwnSizeSheet: View {
    var units: UnitSystem
    var onDone: (SIMD3<Double>) -> Void
    @Environment(\.dismiss) private var dismiss
    @AppStorage("own.w") private var w = 1.8
    @AppStorage("own.d") private var d = 0.9
    @AppStorage("own.h") private var h = 0.8

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                row("Width", $w, 4)
                row("Depth", $d, 4)
                row("Height", $h, 3)
                Spacer(minLength: 0)
                Button("Tape it out") { onDone(SIMD3<Double>(w, d, h)); dismiss() }.buttonStyle(TapeButtonStyle())
            }
            .padding(.vertical, 16)
            .background(Theme.desk)
            .navigationTitle("Your size")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .presentationDetents([.height(440), .large])
    }

    private func row(_ t: String, _ v: Binding<Double>, _ most: Double) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(t).font(Theme.heading(20, relativeTo: .headline))
                Spacer()
                Text(Fmt.length(v.wrappedValue, units)).font(Theme.numbers(26)).monospacedDigit()
            }
            .foregroundStyle(Theme.pen)
            .padding(.horizontal, 16)
            TapeDial(value: v, range: 0.1...most, units: units, pointsPerMetre: 420, name: t).frame(height: 56)
                .overlay(Rectangle().strokeBorder(Theme.ink, lineWidth: 1.5))
        }
    }
}
